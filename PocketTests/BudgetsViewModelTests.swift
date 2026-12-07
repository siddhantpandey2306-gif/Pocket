import XCTest
import SwiftData
import UserNotifications
@testable import Pocket

private actor GatedBudgetNotificationDispatcher: BudgetNotificationDispatching {
    private(set) var delivered: [(identifier: String, title: String, body: String)] = []
    private var shouldDeliver: Bool = true
    private var gateContinuations: [CheckedContinuation<Void, Never>] = []
    private var waitForGate: Bool = false
    private var firstCallEnteredContinuation: CheckedContinuation<Void, Never>?

    func configure(shouldDeliver: Bool, waitForGate: Bool) {
        self.shouldDeliver = shouldDeliver
        self.waitForGate = waitForGate
    }

    func waitUntilDeliveryEntered() async {
        await withCheckedContinuation { continuation in
            firstCallEnteredContinuation = continuation
        }
    }

    func releaseAllGates() {
        waitForGate = false
        let pending = gateContinuations
        gateContinuations.removeAll()
        for continuation in pending {
            continuation.resume()
        }
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        shouldDeliver ? .authorized : .denied
    }
    func requestAuthorizationIfNeeded() async -> Bool { shouldDeliver }

    func deliverNotification(identifier: String, title: String, body: String) async -> Bool {
        if let entered = firstCallEnteredContinuation {
            firstCallEnteredContinuation = nil
            entered.resume()
        }

        if waitForGate {
            await withCheckedContinuation { continuation in
                gateContinuations.append(continuation)
            }
        }

        guard shouldDeliver else { return false }
        delivered.append((identifier, title, body))
        return true
    }

    func count() -> Int { delivered.count }
}

private actor SpyBudgetNotificationDispatcher: BudgetNotificationDispatching {
    private(set) var delivered: [(identifier: String, title: String, body: String)] = []
    private var shouldDeliver: Bool

    init(shouldDeliver: Bool = true) {
        self.shouldDeliver = shouldDeliver
    }

    func setShouldDeliver(_ allow: Bool) {
        shouldDeliver = allow
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        shouldDeliver ? .authorized : .denied
    }
    func requestAuthorizationIfNeeded() async -> Bool { shouldDeliver }
    func deliverNotification(identifier: String, title: String, body: String) async -> Bool {
        guard shouldDeliver else { return false }
        delivered.append((identifier, title, body))
        return true
    }

    func count() -> Int { delivered.count }
}

@MainActor
final class BudgetsViewModelTests: XCTestCase {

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

    private func makeIsolatedNotificationService() -> (BudgetNotificationService, SpyBudgetNotificationDispatcher, String) {
        let suiteName = "pocket.tests.budget.notif.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let spy = SpyBudgetNotificationDispatcher()
        let service = BudgetNotificationService(dispatcher: spy, userDefaults: defaults, calendar: gregorianUTC)
        return (service, spy, suiteName)
    }

    func testCreateWeeklyMonthlyOverallAndCategoryBudgets() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let (notifService, _, suite) = makeIsolatedNotificationService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let viewModel = BudgetsViewModel(
            selectedPeriod: .weekly,
            referenceDate: refDate,
            calendar: gregorianUTC,
            notificationService: notifService
        )

        let weeklyOverall = try viewModel.createBudget(
            period: .weekly,
            category: nil,
            amountText: "2,500",
            in: context
        )
        XCTAssertEqual(weeklyOverall.limitPaise, 250_000)
        XCTAssertEqual(weeklyOverall.period, .weekly)
        XCTAssertNil(weeklyOverall.category)
        XCTAssertEqual(viewModel.overallBudget?.id, weeklyOverall.id)

        let monthlyOverall = try viewModel.createBudget(
            period: .monthly,
            category: nil,
            amountText: "10,000.50",
            in: context
        )
        XCTAssertEqual(monthlyOverall.limitPaise, 1_000_050)
        XCTAssertEqual(monthlyOverall.period, .monthly)

        let foodMonthly = try viewModel.createBudget(
            period: .monthly,
            category: .foodAndDining,
            amountText: "4000",
            in: context
        )
        XCTAssertEqual(foodMonthly.category, .foodAndDining)
        XCTAssertEqual(foodMonthly.limitPaise, 400_000)

