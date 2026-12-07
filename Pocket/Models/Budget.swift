import Foundation
import SwiftData

/// Represents a weekly or monthly spending cap—either overall (`categoryRaw == nil`)
/// or scoped to a specific `ExpenseCategory`.
///
/// Spent totals and remaining balances are computed dynamically by `FinancialEngine`
/// against TrueSpend rather than persisted as mutable fields here.
@Model
public final class Budget {
    public var id: UUID
    public var periodRaw: String
    /// `nil` represents the overall period budget; non-nil targets a specific `ExpenseCategory`.
    public var categoryRaw: String?
    /// Maximum budget cap stored in integer paise (`> 0`).
    public var limitPaise: Int64
    public var isActive: Bool
    public var isDemoRecord: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        period: BudgetPeriod = .monthly,
        category: ExpenseCategory? = nil,
        limitPaise: Int64,
        isActive: Bool = true,
        isDemoRecord: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.periodRaw = period.rawValue
        self.categoryRaw = category?.rawValue
        self.limitPaise = limitPaise
        self.isActive = isActive
        self.isDemoRecord = isDemoRecord
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var period: BudgetPeriod {
        get { BudgetPeriod(rawValue: periodRaw) ?? .monthly }
        set { periodRaw = newValue.rawValue }
    }

    public var category: ExpenseCategory? {
        get { categoryRaw.flatMap(ExpenseCategory.init(rawValue:)) }
        set { categoryRaw = newValue?.rawValue }
    }
}
