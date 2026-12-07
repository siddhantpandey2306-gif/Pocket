import Foundation
import Observation
import SwiftData
import UserNotifications

/// Display status derived from persisted `ReminderStatus` and the current calendar day.
public enum ReminderDisplayStatus: String, CaseIterable, Sendable {
    case overdue = "Overdue"
    case dueToday = "Due Today"
    case upcoming = "Upcoming"
    case completed = "Completed"
    case cancelled = "Cancelled"

    public var displayName: String { rawValue }
}

/// Validation and persistence errors surfaced by `RemindersViewModel`.
public enum ReminderFormError: LocalizedError, Equatable, Sendable {
    case emptyTitle
    case invalidAmount
    case nonPositiveAmount
    case pastDueDate
    case recordNotFound
    case reminderAlreadyFinalized
    case notificationsDisabledInSettings
    case persistenceFailed

    public var errorDescription: String? {
        switch self {
        case .emptyTitle:
            return "Please enter a reminder title."
        case .invalidAmount:
            return "Enter a valid reminder amount (for example, 500 or 500.50)."
        case .nonPositiveAmount:
            return "Reminder amount must be greater than ₹0.00."
        case .pastDueDate:
            return "Due date cannot be in the past."
        case .recordNotFound:
            return "The requested reminder could not be found."
        case .reminderAlreadyFinalized:
            return "Completed or cancelled reminders can no longer be finalized again."
        case .notificationsDisabledInSettings:
            return "Payment reminder notifications are turned off in Pocket Settings."
        case .persistenceFailed:
            return "Unable to save reminder changes to your local Pocket store."
        }
    }
}

/// Immutable display row for a `PaymentReminder`.
public struct ReminderListItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let amountPaise: Int64
    public let scheduledDate: Date
    public let repeatRule: ReminderRepeatRule
    public let persistedStatus: ReminderStatus
    public let displayStatus: ReminderDisplayStatus
    public let friendID: UUID?
    public let friendName: String?
    public let groupID: UUID?
    public let groupName: String?
    public let relatedExpenseTitle: String?
    public let note: String
    public let isNotificationScheduled: Bool
}

/// Detailed view state for a single `PaymentReminder`.
public struct ReminderDetailState: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let amountPaise: Int64
    public let scheduledDate: Date
    public let repeatRule: ReminderRepeatRule
    public let persistedStatus: ReminderStatus
    public let displayStatus: ReminderDisplayStatus
    public let notificationIdentifier: String
    public let friendID: UUID?
    public let friendName: String?
    public let groupID: UUID?
    public let groupName: String?
    public let relatedExpenseID: UUID?
    public let relatedExpenseTitle: String?
    public let relatedSettlementID: UUID?
    public let note: String
    public let isNotificationScheduled: Bool
}

/// Coordinates local `PaymentReminder` persistence, settlement-linked obligation completion,
/// privacy-safe notification scheduling, and cancellation via `PaymentReminderNotificationService`.
@MainActor
@Observable
public final class RemindersViewModel {

    public var showCancelledReminders: Bool = false

    public private(set) var overdueReminders: [ReminderListItem] = []
    public private(set) var dueTodayReminders: [ReminderListItem] = []
    public private(set) var upcomingReminders: [ReminderListItem] = []
    public private(set) var completedReminders: [ReminderListItem] = []
    public private(set) var cancelledReminders: [ReminderListItem] = []

    public private(set) var activeFriends: [FriendListItem] = []
    public private(set) var activeGroups: [GroupListItem] = []
    public private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    public private(set) var lastScheduleNotice: String?
    public private(set) var errorMessage: String?

    private var lastReferenceDate: Date
    private let calendar: Calendar
    private let notificationService: PaymentReminderNotificationService
    private let notificationsEnabledProvider: @MainActor () -> Bool

