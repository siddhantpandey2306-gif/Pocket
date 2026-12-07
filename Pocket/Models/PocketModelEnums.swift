import Foundation

/// Supported personal and shared expense categories.
public enum ExpenseCategory: String, Codable, CaseIterable, Sendable {
    case foodAndDining
    case groceries
    case rentAndUtilities
    case transport
    case entertainment
    case shopping
    case health
    case education
    case subscriptions
    case other

    public var displayName: String {
        switch self {
        case .foodAndDining: return "Food & Dining"
        case .groceries: return "Groceries"
        case .rentAndUtilities: return "Rent & Utilities"
        case .transport: return "Transport"
        case .entertainment: return "Entertainment"
        case .shopping: return "Shopping"
        case .health: return "Health"
        case .education: return "Education"
        case .subscriptions: return "Subscriptions"
        case .other: return "Other"
        }
    }

    /// Reuses centralized SF Symbol names from Phase 1 `PocketIcons.Category`.
    public var symbolName: String {
        switch self {
        case .foodAndDining: return PocketIcons.Category.foodAndDining
        case .groceries: return PocketIcons.Category.groceries
        case .rentAndUtilities: return PocketIcons.Category.rentAndUtilities
        case .transport: return PocketIcons.Category.transport
        case .entertainment: return PocketIcons.Category.entertainment
        case .shopping: return PocketIcons.Category.shopping
        case .health: return PocketIcons.Category.health
        case .education: return PocketIcons.Category.education
        case .subscriptions: return PocketIcons.Category.subscriptions
        case .other: return PocketIcons.Category.other
        }
    }
}

/// Distinguishes personal expenses from locally recorded shared bills.
public enum ExpenseType: String, Codable, CaseIterable, Sendable {
    case personal
    case shared

    public var displayName: String {
        switch self {
        case .personal: return "Personal"
        case .shared: return "Shared"
        }
    }
}

/// Informational local payment method tag attached to an expense.
public enum PaymentMethod: String, Codable, CaseIterable, Sendable {
    case upi
    case cash
    case card
    case bankTransfer

    public var displayName: String {
        switch self {
        case .upi: return "UPI"
        case .cash: return "Cash"
        case .card: return "Card"
        case .bankTransfer: return "Bank Transfer"
        }
    }
}

/// Method used to divide a shared expense among participants.
public enum SplitType: String, Codable, CaseIterable, Sendable {
    case equal
    case exact
    case percentage

    public var displayName: String {
        switch self {
        case .equal: return "Equal"
        case .exact: return "Exact Amounts"
        case .percentage: return "Percentage"
        }
    }
}

/// Cashflow direction of a friend-to-friend settlement.
public enum SettlementDirection: String, Codable, CaseIterable, Sendable {
    /// A friend paid the user back to reduce what the friend owes.
    case friendPaidUser
    /// The user paid a friend back to reduce what the user owes.
    case userPaidFriend

    public var displayName: String {
        switch self {
        case .friendPaidUser: return "Friend paid you"
        case .userPaidFriend: return "You paid friend"
        }
    }
}

/// Lifecycle state of a recorded settlement obligation.
public enum SettlementStatus: String, Codable, CaseIterable, Sendable {
    case pending
    case settled
    case cancelled

    public var displayName: String {
        switch self {
        case .pending: return "Pending"
        case .settled: return "Settled"
        case .cancelled: return "Cancelled"
        }
    }
}

/// Recurrence cadence for a configured budget cap.
public enum BudgetPeriod: String, Codable, CaseIterable, Sendable {
    case weekly
    case monthly

    public var displayName: String {
        switch self {
        case .weekly: return "Weekly"
        case .monthly: return "Monthly"
        }
    }

    public var datePeriodKind: DatePeriodKind {
        switch self {
        case .weekly: return .week
        case .monthly: return .month
        }
    }
}

/// Repeat schedule for local payment reminders.
public enum ReminderRepeatRule: String, Codable, CaseIterable, Sendable {
    case none
    case daily
    case weekly

    public var displayName: String {
        switch self {
        case .none: return "Once"
        case .daily: return "Daily"
        case .weekly: return "Weekly"
        }
    }
}

/// Lifecycle status for local payment and budget reminders.
public enum ReminderStatus: String, Codable, CaseIterable, Sendable {
    case scheduled
    case completed
    case cancelled

    public var displayName: String {
        switch self {
        case .scheduled: return "Scheduled"
        case .completed: return "Completed"
        case .cancelled: return "Cancelled"
        }
    }
}

/// Deterministic botanical-earth tint options for local friend avatar badges.
public enum AvatarTint: String, Codable, CaseIterable, Sendable {
    case green
    case forest
    case amber
    case coral
    case sage
    case stone
}
