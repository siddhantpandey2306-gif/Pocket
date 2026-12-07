import Foundation
import Observation
import SwiftData

/// Validation and persistence errors surfaced by `BudgetsViewModel`.
public enum BudgetFormError: LocalizedError, Equatable, Sendable {
    case invalidAmount
    case nonPositiveAmount
    case duplicateActiveBudget(period: BudgetPeriod, category: ExpenseCategory?)
    case budgetNotFound
    case persistenceFailed

    public var errorDescription: String? {
        switch self {
        case .invalidAmount:
            return "Enter a valid budget limit (for example, 5000 or 5000.00)."
        case .nonPositiveAmount:
            return "Budget limit must be greater than ₹0.00."
        case let .duplicateActiveBudget(period, category):
            let scope = category?.displayName ?? "overall spending"
            return "An active \(period.displayName.lowercased()) budget for \(scope) already exists."
        case .budgetNotFound:
            return "This budget could not be found."
        case .persistenceFailed:
            return "Unable to save budget changes to your local Pocket store."
        }
    }
}

/// Immutable row model representing an evaluated budget on the Budgets screen.
public struct BudgetRowItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let summary: BudgetSummary
    public let isActive: Bool

    public var title: String {
        if let category = summary.category {
            return category.displayName
        }
        return "\(summary.period.displayName) overall"
    }

    public var symbolName: String {
        summary.category?.symbolName ?? PocketIcons.Navigation.budget
    }

    public var statusLabel: String {
        switch summary.status {
        case .healthy: return "On track"
        case .approaching: return "Approaching limit"
        case .exceeded: return "Budget exceeded"
        }
    }
}

/// Top summary metrics displayed on the Budgets dashboard for the selected period.
public struct BudgetDashboardOverview: Equatable, Sendable {
    public let period: BudgetPeriod
    public let periodTitle: String
    public let totalLimitPaise: Int64
    public let totalSpentPaise: Int64
    public let remainingPaise: Int64
    public let status: BudgetHealthStatus
    public let isOverallBudgetConfigured: Bool
    public let activeBudgetCount: Int
    public let daysElapsed: Int
    public let totalDays: Int

    public var overspentPaise: Int64 {
        remainingPaise < 0 ? -remainingPaise : 0
    }
}

/// Contributing active expense displayed on `BudgetDetailView`.
public struct BudgetContributingExpenseItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let category: ExpenseCategory
    public let date: Date
    /// User's personal spending share (`TrueSpend` contribution, never full shared bill if split).
    public let userSpendingPaise: Int64
    public let fullBillPaise: Int64
    public let isShared: Bool
}

/// Immutable detail state displayed by `BudgetDetailView`.
public struct BudgetDetailState: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let summary: BudgetSummary
    public let isActive: Bool
    public let periodTitle: String
    public let categoryBreakdown: [CategorySpendingTotal]
    public let contributingExpenses: [BudgetContributingExpenseItem]
}

/// Coordinates SwiftData queries, `BudgetEvaluator` calculations, duplicate prevention,
/// and local threshold notifications for Pocket's Budget Planner.
@MainActor
@Observable
public final class BudgetsViewModel {

    // MARK: - Observable State

    public var selectedPeriod: BudgetPeriod = .monthly
    public var showInactiveBudgets: Bool = false

    public private(set) var activePeriod: DatePeriod
    public private(set) var overview: BudgetDashboardOverview?
    public private(set) var overallBudget: BudgetRowItem?
    public private(set) var categoryBudgets: [BudgetRowItem] = []
    public private(set) var inactiveBudgets: [BudgetRowItem] = []
    public private(set) var errorMessage: String?

    private var cachedBudgets: [BudgetSnapshot] = []
    private var cachedExpenses: [ExpenseSnapshot] = []
    private var lastReferenceDate: Date
    private var calendar: Calendar
    private let notificationService: BudgetNotificationService
    private let notificationsEnabledProvider: @MainActor () -> Bool

    public init(
        selectedPeriod: BudgetPeriod = .monthly,
        referenceDate: Date = Date(),
        calendar: Calendar = .current,
        notificationService: BudgetNotificationService = .shared,
        notificationsEnabledProvider: @escaping @MainActor () -> Bool = { PocketPreferencesStore.shared.budgetNotificationsEnabled }
    ) {
        self.selectedPeriod = selectedPeriod
        self.lastReferenceDate = referenceDate
        self.calendar = calendar
        self.notificationService = notificationService
        self.notificationsEnabledProvider = notificationsEnabledProvider
        self.activePeriod = DatePeriod.current(
            selectedPeriod.datePeriodKind,
            containing: referenceDate,
            calendar: calendar
        )
    }

