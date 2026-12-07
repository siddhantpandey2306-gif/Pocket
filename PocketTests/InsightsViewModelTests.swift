import XCTest
import SwiftData
@testable import Pocket

@MainActor
final class InsightsViewModelTests: XCTestCase {

    private let friendA = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let friendB = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

    private var gregorianUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        gregorianUTC.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    // MARK: - Insights Summary, Comparisons & Exclusions

    func testEmptyTransactionHistoryYieldsCleanEmptyState() {
        let refDate = makeDate(year: 2026, month: 5, day: 15)
        let vm = InsightsViewModel(selectedPeriod: .month, referenceDate: refDate, calendar: gregorianUTC)
        vm.apply(expenses: [], settlements: [], budgets: [], asOf: refDate)

        XCTAssertFalse(vm.state.hasActiveTransactionsInPeriod)
        XCTAssertFalse(vm.state.hasAnyHistoricalTransactions)
        XCTAssertEqual(vm.state.summary.trueSpendPaise, 0)
        XCTAssertNil(vm.state.summary.periodChange)
        XCTAssertTrue(vm.state.categories.isEmpty)
        XCTAssertTrue(vm.state.insights.isEmpty)
        XCTAssertTrue(vm.state.recurringPatterns.isEmpty)
        XCTAssertNil(vm.state.safeToSpend)
    }

    func testIncreasedDecreasedAndZeroPreviousPeriodComparison() {
        let refMay = makeDate(year: 2026, month: 5, day: 15)
        let aprDate = makeDate(year: 2026, month: 4, day: 10)

        // Zero previous-period spending: must suppress misleading percentage & emit insufficientHistory.
        let mayOnly = [
            ExpenseSnapshot(title: "Groceries", amountPaise: 50_000, category: .groceries, date: refMay)
        ]
        let vmZeroPrev = InsightsViewModel(selectedPeriod: .month, referenceDate: refMay, calendar: gregorianUTC)
        vmZeroPrev.apply(expenses: mayOnly, settlements: [], budgets: [], asOf: refMay)

        XCTAssertNil(vmZeroPrev.state.summary.periodChange)
        XCTAssertEqual(vmZeroPrev.state.summary.previousTrueSpendPaise, 0)
        XCTAssertTrue(vmZeroPrev.state.insights.contains { $0.kind == .insufficientHistory })

        // Increased spending: April ₹1,000 -> May ₹1,600 (+60%)
        let aprFood = ExpenseSnapshot(title: "Food Apr", amountPaise: 100_000, category: .foodAndDining, date: aprDate)
        let mayFood = ExpenseSnapshot(title: "Food May", amountPaise: 160_000, category: .foodAndDining, date: refMay)
        let vmIncrease = InsightsViewModel(selectedPeriod: .month, referenceDate: refMay, calendar: gregorianUTC)
        vmIncrease.apply(expenses: [aprFood, mayFood], asOf: refMay)

        XCTAssertEqual(vmIncrease.state.summary.periodChange?.direction, .increased)
        XCTAssertEqual(vmIncrease.state.summary.periodChange?.percentageBasisPoints, 6_000)
        XCTAssertEqual(vmIncrease.state.unusualIncreaseCategories.first?.category, .foodAndDining)

        // Decreased spending: April ₹2,000 -> May ₹1,000 (-50%)
        let aprDouble = ExpenseSnapshot(title: "Food Apr Big", amountPaise: 200_000, category: .foodAndDining, date: aprDate)
        let mayHalf = ExpenseSnapshot(title: "Food May Small", amountPaise: 100_000, category: .foodAndDining, date: refMay)
        let vmDecrease = InsightsViewModel(selectedPeriod: .month, referenceDate: refMay, calendar: gregorianUTC)
        vmDecrease.apply(expenses: [aprDouble, mayHalf], asOf: refMay)

        XCTAssertEqual(vmDecrease.state.summary.periodChange?.direction, .decreased)
        XCTAssertEqual(vmDecrease.state.summary.periodChange?.percentageBasisPoints, 5_000)
        XCTAssertEqual(vmDecrease.state.categories.first?.changeBasisPoints, -5_000)
    }

