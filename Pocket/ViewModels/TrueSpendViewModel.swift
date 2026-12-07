import Foundation
import Observation
import SwiftData

/// Settlement progress state for a single shared expense.
public enum SharedObligationProgress: Equatable, Sendable {
    case noObligation
    case unsettled
    case partiallySettled(settledPaise: Int64, totalObligationPaise: Int64)
    case fullySettled

    public var label: String {
        switch self {
        case .noObligation:
            return "No balance owed"
        case .unsettled:
            return "Unsettled"
        case let .partiallySettled(settled, total):
            return "\(CurrencyFormatter.format(settled)) of \(CurrencyFormatter.format(total)) settled"
        case .fullySettled:
            return "Fully settled"
        }
    }
}

/// Immutable per-bill explanation model showing total bill, user's share,
/// cash paid by user, net owed, and settlement progress.
public struct SharedExpenseExplanationItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let category: ExpenseCategory
    public let date: Date
    public let totalBillPaise: Int64
    public let userSharePaise: Int64
    public let amountPaidByUserPaise: Int64
    /// Positive = owed to user; negative = user owes friend; zero = settled/none.
    public let remainingObligationPaise: Int64
    /// Signed initial obligation before settlements (`+` receivable, `-` payable).
    public let initialObligationPaise: Int64
    public let settlementProgress: SharedObligationProgress
    public let paidByName: String
    public let isArchived: Bool

    public var plainExplanation: String {
        if amountPaidByUserPaise > 0 {
            let totalText = CurrencyFormatter.format(totalBillPaise)
            let shareText = CurrencyFormatter.format(userSharePaise)
            let fronted = totalBillPaise - userSharePaise
            if fronted > 0 {
                return "You paid \(totalText), but your actual spending is \(shareText). \(CurrencyFormatter.format(fronted)) is fronted for others."
            }
            return "You paid \(totalText) and your share is \(shareText)."
        } else {
            let totalText = CurrencyFormatter.format(totalBillPaise)
            let shareText = CurrencyFormatter.format(userSharePaise)
            return "\(paidByName) paid \(totalText). Your share is \(shareText) and you paid ₹0.00 out of pocket."
        }
    }
}

/// Immutable display item for a recorded settlement entry, using persisted `SettlementStatus` directly.
public struct SettlementHistoryItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let counterpartyName: String
    public let amountPaise: Int64
    public let direction: SettlementDirection
    public let status: SettlementStatus
    public let date: Date
    public let note: String
    public let relatedExpenseTitle: String?

    public var statusLabel: String {
        status.displayName
    }
}

/// Immutable display state exposed by `TrueSpendViewModel`.
public struct TrueSpendScreenState: Equatable, Sendable {
    public let activePeriod: DatePeriod
    public let summary: TrueSpendSummary
    public let periodChange: PeriodSpendingChange?
    public let sharedExplanations: [SharedExpenseExplanationItem]
    public let settlementHistory: [SettlementHistoryItem]
    public let hasAnyTransactions: Bool

    public static func empty(for period: DatePeriod) -> TrueSpendScreenState {
        TrueSpendScreenState(
            activePeriod: period,
            summary: TrueSpendSummary(
                personalExpensePaise: 0,
                sharedUserSharePaise: 0,
                trueSpendPaise: 0,
                cashPaidByUserPaise: 0,
                totalReceivablesPaise: 0,
                totalPayablesPaise: 0,
                netOutstandingBalancePaise: 0,
                excludedTransactionCount: 0
            ),
            periodChange: nil,
            sharedExplanations: [],
            settlementHistory: [],
            hasAnyTransactions: false
        )
    }
}

/// Coordinates SwiftData queries and `FinancialEngine` (`TrueSpendCalculator`,
/// `ReportAggregator`, `ExpenseValidator`) for the dedicated TrueSpend screen.
@MainActor
@Observable
public final class TrueSpendViewModel {

