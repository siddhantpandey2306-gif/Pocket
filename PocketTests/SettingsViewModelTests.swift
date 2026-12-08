import XCTest
import SwiftData
import UserNotifications
@testable import Pocket

private actor SpySettingsBudgetDispatcher: BudgetNotificationDispatching {
    private(set) var authStatus: UNAuthorizationStatus
    private(set) var requestAuthorizationCallCount = 0
    private(set) var cancelPendingCount = 0
    private(set) var deliveredIdentifiers: [String] = []

    init(authStatus: UNAuthorizationStatus = .authorized) {
        self.authStatus = authStatus
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        authStatus
    }

    func setAuthStatus(_ status: UNAuthorizationStatus) {
        authStatus = status
    }

    func requestAuthorizationIfNeeded() async -> Bool {
        requestAuthorizationCallCount += 1
        return authStatus == .authorized || authStatus == .provisional || authStatus == .ephemeral
    }

    func deliverNotification(identifier: String, title: String, body: String) async -> Bool {
        guard authStatus == .authorized else { return false }
        deliveredIdentifiers.append(identifier)
        return true
    }

    func cancelPendingBudgetNotifications() async {
        cancelPendingCount += 1
    }
}

private actor SpySettingsReminderDispatcher: PaymentReminderNotificationDispatching {
    private(set) var authStatus: UNAuthorizationStatus
    private(set) var requestAuthorizationCallCount = 0
    private(set) var scheduledIdentifiers: [String] = []
    private(set) var cancelledIdentifiers: [String] = []
    private var activePending: Set<String> = []

    init(authStatus: UNAuthorizationStatus = .authorized) {
        self.authStatus = authStatus
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        authStatus
    }

    func setAuthStatus(_ status: UNAuthorizationStatus) {
        authStatus = status
    }

    func requestAuthorizationIfNeeded() async -> Bool {
        requestAuthorizationCallCount += 1
        return authStatus == .authorized || authStatus == .provisional || authStatus == .ephemeral
    }

    func scheduleNotification(
        identifier: String,
        title: String,
        body: String,
        scheduledDate: Date,
        repeatRule: ReminderRepeatRule,
        calendar: Calendar
    ) async -> Bool {
        guard authStatus == .authorized else { return false }
        scheduledIdentifiers.append(identifier)
        activePending.insert(identifier)
        return true
    }

    func cancelNotifications(identifiers: [String]) async {
        cancelledIdentifiers.append(contentsOf: identifiers)
        for identifier in identifiers {
            activePending.remove(identifier)
        }
    }

    func pendingNotificationIdentifiers() async -> Set<String> {
        activePending
    }
}

@MainActor
final class SettingsViewModelTests: XCTestCase {

    private var gregorianUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        gregorianUTC.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func makeIsolatedDefaultsSuite() -> (UserDefaults, String) {
        let suite = "pocket.tests.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (defaults, suite)
    }

    func testAppearanceAndWeekStartPersistAcrossStoreInstances() {
        let (defaults, suite) = makeIsolatedDefaultsSuite()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let initialStore = PocketPreferencesStore(userDefaults: defaults)
        XCTAssertEqual(initialStore.appearance, .system)
        XCTAssertNil(initialStore.appearance.colorScheme)
        XCTAssertEqual(initialStore.weekStart, .monday)
        XCTAssertTrue(initialStore.budgetNotificationsEnabled)
        XCTAssertTrue(initialStore.reminderNotificationsEnabled)
        XCTAssertFalse(initialStore.hasCompletedOnboarding)

        let viewModel = SettingsViewModel(preferences: initialStore)
        viewModel.setAppearance(.dark)
        viewModel.setWeekStart(.sunday)
        viewModel.completeOnboarding()

        let reloadedStore = PocketPreferencesStore(userDefaults: defaults)
        XCTAssertEqual(reloadedStore.appearance, .dark)
        XCTAssertEqual(reloadedStore.appearance.colorScheme, .dark)
        XCTAssertEqual(reloadedStore.weekStart, .sunday)
        XCTAssertTrue(reloadedStore.hasCompletedOnboarding)
        XCTAssertEqual(reloadedStore.calendar(base: gregorianUTC).firstWeekday, 1)

        viewModel.setAppearance(.light)
        viewModel.replayOnboarding()
        let secondReload = PocketPreferencesStore(userDefaults: defaults)
        XCTAssertEqual(secondReload.appearance, .light)
        XCTAssertEqual(secondReload.appearance.colorScheme, .light)
        XCTAssertFalse(secondReload.hasCompletedOnboarding)
    }

