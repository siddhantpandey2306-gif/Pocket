import Foundation
import SwiftData

/// Represents one participant's assigned share of a shared `Expense`.
///
/// Each split identifies whether the participant is the user (`participantIsUser`)
/// or a `Friend`, preserves a `participantDisplayName` snapshot for historical integrity,
/// and stores the exact share in `Int64` paise so all splits can sum strictly to `Expense.amountPaise`.
@Model
public final class ExpenseSplit {
    public var id: UUID
    public var expense: Expense?
    /// `true` when this slice represents the current user's personal TrueSpend share.
    public var participantIsUser: Bool
    /// Non-nil when `participantIsUser == false` and the friend record exists locally.
    public var friend: Friend?
    /// Snapshot of the participant's name so historical splits remain legible if a contact is removed.
    public var participantDisplayName: String
    /// Exact integer paise assigned to this participant.
    public var sharePaise: Int64
    public var splitTypeRaw: String
    /// Optional integer percentage stored as basis points (`10_000 = 100.00%`, `2_550 = 25.50%`).
    public var basisPoints: Int?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        expense: Expense? = nil,
        participantIsUser: Bool,
        friend: Friend? = nil,
        participantDisplayName: String,
        sharePaise: Int64,
        splitType: SplitType = .equal,
        basisPoints: Int? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.expense = expense
        self.participantIsUser = participantIsUser
        self.friend = friend
        self.participantDisplayName = participantDisplayName
        self.sharePaise = sharePaise
        self.splitTypeRaw = splitType.rawValue
        self.basisPoints = basisPoints
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var splitType: SplitType {
        get { SplitType(rawValue: splitTypeRaw) ?? .equal }
        set { splitTypeRaw = newValue.rawValue }
    }
}