    func testSharedUserShareArchivedVoidedAndSettlementExclusions() {
        let refDate = makeDate(year: 2026, month: 5, day: 15)

        // Shared ₹900 dinner across 3 -> User's TrueSpend share is ₹300, cashPaid ₹900.
        let shared = ExpenseSnapshot(
            title: "Team Dinner",
            amountPaise: 90_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: refDate,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, sharePaise: 30_000)
            ]
        )
        let personal = ExpenseSnapshot(title: "Personal Book", amountPaise: 40_000, category: .education, date: refDate)
        let archived = ExpenseSnapshot(title: "Archived", amountPaise: 100_000, category: .shopping, date: refDate, isArchived: true)
        let voided = ExpenseSnapshot(title: "Voided", amountPaise: 100_000, category: .shopping, date: refDate, isVoided: true)

        // Confirmed settlement ₹300 from Friend A must NOT count as spending or category spend.
        let settlement = SettlementSnapshot(
            amountPaise: 30_000,
            direction: .friendPaidUser,
            status: .settled,
            date: refDate,
            friendID: friendA,
            friendName: "Aarav"
        )

        let vm = InsightsViewModel(selectedPeriod: .month, referenceDate: refDate, calendar: gregorianUTC)
        vm.apply(expenses: [shared, personal, archived, voided], settlements: [settlement], budgets: [], asOf: refDate)

        // TrueSpend = ₹300 shared + ₹400 personal = ₹700 (70,000 paise); Cash paid = ₹900 + ₹400 = ₹1,300 (130,000 paise).
        XCTAssertEqual(vm.state.summary.trueSpendPaise, 70_000)
        XCTAssertEqual(vm.state.summary.sharedUserSharePaise, 30_000)
        XCTAssertEqual(vm.state.summary.personalExpensePaise, 40_000)
        XCTAssertEqual(vm.state.summary.cashPaidPaise, 130_000)

        // Shopping (only archived/voided) must NOT appear; Education (₹400) > Food (₹300 share).
        XCTAssertEqual(vm.state.categories.map(\.category), [.education, .foodAndDining])
        XCTAssertEqual(vm.state.highlights.largestExpenseTitle, "Personal Book")
        XCTAssertEqual(vm.state.highlights.largestExpenseSharePaise, 40_000)
    }

    // MARK: - Safe-to-Spend Forecast

    func testSafeToSpendNormalExceededFinalDayMissingAndCategoryNoSubstitution() throws {
        // 1. Category budget alone must NEVER substitute for overall budget.
        let day15 = makeDate(year: 2026, month: 4, day: 15) // April has 30 days -> 16 days remaining incl. day 15
        let categoryBudget = BudgetSnapshot(period: .monthly, category: .foodAndDining, limitPaise: 100_000, isActive: true)
        let vmCatOnly = InsightsViewModel(selectedPeriod: .month, referenceDate: day15, calendar: gregorianUTC)
        vmCatOnly.apply(expenses: [], budgets: [categoryBudget], asOf: day15)
        XCTAssertNil(vmCatOnly.state.safeToSpend)

        // 2. Normal remaining budget + empty spending history -> ₹3,100 over 16 remaining days (Wait: let's use ₹1,600 = 160,000 paise -> ₹100/day!)
        let overallApr = BudgetSnapshot(period: .monthly, category: nil, limitPaise: 320_000, isActive: true)
        let spentApr = ExpenseSnapshot(title: "Mid-Month", amountPaise: 160_000, category: .groceries, date: day15)
        let vmNormal = InsightsViewModel(selectedPeriod: .month, referenceDate: day15, calendar: gregorianUTC)
        vmNormal.apply(expenses: [spentApr], budgets: [overallApr, categoryBudget], asOf: day15)

        let forecastNormal = try XCTUnwrap(vmNormal.state.safeToSpend)
        XCTAssertEqual(forecastNormal.remainingPaise, 160_000)
        XCTAssertEqual(forecastNormal.daysRemaining, 16)
        XCTAssertEqual(forecastNormal.recommendedDailyAllowancePaise, 10_000)
        XCTAssertFalse(forecastNormal.isFinalDay)

        // Empty spending history with overall budget: full limit / daysRemaining.
        let vmEmptyHistory = InsightsViewModel(selectedPeriod: .month, referenceDate: day15, calendar: gregorianUTC)
        vmEmptyHistory.apply(expenses: [], budgets: [overallApr], asOf: day15)
        XCTAssertEqual(vmEmptyHistory.state.safeToSpend?.recommendedDailyAllowancePaise, 20_000)

        // 3. Exceeded budget -> daily allowance must NEVER go negative (clamped to 0) and overspentPaise set.
        let bigSpend = ExpenseSnapshot(title: "Rent", amountPaise: 400_000, category: .rentAndUtilities, date: day15)
        let vmExceeded = InsightsViewModel(selectedPeriod: .month, referenceDate: day15, calendar: gregorianUTC)
        vmExceeded.apply(expenses: [bigSpend], budgets: [overallApr], asOf: day15)

        let forecastExceeded = try XCTUnwrap(vmExceeded.state.safeToSpend)
        XCTAssertEqual(forecastExceeded.recommendedDailyAllowancePaise, 0)
        XCTAssertEqual(forecastExceeded.overspentPaise, 80_000)
        XCTAssertEqual(forecastExceeded.status, .exceeded)

        // 4. Final day of period (Apr 30): daysRemaining == 1, full remaining allocated to final day.
        let apr30 = makeDate(year: 2026, month: 4, day: 30)
        let vmFinal = InsightsViewModel(selectedPeriod: .month, referenceDate: apr30, calendar: gregorianUTC)
        vmFinal.apply(expenses: [spentApr], budgets: [overallApr], asOf: apr30)

        let forecastFinal = try XCTUnwrap(vmFinal.state.safeToSpend)
        XCTAssertTrue(forecastFinal.isFinalDay)
        XCTAssertEqual(forecastFinal.daysRemaining, 1)
        XCTAssertEqual(forecastFinal.recommendedDailyAllowancePaise, 160_000)
    }

    // MARK: - Recurring Expense Detector

    func testRecurringExpenseDetectionMonthlyWeeklyAndFalsePositivePrevention() throws {
        let expenses: [ExpenseSnapshot] = [
            // Valid monthly subscription (similar normalized titles `"Netflix #1"` / `"Netflix"` and exact amount)
            ExpenseSnapshot(title: "Netflix #1", amountPaise: 64_900, category: .subscriptions, date: makeDate(year: 2026, month: 2, day: 5)),
            ExpenseSnapshot(title: "Netflix", amountPaise: 64_900, category: .subscriptions, date: makeDate(year: 2026, month: 3, day: 5)),
            ExpenseSnapshot(title: "Netflix", amountPaise: 64_900, category: .subscriptions, date: makeDate(year: 2026, month: 4, day: 5)),

            // Valid weekly transport within ±15% tolerance (₹200, ₹210, ₹195)
            ExpenseSnapshot(title: "Metro Pass", amountPaise: 20_000, category: .transport, date: makeDate(year: 2026, month: 4, day: 1)),
            ExpenseSnapshot(title: "Metro Pass", amountPaise: 21_000, category: .transport, date: makeDate(year: 2026, month: 4, day: 8)),
            ExpenseSnapshot(title: "Metro Pass", amountPaise: 19_500, category: .transport, date: makeDate(year: 2026, month: 4, day: 15)),

            // Unrelated amounts outside tolerance (₹100, ₹1,200, ₹400) -> MUST NOT trigger false positive
            ExpenseSnapshot(title: "Cafe", amountPaise: 10_000, category: .foodAndDining, date: makeDate(year: 2026, month: 3, day: 1)),
            ExpenseSnapshot(title: "Cafe", amountPaise: 120_000, category: .foodAndDining, date: makeDate(year: 2026, month: 3, day: 8)),
            ExpenseSnapshot(title: "Cafe", amountPaise: 40_000, category: .foodAndDining, date: makeDate(year: 2026, month: 3, day: 15)),

            // Insufficient observations (only 2 weekly entries -> weekly requires >= 3)
            ExpenseSnapshot(title: "Bus", amountPaise: 5_000, category: .transport, date: makeDate(year: 2026, month: 4, day: 1)),
            ExpenseSnapshot(title: "Bus", amountPaise: 5_000, category: .transport, date: makeDate(year: 2026, month: 4, day: 8)),

            // Archived & voided entries MUST be ignored even if matching dates/titles
            ExpenseSnapshot(title: "Gym", amountPaise: 150_000, category: .health, date: makeDate(year: 2026, month: 2, day: 1), isArchived: true),
            ExpenseSnapshot(title: "Gym", amountPaise: 150_000, category: .health, date: makeDate(year: 2026, month: 3, day: 1), isArchived: true),
            ExpenseSnapshot(title: "Voided", amountPaise: 50_000, category: .other, date: makeDate(year: 2026, month: 2, day: 1), isVoided: true),
            ExpenseSnapshot(title: "Voided", amountPaise: 50_000, category: .other, date: makeDate(year: 2026, month: 3, day: 1), isVoided: true)
        ]

        let detected = try RecurringExpenseDetector.detect(in: expenses, calendar: gregorianUTC)
        XCTAssertEqual(detected.count, 2)

        let netflix = try XCTUnwrap(detected.first { $0.normalizedTitle == "netflix" })
        XCTAssertEqual(netflix.frequency, .monthly)
        XCTAssertEqual(netflix.occurrenceCount, 3)
        XCTAssertEqual(netflix.typicalAmountPaise, 64_900)

        let metro = try XCTUnwrap(detected.first { $0.normalizedTitle == "metro pass" })
        XCTAssertEqual(metro.frequency, .weekly)
        XCTAssertEqual(metro.occurrenceCount, 3)
        XCTAssertEqual(metro.typicalAmountPaise, 20_000)
    }

    // MARK: - Smart Insights Rules & Thresholds

    func testHighSpendingDayConsistentlyUnderBudgetAndDeterministicDeduplication() throws {
        let cal = gregorianUTC
        let monthPeriod = DatePeriod.month(containing: makeDate(year: 2026, month: 5, day: 1), calendar: cal)
        let refDay10 = makeDate(year: 2026, month: 5, day: 10)

        // 4 active days: ₹100, ₹100, ₹100, ₹900 -> total ₹1,200, active-day mean = ₹300; ₹900 >= 2 * ₹300 (spike!)
        let expenses = [
            ExpenseSnapshot(title: "Coffee 1", amountPaise: 10_000, category: .foodAndDining, date: makeDate(year: 2026, month: 5, day: 2)),
            ExpenseSnapshot(title: "Coffee 2", amountPaise: 10_000, category: .foodAndDining, date: makeDate(year: 2026, month: 5, day: 4)),
            ExpenseSnapshot(title: "Coffee 3", amountPaise: 10_000, category: .foodAndDining, date: makeDate(year: 2026, month: 5, day: 6)),
            ExpenseSnapshot(title: "Electronics", amountPaise: 90_000, category: .shopping, date: makeDate(year: 2026, month: 5, day: 8))
        ]
        // Overall budget ₹10,000 over 31 days; 10 days elapsed (~32% elapsed vs ₹1,200 spent = 12% utilization -> well under 80% pace!)
        let generousBudget = BudgetSnapshot(period: .monthly, category: nil, limitPaise: 1_000_000)

        let report = try ReportAggregator.generate(expenses: expenses, for: monthPeriod, calendar: cal)
        let budgetSummary = try BudgetEvaluator.evaluate(
            budget: generousBudget,
            expenses: expenses,
            asOf: refDay10,
            periodOverride: monthPeriod,
            calendar: cal
        )

        let run1 = try InsightGenerator.generate(currentReport: report, budgetSummaries: [budgetSummary])
        let run2 = try InsightGenerator.generate(currentReport: report, budgetSummaries: [budgetSummary])

        XCTAssertEqual(run1, run2) // Deterministic output
        XCTAssertEqual(Set(run1.map(\.id)).count, run1.count) // Zero duplicate insight IDs
        XCTAssertTrue(run1.contains { $0.kind == .highSpendingDay })
        XCTAssertTrue(run1.contains { $0.kind == .consistentlyUnderBudget })
        XCTAssertTrue(run1.contains { $0.kind == .insufficientHistory })
    }

    // MARK: - Phase 10.1 Custom Period Chart Alignment Tests

    func testCustomRangeBeginningOnMondayAcrossMonthAndYearBoundaries() {
        var mondayCal = gregorianUTC
        mondayCal.firstWeekday = 2 // Monday

        // Current: Mon Feb 2, 2026 .. Sun Mar 15, 2026 (42 days = 6 full weeks across Feb 28 -> Mar)
        // Prior:   Mon Dec 22, 2025 .. Sun Feb 1, 2026 (42 days = 6 full weeks across Dec 31 -> Jan 2026)
        let currStart = mondayCal.date(from: DateComponents(year: 2026, month: 2, day: 2))!
        let currEnd = mondayCal.date(from: DateComponents(year: 2026, month: 3, day: 15))!

        let prevDec23 = mondayCal.date(from: DateComponents(year: 2025, month: 12, day: 23, hour: 12))!
        let currFeb03 = mondayCal.date(from: DateComponents(year: 2026, month: 2, day: 3, hour: 12))!

        let vm = InsightsViewModel(selectedPeriod: .custom, referenceDate: currEnd, calendar: mondayCal)
        vm.customStartDate = currStart
        vm.customEndDate = currEnd
        vm.apply(
            expenses: [
                ExpenseSnapshot(title: "Prev Dec Week 0", amountPaise: 25_000, date: prevDec23),
                ExpenseSnapshot(title: "Curr Feb Week 0", amountPaise: 40_000, date: currFeb03)
            ],
            asOf: currEnd
        )

        XCTAssertTrue(vm.state.usesWeeklyChartBuckets)
        XCTAssertTrue(vm.state.isPreviousOverlayAligned)
        XCTAssertNil(vm.state.previousOverlayUnavailableReason)
        XCTAssertEqual(vm.state.trendPoints.count, 6)
        XCTAssertTrue(vm.state.trendPoints.allSatisfy { !$0.isPartialInterval && $0.dayCount == 7 })
        XCTAssertEqual(vm.state.trendPoints[0].currentTrueSpendPaise, 40_000)
        XCTAssertEqual(vm.state.trendPoints[0].previousTrueSpendPaise, 25_000)
        XCTAssertNotNil(vm.state.trendPoints[0].previousIntervalDescription)
    }

    func testCustomRangeMidweekEqualLengthHandlesPartialFirstAndLastWeeksCleanly() {
        var sundayCal = gregorianUTC
        sundayCal.firstWeekday = 1 // Sunday

        // 42-day midweek custom range: Wed May 6, 2026 .. Tue Jun 16, 2026
        // Week slices:
        //   0: Wed May 6 .. Sat May 9 (4d partial)
        //   1..5: Sun-Sat (5 x 7d full weeks)
        //   6: Sun Jun 14 .. Tue Jun 16 (3d partial)
        // Previous 42-day period: Wed Mar 25, 2026 .. Tue May 5, 2026 (identical 4d + 5x7d + 3d weekday structure)
        let currStart = sundayCal.date(from: DateComponents(year: 2026, month: 5, day: 6))!
        let currEnd = sundayCal.date(from: DateComponents(year: 2026, month: 6, day: 16))!

        // Expense BEFORE custom range inside Week 0's calendar week (Sun May 3) must NOT appear in slice 0!
        let outsideBeforeStart = sundayCal.date(from: DateComponents(year: 2026, month: 5, day: 3, hour: 12))!
        let insidePartialFirst = sundayCal.date(from: DateComponents(year: 2026, month: 5, day: 8, hour: 12))!
        let insidePrevPartialFirst = sundayCal.date(from: DateComponents(year: 2026, month: 3, day: 27, hour: 12))!
        let insidePartialLast = sundayCal.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12))!

        let vm = InsightsViewModel(selectedPeriod: .custom, referenceDate: currEnd, calendar: sundayCal)
        vm.customStartDate = currStart
        vm.customEndDate = currEnd
        vm.apply(
            expenses: [
                ExpenseSnapshot(title: "Outside Before", amountPaise: 99_900, date: outsideBeforeStart),
                ExpenseSnapshot(title: "Curr Partial 0", amountPaise: 30_000, date: insidePartialFirst),
                ExpenseSnapshot(title: "Prev Partial 0", amountPaise: 15_000, date: insidePrevPartialFirst),
                ExpenseSnapshot(title: "Curr Partial Last", amountPaise: 12_000, date: insidePartialLast)
            ],
            asOf: currEnd
        )

        XCTAssertTrue(vm.state.usesWeeklyChartBuckets)
        XCTAssertTrue(vm.state.isPreviousOverlayAligned)
        XCTAssertEqual(vm.state.trendPoints.count, 7)

        // First slice: 4-day partial (Wed May 6 .. Sat May 9), never including May 3 expense.
        XCTAssertTrue(vm.state.trendPoints[0].isPartialInterval)
        XCTAssertEqual(vm.state.trendPoints[0].dayCount, 4)
        XCTAssertEqual(vm.state.trendPoints[0].date, currStart)
        XCTAssertEqual(vm.state.trendPoints[0].currentTrueSpendPaise, 30_000)
        XCTAssertEqual(vm.state.trendPoints[0].previousTrueSpendPaise, 15_000)

        // Last slice: 3-day partial (Sun Jun 14 .. Tue Jun 16)
        XCTAssertTrue(vm.state.trendPoints[6].isPartialInterval)
        XCTAssertEqual(vm.state.trendPoints[6].dayCount, 3)
        XCTAssertEqual(vm.state.trendPoints[6].rangeEndDate, currEnd)
        XCTAssertEqual(vm.state.trendPoints[6].currentTrueSpendPaise, 12_000)
    }

    func testCustomRangeWithMismatchedWeekdaysHidesPreviousOverlaySafely() {
        var sundayCal = gregorianUTC
        sundayCal.firstWeekday = 1

        // 40-day range: Wed May 6 .. Sun Jun 14 (not divisible by 7)
        // Prior 40-day range starts on Friday Mar 27 -> mismatched weekday alignment!
        let currStart = sundayCal.date(from: DateComponents(year: 2026, month: 5, day: 6))!
        let currEnd = sundayCal.date(from: DateComponents(year: 2026, month: 6, day: 14))!

        let prevExpense = ExpenseSnapshot(
            title: "Prior Unaligned",
            amountPaise: 50_000,
            date: sundayCal.date(from: DateComponents(year: 2026, month: 3, day: 28, hour: 12))!
        )
        let currExpense = ExpenseSnapshot(
            title: "Current Week 0",
            amountPaise: 40_000,
            date: sundayCal.date(from: DateComponents(year: 2026, month: 5, day: 8, hour: 12))!
        )

        let vm = InsightsViewModel(selectedPeriod: .custom, referenceDate: currEnd, calendar: sundayCal)
        vm.customStartDate = currStart
        vm.customEndDate = currEnd
        vm.apply(expenses: [prevExpense, currExpense], asOf: currEnd)

        XCTAssertTrue(vm.state.usesWeeklyChartBuckets)
        XCTAssertFalse(vm.state.isPreviousOverlayAligned)
        XCTAssertNotNil(vm.state.previousOverlayUnavailableReason)
        // Every point must have nil previousTrueSpendPaise and nil previousIntervalDescription so nothing misleading is exposed.
        XCTAssertTrue(vm.state.trendPoints.allSatisfy { $0.previousTrueSpendPaise == nil && $0.previousIntervalDescription == nil })
        XCTAssertEqual(vm.state.trendPoints[0].currentTrueSpendPaise, 40_000)
    }

    func testCustomRangeLeapYearMonthLengthsAndEmptyPreviousBuckets() {
        var mondayCal = gregorianUTC
        mondayCal.firstWeekday = 2

        // Leap-year span: Mon Feb 5, 2024 .. Sun Mar 17, 2024 (42 days across 29-day Feb 2024 -> Mar)
        // vs Mon Dec 25, 2023 .. Sun Feb 4, 2024 (42 days across Dec 2023 -> Jan 2024 -> Feb 2024)
        let leapStart = mondayCal.date(from: DateComponents(year: 2024, month: 2, day: 5))!
        let leapEnd = mondayCal.date(from: DateComponents(year: 2024, month: 3, day: 17))!

        let vm = InsightsViewModel(selectedPeriod: .custom, referenceDate: leapEnd, calendar: mondayCal)
        vm.customStartDate = leapStart
        vm.customEndDate = leapEnd
        // Empty previous-period expenses, active spending in week 0 only
        vm.apply(
            expenses: [ExpenseSnapshot(title: "Leap Rent", amountPaise: 150_000, date: leapStart)],
            asOf: leapEnd
        )

        XCTAssertTrue(vm.state.usesWeeklyChartBuckets)
        XCTAssertTrue(vm.state.isPreviousOverlayAligned)
        XCTAssertEqual(vm.state.trendPoints.count, 6)
        XCTAssertEqual(vm.state.summary.previousTrueSpendPaise, 0)
        XCTAssertTrue(vm.state.trendPoints.allSatisfy { $0.previousTrueSpendPaise == 0 })
    }

    func testCustomRangeUnderOrEqual35DaysPreservesDailyChartBehavior() {
        let start = makeDate(year: 2026, month: 5, day: 1)
        let end = makeDate(year: 2026, month: 5, day: 31)
        let customEndPlus = gregorianUTC.date(byAdding: .day, value: 34, to: start)! // 35 days inclusive!

        let vm = InsightsViewModel(selectedPeriod: .custom, referenceDate: customEndPlus, calendar: gregorianUTC)
        vm.customStartDate = start
        vm.customEndDate = customEndPlus
        vm.apply(
            expenses: [ExpenseSnapshot(title: "Day 1", amountPaise: 25_000, date: end)],
            asOf: customEndPlus
        )

        XCTAssertFalse(vm.state.usesWeeklyChartBuckets)
        XCTAssertEqual(vm.state.trendPoints.count, 35)
        XCTAssertTrue(vm.state.trendPoints.allSatisfy { $0.dayCount == 1 })
    }

    // MARK: - Phase 10.2 Monthly Chart Alignment Tests

    func testMonthlyComparison31DayCurrentVs30DayPreviousMarksDay31Unavailable() {
        // May 2026 (31 days) vs April 2026 (30 days)
        let mayRef = makeDate(year: 2026, month: 5, day: 15)
        let apr15 = makeDate(year: 2026, month: 4, day: 15)
        let may15 = makeDate(year: 2026, month: 5, day: 15)
        let may31 = makeDate(year: 2026, month: 5, day: 31)

        let vm = InsightsViewModel(selectedPeriod: .month, referenceDate: mayRef, calendar: gregorianUTC)
        vm.apply(
            expenses: [
                ExpenseSnapshot(title: "Apr 15", amountPaise: 20_000, date: apr15),
                ExpenseSnapshot(title: "May 15", amountPaise: 35_000, date: may15),
                ExpenseSnapshot(title: "May 31", amountPaise: 15_000, date: may31)
            ],
            asOf: mayRef
        )

        XCTAssertEqual(vm.state.trendPoints.count, 31)

        // Matching day 15 preserves prior spend (₹200) and matching interval label.
        XCTAssertEqual(vm.state.trendPoints[14].currentTrueSpendPaise, 35_000)
        XCTAssertEqual(vm.state.trendPoints[14].previousTrueSpendPaise, 20_000)
        XCTAssertNotNil(vm.state.trendPoints[14].previousIntervalDescription)

        // Actual zero spending on matching day 10 preserves 0 (not nil!).
        XCTAssertEqual(vm.state.trendPoints[9].previousTrueSpendPaise, 0)
        XCTAssertNotNil(vm.state.trendPoints[9].previousIntervalDescription)

        // Day 31 of May has NO April 31: must be nil (unavailable), NOT ₹0!
        XCTAssertEqual(vm.state.trendPoints[30].currentTrueSpendPaise, 15_000)
        XCTAssertNil(vm.state.trendPoints[30].previousTrueSpendPaise)
        XCTAssertNil(vm.state.trendPoints[30].previousIntervalDescription)
    }

    func testMonthlyComparison30DayCurrentVs31DayPreviousAlignsDays1To30() {
        // April 2026 (30 days) vs March 2026 (31 days)
        let aprRef = makeDate(year: 2026, month: 4, day: 20)
        let mar30 = makeDate(year: 2026, month: 3, day: 30)
        let apr30 = makeDate(year: 2026, month: 4, day: 30)

        let vm = InsightsViewModel(selectedPeriod: .month, referenceDate: aprRef, calendar: gregorianUTC)
        vm.apply(
            expenses: [
                ExpenseSnapshot(title: "Mar 30", amountPaise: 18_000, date: mar30),
                ExpenseSnapshot(title: "Apr 30", amountPaise: 22_000, date: apr30)
            ],
            asOf: aprRef
        )

        XCTAssertEqual(vm.state.trendPoints.count, 30)
        XCTAssertTrue(vm.state.trendPoints.allSatisfy { $0.previousTrueSpendPaise != nil })
        XCTAssertEqual(vm.state.trendPoints[29].currentTrueSpendPaise, 22_000)
        XCTAssertEqual(vm.state.trendPoints[29].previousTrueSpendPaise, 18_000)
    }

    func testMonthlyComparisonNonLeapFebVsJanAndMarVsNonLeapFeb() {
        // Non-leap Feb 2026 (28 days) vs Jan 2026 (31 days)
        let febRef = makeDate(year: 2026, month: 2, day: 28)
        let vmFeb = InsightsViewModel(selectedPeriod: .month, referenceDate: febRef, calendar: gregorianUTC)
        vmFeb.apply(
            expenses: [
                ExpenseSnapshot(title: "Jan 28", amountPaise: 12_000, date: makeDate(year: 2026, month: 1, day: 28)),
                ExpenseSnapshot(title: "Feb 28", amountPaise: 24_000, date: febRef)
            ],
            asOf: febRef
        )
        XCTAssertEqual(vmFeb.state.trendPoints.count, 28)
        XCTAssertTrue(vmFeb.state.trendPoints.allSatisfy { $0.previousTrueSpendPaise != nil })
        XCTAssertEqual(vmFeb.state.trendPoints[27].currentTrueSpendPaise, 24_000)
        XCTAssertEqual(vmFeb.state.trendPoints[27].previousTrueSpendPaise, 12_000)

        // March 2026 (31 days) vs Non-leap Feb 2026 (28 days): Days 29, 30, 31 unavailable (`nil`)!
        let marRef = makeDate(year: 2026, month: 3, day: 15)
        let vmMar = InsightsViewModel(selectedPeriod: .month, referenceDate: marRef, calendar: gregorianUTC)
        vmMar.apply(
            expenses: [ExpenseSnapshot(title: "Feb 28", amountPaise: 10_000, date: febRef)],
            asOf: marRef
        )
        XCTAssertEqual(vmMar.state.trendPoints.count, 31)
        XCTAssertEqual(vmMar.state.trendPoints[27].previousTrueSpendPaise, 10_000)
        XCTAssertNil(vmMar.state.trendPoints[28].previousTrueSpendPaise) // Mar 29
        XCTAssertNil(vmMar.state.trendPoints[29].previousTrueSpendPaise) // Mar 30
        XCTAssertNil(vmMar.state.trendPoints[30].previousTrueSpendPaise) // Mar 31
    }

    func testMonthlyComparisonLeapYearFebVsJanAndMarVsLeapFeb() {
        // Leap Feb 2024 (29 days) vs Jan 2024 (31 days)
        let leapFeb29 = makeDate(year: 2024, month: 2, day: 29)
        let jan29 = makeDate(year: 2024, month: 1, day: 29)

        let vmLeapFeb = InsightsViewModel(selectedPeriod: .month, referenceDate: leapFeb29, calendar: gregorianUTC)
        vmLeapFeb.apply(
            expenses: [
                ExpenseSnapshot(title: "Jan 29", amountPaise: 30_000, date: jan29),
                ExpenseSnapshot(title: "Feb 29", amountPaise: 45_000, date: leapFeb29)
            ],
            asOf: leapFeb29
        )
        XCTAssertEqual(vmLeapFeb.state.trendPoints.count, 29)
        XCTAssertTrue(vmLeapFeb.state.trendPoints.allSatisfy { $0.previousTrueSpendPaise != nil })
        XCTAssertEqual(vmLeapFeb.state.trendPoints[28].currentTrueSpendPaise, 45_000)
        XCTAssertEqual(vmLeapFeb.state.trendPoints[28].previousTrueSpendPaise, 30_000)

        // March 2024 (31 days) vs Leap Feb 2024 (29 days): Day 29 matches Feb 29; Days 30 & 31 are nil!
        let mar2024 = makeDate(year: 2024, month: 3, day: 15)
        let vmMar2024 = InsightsViewModel(selectedPeriod: .month, referenceDate: mar2024, calendar: gregorianUTC)
        vmMar2024.apply(
            expenses: [ExpenseSnapshot(title: "Feb 29", amountPaise: 45_000, date: leapFeb29)],
            asOf: mar2024
        )
        XCTAssertEqual(vmMar2024.state.trendPoints.count, 31)
        XCTAssertEqual(vmMar2024.state.trendPoints[28].previousTrueSpendPaise, 45_000)
        XCTAssertNil(vmMar2024.state.trendPoints[29].previousTrueSpendPaise) // Mar 30
        XCTAssertNil(vmMar2024.state.trendPoints[30].previousTrueSpendPaise) // Mar 31
    }
}