    // MARK: - Refresh & Evaluation

    public func refresh(using modelContext: ModelContext, asOf referenceDate: Date = Date()) {
        lastReferenceDate = referenceDate
        do {
            let budgetDescriptor = FetchDescriptor<Budget>(
                sortBy: [SortDescriptor(\Budget.createdAt, order: .forward)]
            )
            let expenseDescriptor = FetchDescriptor<Expense>(
                sortBy: [SortDescriptor(\Expense.date, order: .reverse)]
            )

            let budgets = try modelContext.fetch(budgetDescriptor)
            let expenses = try modelContext.fetch(expenseDescriptor)

            let budgetSnapshots = budgets.map(HomeViewModel.mapBudgetSnapshot)
            let expenseSnapshots = expenses.map(HomeViewModel.mapExpenseSnapshot)

            apply(budgets: budgetSnapshots, expenses: expenseSnapshots, asOf: referenceDate)
        } catch {
            errorMessage = "Unable to load your local budgets."
        }
    }

    /// Pure snapshot-driven evaluation entry point used by both `refresh(using:)` and unit tests.
    public func apply(
        budgets: [BudgetSnapshot],
        expenses: [ExpenseSnapshot],
        asOf referenceDate: Date? = nil
    ) {
        let evalDate = referenceDate ?? lastReferenceDate
        lastReferenceDate = evalDate
        cachedBudgets = budgets
        cachedExpenses = expenses

        recomputeSelection(asOf: evalDate)
    }

    public func updateCalendar(_ newCalendar: Calendar) {
        guard calendar != newCalendar else { return }
        calendar = newCalendar
        recomputeSelection()
    }

    public func recomputeSelection(asOf referenceDate: Date? = nil) {
        let evalDate = referenceDate ?? lastReferenceDate
        lastReferenceDate = evalDate

        let periodInterval = DatePeriod.current(
            selectedPeriod.datePeriodKind,
            containing: evalDate,
            calendar: calendar
        )
        activePeriod = periodInterval

        do {
            let matchingPeriodBudgets = cachedBudgets.filter { $0.period == selectedPeriod }
            var activeRows: [BudgetRowItem] = []
            var inactiveRows: [BudgetRowItem] = []

            for budget in matchingPeriodBudgets {
                let summary = try BudgetEvaluator.evaluate(
                    budget: budget,
                    expenses: cachedExpenses,
                    asOf: evalDate,
                    periodOverride: periodInterval,
                    calendar: calendar
                )
                let row = BudgetRowItem(id: budget.id, summary: summary, isActive: budget.isActive)
                if budget.isActive {
                    activeRows.append(row)
                } else {
                    inactiveRows.append(row)
                }
            }

            let activeOverall = activeRows.first { $0.summary.category == nil }
            let activeCategories = activeRows
                .filter { $0.summary.category != nil }
                .sorted { lhs, rhs in
                    if lhs.summary.percentageUsedBasisPoints != rhs.summary.percentageUsedBasisPoints {
                        return lhs.summary.percentageUsedBasisPoints > rhs.summary.percentageUsedBasisPoints
                    }
                    return lhs.title < rhs.title
                }

            overallBudget = activeOverall
            categoryBudgets = activeCategories
            inactiveBudgets = inactiveRows.sorted { $0.title < $1.title }

            overview = try buildOverview(
                period: selectedPeriod,
                periodInterval: periodInterval,
                activeOverall: activeOverall,
                activeCategories: activeCategories,
                evalDate: evalDate
            )
            errorMessage = nil

            if notificationsEnabledProvider() {
                let activeSummaries = activeRows.map(\.summary)
                let evaluationCalendar = calendar
                Task { [notificationService] in
                    await notificationService.evaluateAndNotifyIfNeeded(
                        summaries: activeSummaries,
                        asOf: evalDate,
                        periodCalendar: evaluationCalendar,
                        dispatchNotifications: true
                    )
                }
            }
        } catch {
            overview = nil
            overallBudget = nil
            categoryBudgets = []
            inactiveBudgets = []
            errorMessage = "Some budget calculations could not be completed."
        }
    }

    // MARK: - Form Validation & CRUD