    public init(
        referenceDate: Date = Date(),
        calendar: Calendar = .current,
        notificationService: PaymentReminderNotificationService = .shared,
        notificationsEnabledProvider: @escaping @MainActor () -> Bool = { PocketPreferencesStore.shared.reminderNotificationsEnabled }
    ) {
        self.lastReferenceDate = referenceDate
        self.calendar = calendar
        self.notificationService = notificationService
        self.notificationsEnabledProvider = notificationsEnabledProvider
    }

    public var hasAnyReminders: Bool {
        !overdueReminders.isEmpty
            || !dueTodayReminders.isEmpty
            || !upcomingReminders.isEmpty
            || !completedReminders.isEmpty
            || !cancelledReminders.isEmpty
    }

    public var totalActiveCount: Int {
        overdueReminders.count + dueTodayReminders.count + upcomingReminders.count
    }

    // MARK: - Refresh & Settlement Sync

    /// Syncs reminder statuses against settled obligations, cancels obsolete notifications,
    /// and classifies display sections without prompting for notification permissions.
    public func refresh(using modelContext: ModelContext, asOf referenceDate: Date = Date()) {
        lastReferenceDate = referenceDate
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.syncSettledObligations(in: modelContext, asOf: referenceDate)
            } catch {
                self.errorMessage = "Unable to load local payment reminders."
            }
        }
    }

    /// Awaits full obligation resolution (auto-completing reminders whose linked obligations
    /// became fully settled via `.settled` settlements, auto-cancelling voided-expense reminders,
    /// cancelling obsolete pending notifications) and updates UI state cleanly.
    public func syncSettledObligations(
        in modelContext: ModelContext,
        asOf referenceDate: Date = Date()
    ) async throws {
        lastReferenceDate = referenceDate
        authorizationStatus = await notificationService.currentAuthorizationStatus()

        let reminders = try modelContext.fetch(
            FetchDescriptor<PaymentReminder>(sortBy: [SortDescriptor(\PaymentReminder.scheduledDate, order: .forward)])
        )
        let expenses = try modelContext.fetch(
            FetchDescriptor<Expense>(sortBy: [SortDescriptor(\Expense.date, order: .reverse)])
        )
        let settlements = try modelContext.fetch(
            FetchDescriptor<Settlement>(sortBy: [SortDescriptor(\Settlement.date, order: .reverse)])
        )
        let friends = try modelContext.fetch(
            FetchDescriptor<Friend>(sortBy: [SortDescriptor(\Friend.name, order: .forward)])
        )
        let groups = try modelContext.fetch(
            FetchDescriptor<FriendGroup>(sortBy: [SortDescriptor(\FriendGroup.name, order: .forward)])
        )

        let expenseSnapshots = expenses.map(HomeViewModel.mapExpenseSnapshot)
        let settlementSnapshots = settlements.map(HomeViewModel.mapSettlementSnapshot)
        let friendNames = Dictionary(uniqueKeysWithValues: friends.map { ($0.id, $0.name) })
        let friendBalances = try BalanceEngine.calculateFriendBalances(
            expenses: expenseSnapshots,
            settlements: settlementSnapshots,
            friendNames: friendNames,
            groupID: nil
        )
        let friendNetByID = Dictionary(uniqueKeysWithValues: friendBalances.map { ($0.friendID, $0.confirmedNetPaise) })

        var remindersNeedingCancellation: [(id: UUID, identifier: String)] = []
        var didMutateReminders = false
        let now = referenceDate

        for reminder in reminders where reminder.status == .scheduled {
            if let relatedExpense = reminder.relatedExpense, relatedExpense.isVoided {
                reminder.status = .cancelled
                reminder.updatedAt = now
                remindersNeedingCancellation.append((reminder.id, reminder.notificationIdentifier))
                didMutateReminders = true
                continue
            }

            let settledResult = try isReminderObligationFullySettled(
                reminder,
                expenseSnapshots: expenseSnapshots,
                expensesByID: Dictionary(uniqueKeysWithValues: expenseSnapshots.map { ($0.id, $0) }),
                settlementSnapshots: settlementSnapshots,
                friendNames: friendNames,
                friendNetByID: friendNetByID
            )

            if settledResult {
                reminder.status = .completed
                reminder.updatedAt = now
                remindersNeedingCancellation.append((reminder.id, reminder.notificationIdentifier))
                didMutateReminders = true
            }
        }

        if didMutateReminders {
            try saveContext(modelContext)
        }

        for item in remindersNeedingCancellation {
            await notificationService.cancelReminder(id: item.id, extraIdentifier: item.identifier)
        }

        let validReminderIDs = Set(reminders.map(\.id))
        let activeScheduledIDs = Set(reminders.filter { $0.status == .scheduled }.map(\.id))
        await notificationService.reconcileMetadata(
            validReminderIDs: validReminderIDs,
            activeScheduledReminderIDs: activeScheduledIDs
        )

        try await populateListsAsync(
            reminders: reminders,
            friends: friends,
            groups: groups,
            asOf: referenceDate
        )
    }

    // MARK: - Reminder CRUD & Lifecycle

    @discardableResult
    public func createReminder(
        title: String,
        amountText: String,
        scheduledDate: Date,
        repeatRule: ReminderRepeatRule = .none,
        friendID: UUID? = nil,
        groupID: UUID? = nil,
        relatedExpenseID: UUID? = nil,
        relatedSettlementID: UUID? = nil,
        note: String = "",
        enableNotification: Bool = true,
        asOf referenceDate: Date = Date(),
        in modelContext: ModelContext
    ) async throws -> PaymentReminder {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            throw ReminderFormError.emptyTitle
        }
        guard let amountPaise = CurrencyFormatter.parseToPaise(amountText) else {
            throw ReminderFormError.invalidAmount
        }
        guard amountPaise > 0 else {
            throw ReminderFormError.nonPositiveAmount
        }
        guard calendar.startOfDay(for: scheduledDate) >= calendar.startOfDay(for: referenceDate) else {
            throw ReminderFormError.pastDueDate
        }

        let friend = try friendID.flatMap { try fetchFriend(id: $0, from: modelContext) }
        let group = try groupID.flatMap { try fetchGroup(id: $0, from: modelContext) }
        let expense = try relatedExpenseID.flatMap { try fetchExpense(id: $0, from: modelContext) }
        let settlement = try relatedSettlementID.flatMap { try fetchSettlement(id: $0, from: modelContext) }

        let reminderID = UUID()
        let stableIdentifier = PaymentReminderNotificationService.stableIdentifier(for: reminderID)
        let now = referenceDate

        let reminder = PaymentReminder(
            id: reminderID,
            title: trimmedTitle,
            amountPaise: amountPaise,
            scheduledDate: scheduledDate,
            repeatRule: repeatRule,
            status: .scheduled,
            notificationIdentifier: stableIdentifier,
            isSimulatedDemo: false,
            isDemoRecord: false,
            friend: friend,
            group: group,
            relatedExpense: expense,
            relatedSettlement: settlement,
            createdAt: now,
            updatedAt: now
        )

        modelContext.insert(reminder)
        try saveContext(modelContext)
        await notificationService.saveNote(note, for: reminderID)

        if enableNotification {
            if notificationsEnabledProvider() {
                let outcome = await notificationService.scheduleReminder(
                    id: reminderID,
                    title: trimmedTitle,
                    scheduledDate: scheduledDate,
                    repeatRule: repeatRule,
                    requestPermissionIfNeeded: true,
                    asOf: referenceDate
                )
                updateNotice(for: outcome)
            } else {
                await notificationService.cancelReminder(id: reminderID, extraIdentifier: stableIdentifier)
                lastScheduleNotice = "Reminder saved locally. Payment reminder notifications are disabled in Pocket Settings."
            }
        } else {
            await notificationService.cancelReminder(id: reminderID, extraIdentifier: stableIdentifier)
            lastScheduleNotice = nil
        }

        try await syncSettledObligations(in: modelContext, asOf: referenceDate)
        return reminder
    }

    public func updateReminder(
        id: UUID,
        title: String,
        amountText: String,
        scheduledDate: Date,
        repeatRule: ReminderRepeatRule,
        friendID: UUID?,
        groupID: UUID?,
        relatedExpenseID: UUID?,
        relatedSettlementID: UUID?,
        note: String,
        enableNotification: Bool,
        asOf referenceDate: Date = Date(),
        in modelContext: ModelContext
    ) async throws {
        guard let existing = try fetchReminder(id: id, from: modelContext) else {
            throw ReminderFormError.recordNotFound
        }
        guard existing.status == .scheduled else {
            throw ReminderFormError.reminderAlreadyFinalized
        }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            throw ReminderFormError.emptyTitle
        }
        guard let amountPaise = CurrencyFormatter.parseToPaise(amountText) else {
            throw ReminderFormError.invalidAmount
        }
        guard amountPaise > 0 else {
            throw ReminderFormError.nonPositiveAmount
        }
        guard calendar.startOfDay(for: scheduledDate) >= calendar.startOfDay(for: referenceDate) else {
            throw ReminderFormError.pastDueDate
        }

        let friend = try friendID.flatMap { try fetchFriend(id: $0, from: modelContext) }
        let group = try groupID.flatMap { try fetchGroup(id: $0, from: modelContext) }
        let expense = try relatedExpenseID.flatMap { try fetchExpense(id: $0, from: modelContext) }
        let settlement = try relatedSettlementID.flatMap { try fetchSettlement(id: $0, from: modelContext) }

        let stableIdentifier = PaymentReminderNotificationService.stableIdentifier(for: existing.id)
        existing.title = trimmedTitle
        existing.amountPaise = amountPaise
        existing.scheduledDate = scheduledDate
        existing.repeatRule = repeatRule
        existing.friend = friend
        existing.group = group
        existing.relatedExpense = expense
        existing.relatedSettlement = settlement
        existing.notificationIdentifier = stableIdentifier
        existing.updatedAt = referenceDate

        try saveContext(modelContext)
        await notificationService.saveNote(note, for: existing.id)

        if enableNotification {
            if notificationsEnabledProvider() {
                let outcome = await notificationService.scheduleReminder(
                    id: existing.id,
                    title: trimmedTitle,
                    scheduledDate: scheduledDate,
                    repeatRule: repeatRule,
                    requestPermissionIfNeeded: true,
                    asOf: referenceDate
                )
                updateNotice(for: outcome)
            } else {
                await notificationService.cancelReminder(id: existing.id, extraIdentifier: stableIdentifier)
                lastScheduleNotice = "Reminder saved locally. Payment reminder notifications are disabled in Pocket Settings."
            }
        } else {
            await notificationService.cancelReminder(id: existing.id, extraIdentifier: stableIdentifier)
            lastScheduleNotice = nil
        }

        try await syncSettledObligations(in: modelContext, asOf: referenceDate)
    }

    /// Marks a scheduled reminder completed and cancels any pending local notification.
    /// Never modifies Expenses, Settlements, or financial balances.
    public func completeReminder(
        id: UUID,
        asOf referenceDate: Date = Date(),
        in modelContext: ModelContext
    ) async throws {
        guard let existing = try fetchReminder(id: id, from: modelContext) else {
            throw ReminderFormError.recordNotFound
        }
        guard existing.status == .scheduled else {
            throw ReminderFormError.reminderAlreadyFinalized
        }

        existing.status = .completed
        existing.updatedAt = referenceDate
        try saveContext(modelContext)

        await notificationService.cancelReminder(id: existing.id, extraIdentifier: existing.notificationIdentifier)
        try await syncSettledObligations(in: modelContext, asOf: referenceDate)
    }

    /// Cancels a scheduled reminder and removes any pending local notification.
    /// Never modifies Expenses, Settlements, or financial balances.
    public func cancelReminder(
        id: UUID,
        asOf referenceDate: Date = Date(),
        in modelContext: ModelContext
    ) async throws {
        guard let existing = try fetchReminder(id: id, from: modelContext) else {
            throw ReminderFormError.recordNotFound
        }
        guard existing.status == .scheduled else {
            throw ReminderFormError.reminderAlreadyFinalized
        }

        existing.status = .cancelled
        existing.updatedAt = referenceDate
        try saveContext(modelContext)

        await notificationService.cancelReminder(id: existing.id, extraIdentifier: existing.notificationIdentifier)
        try await syncSettledObligations(in: modelContext, asOf: referenceDate)
    }

    /// Explicit user retry to schedule a local notification for an existing `.scheduled` reminder.
    @discardableResult
    public func rescheduleNotification(
        for id: UUID,
        in modelContext: ModelContext
    ) async throws -> ReminderScheduleOutcome {
        guard notificationsEnabledProvider() else {
            throw ReminderFormError.notificationsDisabledInSettings
        }
        guard let existing = try fetchReminder(id: id, from: modelContext) else {
            throw ReminderFormError.recordNotFound
        }
        guard existing.status == .scheduled else {
            throw ReminderFormError.reminderAlreadyFinalized
        }

        let outcome = await notificationService.scheduleReminder(
            id: existing.id,
            title: existing.title,
            scheduledDate: existing.scheduledDate,
            repeatRule: existing.repeatRule,
            requestPermissionIfNeeded: true,
            asOf: lastReferenceDate
        )
        updateNotice(for: outcome)
        authorizationStatus = await notificationService.currentAuthorizationStatus()
        try await syncSettledObligations(in: modelContext, asOf: lastReferenceDate)
        return outcome
    }

    public func loadDetail(
        id: UUID,
        from modelContext: ModelContext,
        asOf referenceDate: Date = Date()
    ) async throws -> ReminderDetailState? {
        guard let reminder = try fetchReminder(id: id, from: modelContext) else {
            return nil
        }

        let isScheduled = await notificationService.isNotificationScheduled(for: reminder.id)
        let note = await notificationService.note(for: reminder.id)
        let displayStatus = Self.classifyDisplayStatus(
            persistedStatus: reminder.status,
            scheduledDate: reminder.scheduledDate,
            asOf: referenceDate,
            calendar: calendar
        )

        return ReminderDetailState(
            id: reminder.id,
            title: reminder.title,
            amountPaise: reminder.amountPaise,
            scheduledDate: reminder.scheduledDate,
            repeatRule: reminder.repeatRule,
            persistedStatus: reminder.status,
            displayStatus: displayStatus,
            notificationIdentifier: reminder.notificationIdentifier,
            friendID: reminder.friend?.id,
            friendName: reminder.friend?.name,
            groupID: reminder.group?.id,
            groupName: reminder.group?.name,
            relatedExpenseID: reminder.relatedExpense?.id,
            relatedExpenseTitle: reminder.relatedExpense?.title,
            relatedSettlementID: reminder.relatedSettlement?.id,
            note: note,
            isNotificationScheduled: isScheduled
        )
    }

    // MARK: - Status Classification

    public static func classifyDisplayStatus(
        persistedStatus: ReminderStatus,
        scheduledDate: Date,
        asOf referenceDate: Date,
        calendar: Calendar = .current
    ) -> ReminderDisplayStatus {
        switch persistedStatus {
        case .completed:
            return .completed
        case .cancelled:
            return .cancelled
        case .scheduled:
            let dueDay = calendar.startOfDay(for: scheduledDate)
            let today = calendar.startOfDay(for: referenceDate)
            if dueDay < today {
                return .overdue
            } else if dueDay == today {
                return .dueToday
            } else {
                return .upcoming
            }
        }
    }

    // MARK: - Private Obligation Resolution

    private func isReminderObligationFullySettled(
        _ reminder: PaymentReminder,
        expenseSnapshots: [ExpenseSnapshot],
        expensesByID: [UUID: ExpenseSnapshot],
        settlementSnapshots: [SettlementSnapshot],
        friendNames: [UUID: String],
        friendNetByID: [UUID: Int64]
    ) throws -> Bool {
        // 1. Direct Settlement linkage: only `.settled` counts; `.pending`/`.cancelled` never complete.
        if let relatedSettlement = reminder.relatedSettlement {
            guard relatedSettlement.status == .settled else {
                return false
            }
            if let exp = reminder.relatedExpense {
                return try isExpenseObligationSettled(
                    expenseID: exp.id,
                    scopedFriendID: reminder.friend?.id,
                    scopedGroupID: reminder.group?.id,
                    reminderCreatedAt: reminder.createdAt,
                    expensesByID: expensesByID,
                    settlementSnapshots: settlementSnapshots,
                    friendNames: friendNames,
                    friendNetByID: friendNetByID
                )
            }
            return relatedSettlement.amountPaise >= reminder.amountPaise
        }

        // 2. Linked Expense (active or archived shared expense): delegate exact obligation check
        //    to `BalanceEngine` so duplicate settlement IDs, voided items, and overflow are handled uniformly.
        if let relatedExpense = reminder.relatedExpense {
            return try isExpenseObligationSettled(
                expenseID: relatedExpense.id,
                scopedFriendID: reminder.friend?.id,
                scopedGroupID: reminder.group?.id,
                reminderCreatedAt: reminder.createdAt,
                expensesByID: expensesByID,
                settlementSnapshots: settlementSnapshots,
                friendNames: friendNames,
                friendNetByID: friendNetByID
            )
        }

        let createdDayStart = calendar.startOfDay(for: reminder.createdAt)

        // 3. Linked Friend (+ optional Group scope): never mix separate group obligations with
        //    direct friend obligations when a group scope is specified.
        if let friendID = reminder.friend?.id {
            if let groupID = reminder.group?.id {
                let hasGroupFriendSettlement = settlementSnapshots.contains {
                    !$0.isVoided
                        && $0.status == .settled
                        && $0.friendID == friendID
                        && $0.groupID == groupID
                        && $0.date >= createdDayStart
                }
                guard hasGroupFriendSettlement else { return false }

                let groupFriendBalances = try BalanceEngine.calculateFriendBalances(
                    expenses: expenseSnapshots,
                    settlements: settlementSnapshots,
                    friendNames: friendNames,
                    groupID: groupID
                )
                let netInGroup = groupFriendBalances.first(where: { $0.friendID == friendID })?.confirmedNetPaise ?? 0
                return netInGroup == 0
            } else {
                let hasFriendSettlementAfterCreation = settlementSnapshots.contains {
                    !$0.isVoided
                        && $0.status == .settled
                        && $0.friendID == friendID
                        && $0.date >= createdDayStart
                }
                guard hasFriendSettlementAfterCreation else {
                    return false
                }
                return (friendNetByID[friendID] ?? 0) == 0
            }
        }

        // 4. Linked Group without friend/expense:
        //    Auto-complete only if a `.settled` settlement for this group occurred AND user's group net is `0`.
        if let groupID = reminder.group?.id {
            let hasGroupSettlement = settlementSnapshots.contains {
                !$0.isVoided
                    && $0.status == .settled
                    && $0.groupID == groupID
                    && $0.date >= createdDayStart
            }
            guard hasGroupSettlement else {
                return false
            }
            let groupNets = try BalanceEngine.calculateGroupNetBalances(
                expenses: expenseSnapshots,
                settlements: settlementSnapshots,
                groupID: groupID
            )
            return (groupNets[.currentUser] ?? 0) == 0
        }

        return false
    }

    private func isExpenseObligationSettled(
        expenseID: UUID,
        scopedFriendID: UUID?,
        scopedGroupID: UUID?,
        reminderCreatedAt: Date,
        expensesByID: [UUID: ExpenseSnapshot],
        settlementSnapshots: [SettlementSnapshot],
        friendNames: [UUID: String],
        friendNetByID: [UUID: Int64]
    ) throws -> Bool {
        guard let expense = expensesByID[expenseID] else {
            return false
        }
        guard !expense.isExcludedFromBalances else {
            return false
        }
        guard expense.expenseType == .shared else {
            return false
        }

        let initialBalances = try BalanceEngine.calculateFriendBalances(
            expenses: [expense],
            settlements: [],
            friendNames: friendNames
        )
        let linkedSettlements = settlementSnapshots.filter { $0.relatedExpenseID == expenseID }
        let postSettlementBalances = try BalanceEngine.calculateFriendBalances(
            expenses: [expense],
            settlements: linkedSettlements,
            friendNames: friendNames
        )

        let initialNetByFriend = Dictionary(uniqueKeysWithValues: initialBalances.map { ($0.friendID, $0.confirmedNetPaise) })
        let remainingNetByFriend = Dictionary(uniqueKeysWithValues: postSettlementBalances.map { ($0.friendID, $0.confirmedNetPaise) })

        if let friendID = scopedFriendID {
            let initialNet = initialNetByFriend[friendID] ?? 0
            guard initialNet != 0 else {
                return false
            }
            let remainingNet = remainingNetByFriend[friendID] ?? 0
            let isSettledDirectly = (initialNet > 0 && remainingNet <= 0) || (initialNet < 0 && remainingNet >= 0)
            if isSettledDirectly {
                return true
            }

            // Fallback for unlinked settlements (`relatedExpenseID == nil`) that settle the friend's entire confirmed balance.
            let createdDayStart = calendar.startOfDay(for: reminderCreatedAt)
            let hasUnlinkedSettledForFriend = settlementSnapshots.contains {
                !$0.isVoided
                    && $0.status == .settled
                    && $0.relatedExpenseID == nil
                    && $0.friendID == friendID
                    && (scopedGroupID == nil || $0.groupID == scopedGroupID)
                    && $0.date >= createdDayStart
            }
            if hasUnlinkedSettledForFriend, (friendNetByID[friendID] ?? 0) == 0 {
                return true
            }
            return false
        } else {
            guard !initialBalances.isEmpty else {
                return false
            }
            for balance in initialBalances {
                let initialNet = balance.confirmedNetPaise
                let remainingNet = remainingNetByFriend[balance.friendID] ?? 0
                if (initialNet > 0 && remainingNet > 0) || (initialNet < 0 && remainingNet < 0) {
                    return false
                }
            }
            return true
        }
    }

    // MARK: - Private Mapping & Fetching

    private func populateListsAsync(
        reminders: [PaymentReminder],
        friends: [Friend],
        groups: [FriendGroup],
        asOf referenceDate: Date
    ) async throws {
        var overdue: [ReminderListItem] = []
        var dueToday: [ReminderListItem] = []
        var upcoming: [ReminderListItem] = []
        var completed: [ReminderListItem] = []
        var cancelled: [ReminderListItem] = []

        for reminder in reminders {
            let isScheduled = await notificationService.isNotificationScheduled(for: reminder.id)
            let note = await notificationService.note(for: reminder.id)
            let displayStatus = Self.classifyDisplayStatus(
                persistedStatus: reminder.status,
                scheduledDate: reminder.scheduledDate,
                asOf: referenceDate,
                calendar: calendar
            )

            let item = ReminderListItem(
                id: reminder.id,
                title: reminder.title,
                amountPaise: reminder.amountPaise,
                scheduledDate: reminder.scheduledDate,
                repeatRule: reminder.repeatRule,
                persistedStatus: reminder.status,
                displayStatus: displayStatus,
                friendID: reminder.friend?.id,
                friendName: reminder.friend?.name,
                groupID: reminder.group?.id,
                groupName: reminder.group?.name,
                relatedExpenseTitle: reminder.relatedExpense?.title,
                note: note,
                isNotificationScheduled: isScheduled
            )

            switch displayStatus {
            case .overdue: overdue.append(item)
            case .dueToday: dueToday.append(item)
            case .upcoming: upcoming.append(item)
            case .completed: completed.append(item)
            case .cancelled: cancelled.append(item)
            }
        }

        overdueReminders = overdue
        dueTodayReminders = dueToday
        upcomingReminders = upcoming
        completedReminders = completed.sorted { $0.scheduledDate > $1.scheduledDate }
        cancelledReminders = cancelled.sorted { $0.scheduledDate > $1.scheduledDate }

        activeFriends = friends
            .filter { !$0.isArchived }
            .map {
                FriendListItem(
                    id: $0.id,
                    name: $0.name,
                    handleNote: $0.handleNote,
                    avatarTint: $0.avatarTint,
                    isArchived: $0.isArchived,
                    isDemoProfile: $0.isDemoProfile,
                    confirmedNetPaise: 0,
                    unconfirmedPendingPaise: 0
                )
            }

        activeGroups = groups
            .filter { !$0.isArchived }
            .map {
                GroupListItem(
                    id: $0.id,
                    name: $0.name,
                    symbolName: $0.symbolName,
                    isArchived: $0.isArchived,
                    memberCount: $0.members.filter { !$0.isArchived }.count,
                    totalExpensesPaise: 0,
                    userNetBalancePaise: 0
                )
            }

        errorMessage = nil
    }

    private func updateNotice(for outcome: ReminderScheduleOutcome) {
        switch outcome {
        case .scheduled:
            lastScheduleNotice = nil
        case .permissionDenied:
            lastScheduleNotice = "Saved in Pocket without a system alert. Enable notification permission to receive due alerts."
        case .pastTriggerDate:
            lastScheduleNotice = "Saved in Pocket without a system alert because the selected one-time reminder time has already passed."
        case .schedulingFailed:
            lastScheduleNotice = "Reminder saved, but scheduling the system notification failed. You can retry from reminder details."
        case .skippedDuplicateInFlight:
            break
        }
    }

    private func fetchReminder(id: UUID, from modelContext: ModelContext) throws -> PaymentReminder? {
        let targetID = id
        return try modelContext.fetch(FetchDescriptor<PaymentReminder>(predicate: #Predicate<PaymentReminder> { $0.id == targetID })).first
    }

    private func fetchFriend(id: UUID, from modelContext: ModelContext) throws -> Friend? {
        let targetID = id
        return try modelContext.fetch(FetchDescriptor<Friend>(predicate: #Predicate<Friend> { $0.id == targetID })).first
    }

    private func fetchGroup(id: UUID, from modelContext: ModelContext) throws -> FriendGroup? {
        let targetID = id
        return try modelContext.fetch(FetchDescriptor<FriendGroup>(predicate: #Predicate<FriendGroup> { $0.id == targetID })).first
    }

    private func fetchExpense(id: UUID, from modelContext: ModelContext) throws -> Expense? {
        let targetID = id
        return try modelContext.fetch(FetchDescriptor<Expense>(predicate: #Predicate<Expense> { $0.id == targetID })).first
    }

    private func fetchSettlement(id: UUID, from modelContext: ModelContext) throws -> Settlement? {
        let targetID = id
        return try modelContext.fetch(FetchDescriptor<Settlement>(predicate: #Predicate<Settlement> { $0.id == targetID })).first
    }

    private func saveContext(_ modelContext: ModelContext) throws {
        do {
            try modelContext.save()
        } catch {
            throw ReminderFormError.persistenceFailed
        }
    }
}
