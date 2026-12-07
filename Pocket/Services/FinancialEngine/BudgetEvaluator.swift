import Foundation

/// Pure Swift budget evaluator operating on `BudgetSnapshot`, `ExpenseSnapshot`,
/// and `DatePeriod` using `Int64` paise and basis-point thresholds.
///
/// Thresholds:
/// - `< 75%` (`< 7_500` basis points): `.healthy`
/// - `75% ..< 100%` (`7_500 ..< 10_000` basis points): `.approaching`
/// - `>= 100%` (`>= 10_000` basis points): `.exceeded`
public enum BudgetEvaluator {

    public static let approachingThresholdBps: Int64 = 7_500
    public static let exceededThresholdBps: Int64 = 10_000

    /// Evaluates a single budget against active expenses inside the resolved `DatePeriod`.
    ///
    /// - Parameters:
    ///   - budget: Budget configuration snapshot.
    ///   - expenses: Ledger expense snapshots (voided/archived are excluded automatically).
    ///   - referenceDate: Evaluation date used to determine elapsed/remaining days and default period.
    ///   - periodOverride: Optional explicit `DatePeriod` (useful for testing exact historical boundaries).
    ///   - calendar: Calendar used for period and day boundaries.
    public static func evaluate(
        budget: BudgetSnapshot,
        expenses: [ExpenseSnapshot],
        asOf referenceDate: Date = Date(),
        periodOverride: DatePeriod? = nil,
        calendar: Calendar = .current
    ) throws -> BudgetSummary {
        guard budget.limitPaise >= 0 else {
            throw FinancialEngineError.invalidBudgetLimit(budget.limitPaise)
        }

        let period = periodOverride ?? DatePeriod.current(
            budget.period.datePeriodKind,
            containing: referenceDate,
            calendar: calendar
        )

        guard period.endDate > period.startDate else {
            throw FinancialEngineError.invalidDatePeriod
        }

        // Filter expenses matching the budget's optional category before computing TrueSpend.
        let matchingExpenses = expenses.filter { expense in
            guard let targetCategory = budget.category else { return true }
            return expense.category == targetCategory
        }

        let trueSpendSummary = try TrueSpendCalculator.calculate(
            expenses: matchingExpenses,
            settlements: [],
            in: period
        )

        let spentPaise = trueSpendSummary.trueSpendPaise
        let remainingPaise = try CheckedPaiseMath.subtract(
            budget.limitPaise,
            spentPaise,
            context: "budget remaining"
        )

        let percentageUsedBasisPoints: Int64
        if budget.limitPaise == 0 {
            percentageUsedBasisPoints = spentPaise > 0 ? exceededThresholdBps : 0
        } else {
            let scaled = try CheckedPaiseMath.multiply(
                spentPaise,
                10_000,
                context: "budget percentage scaling"
            )
            percentageUsedBasisPoints = scaled / budget.limitPaise
        }

        let status: BudgetHealthStatus
        if percentageUsedBasisPoints >= exceededThresholdBps {
            status = .exceeded
        } else if percentageUsedBasisPoints >= approachingThresholdBps {
            status = .approaching
        } else {
            status = .healthy
        }

        let totalDays = period.totalDays(calendar: calendar)
        let daysElapsed = period.elapsedDays(asOf: referenceDate, calendar: calendar)

        // Remaining days includes the current day while inside [startDate, endDate),
        // giving `1` on the final day and `0` once the period has ended.
        let daysRemaining: Int
        if referenceDate >= period.endDate {
            daysRemaining = 0
        } else if referenceDate < period.startDate {
            daysRemaining = totalDays
        } else {
            daysRemaining = max(1, totalDays - daysElapsed + 1)
        }

        let averageDailySpendingPaise: Int64 = daysElapsed > 0
            ? (spentPaise / Int64(daysElapsed))
            : 0

        let recommendedDailyAllowancePaise: Int64
        if daysRemaining > 0 && remainingPaise > 0 {
            recommendedDailyAllowancePaise = remainingPaise / Int64(daysRemaining)
        } else {
            recommendedDailyAllowancePaise = 0
        }

        return BudgetSummary(
            budgetID: budget.id,
            period: budget.period,
            category: budget.category,
            limitPaise: budget.limitPaise,
            spentPaise: spentPaise,
            remainingPaise: remainingPaise,
            percentageUsedBasisPoints: percentageUsedBasisPoints,
            averageDailySpendingPaise: averageDailySpendingPaise,
            recommendedDailyAllowancePaise: recommendedDailyAllowancePaise,
            daysElapsed: daysElapsed,
            daysRemaining: daysRemaining,
            totalDays: totalDays,
            status: status
        )
    }

    /// Evaluates all active budgets in the provided array.
    public static func evaluateActiveBudgets(
        budgets: [BudgetSnapshot],
        expenses: [ExpenseSnapshot],
        asOf referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) throws -> [BudgetSummary] {
        try budgets
            .filter(\.isActive)
            .map { budget in
                try evaluate(
                    budget: budget,
                    expenses: expenses,
                    asOf: referenceDate,
                    calendar: calendar
                )
            }
    }
}
