import XCTest
import SwiftData
import UserNotifications
@testable import Pocket

private actor SpyResetBudgetDispatcher: BudgetNotificationDispatching {
    private(set) var cancelPendingCount = 0
    private var simulatedRemainingPending: Set<String> = []

    func seedRemainingPending(_ identifiers: Set<String>) {
        simulatedRemainingPending = identifiers
    }

    func authorizationStatus() async -> UNAuthorizationStatus { .authorized }
    func requestAuthorizationIfNeeded() async -> Bool { true }
    func deliverNotification(identifier: String, title: String, body: String) async -> Bool { true }
    func cancelPendingBudgetNotifications() async {
        cancelPendingCount += 1
        simulatedRemainingPending.removeAll()
    }
    func pendingBudgetNotificationIdentifiers() async -> Set<String> {
        simulatedRemainingPending
    }
}

private actor StuckResetBudgetDispatcher: BudgetNotificationDispatching {
    func authorizationStatus() async -> UNAuthorizationStatus { .authorized }
    func requestAuthorizationIfNeeded() async -> Bool { true }
    func deliverNotification(identifier: String, title: String, body: String) async -> Bool { true }
    func cancelPendingBudgetNotifications() async {}
    func pendingBudgetNotificationIdentifiers() async -> Set<String> {
        ["pocket.budget.stuck"]
    }
}