        viewModel.selectedPeriod = .monthly
        viewModel.recomputeSelection(asOf: refDate)
        XCTAssertEqual(viewModel.overallBudget?.id, monthlyOverall.id)
        XCTAssertEqual(viewModel.categoryBudgets.count, 1)
        XCTAssertEqual(viewModel.categoryBudgets.first?.id, foodMonthly.id)
    }

    func testRejectsZeroNegativeAndDuplicateActiveBudgets() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let (notifService, _, suite) = makeIsolatedNotificationService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let viewModel = BudgetsViewModel(
            referenceDate: refDate,
            calendar: gregorianUTC,
            notificationService: notifService
        )

        XCTAssertThrowsError(
            try viewModel.createBudget(period: .monthly, category: nil, amountText: "0.00", in: context)
        ) { error in
            XCTAssertEqual(error as? BudgetFormError, .nonPositiveAmount)
        }

        XCTAssertThrowsError(
            try viewModel.createBudget(period: .monthly, category: nil, amountText: "-500", in: context)
        ) { error in
            XCTAssertEqual(error as? BudgetFormError, .nonPositiveAmount)
        }

        _ = try viewModel.createBudget(
            period: .monthly,
            category: .foodAndDining,
            amountText: "3000",
            in: context
        )

        XCTAssertThrowsError(
            try viewModel.createBudget(
                period: .monthly,
                category: .foodAndDining,
                amountText: "5000",
                in: context
            )
        ) { error in
            XCTAssertEqual(
                error as? BudgetFormError,
                .duplicateActiveBudget(period: .monthly, category: .foodAndDining)
            )
        }
    }

    func testSharedArchivedVoidedAndThresholdStates() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let (notifService, _, suite) = makeIsolatedNotificationService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let aarav = Friend(name: "Aarav", isDemoProfile: false)
        let neha = Friend(name: "Neha", isDemoProfile: false)
        context.insert(aarav)
        context.insert(neha)

        // Shared ₹900 dinner -> user's share is ₹300 (30,000 paise)
        let sharedDinner = Expense(
            title: "Team Dinner",
            amountPaise: 90_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: refDate,
            paidByUser: true
        )
        sharedDinner.splits = [
            ExpenseSplit(expense: sharedDinner, participantIsUser: true, participantDisplayName: "You", sharePaise: 30_000),
            ExpenseSplit(expense: sharedDinner, participantIsUser: false, friend: aarav, participantDisplayName: "Aarav", sharePaise: 30_000),
            ExpenseSplit(expense: sharedDinner, participantIsUser: false, friend: neha, participantDisplayName: "Neha", sharePaise: 30_000)
        ]

        // Personal ₹500 (50,000 paise) in Food -> total Food = ₹800 (80,000 paise)
        let lunch = Expense(
            title: "Canteen",
            amountPaise: 50_000,
            category: .foodAndDining,
            expenseType: .personal,
            date: refDate
        )

        // Archived ₹600 & Voided ₹600 -> must NOT count toward budget spending
        let archived = Expense(
            title: "Archived Food",
            amountPaise: 60_000,
            category: .foodAndDining,
            expenseType: .personal,
            date: refDate,
            isArchived: true
        )
        let voided = Expense(
            title: "Voided Food",
            amountPaise: 60_000,
            category: .foodAndDining,
            expenseType: .personal,
            date: refDate,
            isVoided: true
        )

        // Transport ₹500 -> must NOT count toward Food budget, MUST count toward Overall budget (total ₹1,300)
        let transport = Expense(
            title: "Metro",
            amountPaise: 50_000,
            category: .transport,
            expenseType: .personal,
            date: refDate
        )

        context.insert(sharedDinner)
        context.insert(lunch)
        context.insert(archived)
        context.insert(voided)
        context.insert(transport)
        try context.save()

        let viewModel = BudgetsViewModel(
            selectedPeriod: .monthly,
            referenceDate: refDate,
            calendar: gregorianUTC,
            notificationService: notifService
        )

        // Food limit ₹1,000 -> ₹800 spent = 80% (.approaching)
        let foodBudget = try viewModel.createBudget(
            period: .monthly,
            category: .foodAndDining,
            amountText: "1000",
            in: context
        )
        // Overall limit ₹1,200 -> ₹1,300 spent = 108% (.exceeded)
        let overallBudget = try viewModel.createBudget(
            period: .monthly,
            category: nil,
            amountText: "1200",
            in: context
        )

        XCTAssertEqual(viewModel.overallBudget?.id, overallBudget.id)
        XCTAssertEqual(viewModel.overallBudget?.summary.spentPaise, 130_000)
        XCTAssertEqual(viewModel.overallBudget?.summary.status, .exceeded)

        let foodRow = try XCTUnwrap(viewModel.categoryBudgets.first { $0.id == foodBudget.id })
        XCTAssertEqual(foodRow.summary.spentPaise, 80_000)
        XCTAssertEqual(foodRow.summary.status, .approaching)

        let foodDetail = try XCTUnwrap(viewModel.loadDetail(budgetID: foodBudget.id, from: context, asOf: refDate))
        XCTAssertEqual(foodDetail.contributingExpenses.count, 2) // sharedDinner + lunch only
        let dinnerRow = try XCTUnwrap(foodDetail.contributingExpenses.first { $0.id == sharedDinner.id })
        XCTAssertEqual(dinnerRow.userSpendingPaise, 30_000)
    }

    func testEditAndDeleteBudgetDoNotAffectExpensesOrSettlements() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let (notifService, _, suite) = makeIsolatedNotificationService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let expense = Expense(title: "Groceries", amountPaise: 45_000, category: .groceries, date: refDate)
        let friend = Friend(name: "Neha", isDemoProfile: false)
        let settlement = Settlement(amountPaise: 15_000, direction: .friendPaidUser, status: .settled, date: refDate, friend: friend)
        context.insert(expense)
        context.insert(friend)
        context.insert(settlement)
        try context.save()

        let viewModel = BudgetsViewModel(
            selectedPeriod: .monthly,
            referenceDate: refDate,
            calendar: gregorianUTC,
            notificationService: notifService
        )
        let budget = try viewModel.createBudget(period: .monthly, category: .groceries, amountText: "1000", in: context)

        try viewModel.updateBudget(
            id: budget.id,
            period: .monthly,
            category: .groceries,
            amountText: "2000",
            isActive: true,
            in: context
        )
        XCTAssertEqual(viewModel.categoryBudgets.first?.summary.limitPaise, 200_000)

        try viewModel.deleteBudget(id: budget.id, in: context)
        XCTAssertTrue(viewModel.categoryBudgets.isEmpty)

        // Expenses and settlements must remain untouched.
        let expenses = try context.fetch(FetchDescriptor<Expense>())
        let settlements = try context.fetch(FetchDescriptor<Settlement>())
        XCTAssertEqual(expenses.count, 1)
        XCTAssertEqual(expenses[0].id, expense.id)
        XCTAssertEqual(settlements.count, 1)
        XCTAssertEqual(settlements[0].id, settlement.id)
    }

    func testBudgetNotificationDeduplicationPerThresholdAndPeriod() async throws {
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let (service, spy, suite) = makeIsolatedNotificationService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let budgetID = UUID()
        let approachingSummary = BudgetSummary(
            budgetID: budgetID,
            period: .monthly,
            category: .foodAndDining,
            limitPaise: 100_000,
            spentPaise: 80_000,
            remainingPaise: 20_000,
            percentageUsedBasisPoints: 8_000,
            averageDailySpendingPaise: 5_000,
            recommendedDailyAllowancePaise: 1_250,
            daysElapsed: 15,
            daysRemaining: 16,
            totalDays: 30,
            status: .approaching
        )

        let first = await service.evaluateAndNotifyIfNeeded(summaries: [approachingSummary], asOf: refDate)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first[0].threshold, .approaching)

        // Repeated evaluation in the same month and threshold must NOT duplicate.
        let duplicate = await service.evaluateAndNotifyIfNeeded(summaries: [approachingSummary], asOf: refDate)
        XCTAssertTrue(duplicate.isEmpty)

        // Crossing into .exceeded triggers a new alert once.
        let exceededSummary = BudgetSummary(
            budgetID: budgetID,
            period: .monthly,
            category: .foodAndDining,
            limitPaise: 100_000,
            spentPaise: 110_000,
            remainingPaise: -10_000,
            percentageUsedBasisPoints: 11_000,
            averageDailySpendingPaise: 7_333,
            recommendedDailyAllowancePaise: 0,
            daysElapsed: 15,
            daysRemaining: 16,
            totalDays: 30,
            status: .exceeded
        )
        let escalated = await service.evaluateAndNotifyIfNeeded(summaries: [exceededSummary], asOf: refDate)
        XCTAssertEqual(escalated.count, 1)
        XCTAssertEqual(escalated[0].threshold, .exceeded)

        let deliveredCount = await spy.count()
        XCTAssertEqual(deliveredCount, 2)
    }

    func testCombinedCategoryBudgetSummaryIsDistinctAndExcludesUnbudgetedCategories() throws {
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let (notifService, _, suite) = makeIsolatedNotificationService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let foodBudget = BudgetSnapshot(period: .monthly, category: .foodAndDining, limitPaise: 100_000)
        let transportBudget = BudgetSnapshot(period: .monthly, category: .transport, limitPaise: 50_000)

        let foodShared = ExpenseSnapshot(
            title: "Shared Dinner",
            amountPaise: 90_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: refDate,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 60_000)
            ]
        )
        let metro = ExpenseSnapshot(
            title: "Metro",
            amountPaise: 20_000,
            category: .transport,
            date: refDate
        )
        let unbudgetedShopping = ExpenseSnapshot(
            title: "Shoes",
            amountPaise: 80_000,
            category: .shopping,
            date: refDate
        )

        let viewModel = BudgetsViewModel(
            selectedPeriod: .monthly,
            referenceDate: refDate,
            calendar: gregorianUTC,
            notificationService: notifService
        )
        viewModel.apply(
            budgets: [foodBudget, transportBudget],
            expenses: [foodShared, metro, unbudgetedShopping],
            asOf: refDate
        )

        XCTAssertNil(viewModel.overallBudget)
        let overview = try XCTUnwrap(viewModel.overview)
        XCTAssertFalse(overview.isOverallBudgetConfigured)
        XCTAssertEqual(overview.activeBudgetCount, 2)
        XCTAssertEqual(overview.totalLimitPaise, 150_000)
        // Counts only Food (₹300 share) + Transport (₹200) = ₹500; Shopping (₹800) excluded.
        XCTAssertEqual(overview.totalSpentPaise, 50_000)
        XCTAssertEqual(overview.remainingPaise, 100_000)
    }

    func testNotificationDeduplicationSurvivesRecreationResetsInNewPeriodAndRespectsDeniedAuth() async throws {
        let aprDate = makeDate(year: 2026, month: 4, day: 15)
        let mayDate = makeDate(year: 2026, month: 5, day: 2)
        let suiteName = "pocket.tests.budget.persist.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let spy = SpyBudgetNotificationDispatcher(shouldDeliver: false)
        let budgetID = UUID()
        let summary = BudgetSummary(
            budgetID: budgetID,
            period: .monthly,
            category: nil,
            limitPaise: 100_000,
            spentPaise: 85_000,
            remainingPaise: 15_000,
            percentageUsedBasisPoints: 8_500,
            averageDailySpendingPaise: 5_000,
            recommendedDailyAllowancePaise: 1_000,
            daysElapsed: 15,
            daysRemaining: 16,
            totalDays: 30,
            status: .approaching
        )

        // Denied permission must NOT mark threshold as already notified.
        let deniedService = BudgetNotificationService(dispatcher: spy, userDefaults: defaults, calendar: gregorianUTC)
        let blocked = await deniedService.evaluateAndNotifyIfNeeded(summaries: [summary], asOf: aprDate)
        XCTAssertTrue(blocked.isEmpty)

        // Once authorized, same service delivers once.
        await spy.setShouldDeliver(true)
        let firstService = BudgetNotificationService(dispatcher: spy, userDefaults: defaults, calendar: gregorianUTC)
        let deliveredApr = await firstService.evaluateAndNotifyIfNeeded(summaries: [summary], asOf: aprDate)
        XCTAssertEqual(deliveredApr.count, 1)

        // Recreating service (simulating app restart) must still deduplicate in April.
        let restartedService = BudgetNotificationService(dispatcher: spy, userDefaults: defaults, calendar: gregorianUTC)
        let duplicateApr = await restartedService.evaluateAndNotifyIfNeeded(summaries: [summary], asOf: aprDate)
        XCTAssertTrue(duplicateApr.isEmpty)

        // Advancing into May allows a fresh notification for the new period.
        let deliveredMay = await restartedService.evaluateAndNotifyIfNeeded(summaries: [summary], asOf: mayDate)
        XCTAssertEqual(deliveredMay.count, 1)

        let totalDelivered = await spy.count()
        XCTAssertEqual(totalDelivered, 2)
    }

    func testWeeklyMonthlyAndYearBoundaryIsolation() throws {
        let cal = gregorianUTC
        let dec31 = makeDate(year: 2025, month: 12, day: 31, hour: 23)
        let jan1 = makeDate(year: 2026, month: 1, day: 1, hour: 1)
        let (notifService, _, suite) = makeIsolatedNotificationService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let monthlyOverall = BudgetSnapshot(period: .monthly, category: nil, limitPaise: 100_000)
        let weeklyOverall = BudgetSnapshot(period: .weekly, category: nil, limitPaise: 50_000)

        let decExpense = ExpenseSnapshot(title: "NYE Dinner", amountPaise: 30_000, category: .foodAndDining, date: dec31)
        let janExpense = ExpenseSnapshot(title: "New Year Brunch", amountPaise: 15_000, category: .foodAndDining, date: jan1)

        // Month view on Jan 1 must include ONLY janExpense (₹150), excluding Dec 31 (₹300).
        let viewModel = BudgetsViewModel(
            selectedPeriod: .monthly,
            referenceDate: jan1,
            calendar: cal,
            notificationService: notifService
        )
        viewModel.apply(budgets: [monthlyOverall, weeklyOverall], expenses: [decExpense, janExpense], asOf: jan1)

        XCTAssertEqual(viewModel.overallBudget?.id, monthlyOverall.id)
        XCTAssertEqual(viewModel.overallBudget?.summary.spentPaise, 15_000)

        // Week containing Jan 1, 2026 (Thu) spans Dec 28, 2025 – Jan 3, 2026 in Gregorian UTC,
        // so Weekly view includes BOTH Dec 31 and Jan 1 (₹450 total).
        viewModel.selectedPeriod = .weekly
        viewModel.recomputeSelection(asOf: jan1)
        XCTAssertEqual(viewModel.overallBudget?.id, weeklyOverall.id)
        XCTAssertEqual(viewModel.overallBudget?.summary.spentPaise, 45_000)
    }

    func testSimultaneousCallsForSameKeyDeliverOnlyOnce() async throws {
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let suiteName = "pocket.tests.budget.concurrent.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let gatedDispatcher = GatedBudgetNotificationDispatcher()
        await gatedDispatcher.configure(shouldDeliver: true, waitForGate: true)
        let service = BudgetNotificationService(dispatcher: gatedDispatcher, userDefaults: defaults, calendar: gregorianUTC)

        let summary = BudgetSummary(
            budgetID: UUID(),
            period: .monthly,
            category: .foodAndDining,
            limitPaise: 100_000,
            spentPaise: 85_000,
            remainingPaise: 15_000,
            percentageUsedBasisPoints: 8_500,
            averageDailySpendingPaise: 5_000,
            recommendedDailyAllowancePaise: 1_000,
            daysElapsed: 15,
            daysRemaining: 16,
            totalDays: 30,
            status: .approaching
        )

        let entryWaiter = Task {
            await gatedDispatcher.waitUntilDeliveryEntered()
        }
        let call1 = Task {
            await service.evaluateAndNotifyIfNeeded(summaries: [summary], asOf: refDate)
        }

        // Wait until call1 is suspended inside dispatcher.deliverNotification(...)
        await entryWaiter.value

        // Launch two concurrent calls while call1 is suspended across await.
        let call2 = Task {
            await service.evaluateAndNotifyIfNeeded(summaries: [summary], asOf: refDate)
        }
        let call3 = Task {
            await service.evaluateAndNotifyIfNeeded(summaries: [summary], asOf: refDate)
        }

        let r2 = await call2.value
        let r3 = await call3.value
        XCTAssertTrue(r2.isEmpty)
        XCTAssertTrue(r3.isEmpty)

        await gatedDispatcher.releaseAllGates()
        let r1 = await call1.value
        XCTAssertEqual(r1.count, 1)

        let totalDelivered = await gatedDispatcher.count()
        XCTAssertEqual(totalDelivered, 1)
    }

    func testSimultaneousApproachingAndExceededForDifferentBudgetsDeliverIndependently() async throws {
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let suiteName = "pocket.tests.budget.thresholds.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let dispatcher = GatedBudgetNotificationDispatcher()
        await dispatcher.configure(shouldDeliver: true, waitForGate: false)
        let service = BudgetNotificationService(dispatcher: dispatcher, userDefaults: defaults, calendar: gregorianUTC)

        let budgetA = UUID()
        let budgetB = UUID()
        let approaching = BudgetSummary(
            budgetID: budgetA,
            period: .monthly,
            category: .foodAndDining,
            limitPaise: 100_000,
            spentPaise: 80_000,
            remainingPaise: 20_000,
            percentageUsedBasisPoints: 8_000,
            averageDailySpendingPaise: 5_000,
            recommendedDailyAllowancePaise: 1_250,
            daysElapsed: 15,
            daysRemaining: 16,
            totalDays: 30,
            status: .approaching
        )
        let exceeded = BudgetSummary(
            budgetID: budgetB,
            period: .monthly,
            category: .transport,
            limitPaise: 50_000,
            spentPaise: 60_000,
            remainingPaise: -10_000,
            percentageUsedBasisPoints: 12_000,
            averageDailySpendingPaise: 4_000,
            recommendedDailyAllowancePaise: 0,
            daysElapsed: 15,
            daysRemaining: 16,
            totalDays: 30,
            status: .exceeded
        )

        async let firstBatch = service.evaluateAndNotifyIfNeeded(summaries: [approaching], asOf: refDate)
        async let secondBatch = service.evaluateAndNotifyIfNeeded(summaries: [exceeded], asOf: refDate)

        let (resA, resB) = await (firstBatch, secondBatch)
        XCTAssertEqual(resA.count, 1)
        XCTAssertEqual(resB.count, 1)
        XCTAssertNotEqual(resA[0].notificationIdentifier, resB[0].notificationIdentifier)

        let deliveredCount = await dispatcher.count()
        XCTAssertEqual(deliveredCount, 2)
    }

    func testFailedDeliveryAllowsRetryAndPrunesMalformedOrStaleKeys() async throws {
        let aprDate = makeDate(year: 2026, month: 4, day: 15)
        let suiteName = "pocket.tests.budget.retry.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        // Seed malformed and stale (> 90 days old) keys into UserDefaults.
        let staleTimestamp = Int64(makeDate(year: 2025, month: 1, day: 1).timeIntervalSince1970)
        defaults.set(
            ["malformed-key", "\(UUID().uuidString)|\(staleTimestamp)|approaching"],
            forKey: "pocket.budget.notifiedThresholds.v1"
        )

        let dispatcher = GatedBudgetNotificationDispatcher()
        await dispatcher.configure(shouldDeliver: false, waitForGate: false)
        let service = BudgetNotificationService(dispatcher: dispatcher, userDefaults: defaults, calendar: gregorianUTC)

        let summary = BudgetSummary(
            budgetID: UUID(),
            period: .monthly,
            category: nil,
            limitPaise: 100_000,
            spentPaise: 105_000,
            remainingPaise: -5_000,
            percentageUsedBasisPoints: 10_500,
            averageDailySpendingPaise: 7_000,
            recommendedDailyAllowancePaise: 0,
            daysElapsed: 15,
            daysRemaining: 16,
            totalDays: 30,
            status: .exceeded
        )

        // First attempt fails -> must not suppress retry; malformed/stale keys pruned.
        let failedEvents = await service.evaluateAndNotifyIfNeeded(summaries: [summary], asOf: aprDate)
        XCTAssertTrue(failedEvents.isEmpty)
        let countAfterPrune = await service.trackedKeyCount(asOf: aprDate)
        XCTAssertEqual(countAfterPrune, 0)

        // Retry after delivery succeeds -> delivers once and persists key.
        await dispatcher.configure(shouldDeliver: true, waitForGate: false)
        let retryEvents = await service.evaluateAndNotifyIfNeeded(summaries: [summary], asOf: aprDate)
        XCTAssertEqual(retryEvents.count, 1)
        let countAfterSuccess = await service.trackedKeyCount(asOf: aprDate)
        XCTAssertEqual(countAfterSuccess, 1)
    }
}
