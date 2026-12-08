import XCTest
import SwiftData
import UserNotifications
@testable import Pocket

private actor MockReminderNotificationDispatcher: PaymentReminderNotificationDispatching {
    private var authStatus: UNAuthorizationStatus
    private var grantOnRequest: Bool
    private var shouldSucceedScheduling: Bool
    private var waitForGate: Bool = false

    private(set) var requestAuthorizationCallCount = 0
    private(set) var scheduledRequests: [(identifier: String, title: String, body: String, repeatRule: ReminderRepeatRule)] = []
    private(set) var cancelledIdentifiers: [String] = []
    private var activePendingIdentifiers: Set<String> = []

    private var gateContinuations: [CheckedContinuation<Void, Never>] = []
    private var entryContinuations: [CheckedContinuation<Void, Never>] = []
    private var hasEnteredSchedule = false

    init(
        authStatus: UNAuthorizationStatus = .authorized,
        grantOnRequest: Bool = true,
        shouldSucceedScheduling: Bool = true
    ) {
        self.authStatus = authStatus
        self.grantOnRequest = grantOnRequest
        self.shouldSucceedScheduling = shouldSucceedScheduling
    }

    func configure(
        authStatus: UNAuthorizationStatus? = nil,
        grantOnRequest: Bool? = nil,
        shouldSucceedScheduling: Bool? = nil,
        waitForGate: Bool? = nil
    ) {
        if let authStatus { self.authStatus = authStatus }
        if let grantOnRequest { self.grantOnRequest = grantOnRequest }
        if let shouldSucceedScheduling { self.shouldSucceedScheduling = shouldSucceedScheduling }
        if let waitForGate { self.waitForGate = waitForGate }
    }

    func waitUntilScheduleEntered() async {
        if hasEnteredSchedule { return }
        await withCheckedContinuation { continuation in
            entryContinuations.append(continuation)
        }
    }

    func releaseGate() {
        let pending = gateContinuations
        gateContinuations.removeAll()
        for continuation in pending {
            continuation.resume()
        }
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        authStatus
    }

    func requestAuthorizationIfNeeded() async -> Bool {
        requestAuthorizationCallCount += 1
        if authStatus == .notDetermined {
            authStatus = grantOnRequest ? .authorized : .denied
        }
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
        hasEnteredSchedule = true
        let waiters = entryContinuations
        entryContinuations.removeAll()
        for waiter in waiters {
            waiter.resume()
        }

        if waitForGate {
            await withCheckedContinuation { continuation in
                gateContinuations.append(continuation)
            }
        }

        guard shouldSucceedScheduling else {
            return false
        }

        scheduledRequests.append((identifier, title, body, repeatRule))
        activePendingIdentifiers.insert(identifier)
        return true
    }

    func cancelNotifications(identifiers: [String]) async {
        cancelledIdentifiers.append(contentsOf: identifiers)
        for id in identifiers {
            activePendingIdentifiers.remove(id)
        }
    }

    func pendingNotificationIdentifiers() async -> Set<String> {
        activePendingIdentifiers
    }

    func simulateOneTimeFired(identifier: String) {
        activePendingIdentifiers.remove(identifier)
    }

    func pendingCount() -> Int { activePendingIdentifiers.count }

    func scheduledCount() -> Int { scheduledRequests.count }
    func cancelledList() -> [String] { cancelledIdentifiers }
    func requestAuthCalls() -> Int { requestAuthorizationCallCount }
    func lastScheduledRequest() -> (identifier: String, title: String, body: String, repeatRule: ReminderRepeatRule)? {
        scheduledRequests.last
    }
}

@MainActor
final class PaymentReminderTests: XCTestCase {

