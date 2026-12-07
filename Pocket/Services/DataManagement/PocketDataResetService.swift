import Foundation
import SwiftData

/// Summary of deleted SwiftData records produced by a successful local data reset.
public struct PocketDataResetSummary: Equatable, Sendable {
    public let deletedExpensesCount: Int
    public let deletedExpenseSplitsCount: Int
    public let deletedBudgetsCount: Int
    public let deletedFriendsCount: Int
    public let deletedGroupsCount: Int
    public let deletedSettlementsCount: Int
    public let deletedRemindersCount: Int
    public let notificationCleanupVerified: Bool

    public var totalDeletedRecords: Int {
        deletedExpensesCount
            + deletedExpenseSplitsCount
            + deletedBudgetsCount
            + deletedFriendsCount
            + deletedGroupsCount
            + deletedSettlementsCount
            + deletedRemindersCount
    }
}

/// Errors surfaced by `PocketDataResetService` when full local deletion cannot be committed.
public enum PocketDataResetError: LocalizedError, Equatable, Sendable {
    case resetAlreadyInProgress
    case persistenceFailed

    public var errorDescription: String? {
        switch self {
        case .resetAlreadyInProgress:
            return "A data reset is already running. Please wait for it to finish."
        case .persistenceFailed:
            return "Could not delete Pocket data safely. Your existing records were preserved."
        }
    }
}

/// Performs atomic SwiftData ledger deletion across all 7 Pocket models followed by
/// pending notification cancellation and notification-metadata cleanup.
///
/// App preferences (`PocketPreferencesStore`) such as Appearance and Week Start are intentionally preserved.
@MainActor
public final class PocketDataResetService {
    private let budgetNotificationService: BudgetNotificationService
    private let reminderNotificationService: PaymentReminderNotificationService
    private let persistHandler: @MainActor (ModelContext) throws -> Void

    private var isResetting = false

    public init(
        budgetNotificationService: BudgetNotificationService = .shared,
        reminderNotificationService: PaymentReminderNotificationService = .shared,
        persistHandler: @escaping @MainActor (ModelContext) throws -> Void = { try $0.save() }
    ) {
        self.budgetNotificationService = budgetNotificationService
        self.reminderNotificationService = reminderNotificationService
        self.persistHandler = persistHandler
    }

    /// Deletes all local expenses, splits, budgets, friends, groups, settlements, and reminders
    /// in a single SwiftData transaction, rolling back if persistence fails.
    @discardableResult
    public func deleteAllPocketData(in modelContext: ModelContext) async throws -> PocketDataResetSummary {
        guard !isResetting else {
            throw PocketDataResetError.resetAlreadyInProgress
        }
        isResetting = true
        defer { isResetting = false }

        let reminders: [PaymentReminder]
        let settlements: [Settlement]
        let splits: [ExpenseSplit]
        let expenses: [Expense]
        let budgets: [Budget]
        let groups: [FriendGroup]
        let friends: [Friend]

        do {
            reminders = try modelContext.fetch(FetchDescriptor<PaymentReminder>())
            settlements = try modelContext.fetch(FetchDescriptor<Settlement>())
            splits = try modelContext.fetch(FetchDescriptor<ExpenseSplit>())
            expenses = try modelContext.fetch(FetchDescriptor<Expense>())
            budgets = try modelContext.fetch(FetchDescriptor<Budget>())
            groups = try modelContext.fetch(FetchDescriptor<FriendGroup>())
            friends = try modelContext.fetch(FetchDescriptor<Friend>())
        } catch {
            throw PocketDataResetError.persistenceFailed
        }

        let countsSummary = (
            expenses: expenses.count,
            splits: splits.count,
            budgets: budgets.count,
            friends: friends.count,
            groups: groups.count,
            settlements: settlements.count,
            reminders: reminders.count
        )

        let reminderTargets = reminders.map { (id: $0.id, identifier: $0.notificationIdentifier) }

        // Delete leaf-to-root entities explicitly so nullify/cascade relationships never leave orphans.
        for reminder in reminders {
            modelContext.delete(reminder)
        }
        for settlement in settlements {
            modelContext.delete(settlement)
        }
        for split in splits {
            modelContext.delete(split)
        }
        for expense in expenses {
            modelContext.delete(expense)
        }
        for budget in budgets {
            modelContext.delete(budget)
        }
        for group in groups {
            modelContext.delete(group)
        }
        for friend in friends {
            modelContext.delete(friend)
        }

        do {
            try persistHandler(modelContext)
        } catch {
            modelContext.rollback()
            throw PocketDataResetError.persistenceFailed
        }

        // Only clean up scheduled OS notifications and companion UserDefaults metadata
        // AFTER SwiftData has persisted the reset cleanly.
        for target in reminderTargets {
            await reminderNotificationService.cancelReminder(id: target.id, extraIdentifier: target.identifier)
            await reminderNotificationService.removeMetadata(for: target.id)
        }
        await reminderNotificationService.cancelAllPendingReminderNotifications()
        await reminderNotificationService.reconcileMetadata(
            validReminderIDs: [],
            activeScheduledReminderIDs: []
        )

        await budgetNotificationService.clearTrackedHistory()
        await budgetNotificationService.cancelPendingBudgetNotifications()

        let remainingReminders = await reminderNotificationService.pendingReminderNotificationIdentifiers()
        let remainingBudgets = await budgetNotificationService.pendingBudgetNotificationIdentifiers()
        let cleanupVerified = remainingReminders.isEmpty && remainingBudgets.isEmpty

        return PocketDataResetSummary(
            deletedExpensesCount: countsSummary.expenses,
            deletedExpenseSplitsCount: countsSummary.splits,
            deletedBudgetsCount: countsSummary.budgets,
            deletedFriendsCount: countsSummary.friends,
            deletedGroupsCount: countsSummary.groups,
            deletedSettlementsCount: countsSummary.settlements,
            deletedRemindersCount: countsSummary.reminders,
            notificationCleanupVerified: cleanupVerified
        )
    }
}
