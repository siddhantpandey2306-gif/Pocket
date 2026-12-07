import Foundation
import SwiftData

/// Represents a local payment or budget check-in reminder scheduled via `UserNotifications`,
/// or a simulated local demonstration notification.
///
/// References the relevant `Friend`, `FriendGroup`, `Expense`, or `Settlement` obligation
/// without relying on remote push servers or backend synchronization.
@Model
public final class PaymentReminder {
    public var id: UUID
    public var title: String
    /// Associated obligation amount stored in integer paise.
    public var amountPaise: Int64
    public var scheduledDate: Date
    public var repeatRuleRaw: String
    public var statusRaw: String
    /// Identifier matching `UNNotificationRequest.identifier` for local cancellation/updates.
    public var notificationIdentifier: String
    /// Distinguishes Pocket Connect simulated demo notifications from user-scheduled reminders.
    public var isSimulatedDemo: Bool
    public var isDemoRecord: Bool
    /// Optional friend, group, expense, or settlement obligation associated with this reminder.
    public var friend: Friend?
    public var group: FriendGroup?
    public var relatedExpense: Expense?
    public var relatedSettlement: Settlement?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        amountPaise: Int64,
        scheduledDate: Date,
        repeatRule: ReminderRepeatRule = .none,
        status: ReminderStatus = .scheduled,
        notificationIdentifier: String = UUID().uuidString,
        isSimulatedDemo: Bool = false,
        isDemoRecord: Bool = false,
        friend: Friend? = nil,
        group: FriendGroup? = nil,
        relatedExpense: Expense? = nil,
        relatedSettlement: Settlement? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.amountPaise = amountPaise
        self.scheduledDate = scheduledDate
        self.repeatRuleRaw = repeatRule.rawValue
        self.statusRaw = status.rawValue
        self.notificationIdentifier = notificationIdentifier
        self.isSimulatedDemo = isSimulatedDemo
        self.isDemoRecord = isDemoRecord
        self.friend = friend
        self.group = group
        self.relatedExpense = relatedExpense
        self.relatedSettlement = relatedSettlement
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var repeatRule: ReminderRepeatRule {
        get { ReminderRepeatRule(rawValue: repeatRuleRaw) ?? .none }
        set { repeatRuleRaw = newValue.rawValue }
    }

    public var status: ReminderStatus {
        get { ReminderStatus(rawValue: statusRaw) ?? .scheduled }
        set { statusRaw = newValue.rawValue }
    }
}
