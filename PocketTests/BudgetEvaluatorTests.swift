import XCTest
@testable import Pocket

final class BudgetEvaluatorTests: XCTestCase {

    private let friendA = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let friendB = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

    private var gregorianUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: hour)
        return gregorianUTC.date(from: components)!
    }

    func testNormalHealthyBudget() throws {
        let cal = gregorianUTC
        let refDate = makeDate(year: 2026, month: 4, day: 10)
        let budget = BudgetSnapshot(period: .monthly, category: .foodAndDining, limitPaise: 100_000)
        let expense = ExpenseSnapshot(
            title: "Lunch",
            amountPaise: 40_000,
            category: .foodAndDining,
            date: refDate
        )

        let summary = try BudgetEvaluator.evaluate(
            budget: budget,
            expenses: [expense],
            asOf: refDate,
            calendar: cal
        )

        XCTAssertEqual(summary.spentPaise, 40_000)
        XCTAssertEqual(summary.remainingPaise, 60_000)
        XCTAssertEqual(summary.percentageUsedBasisPoints, 4_000)
        XCTAssertEqual(summary.status, .healthy)
        XCTAssertEqual(summary.daysElapsed, 10)
        XCTAssertEqual(summary.totalDays, 30)
        XCTAssertEqual(summary.daysRemaining, 21)
        XCTAssertEqual(summary.averageDailySpendingPaise, 4_000)
    }

    func testSharedExpenseCountsOnlyUserShareAndExcludesOtherCategories() throws {
        let cal = gregorianUTC
        let refDate = makeDate(year: 2026, month: 4, day: 10)
        let foodBudget = BudgetSnapshot(period: .monthly, category: .foodAndDining, limitPaise: 100_000)

        let sharedDinner = ExpenseSnapshot(
            title: "Group Dinner",
            amountPaise: 150_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: refDate,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, sharePaise: 50_000)
            ]
        )
        let transportExpense = ExpenseSnapshot(
            title: "Metro",
            amountPaise: 80_000,
            category: .transport,
            date: refDate
        )

        let summary = try BudgetEvaluator.evaluate(
            budget: foodBudget,
            expenses: [sharedDinner, transportExpense],
            asOf: refDate,
            calendar: cal
        )

        XCTAssertEqual(summary.spentPaise, 50_000) // User's ₹500 share only, not ₹1,500 or ₹800 metro
        XCTAssertEqual(summary.remainingPaise, 50_000)
        XCTAssertEqual(summary.status, .healthy)
    }

    func testExactPeriodBoundariesAndYearRollover() throws {
        let cal = gregorianUTC
        let decPeriod = DatePeriod.month(containing: makeDate(year: 2025, month: 12, day: 15), calendar: cal)
        let decStart = decPeriod.startDate // 2025-12-01 00:00:00 UTC (inclusive)
        let janStart = decPeriod.endDate   // 2026-01-01 00:00:00 UTC (exclusive)

        let budget = BudgetSnapshot(period: .monthly, limitPaise: 100_000)
        let inPeriod = ExpenseSnapshot(title: "Dec 1", amountPaise: 25_000, date: decStart)
        let outOfPeriod = ExpenseSnapshot(title: "Jan 1 Midnight", amountPaise: 60_000, date: janStart)

        let summary = try BudgetEvaluator.evaluate(
            budget: budget,
            expenses: [inPeriod, outOfPeriod],
            asOf: makeDate(year: 2025, month: 12, day: 20),
            periodOverride: decPeriod,
            calendar: cal
        )

        XCTAssertEqual(summary.spentPaise, 25_000)
        XCTAssertEqual(summary.totalDays, 31)
    }

    func testApproachingThresholdAt75Percent() throws {
        let cal = gregorianUTC
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let budget = BudgetSnapshot(period: .monthly, limitPaise: 100_000)
        let expense = ExpenseSnapshot(title: "Rent", amountPaise: 75_000, date: refDate)

        let summary = try BudgetEvaluator.evaluate(
            budget: budget,
            expenses: [expense],
            asOf: refDate,
            calendar: cal
        )

        XCTAssertEqual(summary.percentageUsedBasisPoints, 7_500)
        XCTAssertEqual(summary.status, .approaching)
    }

    func testExceededBudget() throws {
        let cal = gregorianUTC
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let budget = BudgetSnapshot(period: .weekly, limitPaise: 50_000)
        let expense = ExpenseSnapshot(title: "Concert", amountPaise: 65_000, date: refDate)

        let summary = try BudgetEvaluator.evaluate(
            budget: budget,
            expenses: [expense],
            asOf: refDate,
            calendar: cal
        )

        XCTAssertEqual(summary.status, .exceeded)
        XCTAssertEqual(summary.remainingPaise, -15_000)
        XCTAssertEqual(summary.overspentPaise, 15_000)
        XCTAssertEqual(summary.recommendedDailyAllowancePaise, 0)
    }

    func testZeroAndNegativeBudget() throws {
        let cal = gregorianUTC
        let refDate = makeDate(year: 2026, month: 4, day: 15)

        let zeroBudget = BudgetSnapshot(period: .monthly, limitPaise: 0)
        let zeroSpentZeroBudget = try BudgetEvaluator.evaluate(
            budget: zeroBudget,
            expenses: [],
            asOf: refDate,
            calendar: cal
        )
        XCTAssertEqual(zeroSpentZeroBudget.status, .healthy)
        XCTAssertEqual(zeroSpentZeroBudget.percentageUsedBasisPoints, 0)
        XCTAssertEqual(zeroSpentZeroBudget.recommendedDailyAllowancePaise, 0)

        let positiveSpentZeroBudget = try BudgetEvaluator.evaluate(
            budget: zeroBudget,
            expenses: [ExpenseSnapshot(title: "Tea", amountPaise: 2_000, date: refDate)],
            asOf: refDate,
            calendar: cal
        )
        XCTAssertEqual(positiveSpentZeroBudget.status, .exceeded)
        XCTAssertEqual(positiveSpentZeroBudget.recommendedDailyAllowancePaise, 0)

        let negativeBudget = BudgetSnapshot(period: .monthly, limitPaise: -500)
        XCTAssertThrowsError(
            try BudgetEvaluator.evaluate(budget: negativeBudget, expenses: [], asOf: refDate, calendar: cal)
        ) { error in
            XCTAssertEqual(error as? FinancialEngineError, .invalidBudgetLimit(-500))
        }
    }

    func testInactiveBudgetsExcludedByEvaluateActiveBudgets() throws {
        let cal = gregorianUTC
        let refDate = makeDate(year: 2026, month: 4, day: 10)
        let active = BudgetSnapshot(period: .monthly, limitPaise: 100_000, isActive: true)
        let inactive = BudgetSnapshot(period: .weekly, limitPaise: 20_000, isActive: false)

        let summaries = try BudgetEvaluator.evaluateActiveBudgets(
            budgets: [active, inactive],
            expenses: [],
            asOf: refDate,
            calendar: cal
        )

        XCTAssertEqual(summaries.count, 1)
        XCTAssertEqual(summaries[0].budgetID, active.id)
    }

    func testFinalDayOfBudgetPeriodAndLeapYear() throws {
        let cal = gregorianUTC
        let finalDay = makeDate(year: 2024, month: 2, day: 29)
        let budget = BudgetSnapshot(period: .monthly, limitPaise: 100_000)
        let expense = ExpenseSnapshot(title: "Books", amountPaise: 70_000, date: finalDay)

        let summary = try BudgetEvaluator.evaluate(
            budget: budget,
            expenses: [expense],
            asOf: finalDay,
            calendar: cal
        )

        XCTAssertEqual(summary.totalDays, 29)
        XCTAssertEqual(summary.daysElapsed, 29)
        XCTAssertEqual(summary.daysRemaining, 1)
        XCTAssertEqual(summary.recommendedDailyAllowancePaise, 30_000)
    }

    func testNoDaysRemainingAfterPeriodEnds() throws {
        let cal = gregorianUTC
        let marchPeriod = DatePeriod.month(containing: makeDate(year: 2026, month: 3, day: 15), calendar: cal)
        let afterPeriod = makeDate(year: 2026, month: 4, day: 2)
        let budget = BudgetSnapshot(period: .monthly, limitPaise: 100_000)
        let expense = ExpenseSnapshot(
            title: "March Expense",
            amountPaise: 50_000,
            date: makeDate(year: 2026, month: 3, day: 10)
        )

        let summary = try BudgetEvaluator.evaluate(
            budget: budget,
            expenses: [expense],
            asOf: afterPeriod,
            periodOverride: marchPeriod,
            calendar: cal
        )

        XCTAssertEqual(summary.daysRemaining, 0)
        XCTAssertEqual(summary.recommendedDailyAllowancePaise, 0)
        XCTAssertEqual(summary.spentPaise, 50_000)
    }
}
