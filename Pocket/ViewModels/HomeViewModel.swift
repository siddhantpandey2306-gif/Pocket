import Foundation
import Observation
import SwiftData

/// Period granularity options displayed in the Home Dashboard segmented selector.
public enum DashboardPeriodOption: String, CaseIterable, Identifiable, Sendable {
    case week = "Week"
    case month = "Month"

    public var id: String { rawValue }

    public var datePeriodKind: DatePeriodKind {
        switch self {
        case .week: return .week
        case .month: return .month
        }
    }
}

/// Immutable display model representing a single row in Recent Activity.
public struct RecentExpenseItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let category: ExpenseCategory
    public let date: Date
    /// User's actual spending on this transaction (full amount for personal, user's split share for shared).
    public let userSpendingPaise: Int64
    /// Original total bill amount in integer paise.
    public let totalBillPaise: Int64
    public let isShared: Bool
    public let paidByUser: Bool
    public let paidByName: String?

    public init(
        id: UUID,
        title: String,
        category: ExpenseCategory,
        date: Date,
        userSpendingPaise: Int64,
        totalBillPaise: Int64,
        isShared: Bool,
        paidByUser: Bool,
        paidByName: String?
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.date = date
        self.userSpendingPaise = userSpendingPaise
        self.totalBillPaise = totalBillPaise
        self.isShared = isShared
        self.paidByUser = paidByUser
        self.paidByName = paidByName
    }
}

/// Immutable display model for period-over-period spending comparison.
public struct PeriodSpendingChange: Equatable, Sendable {
    public enum Direction: Equatable, Sendable {
        case increased
        case decreased
        case unchanged
    }

    public let direction: Direction
    public let deltaPaise: Int64
    public let percentageBasisPoints: Int64
    public let comparisonLabel: String

    public init(
        direction: Direction,
        deltaPaise: Int64,
        percentageBasisPoints: Int64,
        comparisonLabel: String
    ) {
        self.direction = direction
        self.deltaPaise = deltaPaise
        self.percentageBasisPoints = percentageBasisPoints
        self.comparisonLabel = comparisonLabel
    }
}

/// Immutable display snapshot exposed by `HomeViewModel` to `HomeView`.
public struct HomeDashboardState: Equatable, Sendable {
    public let activePeriod: DatePeriod
    public let trueSpendSummary: TrueSpendSummary
    public let periodChange: PeriodSpendingChange?
    public let featuredBudget: BudgetSummary?
    public let recentExpenses: [RecentExpenseItem]
    public let primaryInsight: SpendingInsight?
    public let hasAnyExpenses: Bool
    public let hasAnyFriendsOrBalances: Bool
    public let hasAnyBudgets: Bool

    public static func empty(for period: DatePeriod) -> HomeDashboardState {
        HomeDashboardState(
            activePeriod: period,
            trueSpendSummary: TrueSpendSummary(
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
            featuredBudget: nil,
            recentExpenses: [],
            primaryInsight: nil,
            hasAnyExpenses: false,
            hasAnyFriendsOrBalances: false,
            hasAnyBudgets: false
        )
    }
}

/// Coordinates SwiftData reads, snapshot conversion, and pure `FinancialEngine`
/// calculations for the Pocket Home Dashboard.
@MainActor
@Observable
public final class HomeViewModel {

    // MARK: - Observable State

    public var selectedPeriod: DashboardPeriodOption = .month
    public private(set) var isLoading: Bool = false
    public private(set) var errorMessage: String?
    public private(set) var state: HomeDashboardState

    // Cached full-ledger snapshots so toggling Week/Month recalculates instantaneously
    // without losing cross-period balance context.
    private var cachedExpenses: [ExpenseSnapshot] = []
    private var cachedSettlements: [SettlementSnapshot] = []
    private var cachedBudgets: [BudgetSnapshot] = []
    private var cachedFriendCount: Int = 0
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

    /// Reads persisted `Expense`, `Settlement`, `Budget`, and `Friend` records from `modelContext`,
    /// converts them into immutable value snapshots, and evaluates dashboard state.
    public func refresh(using modelContext: ModelContext, asOf referenceDate: Date = Date()) {
        isLoading = true
        defer { isLoading = false }

        do {
            let expenseDescriptor = FetchDescriptor<Expense>(
                sortBy: [
                    SortDescriptor(\Expense.date, order: .reverse),
                    SortDescriptor(\Expense.createdAt, order: .reverse)
                ]
            )
            let settlementDescriptor = FetchDescriptor<Settlement>(
                sortBy: [SortDescriptor(\Settlement.date, order: .reverse)]
            )
            let budgetDescriptor = FetchDescriptor<Budget>(
                sortBy: [SortDescriptor(\Budget.createdAt, order: .forward)]
            )
            let friendDescriptor = FetchDescriptor<Friend>()

            let expenses = try modelContext.fetch(expenseDescriptor)
            let settlements = try modelContext.fetch(settlementDescriptor)
            let budgets = try modelContext.fetch(budgetDescriptor)
            let friends = try modelContext.fetch(friendDescriptor)

            let expenseSnapshots = expenses.map(Self.mapExpenseSnapshot)
            let settlementSnapshots = settlements.map(Self.mapSettlementSnapshot)
            let budgetSnapshots = budgets.map(Self.mapBudgetSnapshot)
            let activeFriendCount = friends.filter { !$0.isArchived }.count

            apply(
                expenses: expenseSnapshots,
                settlements: settlementSnapshots,
                budgets: budgetSnapshots,
                knownFriendCount: activeFriendCount,
                asOf: referenceDate
            )
        } catch {
            errorMessage = "Unable to load your local Pocket records."
        }
    }

