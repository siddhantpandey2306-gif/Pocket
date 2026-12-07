import Foundation
import Observation
import SwiftData

/// Period filter choices for the Expenses screen.
public enum ExpensePeriodFilter: String, CaseIterable, Identifiable, Sendable {
    case week = "Week"
    case month = "Month"
    case custom = "Custom"

    public var id: String { rawValue }
}

/// Validation and persistence errors surfaced by `ExpensesViewModel`.
public enum ExpenseFormError: LocalizedError, Equatable, Sendable {
    case emptyTitle
    case invalidAmount
    case nonPositiveAmount
    case expenseNotFound
    case sharedAmountLocked
    case persistenceFailed

    public var errorDescription: String? {
        switch self {
        case .emptyTitle:
            return "Please enter an expense title."
        case .invalidAmount:
            return "Enter a valid amount (for example, 250 or 250.50)."
        case .nonPositiveAmount:
            return "Amount must be greater than ₹0.00."
        case .expenseNotFound:
            return "This expense could not be found."
        case .sharedAmountLocked:
            return "The total amount of a shared bill cannot be changed while split shares are attached."
        case .persistenceFailed:
            return "Unable to save changes to your local Pocket ledger."
        }
    }
}

/// Outcome returned when removing or archiving an expense.
public enum ExpenseRemovalOutcome: Equatable, Sendable {
    case deleted
    case archived
}

/// Immutable display row for the Expenses list.
public struct ExpenseListItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let category: ExpenseCategory
    public let date: Date
    public let paymentMethod: PaymentMethod
    public let notes: String
    /// User's personal spending (full amount for personal, user's split share for shared).
    public let userSpendingPaise: Int64
    /// Full bill amount in integer paise.
    public let fullBillPaise: Int64
    public let isShared: Bool
    public let paidByUser: Bool
    public let paidByName: String?
    public let isArchived: Bool
    public let hasFinancialHistory: Bool

    public init(
        id: UUID,
        title: String,
        category: ExpenseCategory,
        date: Date,
        paymentMethod: PaymentMethod,
        notes: String,
        userSpendingPaise: Int64,
        fullBillPaise: Int64,
        isShared: Bool,
        paidByUser: Bool,
        paidByName: String?,
        isArchived: Bool,
        hasFinancialHistory: Bool
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.date = date
        self.paymentMethod = paymentMethod
        self.notes = notes
        self.userSpendingPaise = userSpendingPaise
        self.fullBillPaise = fullBillPaise
        self.isShared = isShared
        self.paidByUser = paidByUser
        self.paidByName = paidByName
        self.isArchived = isArchived
        self.hasFinancialHistory = hasFinancialHistory
    }
}

/// Expenses grouped under a single calendar day header.
public struct ExpenseDaySection: Identifiable, Equatable, Sendable {
    public let dayStart: Date
    public let title: String
    public let items: [ExpenseListItem]

    public var id: Date { dayStart }
}

/// Immutable participant share row displayed on `ExpenseDetailView`.
public struct ExpenseDetailSplitRow: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let participantName: String
    public let isUser: Bool
    public let sharePaise: Int64
    public let splitType: SplitType
    public let basisPoints: Int?
}

/// Immutable full detail model for `ExpenseDetailView`.
public struct ExpenseDetailState: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let fullAmountPaise: Int64
    public let userSharePaise: Int64
    public let category: ExpenseCategory
    public let expenseType: ExpenseType
    public let date: Date
    public let paymentMethod: PaymentMethod
    public let notes: String
    public let paidByUser: Bool
    public let paidByName: String?
    public let splits: [ExpenseDetailSplitRow]
    public let settlementCount: Int
    public let isArchived: Bool
    public let isVoided: Bool
    public let requiresArchiveInsteadOfDelete: Bool
}

/// Coordinates SwiftData queries, validation, integer-paise formatting,
/// and `FinancialEngine` totals for the Expenses feature.
@MainActor
@Observable
public final class ExpensesViewModel {

    // MARK: - Filter & List State

    public var periodFilter: ExpensePeriodFilter = .month
    public var customStartDate: Date
    public var customEndDate: Date
    public var searchQuery: String = ""
    public var selectedCategory: ExpenseCategory? = nil

    public private(set) var activePeriod: DatePeriod
    public private(set) var periodTrueSpendPaise: Int64 = 0
    public private(set) var filteredTrueSpendPaise: Int64 = 0
    public private(set) var totalItemCount: Int = 0
    public private(set) var sections: [ExpenseDaySection] = []
    public private(set) var errorMessage: String?

