import Foundation
import SwiftData

/// Represents a local friend group (e.g., roommates, trip squad) for organizing
/// locally recorded shared expenses and settlements.
@Model
public final class FriendGroup {
    public var id: UUID
    public var name: String
    /// SF Symbol name representing the group.
    public var symbolName: String
    /// Distinguishes seeded local demonstration groups from user-created groups.
    public var isDemoGroup: Bool
    public var isArchived: Bool
    public var createdAt: Date
    public var updatedAt: Date

    /// Local friends participating in this group. Deleting a group detaches members without deleting them.
    @Relationship(deleteRule: .nullify, inverse: \Friend.groups)
    public var members: [Friend] = []

    /// Shared expenses logged under this group; preserved in ledger if the group is removed.
    @Relationship(deleteRule: .nullify, inverse: \Expense.group)
    public var expenses: [Expense] = []

    /// Settlements logged under this group; preserved in ledger if the group is removed.
    @Relationship(deleteRule: .nullify, inverse: \Settlement.group)
    public var settlements: [Settlement] = []

    /// Reminders scoped to this group.
    @Relationship(deleteRule: .nullify, inverse: \PaymentReminder.group)
    public var reminders: [PaymentReminder] = []

    public init(
        id: UUID = UUID(),
        name: String,
        symbolName: String = PocketIcons.Navigation.groups,
        isDemoGroup: Bool = false,
        isArchived: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.isDemoGroup = isDemoGroup
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