    public var selectedPeriod: DashboardPeriodOption = .month
    public private(set) var state: TrueSpendScreenState
    public private(set) var errorMessage: String?

    private var cachedExpenses: [ExpenseSnapshot] = []
    private var cachedSettlements: [SettlementSnapshot] = []
    private var cachedFriendNames: [UUID: String] = [:]
    private var lastReferenceDate: Date
    private var calendar: Calendar

    public init(
        selectedPeriod: DashboardPeriodOption = .month,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.selectedPeriod = selectedPeriod
        self.lastReferenceDate = referenceDate
        self.calendar = calendar
        let initialPeriod = DatePeriod.current(
            selectedPeriod.datePeriodKind,
            containing: referenceDate,
            calendar: calendar
        )
        self.state = .empty(for: initialPeriod)
    }

    // MARK: - SwiftData Loading

    public func refresh(using modelContext: ModelContext, asOf referenceDate: Date = Date()) {
        lastReferenceDate = referenceDate
        do {
            let expenseDescriptor = FetchDescriptor<Expense>(
                sortBy: [SortDescriptor(\Expense.date, order: .reverse)]
            )
            let settlementDescriptor = FetchDescriptor<Settlement>(
                sortBy: [SortDescriptor(\Settlement.date, order: .reverse)]
            )
            let friendDescriptor = FetchDescriptor<Friend>()

            let expenses = try modelContext.fetch(expenseDescriptor)
            let settlements = try modelContext.fetch(settlementDescriptor)
            let friends = try modelContext.fetch(friendDescriptor)

            let expenseSnapshots = expenses.map(HomeViewModel.mapExpenseSnapshot)
            let settlementSnapshots = settlements.map(HomeViewModel.mapSettlementSnapshot)
            var friendNames: [UUID: String] = [:]
            for friend in friends {
                friendNames[friend.id] = friend.name
            }

            apply(
                expenses: expenseSnapshots,
                settlements: settlementSnapshots,
                friendNames: friendNames,
                asOf: referenceDate
            )
        } catch {
            errorMessage = "Unable to load TrueSpend records from your local store."
        }
    }

    public func selectPeriod(_ option: DashboardPeriodOption, asOf referenceDate: Date? = nil) {
        selectedPeriod = option
        apply(
            expenses: cachedExpenses,
            settlements: cachedSettlements,
            friendNames: cachedFriendNames,
            asOf: referenceDate ?? lastReferenceDate
        )
    }

    public func updateCalendar(_ newCalendar: Calendar) {
        guard calendar != newCalendar else { return }
        calendar = newCalendar
        apply(
            expenses: cachedExpenses,
            settlements: cachedSettlements,
            friendNames: cachedFriendNames,
            asOf: lastReferenceDate
        )
    }

