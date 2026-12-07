import Foundation
import SwiftData

/// Represents a payment settlement between the user and a friend for shared obligations.
///
/// Settlements are stored independently of `Expense` and are never treated as new expenses,
/// preserving TrueSpend accuracy while updating pending vs. settled balances.
@Model
public final class Settlement {
    public var id: UUID
    /// Settlement amount stored strictly in integer paise (`> 0`).
    public var amountPaise: Int64
    public var directionRaw: String
    public var statusRaw: String
    public var date: Date
    public var settledAt: Date?
    public var note: String
    /// Counterparty friend involved in the settlement.
    public var friend: Friend?
    /// Snapshot of friend name to preserve audit trail if the contact is later deleted.
    public var counterpartyNameSnapshot: String
    /// Optional group context for the settlement.
    public var group: FriendGroup?
    /// Optional reference to a specific shared `Expense` obligation being settled.
    public var relatedExpense: Expense?
    /// Reminders linked to this settlement obligation.
    @Relationship(deleteRule: .nullify, inverse: \PaymentReminder.relatedSettlement)
    public var reminders: [PaymentReminder] = []
    public var isDemoRecord: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        amountPaise: Int64,
        direction: SettlementDirection,
        status: SettlementStatus = .settled,
        date: Date = Date(),
        settledAt: Date? = nil,
        note: String = "",
        friend: Friend? = nil,
        counterpartyNameSnapshot: String = "",
        group: FriendGroup? = nil,
        relatedExpense: Expense? = nil,
        isDemoRecord: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.amountPaise = amountPaise
        self.directionRaw = direction.rawValue
        self.statusRaw = status.rawValue
        self.date = date
        self.settledAt = settledAt ?? (status == .settled ? date : nil)
        self.note = note
        self.friend = friend
        self.counterpartyNameSnapshot = counterpartyNameSnapshot.isEmpty
            ? (friend?.name ?? "")
            : counterpartyNameSnapshot
        self.group = group
        self.relatedExpense = relatedExpense
        self.isDemoRecord = isDemoRecord
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var direction: SettlementDirection {
        get { SettlementDirection(rawValue: directionRaw) ?? .friendPaidUser }
        set { directionRaw = newValue.rawValue }
    }

    public var status: SettlementStatus {
        get { SettlementStatus(rawValue: statusRaw) ?? .settled }
        set { statusRaw = newValue.rawValue }
    }
}