    func testWeekStartPreferenceChangesWeeklyBoundsWithoutAlteringMonthBounds() {
        // 2026-05-10 is a Sunday.
        // Under Monday week start: week is May 4 .. May 10.
        // Under Sunday week start: week is May 10 .. May 16.
        let referenceSunday = makeDate(year: 2026, month: 5, day: 10)

        let mondayCalendar = PocketCalendarProvider.calendar(base: gregorianUTC, weekStart: .monday)
        let sundayCalendar = PocketCalendarProvider.calendar(base: gregorianUTC, weekStart: .sunday)

        let mondayWeek = DatePeriod.week(containing: referenceSunday, calendar: mondayCalendar)
        let sundayWeek = DatePeriod.week(containing: referenceSunday, calendar: sundayCalendar)

        XCTAssertEqual(mondayWeek.startDate, makeDate(year: 2026, month: 5, day: 4, hour: 0))
        XCTAssertEqual(mondayWeek.inclusiveEndDate(calendar: mondayCalendar), makeDate(year: 2026, month: 5, day: 10, hour: 0))

        XCTAssertEqual(sundayWeek.startDate, makeDate(year: 2026, month: 5, day: 10, hour: 0))
        XCTAssertEqual(sundayWeek.inclusiveEndDate(calendar: sundayCalendar), makeDate(year: 2026, month: 5, day: 16, hour: 0))

        let mondayMonth = DatePeriod.month(containing: referenceSunday, calendar: mondayCalendar)
        let sundayMonth = DatePeriod.month(containing: referenceSunday, calendar: sundayCalendar)
        XCTAssertEqual(mondayMonth, sundayMonth)
        XCTAssertEqual(mondayMonth.startDate, makeDate(year: 2026, month: 5, day: 1, hour: 0))
    }

    func testUpdateCalendarRecomputesWeeklyViewsAndKeepsMonthlyInvariance() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let (_, suite) = makeIsolatedDefaultsSuite()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        // 2026-05-06 (Wednesday) vs 2026-05-10 (Sunday):
        // Both fall in the Monday-start week (May 4..10),
        // only May 10 falls in the Sunday-start week (May 10..16).
        let wedExpense = Expense(
            title: "Midweek Coffee",
            amountPaise: 25_000,
            category: .foodAndDining,
            date: makeDate(year: 2026, month: 5, day: 6)
        )
        let sunExpense = Expense(
            title: "Sunday Brunch",
            amountPaise: 60_000,
            category: .foodAndDining,
            date: makeDate(year: 2026, month: 5, day: 10)
        )
        let weeklyBudget = Budget(period: .weekly, category: nil, limitPaise: 100_000)

        context.insert(wedExpense)
        context.insert(sunExpense)
        context.insert(weeklyBudget)
        try context.save()

        let refSunday = makeDate(year: 2026, month: 5, day: 10)
        let mondayCal = PocketCalendarProvider.calendar(base: gregorianUTC, weekStart: .monday)
        let sundayCal = PocketCalendarProvider.calendar(base: gregorianUTC, weekStart: .sunday)

        let homeVM = HomeViewModel(selectedPeriod: .week, referenceDate: refSunday, calendar: mondayCal)
        homeVM.refresh(using: context, asOf: refSunday)
        XCTAssertEqual(homeVM.state.trueSpendSummary.trueSpendPaise, 85_000)

        homeVM.updateCalendar(sundayCal)
        homeVM.refresh(using: context, asOf: refSunday)
        XCTAssertEqual(homeVM.state.trueSpendSummary.trueSpendPaise, 60_000)

        let budgetsVM = BudgetsViewModel(
            selectedPeriod: .weekly,
            referenceDate: refSunday,
            calendar: mondayCal,
            notificationsEnabledProvider: { false }
        )
        budgetsVM.refresh(using: context, asOf: refSunday)
        XCTAssertEqual(budgetsVM.overallBudget?.summary.spentPaise, 85_000)

        budgetsVM.updateCalendar(sundayCal)
        budgetsVM.refresh(using: context, asOf: refSunday)
        XCTAssertEqual(budgetsVM.overallBudget?.summary.spentPaise, 60_000)