    /// Pure snapshot-driven evaluation entry point used by both `refresh(using:)` and unit tests.
    ///
    /// Passes the full ledger into `TrueSpendCalculator` so period spending stays strictly inside
    /// `[activePeriod.startDate, activePeriod.endDate)` while receivables and payables remain
    /// cumulative across older unsettled/archived obligations prior to `activePeriod.endDate`.
    public func apply(
        expenses: [ExpenseSnapshot],
        settlements: [SettlementSnapshot],
        friendNames: [UUID: String] = [:],
        asOf referenceDate: Date = Date()
    ) {
        lastReferenceDate = referenceDate
        cachedExpenses = expenses
        cachedSettlements = settlements
        cachedFriendNames = friendNames

        let activePeriod = DatePeriod.current(
            selectedPeriod.datePeriodKind,
            containing: referenceDate,
            calendar: calendar
        )
        let previousPeriod = activePeriod.previous(calendar: calendar)

        do {
            let summary = try TrueSpendCalculator.calculate(
                expenses: expenses,
                settlements: settlements,
                in: activePeriod
            )

            let currentReport = try ReportAggregator.generate(
                expenses: expenses,
                for: activePeriod,
                calendar: calendar
            )
            let previousReport = try ReportAggregator.generate(
                expenses: expenses,
                for: previousPeriod,
                calendar: calendar
            )

            let periodChange = try Self.computePeriodChange(
                currentPaise: currentReport.totalTrueSpendPaise,
                previousPaise: previousReport.totalTrueSpendPaise,
                option: selectedPeriod
            )

            let sharedExplanations = try buildSharedExplanations(
                expenses: expenses,
                settlements: settlements,
                friendNames: friendNames,
                activePeriod: activePeriod
            )

            let settlementHistory = buildSettlementHistory(
                expenses: expenses,
                settlements: settlements,
                friendNames: friendNames,
                beforeEndDate: activePeriod.endDate
            )

            let hasAny = summary.trueSpendPaise > 0
                || summary.cashPaidByUserPaise > 0
                || summary.totalReceivablesPaise > 0
                || summary.totalPayablesPaise > 0
                || !sharedExplanations.isEmpty
                || !settlementHistory.isEmpty

            state = TrueSpendScreenState(
                activePeriod: activePeriod,
                summary: summary,
                periodChange: periodChange,
                sharedExplanations: sharedExplanations,
                settlementHistory: settlementHistory,
                hasAnyTransactions: hasAny
            )
            errorMessage = nil
        } catch {
            state = .empty(for: activePeriod)
            errorMessage = "Some financial records could not be calculated safely."
        }
    }

    // MARK: - Private Builders

    private static func computePeriodChange(
        currentPaise: Int64,
        previousPaise: Int64,
        option: DashboardPeriodOption
    ) throws -> PeriodSpendingChange? {
        guard previousPaise > 0 else { return nil }

        let delta = try CheckedPaiseMath.subtract(currentPaise, previousPaise, context: "truespend period delta")
        let absDelta = delta < 0
            ? try CheckedPaiseMath.subtract(0, delta, context: "truespend abs delta")
            : delta
        let scaled = try CheckedPaiseMath.multiply(absDelta, 10_000, context: "truespend pct")
        let bps = scaled / previousPaise

        let direction: PeriodSpendingChange.Direction
        if delta > 0 {
            direction = .increased
        } else if delta < 0 {
            direction = .decreased
        } else {
            direction = .unchanged
        }

        let label = option == .month ? "vs last month" : "vs last week"
        return PeriodSpendingChange(
            direction: direction,
            deltaPaise: absDelta,
            percentageBasisPoints: bps,
            comparisonLabel: label
        )
    }