    /// Updates the selected period (Week or Month) and recomputes all dashboard sections
    /// using the full cached ledger snapshots.
    public func selectPeriod(_ option: DashboardPeriodOption, asOf referenceDate: Date? = nil) {
        selectedPeriod = option
        apply(
            expenses: cachedExpenses,
            settlements: cachedSettlements,
            budgets: cachedBudgets,
            knownFriendCount: cachedFriendCount,
            asOf: referenceDate ?? lastReferenceDate
        )
    }

    public func updateCalendar(_ newCalendar: Calendar) {
        guard calendar != newCalendar else { return }
        calendar = newCalendar
        apply(
            expenses: cachedExpenses,
            settlements: cachedSettlements,
            budgets: cachedBudgets,
            knownFriendCount: cachedFriendCount,
            asOf: lastReferenceDate
        )
    }

    /// Pure snapshot-driven evaluation entry point used by both `refresh(using:)` and unit tests.
    ///
    /// - Important: `expenses` and `settlements` must represent the full ledger (not pre-filtered
    ///   to `selectedPeriod`) so `TrueSpendCalculator` can isolate period spending while still
    ///   including prior-period unsettled obligations in outstanding balances.
    public func apply(
        expenses: [ExpenseSnapshot],
        settlements: [SettlementSnapshot],
        budgets: [BudgetSnapshot],
        knownFriendCount: Int = 0,
        asOf referenceDate: Date = Date()
    ) {
        lastReferenceDate = referenceDate
        cachedExpenses = expenses
        cachedSettlements = settlements
        cachedBudgets = budgets
        cachedFriendCount = knownFriendCount

        let activePeriod = DatePeriod.current(
            selectedPeriod.datePeriodKind,
            containing: referenceDate,
            calendar: calendar
        )
        let previousPeriod = activePeriod.previous(calendar: calendar)

        do {
            // Pass full-ledger snapshots into TrueSpendCalculator per Phase 3.1 contract:
            // period spending uses [start, end) while receivables/payables include older bills < end.
            let trueSpendSummary = try TrueSpendCalculator.calculate(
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
                currentTrueSpendPaise: currentReport.totalTrueSpendPaise,
                previousTrueSpendPaise: previousReport.totalTrueSpendPaise,
                previousPeriodKind: selectedPeriod
            )

            let activeBudgetSummaries = try BudgetEvaluator.evaluateActiveBudgets(
                budgets: budgets,
                expenses: expenses,
                asOf: referenceDate,
                calendar: calendar
            )

            let featuredBudget = selectFeaturedBudget(from: activeBudgetSummaries)

            let recentItems = try buildRecentActivity(from: expenses)

            let generatedInsights = try InsightGenerator.generate(
                currentReport: currentReport,
                previousReport: previousReport,
                budgetSummaries: activeBudgetSummaries,
                trueSpendSummary: trueSpendSummary
            )
            let primaryInsight = selectPrimaryInsight(from: generatedInsights)

            let hasActiveExpenses = expenses.contains { !$0.isExcludedFromCalculations }
            let hasBalancesOrFriends = knownFriendCount > 0
                || trueSpendSummary.totalReceivablesPaise > 0
                || trueSpendSummary.totalPayablesPaise > 0
                || !settlements.isEmpty

            state = HomeDashboardState(
                activePeriod: activePeriod,
                trueSpendSummary: trueSpendSummary,
                periodChange: periodChange,
                featuredBudget: featuredBudget,
                recentExpenses: recentItems,
                primaryInsight: primaryInsight,
                hasAnyExpenses: hasActiveExpenses,
                hasAnyFriendsOrBalances: hasBalancesOrFriends,
                hasAnyBudgets: !activeBudgetSummaries.isEmpty
            )
            errorMessage = nil
        } catch {
            state = .empty(for: activePeriod)
            errorMessage = "Some financial records could not be calculated safely."
        }
    }

    // MARK: - Greeting Helper

    public func timeOfDayGreeting(for date: Date = Date()) -> String {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 5..<12:
            return "Good morning"
        case 12..<17:
            return "Good afternoon"
        case 17..<22:
            return "Good evening"
        default:
            return "Welcome back"
        }
    }

    // MARK: - Snapshot Mappers (SwiftData -> Immutable Value Types)