    public static func validateAmount(_ amountText: String) throws -> Int64 {
        guard let paise = CurrencyFormatter.parseToPaise(amountText) else {
            throw BudgetFormError.invalidAmount
        }
        guard paise > 0 else {
            throw BudgetFormError.nonPositiveAmount
        }
        return paise
    }

    /// Creates a new overall or category budget after rejecting invalid limits
    /// and duplicate active budgets for the same `(period, category)` scope.
    @discardableResult
    public func createBudget(
        period: BudgetPeriod,
        category: ExpenseCategory?,
        amountText: String,
        in modelContext: ModelContext
    ) throws -> Budget {
        let limitPaise = try Self.validateAmount(amountText)
        try ensureNoDuplicateActiveBudget(
            period: period,
            category: category,
            excludingID: nil,
            in: modelContext
        )

        let now = Date()
        let budget = Budget(
            period: period,
            category: category,
            limitPaise: limitPaise,
            isActive: true,
            createdAt: now,
            updatedAt: now
        )
        modelContext.insert(budget)

        do {
            try modelContext.save()
        } catch {
            throw BudgetFormError.persistenceFailed
        }

        refresh(using: modelContext, asOf: lastReferenceDate)
        return budget
    }

    /// Updates an existing budget in place, preventing duplicate active scopes.
    public func updateBudget(
        id: UUID,
        period: BudgetPeriod,
        category: ExpenseCategory?,
        amountText: String,
        isActive: Bool,
        in modelContext: ModelContext
    ) throws {
        let limitPaise = try Self.validateAmount(amountText)
        guard let existing = try fetchBudget(id: id, from: modelContext) else {
            throw BudgetFormError.budgetNotFound
        }

        if isActive {
            try ensureNoDuplicateActiveBudget(
                period: period,
                category: category,
                excludingID: id,
                in: modelContext
            )
        }

        existing.period = period
        existing.category = category
        existing.limitPaise = limitPaise
        existing.isActive = isActive
        existing.updatedAt = Date()

        do {
            try modelContext.save()
        } catch {
            throw BudgetFormError.persistenceFailed
        }

        refresh(using: modelContext, asOf: lastReferenceDate)
    }

    /// Deletes a `Budget` record without touching any `Expense` or `Settlement` records.
    public func deleteBudget(id: UUID, in modelContext: ModelContext) throws {
        guard let existing = try fetchBudget(id: id, from: modelContext) else {
            throw BudgetFormError.budgetNotFound
        }

        modelContext.delete(existing)
        do {
            try modelContext.save()
        } catch {
            throw BudgetFormError.persistenceFailed
        }

        refresh(using: modelContext, asOf: lastReferenceDate)
    }

    /// Loads immutable detail state, category breakdown (for overall budgets), and
    /// active contributing expenses using `BudgetEvaluator` and `ReportAggregator`.
    public func loadDetail(
        budgetID: UUID,
        from modelContext: ModelContext,
        asOf referenceDate: Date? = nil
    ) throws -> BudgetDetailState? {
        guard let budget = try fetchBudget(id: budgetID, from: modelContext) else {
            return nil
        }

        let evalDate = referenceDate ?? lastReferenceDate
        let expenseDescriptor = FetchDescriptor<Expense>(
            sortBy: [SortDescriptor(\Expense.date, order: .reverse)]
        )
        let expenses = try modelContext.fetch(expenseDescriptor)
        let expenseSnapshots = expenses.map(HomeViewModel.mapExpenseSnapshot)
        let budgetSnapshot = HomeViewModel.mapBudgetSnapshot(budget)

        let periodInterval = DatePeriod.current(
            budget.period.datePeriodKind,
            containing: evalDate,
            calendar: calendar
        )
        let summary = try BudgetEvaluator.evaluate(
            budget: budgetSnapshot,
            expenses: expenseSnapshots,
            asOf: evalDate,
            periodOverride: periodInterval,
            calendar: calendar
        )

        let scopedExpenses = expenseSnapshots.filter { expense in
            guard !expense.isExcludedFromSpending else { return false }
            guard periodInterval.contains(expense.date) else { return false }
            if let targetCategory = budget.category {
                return expense.category == targetCategory
            }
            return true
        }

        let contributingItems: [BudgetContributingExpenseItem] = try scopedExpenses
            .sorted { $0.date > $1.date }
            .map { expense in
                let userShare = try ExpenseValidator.validateActiveExpense(expense)
                return BudgetContributingExpenseItem(
                    id: expense.id,
                    title: expense.title,
                    category: expense.category,
                    date: expense.date,
                    userSpendingPaise: userShare,
                    fullBillPaise: expense.amountPaise,
                    isShared: expense.expenseType == .shared
                )
            }

        let categoryBreakdown: [CategorySpendingTotal]
        if budget.category == nil {
            let report = try ReportAggregator.generate(
                expenses: expenseSnapshots,
                for: periodInterval,
                calendar: calendar
            )
            categoryBreakdown = report.categoryTotals
        } else {
            categoryBreakdown = []
        }

        return BudgetDetailState(
            id: budget.id,
            summary: summary,
            isActive: budget.isActive,
            periodTitle: periodInterval.displayTitle(calendar: calendar),
            categoryBreakdown: categoryBreakdown,
            contributingExpenses: contributingItems
        )
    }