    private var cachedExpenses: [ExpenseSnapshot] = []
    private var cachedMetadataByID: [UUID: (paymentMethod: PaymentMethod, notes: String, hasHistory: Bool, paidByName: String?)] = [:]
    private var lastReferenceDate: Date
    private var calendar: Calendar

    private static let sectionDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    public init(
        periodFilter: ExpensePeriodFilter = .month,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.periodFilter = periodFilter
        self.lastReferenceDate = referenceDate
        self.calendar = calendar

        let initialMonth = DatePeriod.month(containing: referenceDate, calendar: calendar)
        self.customStartDate = initialMonth.startDate
        self.customEndDate = referenceDate
        self.activePeriod = Self.resolvePeriod(
            filter: periodFilter,
            customStart: initialMonth.startDate,
            customEnd: referenceDate,
            referenceDate: referenceDate,
            calendar: calendar
        )
    }

    // MARK: - Refresh & Filtering

    public func refresh(using modelContext: ModelContext, asOf referenceDate: Date = Date()) {
        lastReferenceDate = referenceDate
        do {
            let descriptor = FetchDescriptor<Expense>(
                sortBy: [
                    SortDescriptor(\Expense.date, order: .reverse),
                    SortDescriptor(\Expense.createdAt, order: .reverse)
                ]
            )
            let fetched = try modelContext.fetch(descriptor)

            var snapshots: [ExpenseSnapshot] = []
            var metadata: [UUID: (paymentMethod: PaymentMethod, notes: String, hasHistory: Bool, paidByName: String?)] = [:]
            snapshots.reserveCapacity(fetched.count)

            for expense in fetched {
                snapshots.append(HomeViewModel.mapExpenseSnapshot(expense))
                let hasHistory = !expense.settlements.isEmpty
                    || expense.isShared
                    || !expense.splits.isEmpty
                    || !expense.reminders.isEmpty
                let payerName: String? = expense.paidByUser ? nil : expense.paidByFriend?.name
                metadata[expense.id] = (
                    paymentMethod: expense.paymentMethod,
                    notes: expense.notes,
                    hasHistory: hasHistory,
                    paidByName: payerName
                )
            }

            apply(expenses: snapshots, metadataByID: metadata, asOf: referenceDate)
        } catch {
            errorMessage = "Unable to load your local expenses."
        }
    }

    /// Pure snapshot-based recomputation used by both `refresh(using:)` and unit tests.
    public func apply(
        expenses: [ExpenseSnapshot],
        metadataByID: [UUID: (paymentMethod: PaymentMethod, notes: String, hasHistory: Bool, paidByName: String?)] = [:],
        asOf referenceDate: Date? = nil
    ) {
        let evalDate = referenceDate ?? lastReferenceDate
        lastReferenceDate = evalDate
        cachedExpenses = expenses
        if !metadataByID.isEmpty || expenses.isEmpty {
            cachedMetadataByID = metadataByID
        }

        recomputeFilters()
    }

    public func updateCalendar(_ newCalendar: Calendar) {
        guard calendar != newCalendar else { return }
        calendar = newCalendar
        recomputeFilters()
    }

    public func recomputeFilters() {
        let resolved = Self.resolvePeriod(
            filter: periodFilter,
            customStart: customStartDate,
            customEnd: customEndDate,
            referenceDate: lastReferenceDate,
            calendar: calendar
        )
        activePeriod = resolved

        do {
            let periodSummary = try TrueSpendCalculator.calculate(
                expenses: cachedExpenses,
                settlements: [],
                in: resolved
            )
            periodTrueSpendPaise = periodSummary.trueSpendPaise

            let trimmedSearch = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

            let matchingSnapshots = cachedExpenses.filter { expense in
                guard !expense.isExcludedFromCalculations else { return false }
                guard resolved.contains(expense.date) else { return false }
                if let selectedCategory, expense.category != selectedCategory {
                    return false
                }
                if !trimmedSearch.isEmpty {
                    return expense.title.lowercased().contains(trimmedSearch)
                }
                return true
            }

            let filteredSummary = try TrueSpendCalculator.calculate(
                expenses: matchingSnapshots,
                settlements: [],
                in: resolved
            )
            filteredTrueSpendPaise = filteredSummary.trueSpendPaise

            let sorted = matchingSnapshots.sorted { lhs, rhs in
                if lhs.date != rhs.date {
                    return lhs.date > rhs.date
                }
                return lhs.id.uuidString > rhs.id.uuidString
            }

            let items: [ExpenseListItem] = try sorted.map { expense in
                let userShare = try ExpenseValidator.validateActiveExpense(expense)
                let meta = cachedMetadataByID[expense.id]
                let payerFromSplit = expense.splits.first(where: { $0.friendID == expense.paidByFriendID })?.participantDisplayName
                let resolvedPayerName = meta?.paidByName ?? payerFromSplit

                return ExpenseListItem(
                    id: expense.id,
                    title: expense.title,
                    category: expense.category,
                    date: expense.date,
                    paymentMethod: meta?.paymentMethod ?? .upi,
                    notes: meta?.notes ?? "",
                    userSpendingPaise: userShare,
                    fullBillPaise: expense.amountPaise,
                    isShared: expense.expenseType == .shared,
                    paidByUser: expense.paidByUser,
                    paidByName: resolvedPayerName,
                    isArchived: expense.isArchived,
                    hasFinancialHistory: meta?.hasHistory ?? (expense.expenseType == .shared)
                )
            }

            totalItemCount = items.count
            sections = groupByDay(items)
            errorMessage = nil
        } catch {
            periodTrueSpendPaise = 0
            filteredTrueSpendPaise = 0
            totalItemCount = 0
            sections = []
            errorMessage = "Some expense records could not be validated."
        }
    }