    public static func mapExpenseSnapshot(_ expense: Expense) -> ExpenseSnapshot {
        let splitSnapshots = expense.splits.map { split in
            ExpenseSplitSnapshot(
                id: split.id,
                participantIsUser: split.participantIsUser,
                friendID: split.friend?.id,
                participantDisplayName: split.participantDisplayName,
                sharePaise: split.sharePaise,
                splitType: split.splitType,
                basisPoints: split.basisPoints
            )
        }

        return ExpenseSnapshot(
            id: expense.id,
            title: expense.title,
            amountPaise: expense.amountPaise,
            category: expense.category,
            expenseType: expense.expenseType,
            date: expense.date,
            paidByUser: expense.paidByUser,
            paidByFriendID: expense.paidByFriend?.id,
            groupID: expense.group?.id,
            splits: splitSnapshots,
            isVoided: expense.isVoided,
            isArchived: expense.isArchived
        )
    }

    public static func mapSettlementSnapshot(_ settlement: Settlement) -> SettlementSnapshot {
        SettlementSnapshot(
            id: settlement.id,
            amountPaise: settlement.amountPaise,
            direction: settlement.direction,
            status: settlement.status,
            date: settlement.date,
            friendID: settlement.friend?.id,
            friendName: settlement.friend?.name ?? settlement.counterpartyNameSnapshot,
            groupID: settlement.group?.id,
            relatedExpenseID: settlement.relatedExpense?.id
        )
    }

    public static func mapBudgetSnapshot(_ budget: Budget) -> BudgetSnapshot {
        BudgetSnapshot(
            id: budget.id,
            period: budget.period,
            category: budget.category,
            limitPaise: budget.limitPaise,
            isActive: budget.isActive
        )
    }

    // MARK: - Private Calculation & Selection Helpers

    private static func computePeriodChange(
        currentTrueSpendPaise: Int64,
        previousTrueSpendPaise: Int64,
        previousPeriodKind: DashboardPeriodOption
    ) throws -> PeriodSpendingChange? {
        // Only display a comparison when a valid positive prior-period baseline exists.
        guard previousTrueSpendPaise > 0 else {
            return nil
        }

        let delta = try CheckedPaiseMath.subtract(
            currentTrueSpendPaise,
            previousTrueSpendPaise,
            context: "dashboard period delta"
        )
        let absDelta = delta < 0
            ? try CheckedPaiseMath.subtract(0, delta, context: "dashboard abs delta")
            : delta
        let scaled = try CheckedPaiseMath.multiply(absDelta, 10_000, context: "dashboard delta pct")
        let basisPoints = scaled / previousTrueSpendPaise

        let direction: PeriodSpendingChange.Direction
        if delta > 0 {
            direction = .increased
        } else if delta < 0 {
            direction = .decreased
        } else {
            direction = .unchanged
        }

        let label = previousPeriodKind == .month ? "vs last month" : "vs last week"
        return PeriodSpendingChange(
            direction: direction,
            deltaPaise: absDelta,
            percentageBasisPoints: basisPoints,
            comparisonLabel: label
        )
    }

    private func selectFeaturedBudget(from summaries: [BudgetSummary]) -> BudgetSummary? {
        let preferredPeriod: BudgetPeriod = selectedPeriod == .month ? .monthly : .weekly
        // Strictly select an active overall (category == nil) budget matching the selected period.
        // Never substitute a category-specific budget or a different period's budget.
        return summaries.first(where: { $0.period == preferredPeriod && $0.category == nil })
    }

    private func buildRecentActivity(from expenses: [ExpenseSnapshot]) throws -> [RecentExpenseItem] {
        let activeSorted = expenses
            .filter { !$0.isExcludedFromCalculations }
            .sorted { lhs, rhs in
                if lhs.date != rhs.date {
                    return lhs.date > rhs.date
                }
                return lhs.id.uuidString > rhs.id.uuidString
            }

        return try activeSorted.prefix(5).map { expense in
            let userSharePaise = try ExpenseValidator.validateActiveExpense(expense)
            let payerName: String? = expense.paidByUser
                ? nil
                : expense.splits.first(where: { $0.friendID == expense.paidByFriendID })?.participantDisplayName

            return RecentExpenseItem(
                id: expense.id,
                title: expense.title,
                category: expense.category,
                date: expense.date,
                userSpendingPaise: userSharePaise,
                totalBillPaise: expense.amountPaise,
                isShared: expense.expenseType == .shared,
                paidByUser: expense.paidByUser,
                paidByName: payerName
            )
        }
    }

    private func selectPrimaryInsight(from insights: [SpendingInsight]) -> SpendingInsight? {
        guard !insights.isEmpty else { return nil }
        return insights.max { lhs, rhs in
            severityRank(lhs.severity) < severityRank(rhs.severity)
        }
    }

    private func severityRank(_ severity: InsightSeverity) -> Int {
        switch severity {
        case .informational: return 1
        case .positive: return 2
        case .warning: return 3
        case .alert: return 4
        }
    }
}
