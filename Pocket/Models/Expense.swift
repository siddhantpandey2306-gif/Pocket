import Foundation
import SwiftData

/// Represents a personal expense or a locally recorded shared bill.
///
/// The original bill total is always preserved in `amountPaise` (`Int64` paise).
/// Settlements are stored in the separate `Settlement` model and are never
/// recorded as new `Expense` entries.
@Model
public final class Expense {
    public var id: UUID
    public var title: String
    /// Original total transaction amount stored in integer paise (`1 INR = 100 paise`).
    public var amountPaise: Int64
    public var categoryRaw: String
    public var expenseTypeRaw: String
    public var date: Date
    public var paymentMethodRaw: String
    public var notes: String
    /// `true` if the current user ("You") paid out of pocket; `false` if a friend paid.
    public var paidByUser: Bool
    /// Non-nil when `paidByUser == false`. Nullified on friend deletion to preserve ledger history.
    public var paidByFriend: Friend?
    /// Optional friend group associated with a shared bill.
    public var group: FriendGroup?
    /// Participant shares for shared bills; cascading delete removes orphaned split slices if the bill is deleted.
    @Relationship(deleteRule: .cascade, inverse: \ExpenseSplit.expense)
    public var splits: [ExpenseSplit] = []
    /// Settlements referencing this expense obligation; preserved if expense link is cleared.
    @Relationship(deleteRule: .nullify, inverse: \Settlement.relatedExpense)
    public var settlements: [Settlement] = []
    /// Payment reminders referencing this expense obligation.
    @Relationship(deleteRule: .nullify, inverse: \PaymentReminder.relatedExpense)
    public var reminders: [PaymentReminder] = []
    /// Marks seeded offline demonstration data separately from user-entered records.
    public var isDemoRecord: Bool
    /// Marks a historical record voided so it is excluded from active calculations while preserved.
    public var isVoided: Bool = false
    /// Marks a historical record archived so it is hidden from active lists without losing audit history.
    public var isArchived: Bool = false
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        amountPaise: Int64,
        category: ExpenseCategory = .other,
        expenseType: ExpenseType = .personal,
        date: Date = Date(),
        paymentMethod: PaymentMethod = .upi,
        notes: String = "",
        paidByUser: Bool = true,
        paidByFriend: Friend? = nil,
        group: FriendGroup? = nil,
        isDemoRecord: Bool = false,
        isVoided: Bool = false,
        isArchived: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.amountPaise = amountPaise
        self.categoryRaw = category.rawValue
        self.expenseTypeRaw = expenseType.rawValue
        self.date = date
        self.paymentMethodRaw = paymentMethod.rawValue
        self.notes = notes
        self.paidByUser = paidByUser
        self.paidByFriend = paidByFriend
        self.group = group
        self.isDemoRecord = isDemoRecord
        self.isVoided = isVoided
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var category: ExpenseCategory {
        get { ExpenseCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    public var expenseType: ExpenseType {
        get { ExpenseType(rawValue: expenseTypeRaw) ?? .personal }
        set { expenseTypeRaw = newValue.rawValue }
    }

    public var paymentMethod: PaymentMethod {
        get { PaymentMethod(rawValue: paymentMethodRaw) ?? .upi }
        set { paymentMethodRaw = newValue.rawValue }
    }

    public var isShared: Bool {
        expenseType == .shared
    }
}