    private func buildSharedExplanations(
        expenses: [ExpenseSnapshot],
        settlements: [SettlementSnapshot],
        friendNames: [UUID: String],
        activePeriod: DatePeriod
    ) throws -> [SharedExpenseExplanationItem] {
        var seenExpenseIDs = Set<UUID>()
        var seenSettlementIDs = Set<UUID>()

        // Index confirmed settlement amounts per linked expenseID before period.endDate.
        var confirmedSettledByExpense: [UUID: Int64] = [:]
        for settlement in settlements {
            guard seenSettlementIDs.insert(settlement.id).inserted else { continue }
            guard !settlement.isVoided, settlement.status == .settled else { continue }
            guard settlement.date < activePeriod.endDate else { continue }
            guard let relatedID = settlement.relatedExpenseID else { continue }
            let current = confirmedSettledByExpense[relatedID] ?? 0
            confirmedSettledByExpense[relatedID] = try CheckedPaiseMath.add(
                current,
                settlement.amountPaise,
                context: "settled per expense"
            )
        }

        var items: [SharedExpenseExplanationItem] = []

        for expense in expenses {
            guard seenExpenseIDs.insert(expense.id).inserted else { continue }
            // Voided expenses have neither spending nor balances.
            guard !expense.isExcludedFromBalances else { continue }
            guard expense.date < activePeriod.endDate else { continue }
            guard expense.expenseType == .shared else { continue }

            let userShare = try ExpenseValidator.validateActiveExpense(expense)
            let amountPaidByUser = expense.paidByUser ? expense.amountPaise : 0

            let initialObligation: Int64
            if expense.paidByUser {
                initialObligation = try CheckedPaiseMath.subtract(
                    expense.amountPaise,
                    userShare,
                    context: "shared bill initial receivable"
                )
            } else {
                initialObligation = try CheckedPaiseMath.subtract(
                    0,
                    userShare,
                    context: "shared bill initial payable"
                )
            }

            let absObligation = initialObligation < 0 ? -initialObligation : initialObligation
            let rawSettled = confirmedSettledByExpense[expense.id] ?? 0
            let settledClamped = min(rawSettled, absObligation)
            let remainingMagnitude = try CheckedPaiseMath.subtract(
                absObligation,
                settledClamped,
                context: "shared bill remaining obligation"
            )
            let remainingSigned: Int64 = initialObligation >= 0 ? remainingMagnitude : -remainingMagnitude

            // Include if inside the active spending period OR archived with an open obligation.
            let inActivePeriod = activePeriod.contains(expense.date)
            guard inActivePeriod || remainingMagnitude > 0 else { continue }

            let progress: SharedObligationProgress
            if absObligation == 0 {
                progress = .noObligation
            } else if remainingMagnitude == 0 {
                progress = .fullySettled
            } else if settledClamped > 0 {
                progress = .partiallySettled(settledPaise: settledClamped, totalObligationPaise: absObligation)
            } else {
                progress = .unsettled
            }

            let payerName: String
            if expense.paidByUser {
                payerName = "You"
            } else if let fid = expense.paidByFriendID {
                payerName = friendNames[fid]
                    ?? expense.splits.first(where: { $0.friendID == fid })?.participantDisplayName
                    ?? "Friend"
            } else {
                payerName = "Friend"
            }

            items.append(
                SharedExpenseExplanationItem(
                    id: expense.id,
                    title: expense.title,
                    category: expense.category,
                    date: expense.date,
                    totalBillPaise: expense.amountPaise,
                    userSharePaise: userShare,
                    amountPaidByUserPaise: amountPaidByUser,
                    remainingObligationPaise: remainingSigned,
                    initialObligationPaise: initialObligation,
                    settlementProgress: progress,
                    paidByName: payerName,
                    isArchived: expense.isArchived
                )
            )
        }

        return items.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.id.uuidString > rhs.id.uuidString
        }
    }

    private func buildSettlementHistory(
        expenses: [ExpenseSnapshot],
        settlements: [SettlementSnapshot],
        friendNames: [UUID: String],
        beforeEndDate: Date
    ) -> [SettlementHistoryItem] {
        var seenIDs = Set<UUID>()
        let expenseTitlesByID = Dictionary(uniqueKeysWithValues: expenses.map { ($0.id, $0.title) })

        var items: [SettlementHistoryItem] = []

        for settlement in settlements {
            guard seenIDs.insert(settlement.id).inserted else { continue }
            guard !settlement.isVoided else { continue }
            guard settlement.date < beforeEndDate else { continue }

            let resolvedName: String
            if !settlement.friendName.isEmpty {
                resolvedName = settlement.friendName
            } else if let fid = settlement.friendID, let known = friendNames[fid], !known.isEmpty {
                resolvedName = known
            } else {
                resolvedName = "Friend"
            }

            items.append(
                SettlementHistoryItem(
                    id: settlement.id,
                    counterpartyName: resolvedName,
                    amountPaise: settlement.amountPaise,
                    direction: settlement.direction,
                    status: settlement.status,
                    date: settlement.date,
                    note: "",
                    relatedExpenseTitle: settlement.relatedExpenseID.flatMap { expenseTitlesByID[$0] }
                )
            )
        }

        return items.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.id.uuidString > rhs.id.uuidString
        }
    }
}