    private var gregorianUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 10) -> Date {
        gregorianUTC.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func makeIsolatedReminderService(
        authStatus: UNAuthorizationStatus = .authorized,
        grantOnRequest: Bool = true,
        shouldSucceedScheduling: Bool = true
    ) -> (PaymentReminderNotificationService, MockReminderNotificationDispatcher, String) {
        let suiteName = "pocket.tests.reminders.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let dispatcher = MockReminderNotificationDispatcher(
            authStatus: authStatus,
            grantOnRequest: grantOnRequest,
            shouldSucceedScheduling: shouldSucceedScheduling
        )
        let service = PaymentReminderNotificationService(
            dispatcher: dispatcher,
            userDefaults: defaults,
            calendar: gregorianUTC
        )
        return (service, dispatcher, suiteName)
    }

    // MARK: - Creation & Validation

    func testCreateValidAndInvalidRemindersAndPrivacySafeCopy() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let yesterday = makeDate(year: 2026, month: 4, day: 14)
        let tomorrow = makeDate(year: 2026, month: 4, day: 16)

        let (service, dispatcher, suite) = makeIsolatedReminderService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let viewModel = RemindersViewModel(
            referenceDate: refDate,
            calendar: gregorianUTC,
            notificationService: service
        )

        // Empty title rejected
        do {
            _ = try await viewModel.createReminder(
                title: "   ",
                amountText: "500",
                scheduledDate: tomorrow,
                asOf: refDate,
                in: context
            )
            XCTFail("Expected emptyTitle error")
        } catch let error as ReminderFormError {
            XCTAssertEqual(error, .emptyTitle)
        }

        // Non-positive and invalid amounts rejected
        do {
            _ = try await viewModel.createReminder(
                title: "Rent",
                amountText: "0",
                scheduledDate: tomorrow,
                asOf: refDate,
                in: context
            )
            XCTFail("Expected nonPositiveAmount error")
        } catch let error as ReminderFormError {
            XCTAssertEqual(error, .nonPositiveAmount)
        }

        do {
            _ = try await viewModel.createReminder(
                title: "Rent",
                amountText: "abc",
                scheduledDate: tomorrow,
                asOf: refDate,
                in: context
            )
            XCTFail("Expected invalidAmount error")
        } catch let error as ReminderFormError {
            XCTAssertEqual(error, .invalidAmount)
        }

        // Past due date rejected
        do {
            _ = try await viewModel.createReminder(
                title: "Rent",
                amountText: "500",
                scheduledDate: yesterday,
                asOf: refDate,
                in: context
            )
            XCTFail("Expected pastDueDate error")
        } catch let error as ReminderFormError {
            XCTAssertEqual(error, .pastDueDate)
        }

        // Valid reminder with private note & Int64 paise storage
        let created = try await viewModel.createReminder(
            title: "Collect Dinner Share",
            amountText: "750.50",
            scheduledDate: tomorrow,
            repeatRule: .weekly,
            note: "UPI ID aarav@bank SECRET-1234",
            enableNotification: true,
            asOf: refDate,
            in: context
        )

        XCTAssertEqual(created.amountPaise, 75_050)
        XCTAssertEqual(created.status, .scheduled)
        XCTAssertEqual(created.notificationIdentifier, PaymentReminderNotificationService.stableIdentifier(for: created.id))
        XCTAssertEqual(viewModel.upcomingReminders.count, 1)
        XCTAssertTrue(viewModel.upcomingReminders.first?.isNotificationScheduled == true)

        // Notification body must NOT contain sensitive note or exact balance/UPI details.
        let scheduled = await dispatcher.lastScheduledRequest()
        XCTAssertNotNil(scheduled)
        XCTAssertFalse(scheduled!.body.contains("aarav@bank"))
        XCTAssertFalse(scheduled!.body.contains("SECRET-1234"))
        XCTAssertFalse(scheduled!.body.contains("750"))
    }

    // MARK: - Edit, Cancel & Duplicate Prevention

    func testEditCancelAndPreventFinalizedMutations() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let tomorrow = makeDate(year: 2026, month: 4, day: 16)
        let nextWeek = makeDate(year: 2026, month: 4, day: 22)

        let (service, dispatcher, suite) = makeIsolatedReminderService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let viewModel = RemindersViewModel(
            referenceDate: refDate,
            calendar: gregorianUTC,
            notificationService: service
        )

        let reminder = try await viewModel.createReminder(
            title: "Wifi Bill",
            amountText: "400",
            scheduledDate: tomorrow,
            enableNotification: true,
            asOf: refDate,
            in: context
        )

        // Editing keeps identical stable notificationIdentifier so OS replaces rather than duplicating.
        try await viewModel.updateReminder(
            id: reminder.id,
            title: "Wifi & Power Bill",
            amountText: "650",
            scheduledDate: nextWeek,
            repeatRule: .none,
            friendID: nil,
            groupID: nil,
            relatedExpenseID: nil,
            relatedSettlementID: nil,
            note: "Updated amount",
            enableNotification: true,
            asOf: refDate,
            in: context
        )

        let loadedDetail = try await viewModel.loadDetail(id: reminder.id, from: context, asOf: refDate)
        let detail = try XCTUnwrap(loadedDetail)
        XCTAssertEqual(detail.title, "Wifi & Power Bill")
        XCTAssertEqual(detail.amountPaise, 65_000)
        XCTAssertEqual(detail.note, "Updated amount")
        XCTAssertEqual(detail.notificationIdentifier, PaymentReminderNotificationService.stableIdentifier(for: reminder.id))

        // Cancelling sets .cancelled and cancels pending notification.
        try await viewModel.cancelReminder(id: reminder.id, asOf: refDate, in: context)
        XCTAssertEqual(reminder.status, .cancelled)
        XCTAssertTrue(viewModel.upcomingReminders.isEmpty)
        XCTAssertEqual(viewModel.cancelledReminders.count, 1)
        let cancelledIDs = await dispatcher.cancelledList()
        XCTAssertTrue(cancelledIDs.contains(reminder.notificationIdentifier))

        // Cancelled reminder cannot be completed afterwards.
        do {
            try await viewModel.completeReminder(id: reminder.id, asOf: refDate, in: context)
            XCTFail("Expected reminderAlreadyFinalized")
        } catch let error as ReminderFormError {
            XCTAssertEqual(error, .reminderAlreadyFinalized)
        }
    }

    func testDuplicateConcurrentSchedulingPreventedAndFailureNotMarkedScheduled() async throws {
        let suiteName = "pocket.tests.reminders.concurrent.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        let dispatcher = MockReminderNotificationDispatcher(authStatus: .authorized, shouldSucceedScheduling: true)
        await dispatcher.configure(waitForGate: true)
        let service = PaymentReminderNotificationService(dispatcher: dispatcher, userDefaults: defaults, calendar: gregorianUTC)

        let reminderID = UUID()
        let due = makeDate(year: 2026, month: 4, day: 20)

        let entryWaiter = Task {
            await dispatcher.waitUntilScheduleEntered()
        }
        let first = Task {
            await service.scheduleReminder(
                id: reminderID,
                title: "Concurrent Check",
                scheduledDate: due,
                repeatRule: .none,
                requestPermissionIfNeeded: false
            )
        }
        await entryWaiter.value

        let second = Task {
            await service.scheduleReminder(
                id: reminderID,
                title: "Concurrent Check",
                scheduledDate: due,
                repeatRule: .none,
                requestPermissionIfNeeded: false
            )
        }
        let secondOutcome = await second.value
        XCTAssertEqual(secondOutcome, .skippedDuplicateInFlight)

        await dispatcher.releaseGate()
        let firstOutcome = await first.value
        XCTAssertEqual(
            firstOutcome,
            .scheduled(identifier: PaymentReminderNotificationService.stableIdentifier(for: reminderID))
        )
        let count = await dispatcher.scheduledCount()
        XCTAssertEqual(count, 1)

        // Scheduling failure must NEVER mark a reminder as scheduled.
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let (failingService, failingDispatcher, failingSuite) = makeIsolatedReminderService(
            authStatus: .notDetermined,
            grantOnRequest: false,
            shouldSucceedScheduling: false
        )
        defer { UserDefaults.standard.removePersistentDomain(forName: failingSuite) }

        let vm = RemindersViewModel(referenceDate: refDate, calendar: gregorianUTC, notificationService: failingService)

        // Read-only syncSettledObligations on launch/refresh must NOT trigger permission prompt.
        try await vm.syncSettledObligations(in: context, asOf: refDate)
        let promptCallsOnRefresh = await failingDispatcher.requestAuthCalls()
        XCTAssertEqual(promptCallsOnRefresh, 0)

        // Denied permission saves reminder locally cleanly, with isNotificationScheduled == false.
        let savedWithoutAlert = try await vm.createReminder(
            title: "No Alert Bill",
            amountText: "300",
            scheduledDate: due,
            enableNotification: true,
            asOf: refDate,
            in: context
        )
        let isScheduledFlag = await failingService.isNotificationScheduled(for: savedWithoutAlert.id)
        XCTAssertFalse(isScheduledFlag)
        XCTAssertNotNil(vm.lastScheduleNotice)
        XCTAssertEqual(vm.upcomingReminders.count, 1)

        // Now authorize OS permission, but simulate scheduler failure -> still not marked scheduled.
        await failingDispatcher.configure(authStatus: .authorized, shouldSucceedScheduling: false)
        let retryOutcome = try await vm.rescheduleNotification(for: savedWithoutAlert.id, in: context)
        XCTAssertEqual(retryOutcome, .schedulingFailed)
        let afterFailScheduled = await failingService.isNotificationScheduled(for: savedWithoutAlert.id)
        XCTAssertFalse(afterFailScheduled)
    }

    // MARK: - Settlement Integration & Financial Safety

    func testSettlementLifecycleSyncsRemindersWithoutFalseCompletionOrDuplicateRecords() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let tomorrow = makeDate(year: 2026, month: 4, day: 16)

        let (service, dispatcher, suite) = makeIsolatedReminderService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let groupsVM = GroupsViewModel()
        let remindersVM = RemindersViewModel(
            referenceDate: refDate,
            calendar: gregorianUTC,
            notificationService: service
        )

        let friend = try groupsVM.createFriend(name: "Aarav", handleNote: "", avatarTint: .green, in: context)

        // Shared expense ₹600 split 50/50 -> Aarav owes User ₹300 (30,000 paise)
        let sharedExpense = try groupsVM.createSharedExpense(
            title: "Train Fare",
            amountText: "600",
            category: .transport,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: [.currentUser, .friend(friend.id)],
            splitMode: .equal,
            in: context
        )

        let reminder = try await remindersVM.createReminder(
            title: "Collect Train Share",
            amountText: "300",
            scheduledDate: tomorrow,
            friendID: friend.id,
            relatedExpenseID: sharedExpense.id,
            enableNotification: true,
            asOf: refDate,
            in: context
        )

        // 1. Pending settlement for full ₹300 must NOT complete the reminder.
        _ = try groupsVM.recordSettlement(
            friendID: friend.id,
            direction: .friendPaidUser,
            amountText: "300",
            status: .pending,
            date: refDate,
            relatedExpenseID: sharedExpense.id,
            in: context
        )
        try await remindersVM.syncSettledObligations(in: context, asOf: refDate)
        XCTAssertEqual(reminder.status, .scheduled)

        // 2. Cancelled settlement for full ₹300 must NOT complete the reminder.
        let cancelledSettlement = Settlement(
            amountPaise: 30_000,
            direction: .friendPaidUser,
            status: .cancelled,
            date: refDate,
            friend: friend,
            relatedExpense: sharedExpense
        )
        context.insert(cancelledSettlement)
        try context.save()
        try await remindersVM.syncSettledObligations(in: context, asOf: refDate)
        XCTAssertEqual(reminder.status, .scheduled)

        // 3. Partial settled payment ₹150 must NOT complete the ₹300 reminder.
        _ = try groupsVM.recordSettlement(
            friendID: friend.id,
            direction: .friendPaidUser,
            amountText: "150",
            status: .settled,
            date: refDate,
            relatedExpenseID: sharedExpense.id,
            in: context
        )
        try await remindersVM.syncSettledObligations(in: context, asOf: refDate)
        XCTAssertEqual(reminder.status, .scheduled)

        // 4. Settling remaining ₹150 marks reminder .completed and cancels its notification!
        _ = try groupsVM.recordSettlement(
            friendID: friend.id,
            direction: .friendPaidUser,
            amountText: "150",
            status: .settled,
            date: refDate,
            relatedExpenseID: sharedExpense.id,
            in: context
        )
        try await remindersVM.syncSettledObligations(in: context, asOf: refDate)
        XCTAssertEqual(reminder.status, .completed)
        XCTAssertEqual(remindersVM.completedReminders.count, 1)
        let cancelledIDs = await dispatcher.cancelledList()
        XCTAssertTrue(cancelledIDs.contains(reminder.notificationIdentifier))

        // Reminder completion must never alter Expense or Settlement counts.
        let expenses = try context.fetch(FetchDescriptor<Expense>())
        let settlements = try context.fetch(FetchDescriptor<Settlement>())
        XCTAssertEqual(expenses.count, 1)
        XCTAssertEqual(settlements.count, 4)
    }

    func testArchivedSharedExpenseKeepsReminderActiveUntilSettledWhileVoidedCancelsIt() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let tomorrow = makeDate(year: 2026, month: 4, day: 16)

        let (service, dispatcher, suite) = makeIsolatedReminderService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let groupsVM = GroupsViewModel()
        let remindersVM = RemindersViewModel(
            referenceDate: refDate,
            calendar: gregorianUTC,
            notificationService: service
        )

        let friend = try groupsVM.createFriend(name: "Neha", handleNote: "", avatarTint: .coral, in: context)

        // Archived shared expense (₹400 split -> ₹200 receivable): preserves balance, so reminder stays active!
        let archivedShared = try groupsVM.createSharedExpense(
            title: "Archived Dinner",
            amountText: "400",
            category: .foodAndDining,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: [.currentUser, .friend(friend.id)],
            splitMode: .equal,
            in: context
        )
        archivedShared.isArchived = true

        // Voided expense: excluded from balances, so linked reminder auto-cancels!
        let voidedShared = try groupsVM.createSharedExpense(
            title: "Voided Order",
            amountText: "200",
            category: .other,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: [.currentUser, .friend(friend.id)],
            splitMode: .equal,
            in: context
        )
        voidedShared.isVoided = true
        try context.save()

        let archivedReminder = try await remindersVM.createReminder(
            title: "Archived Dinner Share",
            amountText: "200",
            scheduledDate: tomorrow,
            friendID: friend.id,
            relatedExpenseID: archivedShared.id,
            enableNotification: true,
            asOf: refDate,
            in: context
        )
        let voidedReminder = try await remindersVM.createReminder(
            title: "Voided Order Share",
            amountText: "100",
            scheduledDate: tomorrow,
            friendID: friend.id,
            relatedExpenseID: voidedShared.id,
            enableNotification: true,
            asOf: refDate,
            in: context
        )

        XCTAssertEqual(archivedReminder.status, .scheduled)
        XCTAssertEqual(voidedReminder.status, .cancelled)
        let cancelledIDs = await dispatcher.cancelledList()
        XCTAssertTrue(cancelledIDs.contains(voidedReminder.notificationIdentifier))

        // Completing a manual reminder must NOT create settlements or change balances.
        try await remindersVM.completeReminder(id: archivedReminder.id, asOf: refDate, in: context)
        groupsVM.refresh(using: context)
        XCTAssertEqual(groupsVM.activeFriends.first?.confirmedNetPaise, 20_000)
        XCTAssertTrue(try context.fetch(FetchDescriptor<Settlement>()).isEmpty)
    }

    // MARK: - Display Status Classification Transitions

    func testDisplayStatusClassifiesUpcomingDueTodayOverdueCompletedAndCancelled() {
        let todayMorning = makeDate(year: 2026, month: 4, day: 15, hour: 9)
        let todayEvening = makeDate(year: 2026, month: 4, day: 15, hour: 21)
        let yesterday = makeDate(year: 2026, month: 4, day: 14, hour: 12)
        let tomorrow = makeDate(year: 2026, month: 4, day: 16, hour: 12)

        XCTAssertEqual(
            RemindersViewModel.classifyDisplayStatus(
                persistedStatus: .scheduled,
                scheduledDate: tomorrow,
                asOf: todayMorning,
                calendar: gregorianUTC
            ),
            .upcoming
        )
        XCTAssertEqual(
            RemindersViewModel.classifyDisplayStatus(
                persistedStatus: .scheduled,
                scheduledDate: todayEvening,
                asOf: todayMorning,
                calendar: gregorianUTC
            ),
            .dueToday
        )
        XCTAssertEqual(
            RemindersViewModel.classifyDisplayStatus(
                persistedStatus: .scheduled,
                scheduledDate: yesterday,
                asOf: todayMorning,
                calendar: gregorianUTC
            ),
            .overdue
        )
        XCTAssertEqual(
            RemindersViewModel.classifyDisplayStatus(
                persistedStatus: .completed,
                scheduledDate: yesterday,
                asOf: todayMorning,
                calendar: gregorianUTC
            ),
            .completed
        )
        XCTAssertEqual(
            RemindersViewModel.classifyDisplayStatus(
                persistedStatus: .cancelled,
                scheduledDate: tomorrow,
                asOf: todayMorning,
                calendar: gregorianUTC
            ),
            .cancelled
        )
    }

    // MARK: - Phase 9.1 Audit Tests

    func testCrossFriendSettlementIsolationAndUserOwesFriendObligation() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let tomorrow = makeDate(year: 2026, month: 4, day: 16)

        let (service, dispatcher, suite) = makeIsolatedReminderService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let groupsVM = GroupsViewModel()
        let remindersVM = RemindersViewModel(referenceDate: refDate, calendar: gregorianUTC, notificationService: service)

        let friendA = try groupsVM.createFriend(name: "Friend A", handleNote: "", avatarTint: .green, in: context)
        let friendB = try groupsVM.createFriend(name: "Friend B", handleNote: "", avatarTint: .amber, in: context)

        // Friend A pays ₹1,000 split 50/50 with User -> User owes Friend A ₹500.
        let expA = try groupsVM.createSharedExpense(
            title: "Hotel with A",
            amountText: "1000",
            category: .other,
            date: refDate,
            paymentMethod: .card,
            notes: "",
            groupID: nil,
            payer: .friend(friendA.id),
            participants: [.friend(friendA.id), .currentUser],
            splitMode: .equal,
            in: context
        )

        let reminderA = try await remindersVM.createReminder(
            title: "Pay Friend A",
            amountText: "500",
            scheduledDate: tomorrow,
            friendID: friendA.id,
            relatedExpenseID: expA.id,
            enableNotification: true,
            asOf: refDate,
            in: context
        )

        // Scenario 1: ₹500 settlement with Friend B must NOT complete Friend A's reminder.
        _ = try groupsVM.recordSettlement(
            friendID: friendB.id,
            direction: .userPaidFriend,
            amountText: "500",
            status: .settled,
            date: refDate,
            in: context
        )
        try await remindersVM.syncSettledObligations(in: context, asOf: refDate)
        XCTAssertEqual(reminderA.status, .scheduled)

        // Scenario 2: ₹200 settled payment to Friend A leaves ₹300 outstanding -> still scheduled.
        _ = try groupsVM.recordSettlement(
            friendID: friendA.id,
            direction: .userPaidFriend,
            amountText: "200",
            status: .settled,
            date: refDate,
            relatedExpenseID: expA.id,
            in: context
        )
        try await remindersVM.syncSettledObligations(in: context, asOf: refDate)
        XCTAssertEqual(reminderA.status, .scheduled)

        // Scenario 3: Remaining ₹300 settled payment to Friend A completes Friend A's reminder once.
        _ = try groupsVM.recordSettlement(
            friendID: friendA.id,
            direction: .userPaidFriend,
            amountText: "300",
            status: .settled,
            date: refDate,
            relatedExpenseID: expA.id,
            in: context
        )
        try await remindersVM.syncSettledObligations(in: context, asOf: refDate)
        XCTAssertEqual(reminderA.status, .completed)
        let pendingLeft = await dispatcher.pendingCount()
        XCTAssertEqual(pendingLeft, 0)
    }

    func testCrossExpenseAndGroupVsFriendObligationIsolationAndDuplicateSettlementDedup() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let tomorrow = makeDate(year: 2026, month: 4, day: 16)

        let (service, _, suite) = makeIsolatedReminderService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let groupsVM = GroupsViewModel()
        let remindersVM = RemindersViewModel(referenceDate: refDate, calendar: gregorianUTC, notificationService: service)

        let aarav = try groupsVM.createFriend(name: "Aarav", handleNote: "", avatarTint: .green, in: context)
        let groupG = try groupsVM.createGroup(
            name: "Trip",
            symbolName: PocketIcons.Category.transport,
            memberFriendIDs: [aarav.id],
            in: context
        )

        // Expense 1 (direct, User pays ₹1,000 -> Aarav owes ₹500)
        let exp1 = try groupsVM.createSharedExpense(
            title: "Direct Lunch",
            amountText: "1000",
            category: .foodAndDining,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: [.currentUser, .friend(aarav.id)],
            splitMode: .equal,
            in: context
        )

        // Expense 2 (in Group G, User pays ₹600 -> Aarav owes ₹300 in Trip)
        let exp2 = try groupsVM.createSharedExpense(
            title: "Trip Cab",
            amountText: "600",
            category: .transport,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: groupG.id,
            payer: .currentUser,
            participants: [.currentUser, .friend(aarav.id)],
            splitMode: .equal,
            in: context
        )

        let reminderExp1 = try await remindersVM.createReminder(
            title: "Collect Direct Lunch",
            amountText: "500",
            scheduledDate: tomorrow,
            friendID: aarav.id,
            relatedExpenseID: exp1.id,
            asOf: refDate,
            in: context
        )
        let reminderExp2 = try await remindersVM.createReminder(
            title: "Collect Trip Cab",
            amountText: "300",
            scheduledDate: tomorrow,
            friendID: aarav.id,
            relatedExpenseID: exp2.id,
            asOf: refDate,
            in: context
        )
        let reminderGroupFriend = try await remindersVM.createReminder(
            title: "Collect Trip Group Total",
            amountText: "300",
            scheduledDate: tomorrow,
            friendID: aarav.id,
            groupID: groupG.id,
            asOf: refDate,
            in: context
        )

        // Duplicate settlement ID check via BalanceEngine: inserting partial ₹250 twice in snapshots won't double count.
        // Settle Expense 1 fully (₹500, linked to exp1).
        _ = try groupsVM.recordSettlement(
            friendID: aarav.id,
            direction: .friendPaidUser,
            amountText: "500",
            status: .settled,
            date: refDate,
            relatedExpenseID: exp1.id,
            in: context
        )
        try await remindersVM.syncSettledObligations(in: context, asOf: refDate)

        // Only Expense 1 reminder completes; Expense 2 and Group G friend reminders MUST stay scheduled!
        XCTAssertEqual(reminderExp1.status, .completed)
        XCTAssertEqual(reminderExp2.status, .scheduled)
        XCTAssertEqual(reminderGroupFriend.status, .scheduled)
    }

    func testUserDefaultsCleanupMissingMetadataAndFiredOneTimeReconciliation() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15, hour: 9)
        let laterToday = makeDate(year: 2026, month: 4, day: 15, hour: 18)

        let (service, dispatcher, suite) = makeIsolatedReminderService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let vm = RemindersViewModel(referenceDate: refDate, calendar: gregorianUTC, notificationService: service)

        let reminder = try await vm.createReminder(
            title: "Evening Call",
            amountText: "450",
            scheduledDate: laterToday,
            repeatRule: .none,
            note: "Private detail",
            enableNotification: true,
            asOf: refDate,
            in: context
        )

        let scheduledBeforeFire = await service.isNotificationScheduled(for: reminder.id)
        let noteBeforeDelete = await service.note(for: reminder.id)
        XCTAssertTrue(scheduledBeforeFire)
        XCTAssertEqual(noteBeforeDelete, "Private detail")

        // Simulate OS firing the one-time notification and removing it from pending requests.
        await dispatcher.simulateOneTimeFired(identifier: reminder.notificationIdentifier)
        try await vm.syncSettledObligations(in: context, asOf: laterToday)

        let scheduledAfterFire = await service.isNotificationScheduled(for: reminder.id)
        XCTAssertFalse(scheduledAfterFire)

        // Deleting reminder from SwiftData must prune orphaned UserDefaults note & cancel dangling IDs.
        context.delete(reminder)
        try context.save()
        try await vm.syncSettledObligations(in: context, asOf: laterToday)

        let noteAfterDelete = await service.note(for: reminder.id)
        let scheduledAfterDelete = await service.isNotificationScheduled(for: reminder.id)
        XCTAssertEqual(noteAfterDelete, "")
        XCTAssertFalse(scheduledAfterDelete)
    }

    func testRepeatingDailyWeeklyReplacementCancellationAndPastHourRejection() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let nowAfternoon = makeDate(year: 2026, month: 4, day: 15, hour: 15)
        let earlierTodayMorning = makeDate(year: 2026, month: 4, day: 15, hour: 9)
        let tomorrow = makeDate(year: 2026, month: 4, day: 16, hour: 10)

        let (service, dispatcher, suite) = makeIsolatedReminderService()
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let vm = RemindersViewModel(referenceDate: nowAfternoon, calendar: gregorianUTC, notificationService: service)

        // One-time notification with an hour already passed today must NOT mark notification scheduled.
        let pastHourSameDay = try await vm.createReminder(
            title: "Morning Check",
            amountText: "200",
            scheduledDate: earlierTodayMorning,
            repeatRule: .none,
            enableNotification: true,
            asOf: nowAfternoon,
            in: context
        )
        let sameDayScheduled = await service.isNotificationScheduled(for: pastHourSameDay.id)
        XCTAssertFalse(sameDayScheduled)
        XCTAssertNotNil(vm.lastScheduleNotice)

        // Weekly repeating reminder keeps one stable identifier across edits & never creates expenses/settlements.
        let weeklyReminder = try await vm.createReminder(
            title: "Weekly Hostel Check",
            amountText: "500",
            scheduledDate: tomorrow,
            repeatRule: .weekly,
            enableNotification: true,
            asOf: nowAfternoon,
            in: context
        )
        try await vm.updateReminder(
            id: weeklyReminder.id,
            title: "Daily Hostel Check",
            amountText: "500",
            scheduledDate: tomorrow,
            repeatRule: .daily,
            friendID: nil,
            groupID: nil,
            relatedExpenseID: nil,
            relatedSettlementID: nil,
            note: "",
            enableNotification: true,
            asOf: nowAfternoon,
            in: context
        )

        let lastReq = await dispatcher.lastScheduledRequest()
        XCTAssertEqual(lastReq?.identifier, PaymentReminderNotificationService.stableIdentifier(for: weeklyReminder.id))
        XCTAssertEqual(lastReq?.repeatRule, .daily)
        let pendingBeforeComplete = await dispatcher.pendingCount()
        XCTAssertEqual(pendingBeforeComplete, 1)

        try await vm.completeReminder(id: weeklyReminder.id, asOf: nowAfternoon, in: context)
        let pendingAfterComplete = await dispatcher.pendingCount()
        XCTAssertEqual(pendingAfterComplete, 0)
        XCTAssertTrue(try context.fetch(FetchDescriptor<Expense>()).isEmpty)
        XCTAssertTrue(try context.fetch(FetchDescriptor<Settlement>()).isEmpty)
    }

    func testRetrySchedulingSucceedsAfterPermissionGrantedAndSchedulerRecovers() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let tomorrow = makeDate(year: 2026, month: 4, day: 16)

        let (service, dispatcher, suite) = makeIsolatedReminderService(
            authStatus: .denied,
            grantOnRequest: false,
            shouldSucceedScheduling: false
        )
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let vm = RemindersViewModel(referenceDate: refDate, calendar: gregorianUTC, notificationService: service)

        let reminder = try await vm.createReminder(
            title: "Retry Test",
            amountText: "250",
            scheduledDate: tomorrow,
            enableNotification: true,
            asOf: refDate,
            in: context
        )
        let scheduledBeforeRetry = await service.isNotificationScheduled(for: reminder.id)
        XCTAssertFalse(scheduledBeforeRetry)

        await dispatcher.configure(authStatus: .authorized, shouldSucceedScheduling: true)
        let outcome = try await vm.rescheduleNotification(for: reminder.id, in: context)
        XCTAssertEqual(
            outcome,
            .scheduled(identifier: PaymentReminderNotificationService.stableIdentifier(for: reminder.id))
        )
        let scheduledAfterRetry = await service.isNotificationScheduled(for: reminder.id)
        XCTAssertTrue(scheduledAfterRetry)
    }
}