private actor SpyResetReminderDispatcher: PaymentReminderNotificationDispatching {
    private(set) var cancelledIdentifiers: [String] = []
    private var activePending: Set<String> = []

    func authorizationStatus() async -> UNAuthorizationStatus { .authorized }
    func requestAuthorizationIfNeeded() async -> Bool { true }

    func scheduleNotification(
        identifier: String,
        title: String,
        body: String,
        scheduledDate: Date,
        repeatRule: ReminderRepeatRule,
        calendar: Calendar
    ) async -> Bool {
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

private enum SimulatedPersistenceFailure: Error {
    case writeRejected
}

@MainActor
final class DataManagementTests: XCTestCase {

    private var gregorianUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        gregorianUTC.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testDeleteAllPocketDataClearsAllSevenModelsNotificationsAndPreservesPreferences() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)

        let suite = "pocket.tests.reset.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let budgetDispatcher = SpyResetBudgetDispatcher()
        let reminderDispatcher = SpyResetReminderDispatcher()
        let budgetService = BudgetNotificationService(dispatcher: budgetDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let reminderService = PaymentReminderNotificationService(dispatcher: reminderDispatcher, userDefaults: defaults, calendar: gregorianUTC)

        let preferences = PocketPreferencesStore(userDefaults: defaults)
        preferences.appearance = .dark
        preferences.weekStart = .sunday

        // Seed all 7 SwiftData entities
        let friend = Friend(name: "Rohan", handleNote: "rohan@upi", avatarTint: .orange)
        let group = FriendGroup(name: "Weekend Roommates", symbolName: PocketIcons.Navigation.groups)
        group.members = [friend]

        let expense = Expense(
            title: "Groceries",
            amountPaise: 60_000,
            category: .groceries,
            expenseType: .shared,
            date: makeDate(year: 2026, month: 5, day: 14),
            paidByUser: true,
            group: group
        )
        let splitUser = ExpenseSplit(expense: expense, participantIsUser: true, participantDisplayName: "You", sharePaise: 30_000)
        let splitFriend = ExpenseSplit(expense: expense, participantIsUser: false, friend: friend, participantDisplayName: "Rohan", sharePaise: 30_000)
        expense.splits = [splitUser, splitFriend]

        let budget = Budget(period: .monthly, category: .groceries, limitPaise: 150_000)
        let settlement = Settlement(
            amountPaise: 30_000,
            direction: .friendPaidUser,
            status: .pending,
            date: makeDate(year: 2026, month: 5, day: 15),
            friend: friend,
            group: group,
            relatedExpense: expense
        )
        let reminder = PaymentReminder(
            title: "Follow up with Rohan",
            amountPaise: 30_000,
            scheduledDate: makeDate(year: 2026, month: 5, day: 19),
            status: .scheduled,
            friend: friend,
            group: group,
            relatedExpense: expense,
            relatedSettlement: settlement
        )

        context.insert(friend)
        context.insert(group)
        context.insert(splitUser)
        context.insert(splitFriend)
        context.insert(expense)
        context.insert(budget)
        context.insert(settlement)
        context.insert(reminder)
        try context.save()

        await reminderService.saveNote("Send UPI link", for: reminder.id)
        _ = await reminderService.scheduleReminder(
            id: reminder.id,
            title: reminder.title,
            scheduledDate: reminder.scheduledDate,
            repeatRule: .none,
            requestPermissionIfNeeded: false
        )

        let summary = BudgetSummary(
            budgetID: budget.id,
            period: .monthly,
            category: .groceries,
            limitPaise: budget.limitPaise,
            spentPaise: 130_000,
            remainingPaise: 20_000,
            percentageUsedBasisPoints: 8_667,
            averageDailySpendingPaise: 8_666,
            recommendedDailyAllowancePaise: 1_176,
            daysElapsed: 15,
            daysRemaining: 17,
            totalDays: 31,
            status: .approaching
        )
        _ = await budgetService.evaluateAndNotifyIfNeeded(summaries: [summary], asOf: makeDate(year: 2026, month: 5, day: 15))

        let settingsVM = SettingsViewModel(
            preferences: preferences,
            budgetNotificationService: budgetService,
            reminderNotificationService: reminderService
        )
        settingsVM.refreshRecordCounts(using: context)
        XCTAssertEqual(settingsVM.recordCounts.expensesCount, 1)
        XCTAssertEqual(settingsVM.recordCounts.budgetsCount, 1)
        XCTAssertEqual(settingsVM.recordCounts.friendsCount, 1)
        XCTAssertEqual(settingsVM.recordCounts.groupsCount, 1)
        XCTAssertEqual(settingsVM.recordCounts.settlementsCount, 1)
        XCTAssertEqual(settingsVM.recordCounts.remindersCount, 1)

        let resetSummary = await settingsVM.deleteAllPocketData(in: context)
        XCTAssertNotNil(resetSummary)
        XCTAssertEqual(resetSummary?.deletedExpensesCount, 1)
        XCTAssertEqual(resetSummary?.deletedExpenseSplitsCount, 2)
        XCTAssertEqual(resetSummary?.deletedBudgetsCount, 1)
        XCTAssertEqual(resetSummary?.deletedFriendsCount, 1)
        XCTAssertEqual(resetSummary?.deletedGroupsCount, 1)
        XCTAssertEqual(resetSummary?.deletedSettlementsCount, 1)
        XCTAssertEqual(resetSummary?.deletedRemindersCount, 1)
        XCTAssertEqual(resetSummary?.totalDeletedRecords, 8)
        XCTAssertEqual(resetSummary?.notificationCleanupVerified, true)

        // All 7 SwiftData entity tables are empty
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Expense>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ExpenseSplit>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Budget>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Friend>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<FriendGroup>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Settlement>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<PaymentReminder>()), 0)
        XCTAssertEqual(settingsVM.recordCounts, .zero)

        // Notification metadata & pending requests cleared
        let budgetCancelCalls = await budgetDispatcher.cancelPendingCount
        XCTAssertEqual(budgetCancelCalls, 1)
        let pendingReminderNotifs = await reminderDispatcher.pendingNotificationIdentifiers()
        XCTAssertTrue(pendingReminderNotifs.isEmpty)
        let noteAfterReset = await reminderService.note(for: reminder.id)
        XCTAssertEqual(noteAfterReset, "")

        // User preferences remain preserved across data reset
        XCTAssertEqual(preferences.appearance, .dark)
        XCTAssertEqual(preferences.weekStart, .sunday)
    }

    func testDeleteAllPocketDataRollsBackAndKeepsNotificationsWhenSaveFails() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)

        let suite = "pocket.tests.reset.fail.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let budgetDispatcher = SpyResetBudgetDispatcher()
        let reminderDispatcher = SpyResetReminderDispatcher()
        let budgetService = BudgetNotificationService(dispatcher: budgetDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let reminderService = PaymentReminderNotificationService(dispatcher: reminderDispatcher, userDefaults: defaults, calendar: gregorianUTC)
        let preferences = PocketPreferencesStore(userDefaults: defaults)

        let expense = Expense(title: "Rent", amountPaise: 250_000, category: .rentAndUtilities, date: makeDate(year: 2026, month: 5, day: 1))
        let reminder = PaymentReminder(title: "Rent due", amountPaise: 250_000, scheduledDate: makeDate(year: 2026, month: 6, day: 1))
        context.insert(expense)
        context.insert(reminder)
        try context.save()

        await reminderService.saveNote("Keep this note", for: reminder.id)

        let failingResetService = PocketDataResetService(
            budgetNotificationService: budgetService,
            reminderNotificationService: reminderService,
            persistHandler: { _ in
                throw SimulatedPersistenceFailure.writeRejected
            }
        )
        let settingsVM = SettingsViewModel(
            preferences: preferences,
            budgetNotificationService: budgetService,
            reminderNotificationService: reminderService,
            resetService: failingResetService
        )

        let result = await settingsVM.deleteAllPocketData(in: context)
        XCTAssertNil(result)
        XCTAssertNotNil(settingsVM.errorMessage)

        // Rollback preserves all SwiftData entities and companion metadata
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Expense>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<PaymentReminder>()), 1)
        let noteAfterFailure = await reminderService.note(for: reminder.id)
        XCTAssertEqual(noteAfterFailure, "Keep this note")
        let budgetCancelCalls = await budgetDispatcher.cancelPendingCount
        XCTAssertEqual(budgetCancelCalls, 0)
    }

    func testDeleteAllPocketDataOnEmptyStoreSucceedsCleanly() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)

        let suite = "pocket.tests.reset.empty.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let budgetService = BudgetNotificationService(dispatcher: SpyResetBudgetDispatcher(), userDefaults: defaults, calendar: gregorianUTC)
        let reminderService = PaymentReminderNotificationService(dispatcher: SpyResetReminderDispatcher(), userDefaults: defaults, calendar: gregorianUTC)
        let settingsVM = SettingsViewModel(
            preferences: PocketPreferencesStore(userDefaults: defaults),
            budgetNotificationService: budgetService,
            reminderNotificationService: reminderService
        )

        let summary = await settingsVM.deleteAllPocketData(in: context)
        XCTAssertEqual(summary?.totalDeletedRecords, 0)
        XCTAssertEqual(summary?.notificationCleanupVerified, true)
        XCTAssertNil(settingsVM.errorMessage)
        XCTAssertNotNil(settingsVM.lastStatusMessage)
    }

    func testFailedNotificationCleanupReportsUnverifiedWithoutFalselyClaimingFullCleanup() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)

        let suite = "pocket.tests.reset.stucknotif.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let expense = Expense(title: "Test", amountPaise: 1_000, category: .other, date: makeDate(year: 2026, month: 5, day: 15))
        context.insert(expense)
        try context.save()

        let budgetService = BudgetNotificationService(dispatcher: StuckResetBudgetDispatcher(), userDefaults: defaults, calendar: gregorianUTC)
        let reminderService = PaymentReminderNotificationService(dispatcher: SpyResetReminderDispatcher(), userDefaults: defaults, calendar: gregorianUTC)
        let settingsVM = SettingsViewModel(
            preferences: PocketPreferencesStore(userDefaults: defaults),
            budgetNotificationService: budgetService,
            reminderNotificationService: reminderService
        )

        let summary = await settingsVM.deleteAllPocketData(in: context)
        XCTAssertNotNil(summary)
        XCTAssertEqual(summary?.deletedExpensesCount, 1)
        XCTAssertEqual(summary?.notificationCleanupVerified, false)
        XCTAssertNotNil(settingsVM.errorMessage)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Expense>()), 0)
    }
}
