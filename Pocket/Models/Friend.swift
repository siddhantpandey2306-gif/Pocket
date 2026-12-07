import Foundation
import SwiftData

/// Represents a local friend or local demonstration profile stored strictly on-device.
///
/// Calculated net balances are never stored here as an authoritative field; balances
/// are always derived dynamically by `FinancialEngine` from `Expense`, `ExpenseSplit`,
/// and `Settlement` records.
@Model
public final class Friend {
    public var id: UUID
    public var name: String
    /// Optional local note (e.g., UPI handle or hostel room) stored offline only.
    public var handleNote: String
    public var avatarTintRaw: String
    /// Distinguishes seeded local demo profiles from user-created local friends.
    public var isDemoProfile: Bool
    /// Soft-archive flag so hiding a friend preserves all historical ledger calculations.
    public var isArchived: Bool
    public var createdAt: Date
    public var updatedAt: Date

    /// Groups this friend belongs to (inverse managed by `FriendGroup.members`).
    public var groups: [FriendGroup] = []

    /// Historical bills paid by this friend; nullified rather than deleted if friend is removed.
    @Relationship(deleteRule: .nullify, inverse: \Expense.paidByFriend)
    public var paidExpenses: [Expense] = []

    /// Historical split participations; nullified rather than deleted to preserve expense totals.
    @Relationship(deleteRule: .nullify, inverse: \ExpenseSplit.friend)
    public var expenseSplits: [ExpenseSplit] = []

    /// Historical settlements involving this friend.
    @Relationship(deleteRule: .nullify, inverse: \Settlement.friend)
    public var settlements: [Settlement] = []

    /// Payment reminders associated with this friend.
    @Relationship(deleteRule: .nullify, inverse: \PaymentReminder.friend)
    public var reminders: [PaymentReminder] = []

    public init(
        id: UUID = UUID(),
        name: String,
        handleNote: String = "",
        avatarTint: AvatarTint = .green,
        isDemoProfile: Bool = false,
        isArchived: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.handleNote = handleNote
        self.avatarTintRaw = avatarTint.rawValue
        self.isDemoProfile = isDemoProfile
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var avatarTint: AvatarTint {
        get { AvatarTint(rawValue: avatarTintRaw) ?? .green }
        set { avatarTintRaw = newValue.rawValue }
    }
}
