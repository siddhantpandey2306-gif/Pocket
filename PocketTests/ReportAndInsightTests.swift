import XCTest
@testable import Pocket

final class ReportAndInsightTests: XCTestCase {

    private let friendA = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    private var gregorianUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        gregorianUTC.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testDailyWeeklyMonthlyAndCategoryAggregation() throws {
        let cal = gregorianUTC
        let monthPeriod = DatePeriod.month(containing: makeDate(year: 2026, month: 5, day: 1), calendar: cal)

        let e1 = ExpenseSnapshot(
            title: "Mess Lunch",
            amountPaise: 15_000,
            category: .foodAndDining,
            expenseType: .personal,
            date: makeDate(year: 2026, month: 5, day: 3),
            paidByUser: true
        )
        let e2 = ExpenseSnapshot(
            title: "Group Dinner",
            amountPaise: 100_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: makeDate(year: 2026, month: 5, day: 10),
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 50_000)
            ]
        )
        let e3 = ExpenseSnapshot(
            title: "Metro Pass",
            amountPaise: 35_000,
            category: .transport,
            expenseType: .personal,
            date: makeDate(year: 2026, month: 5, day: 12),
            paidByUser: true
        )

        let report = try ReportAggregator.generate(expenses: [e1, e2, e3], for: monthPeriod, calendar: cal)

        XCTAssertEqual(report.totalTrueSpendPaise, 100_000)
        XCTAssertEqual(report.totalCashPaidPaise, 150_000)
        XCTAssertEqual(report.frontedForOthersPaise, 50_000)
        XCTAssertEqual(report.transactionCount, 3)
        XCTAssertEqual(report.dailyBuckets.count, 31)
        XCTAssertEqual(report.monthlyBuckets.count, 1)
        XCTAssertFalse(report.weeklyBuckets.isEmpty)
        XCTAssertEqual(report.highestSpendingDay?.trueSpendPaise, 50_000)
        XCTAssertEqual(report.categoryTotals.first?.category, .foodAndDining)
        XCTAssertEqual(report.categoryTotals.first?.trueSpendPaise, 65_000)
        XCTAssertEqual(report.categoryTotals.first?.shareBasisPoints, 6_500)
    }

    func testFriendPaidSharedExpenseAndBoundaryRollover() throws {
        let cal = gregorianUTC
        let dec31 = makeDate(year: 2025, month: 12, day: 31, hour: 23)
        let jan1 = makeDate(year: 2026, month: 1, day: 1, hour: 0)
        let customRollover = DatePeriod.custom(from: dec31, to: jan1, calendar: cal)

        let friendPaidBill = ExpenseSnapshot(
            title: "NYE Cab",
            amountPaise: 80_000,
            category: .transport,
            expenseType: .shared,
            date: dec31,
            paidByUser: false,
            paidByFriendID: friendA,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 40_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 40_000)
            ]
        )
        let excludedAtEndDate = ExpenseSnapshot(
            title: "Future Item",
            amountPaise: 50_000,
            category: .other,
            date: customRollover.endDate
        )

        let report = try ReportAggregator.generate(
            expenses: [friendPaidBill, excludedAtEndDate],
            for: customRollover,
            calendar: cal
        )

        XCTAssertEqual(report.totalTrueSpendPaise, 40_000)
        XCTAssertEqual(report.totalCashPaidPaise, 0)
        XCTAssertEqual(report.frontedForOthersPaise, 0)
        XCTAssertEqual(report.transactionCount, 1)
        XCTAssertEqual(report.dailyBuckets.count, 2)
        XCTAssertEqual(report.monthlyBuckets.count, 2) // Dec 2025 and Jan 2026
    }

    func testEmptyDataReport() throws {
        let cal = gregorianUTC
        let week = DatePeriod.week(containing: makeDate(year: 2026, month: 5, day: 4), calendar: cal)

        let report = try ReportAggregator.generate(expenses: [], for: week, calendar: cal)

        XCTAssertEqual(report.totalTrueSpendPaise, 0)
        XCTAssertEqual(report.totalCashPaidPaise, 0)
        XCTAssertEqual(report.frontedForOthersPaise, 0)
        XCTAssertEqual(report.averageDailySpendingPaise, 0)
        XCTAssertNil(report.highestSpendingDay)
        XCTAssertEqual(report.transactionCount, 0)
        XCTAssertEqual(report.dailyBuckets.count, 7)
        XCTAssertTrue(report.categoryTotals.isEmpty)
    }

    func testSubOnePercentSpendingIncreaseAndSpendingDecreaseInsights() throws {
        let cal = gregorianUTC
        let currentPeriod = DatePeriod.week(containing: makeDate(year: 2026, month: 5, day: 11), calendar: cal)
        let previousPeriod = currentPeriod.previous(calendar: cal)

        // 0.5% increase: ₹10,000 -> ₹10,050 (50 basis points)
        let prevReport = try ReportAggregator.generate(
            expenses: [ExpenseSnapshot(title: "Prev", amountPaise: 1_000_000, date: previousPeriod.startDate)],
            for: previousPeriod,
            calendar: cal
        )
        let currSmallUp = try ReportAggregator.generate(
            expenses: [ExpenseSnapshot(title: "Curr", amountPaise: 1_005_000, date: currentPeriod.startDate)],
            for: currentPeriod,
            calendar: cal
        )

        let upInsights = try InsightGenerator.generate(currentReport: currSmallUp, previousReport: prevReport)
        let trendUp = try XCTUnwrap(upInsights.first { $0.kind == .spendingTrend })
        XCTAssertEqual(trendUp.percentageBasisPoints, 50)
        XCTAssertFalse(trendUp.title.contains("0%"))
        XCTAssertTrue(trendUp.title.contains("less than 1%"))

        // Spending decrease: ₹10,000 -> ₹7,500 (-25%)
        let currDown = try ReportAggregator.generate(
            expenses: [ExpenseSnapshot(title: "Curr Down", amountPaise: 750_000, date: currentPeriod.startDate)],
            for: currentPeriod,
            calendar: cal
        )
        let downInsights = try InsightGenerator.generate(currentReport: currDown, previousReport: prevReport)
        let trendDown = try XCTUnwrap(downInsights.first { $0.kind == .spendingTrend })
        XCTAssertEqual(trendDown.severity, .positive)
        XCTAssertEqual(trendDown.title, "Spending down 25%")
    }

    func testAlreadyExceededBudgetDoesNotEmitZeroAllowancePaceWarning() throws {
        let cal = gregorianUTC
        let monthPeriod = DatePeriod.month(containing: makeDate(year: 2026, month: 5, day: 1), calendar: cal)
        let midMonth = makeDate(year: 2026, month: 5, day: 10)

        let expense = ExpenseSnapshot(title: "Overspend", amountPaise: 120_000, category: .foodAndDining, date: midMonth)
        let report = try ReportAggregator.generate(expenses: [expense], for: monthPeriod, calendar: cal)
        let budget = BudgetSnapshot(period: .monthly, category: .foodAndDining, limitPaise: 100_000)
        let budgetSummary = try BudgetEvaluator.evaluate(
            budget: budget,
            expenses: [expense],
            asOf: midMonth,
            periodOverride: monthPeriod,
            calendar: cal
        )

        let insights = try InsightGenerator.generate(currentReport: report, budgetSummaries: [budgetSummary])

        XCTAssertTrue(insights.contains { $0.kind == .budgetExceeded })
        XCTAssertFalse(insights.contains { $0.kind == .dailyPaceWarning })
    }

    func testApproachingBudgetPaceWarningEmittedWhenDailySpendExceedsAllowance() throws {
        let cal = gregorianUTC
        let monthPeriod = DatePeriod.month(containing: makeDate(year: 2026, month: 4, day: 1), calendar: cal)
        let day5 = makeDate(year: 2026, month: 4, day: 5)

        // Limit ₹1,000 over 30 days; spent ₹800 by day 5 -> avg ₹160/day vs remaining ₹200 / 26 days ≈ ₹7.69/day
        let expense = ExpenseSnapshot(title: "Early Spend", amountPaise: 80_000, category: .shopping, date: day5)
        let report = try ReportAggregator.generate(expenses: [expense], for: monthPeriod, calendar: cal)
        let budget = BudgetSnapshot(period: .monthly, category: .shopping, limitPaise: 100_000)
        let budgetSummary = try BudgetEvaluator.evaluate(
            budget: budget,
            expenses: [expense],
            asOf: day5,
            periodOverride: monthPeriod,
            calendar: cal
        )

        let insights = try InsightGenerator.generate(currentReport: report, budgetSummaries: [budgetSummary])

        XCTAssertTrue(insights.contains { $0.kind == .budgetApproaching })
        XCTAssertTrue(insights.contains { $0.kind == .dailyPaceWarning })
    }

    func testArchivedAndVoidedExpensesExcludedFromReportAndBudgetSpending() throws {
        let cal = gregorianUTC
        let monthPeriod = DatePeriod.month(containing: makeDate(year: 2026, month: 5, day: 1), calendar: cal)
        let refDate = makeDate(year: 2026, month: 5, day: 10)

        let active = ExpenseSnapshot(title: "Active Lunch", amountPaise: 20_000, category: .foodAndDining, date: refDate)
        let archived = ExpenseSnapshot(
            title: "Archived Dinner",
            amountPaise: 90_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: refDate,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 60_000)
            ],
            isArchived: true
        )
        let voided = ExpenseSnapshot(
            title: "Voided",
            amountPaise: 50_000,
            category: .foodAndDining,
            date: refDate,
            isVoided: true
        )

        let report = try ReportAggregator.generate(expenses: [active, archived, voided], for: monthPeriod, calendar: cal)
        XCTAssertEqual(report.totalTrueSpendPaise, 20_000)
        XCTAssertEqual(report.transactionCount, 1)

        let budget = BudgetSnapshot(period: .monthly, category: .foodAndDining, limitPaise: 100_000)
        let budgetSummary = try BudgetEvaluator.evaluate(
            budget: budget,
            expenses: [active, archived, voided],
            asOf: refDate,
            periodOverride: monthPeriod,
            calendar: cal
        )
        XCTAssertEqual(budgetSummary.spentPaise, 20_000)
    }
}