        let insightsVM = InsightsViewModel(selectedPeriod: .week, referenceDate: refSunday, calendar: mondayCal)
        insightsVM.refresh(using: context, asOf: refSunday)
        XCTAssertEqual(insightsVM.state.summary.trueSpendPaise, 85_000)

        insightsVM.updateCalendar(sundayCal)
        insightsVM.refresh(using: context, asOf: refSunday)
        XCTAssertEqual(insightsVM.state.summary.trueSpendPaise, 60_000)
    }

    func testRefreshNotificationStatusDoesNotPromptWhenDenied() async {
        let (defaults, suite) = makeIsolatedDefaultsSuite()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let budgetDispatcher = SpySettingsBudgetDispatcher(authStatus: .denied)
        let reminderDispatcher = SpySettingsReminderDispatcher(authStatus: .denied)

        let budgetService = BudgetNotificationService(dispatcher: budgetDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let reminderService = PaymentReminderNotificationService(dispatcher: reminderDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let store = PocketPreferencesStore(userDefaults: defaults)

        let settingsVM = SettingsViewModel(
            preferences: store,
            budgetNotificationService: budgetService,
            reminderNotificationService: reminderService
        )

        await settingsVM.refreshNotificationStatus()
        XCTAssertEqual(settingsVM.notificationAuthorizationStatus, .denied)
        XCTAssertEqual(settingsVM.notificationPermissionLabel, "Denied in iOS Settings")

        let budgetRequests = await budgetDispatcher.requestAuthorizationCallCount
        let reminderRequests = await reminderDispatcher.requestAuthorizationCallCount
        XCTAssertEqual(budgetRequests, 0)
        XCTAssertEqual(reminderRequests, 0)
    }

    func testDisablingBudgetNotificationsStopsDeliveryAndPreservesBudgets() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let (defaults, suite) = makeIsolatedDefaultsSuite()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let budgetDispatcher = SpySettingsBudgetDispatcher(authStatus: .authorized)
        let reminderDispatcher = SpySettingsReminderDispatcher(authStatus: .authorized)
        let budgetService = BudgetNotificationService(dispatcher: budgetDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let reminderService = PaymentReminderNotificationService(dispatcher: reminderDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let store = PocketPreferencesStore(userDefaults: defaults)

        let refDate = makeDate(year: 2026, month: 5, day: 15)
        let budget = Budget(period: .monthly, category: nil, limitPaise: 100_000)
        let expense = Expense(title: "Rent", amountPaise: 95_000, category: .rentAndUtilities, date: refDate)
        context.insert(budget)
        context.insert(expense)
        try context.save()

        let settingsVM = SettingsViewModel(
            preferences: store,
            budgetNotificationService: budgetService,
            reminderNotificationService: reminderService
        )
        await settingsVM.setBudgetNotificationsEnabled(false)
        XCTAssertFalse(store.budgetNotificationsEnabled)

        let cancelCount = await budgetDispatcher.cancelPendingCount
        XCTAssertEqual(cancelCount, 1)

        let budgetsVM = BudgetsViewModel(
            selectedPeriod: .monthly,
            referenceDate: refDate,
            calendar: gregorianUTC,
            notificationService: budgetService,
            notificationsEnabledProvider: { store.budgetNotificationsEnabled }
        )
        budgetsVM.refresh(using: context, asOf: refDate)
        try await Task.sleep(for: .milliseconds(50))

        let deliveredCount = await budgetDispatcher.deliveredIdentifiers.count
        XCTAssertEqual(deliveredCount, 0)

        let persistedBudgets = try context.fetchCount(FetchDescriptor<Budget>())
        XCTAssertEqual(persistedBudgets, 1)
    }

    func testDisablingReminderNotificationsCancelsPendingAlertsAndPreservesReminders() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let (defaults, suite) = makeIsolatedDefaultsSuite()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let budgetDispatcher = SpySettingsBudgetDispatcher(authStatus: .authorized)
        let reminderDispatcher = SpySettingsReminderDispatcher(authStatus: .authorized)
        let budgetService = BudgetNotificationService(dispatcher: budgetDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let reminderService = PaymentReminderNotificationService(dispatcher: reminderDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let store = PocketPreferencesStore(userDefaults: defaults)

        let refDate = makeDate(year: 2026, month: 5, day: 15, hour: 10)
        let futureDue = makeDate(year: 2026, month: 5, day: 20, hour: 18)

        let remindersVM = RemindersViewModel(
            referenceDate: refDate,
            calendar: gregorianUTC,
            notificationService: reminderService,
            notificationsEnabledProvider: { store.reminderNotificationsEnabled }
        )

        let reminder = try await remindersVM.createReminder(
            title: "Pay Electricity Bill",
            amountText: "1500",
            scheduledDate: futureDue,
            enableNotification: true,
            asOf: refDate,
            in: context
        )
        let scheduledBeforeDisable = await reminderDispatcher.scheduledIdentifiers
        XCTAssertEqual(scheduledBeforeDisable.count, 1)

        let settingsVM = SettingsViewModel(
            preferences: store,
            budgetNotificationService: budgetService,
            reminderNotificationService: reminderService
        )
        await settingsVM.setReminderNotificationsEnabled(false, in: context)
        XCTAssertFalse(store.reminderNotificationsEnabled)

        let pendingAfterDisable = await reminderDispatcher.pendingNotificationIdentifiers()
        XCTAssertTrue(pendingAfterDisable.isEmpty)

        // Creating a second reminder while reminder notifications are disabled in settings
        // must save locally without scheduling an OS notification.
        let secondReminder = try await remindersVM.createReminder(
            title: "Pay Water Bill",
            amountText: "450",
            scheduledDate: futureDue,
            enableNotification: true,
            asOf: refDate,
            in: context
        )

        let scheduledAfterDisable = await reminderDispatcher.scheduledIdentifiers
        XCTAssertEqual(scheduledAfterDisable.count, 1)
        XCTAssertEqual(scheduledAfterDisable.first, reminder.notificationIdentifier)

        let persistedReminders = try context.fetch(FetchDescriptor<PaymentReminder>())
        XCTAssertEqual(persistedReminders.count, 2)
        XCTAssertTrue(persistedReminders.contains { $0.id == reminder.id })
        XCTAssertTrue(persistedReminders.contains { $0.id == secondReminder.id })
    }

    func testCurrencyMetadataAndAppVersionFallback() {
        XCTAssertEqual(PocketCurrencyInfo.code, "INR")
        XCTAssertEqual(PocketCurrencyInfo.symbol, "₹")
        XCTAssertFalse(PocketCurrencyInfo.detailDescription.isEmpty)
        XCTAssertFalse(SettingsViewModel.appVersionDisplayString().isEmpty)
    }

    func testReEnablingBudgetNotificationsDeduplicatesNotifiedPeriodAndRetriesFailedDelivery() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let (defaults, suite) = makeIsolatedDefaultsSuite()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let budgetDispatcher = SpySettingsBudgetDispatcher(authStatus: .denied)
        let reminderDispatcher = SpySettingsReminderDispatcher(authStatus: .authorized)
        let budgetService = BudgetNotificationService(dispatcher: budgetDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let reminderService = PaymentReminderNotificationService(dispatcher: reminderDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let store = PocketPreferencesStore(userDefaults: defaults)

        let refDate = makeDate(year: 2026, month: 5, day: 15)
        let summary = BudgetSummary(
            budgetID: UUID(),
            period: .monthly,
            category: nil,
            limitPaise: 100_000,
            spentPaise: 85_000,
            remainingPaise: 15_000,
            percentageUsedBasisPoints: 8_500,
            averageDailySpendingPaise: 5_666,
            recommendedDailyAllowancePaise: 882,
            daysElapsed: 15,
            daysRemaining: 17,
            totalDays: 31,
            status: .approaching
        )

        // Failed/denied delivery must NOT suppress future retry.
        let deniedEvents = await budgetService.evaluateAndNotifyIfNeeded(
            summaries: [summary],
            asOf: refDate,
            periodCalendar: gregorianUTC,
            dispatchNotifications: true
        )
        XCTAssertTrue(deniedEvents.isEmpty)

        // Grant permission and retry -> delivers once.
        await budgetDispatcher.setAuthStatus(.authorized)
        let retryEvents = await budgetService.evaluateAndNotifyIfNeeded(
            summaries: [summary],
            asOf: refDate,
            periodCalendar: gregorianUTC,
            dispatchNotifications: true
        )
        XCTAssertEqual(retryEvents.count, 1)

        // Turn notifications OFF then back ON in Settings -> must NOT duplicate within the same period.
        let settingsVM = SettingsViewModel(
            preferences: store,
            budgetNotificationService: budgetService,
            reminderNotificationService: reminderService
        )
        await settingsVM.setBudgetNotificationsEnabled(false)
        await settingsVM.setBudgetNotificationsEnabled(true)

        let duplicateAttempt = await budgetService.evaluateAndNotifyIfNeeded(
            summaries: [summary],
            asOf: refDate,
            periodCalendar: gregorianUTC,
            dispatchNotifications: true
        )
        XCTAssertTrue(duplicateAttempt.isEmpty)
        let delivered = await budgetDispatcher.deliveredIdentifiers
        XCTAssertEqual(delivered.count, 1)

        _ = context
    }

    func testReEnablingReminderNotificationsAllowsExplicitRetryAndYearBoundaryWeekStartConsistency() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let (defaults, suite) = makeIsolatedDefaultsSuite()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let budgetDispatcher = SpySettingsBudgetDispatcher(authStatus: .authorized)
        let reminderDispatcher = SpySettingsReminderDispatcher(authStatus: .authorized)
        let budgetService = BudgetNotificationService(dispatcher: budgetDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let reminderService = PaymentReminderNotificationService(dispatcher: reminderDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let store = PocketPreferencesStore(userDefaults: defaults)

        // Year-boundary test: Wednesday 2025-12-31 and Sunday 2026-01-04.
        // Under Monday week start: Dec 29, 2025 .. Jan 4, 2026 includes BOTH dates!
        // Under Sunday week start: Dec 28, 2025 .. Jan 3, 2026 includes ONLY Dec 31, while Jan 4 starts the next week!
        let dec31 = makeDate(year: 2025, month: 12, day: 31)
        let jan04 = makeDate(year: 2026, month: 1, day: 4)
        let dec31Expense = Expense(title: "New Year Groceries", amountPaise: 40_000, category: .groceries, date: dec31)
        let jan04Expense = Expense(title: "Sunday Dinner", amountPaise: 25_000, category: .foodAndDining, date: jan04)
        context.insert(dec31Expense)
        context.insert(jan04Expense)
        try context.save()

        let mondayCal = PocketCalendarProvider.calendar(base: gregorianUTC, weekStart: .monday)
        let sundayCal = PocketCalendarProvider.calendar(base: gregorianUTC, weekStart: .sunday)

        let expensesVM = ExpensesViewModel(periodFilter: .week, referenceDate: jan04, calendar: mondayCal)
        expensesVM.refresh(using: context, asOf: jan04)
        XCTAssertEqual(expensesVM.periodTrueSpendPaise, 65_000)

        expensesVM.updateCalendar(sundayCal)
        expensesVM.refresh(using: context, asOf: jan04)
        XCTAssertEqual(expensesVM.periodTrueSpendPaise, 25_000)

        let trueSpendVM = TrueSpendViewModel(selectedPeriod: .week, referenceDate: jan04, calendar: mondayCal)
        trueSpendVM.refresh(using: context, asOf: jan04)
        XCTAssertEqual(trueSpendVM.state.summary.trueSpendPaise, 65_000)

        trueSpendVM.updateCalendar(sundayCal)
        trueSpendVM.refresh(using: context, asOf: jan04)
        XCTAssertEqual(trueSpendVM.state.summary.trueSpendPaise, 25_000)

        // Reminder re-enable + explicit retry test
        let remindersVM = RemindersViewModel(
            referenceDate: dec31,
            calendar: mondayCal,
            notificationService: reminderService,
            notificationsEnabledProvider: { store.reminderNotificationsEnabled }
        )
        let settingsVM = SettingsViewModel(
            preferences: store,
            budgetNotificationService: budgetService,
            reminderNotificationService: reminderService
        )
        await settingsVM.setReminderNotificationsEnabled(false, in: context)

        let reminder = try await remindersVM.createReminder(
            title: "Retryable Reminder",
            amountText: "500",
            scheduledDate: makeDate(year: 2026, month: 1, day: 10),
            enableNotification: true,
            asOf: dec31,
            in: context
        )
        var scheduledCount = await reminderDispatcher.scheduledIdentifiers.count
        XCTAssertEqual(scheduledCount, 0)

        await settingsVM.setReminderNotificationsEnabled(true, in: context)
        let retryOutcome = try await remindersVM.rescheduleNotification(for: reminder.id, in: context)
        XCTAssertEqual(retryOutcome, .scheduled(identifier: PaymentReminderNotificationService.stableIdentifier(for: reminder.id)))
        scheduledCount = await reminderDispatcher.scheduledIdentifiers.count
        XCTAssertEqual(scheduledCount, 1)
    }
}