    // MARK: - Private Helpers

    private func fetchBudget(id: UUID, from modelContext: ModelContext) throws -> Budget? {
        let targetID = id
        let descriptor = FetchDescriptor<Budget>(
            predicate: #Predicate<Budget> { $0.id == targetID }
        )
        return try modelContext.fetch(descriptor).first
    }

    private func ensureNoDuplicateActiveBudget(
        period: BudgetPeriod,
        category: ExpenseCategory?,
        excludingID: UUID?,
        in modelContext: ModelContext
    ) throws {
        let allBudgets = try modelContext.fetch(FetchDescriptor<Budget>())
        let hasDuplicate = allBudgets.contains { candidate in
            candidate.isActive
                && candidate.id != excludingID
                && candidate.period == period
                && candidate.category == category
        }
        if hasDuplicate {
            throw BudgetFormError.duplicateActiveBudget(period: period, category: category)
        }
    }

    private func buildOverview(
        period: BudgetPeriod,
        periodInterval: DatePeriod,
        activeOverall: BudgetRowItem?,
        activeCategories: [BudgetRowItem],
        evalDate: Date
    ) throws -> BudgetDashboardOverview? {
        let totalDays = periodInterval.totalDays(calendar: calendar)
        let daysElapsed = periodInterval.elapsedDays(asOf: evalDate, calendar: calendar)

        if let overall = activeOverall {
            return BudgetDashboardOverview(
                period: period,
                periodTitle: periodInterval.displayTitle(calendar: calendar),
                totalLimitPaise: overall.summary.limitPaise,
                totalSpentPaise: overall.summary.spentPaise,
                remainingPaise: overall.summary.remainingPaise,
                status: overall.summary.status,
                isOverallBudgetConfigured: true,
                activeBudgetCount: 1 + activeCategories.count,
                daysElapsed: daysElapsed,
                totalDays: totalDays
            )
        }

        guard !activeCategories.isEmpty else {
            return nil
        }

        let totalLimit = try CheckedPaiseMath.sum(
            activeCategories.map(\.summary.limitPaise),
            context: "category budget limits sum"
        )
        let budgetedCategories = Set(activeCategories.compactMap(\.summary.category))
        let scopedExpenses = cachedExpenses.filter { budgetedCategories.contains($0.category) }
        let trueSpend = try TrueSpendCalculator.calculate(
            expenses: scopedExpenses,
            settlements: [],
            in: periodInterval
        )
        let totalSpent = trueSpend.trueSpendPaise
        let remaining = try CheckedPaiseMath.subtract(
            totalLimit,
            totalSpent,
            context: "category budgets remaining"
        )

        let status: BudgetHealthStatus
        if totalLimit == 0 {
            status = totalSpent > 0 ? .exceeded : .healthy
        } else {
            let scaled = try CheckedPaiseMath.multiply(totalSpent, 10_000, context: "overview pct")
            let bps = scaled / totalLimit
            if bps >= BudgetEvaluator.exceededThresholdBps {
                status = .exceeded
            } else if bps >= BudgetEvaluator.approachingThresholdBps {
                status = .approaching
            } else {
                status = .healthy
            }
        }

        return BudgetDashboardOverview(
            period: period,
            periodTitle: periodInterval.displayTitle(calendar: calendar),
            totalLimitPaise: totalLimit,
            totalSpentPaise: totalSpent,
            remainingPaise: remaining,
            status: status,
            isOverallBudgetConfigured: false,
            activeBudgetCount: activeCategories.count,
            daysElapsed: daysElapsed,
            totalDays: totalDays
        )
    }
}