    public func clearFilters() {
        searchQuery = ""
        selectedCategory = nil
        recomputeFilters()
    }

    public var hasActiveSearchOrCategoryFilter: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedCategory != nil
    }

    // MARK: - Form Validation & Persistence (CRUD)

    /// Validates title and integer-paise currency input without using `Float` or `Double`.
    public static func validateFormInput(
        title: String,
        amountText: String
    ) throws -> (title: String, amountPaise: Int64) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            throw ExpenseFormError.emptyTitle
        }

        guard let parsedPaise = CurrencyFormatter.parseToPaise(amountText) else {
            throw ExpenseFormError.invalidAmount
        }

        guard parsedPaise > 0 else {
            throw ExpenseFormError.nonPositiveAmount
        }

        return (trimmedTitle, parsedPaise)
    }

    /// Creates and persists a new personal expense (never creating settlements).
    @discardableResult
    public func createPersonalExpense(
        title: String,
        amountText: String,
        category: ExpenseCategory,
        date: Date,
        paymentMethod: PaymentMethod,
        notes: String,
        in modelContext: ModelContext
    ) throws -> Expense {
        let validated = try Self.validateFormInput(title: title, amountText: amountText)
        let now = Date()

        let expense = Expense(
            title: validated.title,
            amountPaise: validated.amountPaise,
            category: category,
            expenseType: .personal,
            date: date,
            paymentMethod: paymentMethod,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            paidByUser: true,
            createdAt: now,
            updatedAt: now
        )

        modelContext.insert(expense)
        do {
            try modelContext.save()
        } catch {
            throw ExpenseFormError.persistenceFailed
        }

        refresh(using: modelContext, asOf: lastReferenceDate)
        return expense
    }

    /// Updates an existing persisted expense in place without duplicating records.
    public func updateExpense(
        id: UUID,
        title: String,
        amountText: String,
        category: ExpenseCategory,
        date: Date,
        paymentMethod: PaymentMethod,
        notes: String,
        in modelContext: ModelContext
    ) throws {
        let validated = try Self.validateFormInput(title: title, amountText: amountText)
        guard let existing = try fetchExpense(id: id, from: modelContext) else {
            throw ExpenseFormError.expenseNotFound
        }

        if existing.isShared || !existing.splits.isEmpty {
            guard validated.amountPaise == existing.amountPaise else {
                throw ExpenseFormError.sharedAmountLocked
            }
        }

        existing.title = validated.title
        existing.amountPaise = validated.amountPaise
        existing.category = category
        existing.date = date
        existing.paymentMethod = paymentMethod
        existing.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        existing.updatedAt = Date()

        do {
            try modelContext.save()
        } catch {
            throw ExpenseFormError.persistenceFailed
        }

        refresh(using: modelContext, asOf: lastReferenceDate)
    }

    /// Removes an ordinary personal expense, or archives/preserves it if it has settlements,
    /// shared splits, or reminders attached so historical financial records are never destroyed.
    @discardableResult
    public func deleteOrArchiveExpense(id: UUID, in modelContext: ModelContext) throws -> ExpenseRemovalOutcome {
        guard let existing = try fetchExpense(id: id, from: modelContext) else {
            throw ExpenseFormError.expenseNotFound
        }

        let requiresPreservation = !existing.settlements.isEmpty
            || existing.isShared
            || !existing.splits.isEmpty
            || !existing.reminders.isEmpty

        if requiresPreservation {
            existing.isArchived = true
            existing.updatedAt = Date()
            do {
                try modelContext.save()
            } catch {
                throw ExpenseFormError.persistenceFailed
            }
            refresh(using: modelContext, asOf: lastReferenceDate)
            return .archived
        } else {
            modelContext.delete(existing)
            do {
                try modelContext.save()
            } catch {
                throw ExpenseFormError.persistenceFailed
            }
            refresh(using: modelContext, asOf: lastReferenceDate)
            return .deleted
        }
    }

    /// Loads immutable detail state for a persisted `Expense`.
    public func loadDetail(id: UUID, from modelContext: ModelContext) throws -> ExpenseDetailState? {
        guard let expense = try fetchExpense(id: id, from: modelContext) else {
            return nil
        }

        let snapshot = HomeViewModel.mapExpenseSnapshot(expense)
        let userSharePaise: Int64
        if expense.isShared {
            userSharePaise = expense.splits
                .filter(\.participantIsUser)
                .reduce(Int64(0)) { $0 + $1.sharePaise }
        } else {
            userSharePaise = try ExpenseValidator.validateActiveExpense(snapshot)
        }

        let splitRows = expense.splits
            .sorted { lhs, rhs in
                if lhs.participantIsUser != rhs.participantIsUser {
                    return lhs.participantIsUser
                }
                return lhs.participantDisplayName < rhs.participantDisplayName
            }
            .map { split in
                ExpenseDetailSplitRow(
                    id: split.id,
                    participantName: split.participantIsUser ? "You" : split.participantDisplayName,
                    isUser: split.participantIsUser,
                    sharePaise: split.sharePaise,
                    splitType: split.splitType,
                    basisPoints: split.basisPoints
                )
            }

        let requiresArchive = !expense.settlements.isEmpty
            || expense.isShared
            || !expense.splits.isEmpty
            || !expense.reminders.isEmpty

        return ExpenseDetailState(
            id: expense.id,
            title: expense.title,
            fullAmountPaise: expense.amountPaise,
            userSharePaise: userSharePaise,
            category: expense.category,
            expenseType: expense.expenseType,
            date: expense.date,
            paymentMethod: expense.paymentMethod,
            notes: expense.notes,
            paidByUser: expense.paidByUser,
            paidByName: expense.paidByUser ? "You" : expense.paidByFriend?.name,
            splits: splitRows,
            settlementCount: expense.settlements.count,
            isArchived: expense.isArchived,
            isVoided: expense.isVoided,
            requiresArchiveInsteadOfDelete: requiresArchive
        )
    }

    // MARK: - Private Helpers

    private func fetchExpense(id: UUID, from modelContext: ModelContext) throws -> Expense? {
        let targetID = id
        let descriptor = FetchDescriptor<Expense>(
            predicate: #Predicate<Expense> { $0.id == targetID }
        )
        return try modelContext.fetch(descriptor).first
    }

    private static func resolvePeriod(
        filter: ExpensePeriodFilter,
        customStart: Date,
        customEnd: Date,
        referenceDate: Date,
        calendar: Calendar
    ) -> DatePeriod {
        switch filter {
        case .week:
            return DatePeriod.week(containing: referenceDate, calendar: calendar)
        case .month:
            return DatePeriod.month(containing: referenceDate, calendar: calendar)
        case .custom:
            return DatePeriod.custom(from: customStart, to: customEnd, calendar: calendar)
        }
    }

    private func groupByDay(_ items: [ExpenseListItem]) -> [ExpenseDaySection] {
        var grouped: [Date: [ExpenseListItem]] = [:]
        for item in items {
            let dayStart = calendar.startOfDay(for: item.date)
            grouped[dayStart, default: []].append(item)
        }

        return grouped.keys
            .sorted(by: >)
            .map { dayStart in
                ExpenseDaySection(
                    dayStart: dayStart,
                    title: dayTitle(for: dayStart),
                    items: grouped[dayStart] ?? []
                )
            }
    }

    private func dayTitle(for dayStart: Date) -> String {
        if calendar.isDateInToday(dayStart) {
            return "Today"
        }
        if calendar.isDateInYesterday(dayStart) {
            return "Yesterday"
        }
        return Self.sectionDateFormatter.string(from: dayStart)
    }
}
