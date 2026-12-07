import Foundation

// MARK: - Errors

/// Errors returned by the pure Pocket financial engine for invalid inputs or arithmetic overflow.
public enum FinancialEngineError: Error, Equatable, Sendable {
    case emptyParticipants
    case duplicateParticipant(LedgerParticipant)
    case invalidTotalAmount(Int64)
    case negativeShareAmount(Int64)
    case splitTotalMismatch(expectedPaise: Int64, actualPaise: Int64)
    case invalidBasisPointsTotal(actualBasisPoints: Int)
    case negativeBasisPoints(Int)
    case invalidShareWeight(Int64)
    case zeroTotalShareWeight
    case invalidBudgetLimit(Int64)
    case invalidDatePeriod
    case nonZeroGroupBalanceSum(actualSumPaise: Int64)
    case invalidExpenseConfiguration(String)
    case integerOverflow(operation: String)
}

// MARK: - Checked Int64 Arithmetic

/// Overflow-safe `Int64` arithmetic helpers used across all financial calculators.
/// Ensures monetary operations fail explicitly instead of silently wrapping or trapping.
public enum CheckedPaiseMath {
    public static func add(_ lhs: Int64, _ rhs: Int64, context: String = "addition") throws -> Int64 {
        let (result, overflow) = lhs.addingReportingOverflow(rhs)
        if overflow {
            throw FinancialEngineError.integerOverflow(operation: context)
        }
        return result
    }

    public static func subtract(_ lhs: Int64, _ rhs: Int64, context: String = "subtraction") throws -> Int64 {
        let (result, overflow) = lhs.subtractingReportingOverflow(rhs)
        if overflow {
            throw FinancialEngineError.integerOverflow(operation: context)
        }
        return result
    }

    public static func multiply(_ lhs: Int64, _ rhs: Int64, context: String = "multiplication") throws -> Int64 {
        let (result, overflow) = lhs.multipliedReportingOverflow(by: rhs)
        if overflow {
            throw FinancialEngineError.integerOverflow(operation: context)
        }
        return result
    }

    public static func sum(_ values: [Int64], context: String = "sum") throws -> Int64 {
        var total: Int64 = 0
        for value in values {
            total = try add(total, value, context: context)
        }
        return total
    }
}

// MARK: - Participants

/// Immutable participant identifier for splitting and closed-group debt simplification.
public enum LedgerParticipant: Hashable, Comparable, Sendable {
    case currentUser
    case friend(UUID)

    public static func < (lhs: LedgerParticipant, rhs: LedgerParticipant) -> Bool {
        switch (lhs, rhs) {
        case (.currentUser, .currentUser):
            return false
        case (.currentUser, .friend):
            return true
        case (.friend, .currentUser):
            return false
        case let (.friend(leftID), .friend(rightID)):
            return leftID.uuidString < rightID.uuidString
        }
    }
}

// MARK: - Immutable Input Snapshots

/// Immutable value snapshot of an expense for pure financial calculation.
public struct ExpenseSnapshot: Equatable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    /// Total bill amount in integer paise.
    public let amountPaise: Int64
    public let category: ExpenseCategory
    public let expenseType: ExpenseType
    public let date: Date
    public let paidByUser: Bool
    public let paidByFriendID: UUID?
    public let groupID: UUID?
    public let splits: [ExpenseSplitSnapshot]
    public let isVoided: Bool
    public let isArchived: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        amountPaise: Int64,
        category: ExpenseCategory = .other,
        expenseType: ExpenseType = .personal,
        date: Date = Date(),
        paidByUser: Bool = true,
        paidByFriendID: UUID? = nil,
        groupID: UUID? = nil,
        splits: [ExpenseSplitSnapshot] = [],
        isVoided: Bool = false,
        isArchived: Bool = false
    ) {
        self.id = id
        self.title = title
        self.amountPaise = amountPaise
        self.category = category
        self.expenseType = expenseType
        self.date = date
        self.paidByUser = paidByUser
        self.paidByFriendID = paidByFriendID
        self.groupID = groupID
        self.splits = splits
        self.isVoided = isVoided
        self.isArchived = isArchived
    }

    /// Archived or voided expenses are excluded from active spending totals, budgets, and reports.
    public var isExcludedFromSpending: Bool {
        isVoided || isArchived
    }

    /// Only voided expenses are excluded from cumulative receivables, payables, and group balances.
    /// Archiving hides an expense from active lists without cancelling unpaid peer obligations.
    public var isExcludedFromBalances: Bool {
        isVoided
    }

    /// Backward-compatible alias for spending and active-list exclusion (`isVoided || isArchived`).
    public var isExcludedFromCalculations: Bool {
        isExcludedFromSpending
    }

    public var payerParticipant: LedgerParticipant? {
        if paidByUser {
            return paidByFriendID == nil ? .currentUser : nil
        }
        return paidByFriendID.map { .friend($0) }
    }
}

/// Shared pure-Swift validation helper ensuring consistent payer, amount,
/// and split-integrity enforcement across all financial calculators.
public enum ExpenseValidator {
    /// Validates an active `ExpenseSnapshot` and returns the user's split share
    /// (for `.shared`) or full amount (for `.personal`).
    public static func validateActiveExpense(_ expense: ExpenseSnapshot) throws -> Int64 {
        guard expense.amountPaise >= 0 else {
            throw FinancialEngineError.invalidTotalAmount(expense.amountPaise)
        }

        // Reject ambiguous dual-payer configuration in all cases.
        if expense.paidByUser && expense.paidByFriendID != nil {
            throw FinancialEngineError.invalidExpenseConfiguration(
                "Expense \(expense.id) cannot have both paidByUser = true and a paidByFriendID."
            )
        }

        switch expense.expenseType {
        case .personal:
            guard expense.splits.isEmpty else {
                throw FinancialEngineError.invalidExpenseConfiguration(
                    "Personal expense \(expense.id) cannot contain split allocations."
                )
            }
            return expense.amountPaise

        case .shared:
            if !expense.paidByUser && expense.paidByFriendID == nil {
                throw FinancialEngineError.invalidExpenseConfiguration(
                    "Friend-paid shared expense \(expense.id) is missing paidByFriendID."
                )
            }

            var splitSum: Int64 = 0
            var userShare: Int64 = 0

            for split in expense.splits {
                guard split.sharePaise >= 0 else {
                    throw FinancialEngineError.negativeShareAmount(split.sharePaise)
                }
                if !split.participantIsUser && split.friendID == nil {
                    throw FinancialEngineError.invalidExpenseConfiguration(
                        "Shared expense \(expense.id) split \(split.id) is missing friendID for non-user participant."
                    )
                }

                splitSum = try CheckedPaiseMath.add(splitSum, split.sharePaise, context: "validated split sum")
                if split.participantIsUser {
                    userShare = try CheckedPaiseMath.add(userShare, split.sharePaise, context: "validated user share")
                }
            }

            guard splitSum == expense.amountPaise else {
                throw FinancialEngineError.splitTotalMismatch(
                    expectedPaise: expense.amountPaise,
                    actualPaise: splitSum
                )
            }

            return userShare
        }
    }
}

/// Immutable value snapshot of one participant's split share.
public struct ExpenseSplitSnapshot: Equatable, Hashable, Sendable {
    public let id: UUID
    public let participantIsUser: Bool
    public let friendID: UUID?
    public let participantDisplayName: String
    /// Exact participant share in integer paise.
    public let sharePaise: Int64
    public let splitType: SplitType
    /// Optional integer percentage in basis points (`10_000 = 100.00%`).
    public let basisPoints: Int?

    public init(
        id: UUID = UUID(),
        participantIsUser: Bool,
        friendID: UUID? = nil,
        participantDisplayName: String = "",
        sharePaise: Int64,
        splitType: SplitType = .equal,
        basisPoints: Int? = nil
    ) {
        self.id = id
        self.participantIsUser = participantIsUser
        self.friendID = friendID
        self.participantDisplayName = participantDisplayName
        self.sharePaise = sharePaise
        self.splitType = splitType
        self.basisPoints = basisPoints
    }

    public var participant: LedgerParticipant? {
        if participantIsUser {
            return .currentUser
        }
        return friendID.map { .friend($0) }
    }
}

/// Immutable value snapshot of a friend-to-friend settlement record.
public struct SettlementSnapshot: Equatable, Hashable, Sendable {
    public let id: UUID
    public let amountPaise: Int64
    public let direction: SettlementDirection
    public let status: SettlementStatus
    public let date: Date
    public let friendID: UUID?
    public let friendName: String
    public let groupID: UUID?
    public let relatedExpenseID: UUID?
    public let isVoided: Bool

    public init(
        id: UUID = UUID(),
        amountPaise: Int64,
        direction: SettlementDirection,
        status: SettlementStatus = .settled,
        date: Date = Date(),
        friendID: UUID? = nil,
        friendName: String = "",
        groupID: UUID? = nil,
        relatedExpenseID: UUID? = nil,
        isVoided: Bool = false
    ) {
        self.id = id
        self.amountPaise = amountPaise
        self.direction = direction
        self.status = status
        self.date = date
        self.friendID = friendID
        self.friendName = friendName
        self.groupID = groupID
        self.relatedExpenseID = relatedExpenseID
        self.isVoided = isVoided
    }

    /// Converts a user-relative settlement into a participant-to-participant `GroupSettlementSnapshot`
    /// when a valid counterparty `friendID` is present.
    public func asGroupSettlement(isDisputed: Bool = false) -> GroupSettlementSnapshot? {
        guard let friendID else { return nil }
        let friendParticipant = LedgerParticipant.friend(friendID)
        let payer: LedgerParticipant
        let recipient: LedgerParticipant

        switch direction {
        case .friendPaidUser:
            payer = friendParticipant
            recipient = .currentUser
        case .userPaidFriend:
            payer = .currentUser
            recipient = friendParticipant
        }

        return GroupSettlementSnapshot(
            id: id,
            amountPaise: amountPaise,
            fromParticipant: payer,
            toParticipant: recipient,
            status: status,
            date: date,
            groupID: groupID,
            relatedExpenseID: relatedExpenseID,
            isVoided: isVoided,
            isDisputed: isDisputed
        )
    }
}

/// Participant-to-participant settlement snapshot supporting transfers between any two
/// group members (`currentUser` or `.friend(UUID)`), including friend-to-friend transfers
/// suggested by debt simplification.
///
/// Note: Persisting direct friend-to-friend transfers in SwiftData requires migrating the
/// Phase 2 `Settlement` model (currently user-relative with `SettlementDirection` + `friend`).
public struct GroupSettlementSnapshot: Equatable, Hashable, Sendable {
    public let id: UUID
    public let amountPaise: Int64
    public let fromParticipant: LedgerParticipant
    public let toParticipant: LedgerParticipant
    public let status: SettlementStatus
    public let date: Date
    public let groupID: UUID?
    public let relatedExpenseID: UUID?
    public let isVoided: Bool
    public let isDisputed: Bool

    public init(
        id: UUID = UUID(),
        amountPaise: Int64,
        fromParticipant: LedgerParticipant,
        toParticipant: LedgerParticipant,
        status: SettlementStatus = .settled,
        date: Date = Date(),
        groupID: UUID? = nil,
        relatedExpenseID: UUID? = nil,
        isVoided: Bool = false,
        isDisputed: Bool = false
    ) {
        self.id = id
        self.amountPaise = amountPaise
        self.fromParticipant = fromParticipant
        self.toParticipant = toParticipant
        self.status = status
        self.date = date
        self.groupID = groupID
        self.relatedExpenseID = relatedExpenseID
        self.isVoided = isVoided
        self.isDisputed = isDisputed
    }
}

/// Immutable value snapshot of a configured budget cap.
public struct BudgetSnapshot: Equatable, Hashable, Sendable {
    public let id: UUID
    public let period: BudgetPeriod
    /// `nil` represents an overall period budget; non-nil targets a specific category.
    public let category: ExpenseCategory?
    public let limitPaise: Int64
    public let isActive: Bool

    public init(
        id: UUID = UUID(),
        period: BudgetPeriod,
        category: ExpenseCategory? = nil,
        limitPaise: Int64,
        isActive: Bool = true
    ) {
        self.id = id
        self.period = period
        self.category = category
        self.limitPaise = limitPaise
        self.isActive = isActive
    }
}

// MARK: - Split Output Types

/// Deterministic allocation produced by `SplitCalculator`.
public struct SplitAllocation: Equatable, Hashable, Sendable {
    public let participant: LedgerParticipant
    public let sharePaise: Int64
    public let basisPoints: Int?

    public init(
        participant: LedgerParticipant,
        sharePaise: Int64,
        basisPoints: Int? = nil
    ) {
        self.participant = participant
        self.sharePaise = sharePaise
        self.basisPoints = basisPoints
    }
}

// MARK: - Calculation Output Types

/// Net balance summary between the current user and a specific friend.
public struct FriendBalance: Equatable, Hashable, Sendable {
    public let friendID: UUID
    public let friendName: String
    /// Positive = friend owes user; negative = user owes friend; zero = settled.
    public let confirmedNetPaise: Int64
    /// Net delta of payment-reported-but-unconfirmed (`.pending`) settlement records.
    public let unconfirmedReportedPaise: Int64

    public init(
        friendID: UUID,
        friendName: String,
        confirmedNetPaise: Int64,
        unconfirmedReportedPaise: Int64 = 0
    ) {
        self.friendID = friendID
        self.friendName = friendName
        self.confirmedNetPaise = confirmedNetPaise
        self.unconfirmedReportedPaise = unconfirmedReportedPaise
    }

    public var owedToUserPaise: Int64 {
        confirmedNetPaise > 0 ? confirmedNetPaise : 0
    }

    public var userOwesPaise: Int64 {
        confirmedNetPaise < 0 ? -confirmedNetPaise : 0
    }

    public var isSettled: Bool {
        confirmedNetPaise == 0
    }

    public var hasUnconfirmedReport: Bool {
        unconfirmedReportedPaise != 0
    }
}

/// Suggested minimal transfer produced by closed-group debt simplification.
public struct SettlementTransfer: Equatable, Hashable, Sendable {
    public let fromParticipant: LedgerParticipant
    public let toParticipant: LedgerParticipant
    public let amountPaise: Int64

    public init(
        fromParticipant: LedgerParticipant,
        toParticipant: LedgerParticipant,
        amountPaise: Int64
    ) {
        self.fromParticipant = fromParticipant
        self.toParticipant = toParticipant
        self.amountPaise = amountPaise
    }
}

/// Output of `TrueSpendCalculator` separating real consumption from fronted cashflow.
public struct TrueSpendSummary: Equatable, Hashable, Sendable {
    public let personalExpensePaise: Int64
    public let sharedUserSharePaise: Int64
    /// True personal consumption (`personalExpensePaise + sharedUserSharePaise`).
    public let trueSpendPaise: Int64
    public let cashPaidByUserPaise: Int64
    public let totalReceivablesPaise: Int64
    public let totalPayablesPaise: Int64
    /// Net balance (`totalReceivablesPaise - totalPayablesPaise`).
    public let netOutstandingBalancePaise: Int64
    public let excludedTransactionCount: Int

    public init(
        personalExpensePaise: Int64,
        sharedUserSharePaise: Int64,
        trueSpendPaise: Int64,
        cashPaidByUserPaise: Int64,
        totalReceivablesPaise: Int64,
        totalPayablesPaise: Int64,
        netOutstandingBalancePaise: Int64,
        excludedTransactionCount: Int = 0
    ) {
        self.personalExpensePaise = personalExpensePaise
        self.sharedUserSharePaise = sharedUserSharePaise
        self.trueSpendPaise = trueSpendPaise
        self.cashPaidByUserPaise = cashPaidByUserPaise
        self.totalReceivablesPaise = totalReceivablesPaise
        self.totalPayablesPaise = totalPayablesPaise
        self.netOutstandingBalancePaise = netOutstandingBalancePaise
        self.excludedTransactionCount = excludedTransactionCount
    }
}

/// UI-independent budget health thresholds evaluated using integer basis points.
public enum BudgetHealthStatus: String, Codable, Equatable, Hashable, Sendable {
    /// Strictly below 75% (`< 7_500` basis points).
    case healthy
    /// From 75% up to below 100% (`7_500 ..< 10_000` basis points).
    case approaching
    /// 100% and above (`>= 10_000` basis points).
    case exceeded
}

/// Output of `BudgetEvaluator` for a single budget and `DatePeriod`.
public struct BudgetSummary: Equatable, Hashable, Sendable {
    public let budgetID: UUID
    public let period: BudgetPeriod
    public let category: ExpenseCategory?
    public let limitPaise: Int64
    public let spentPaise: Int64
    /// Signed remaining paise (`limitPaise - spentPaise`; negative when over budget).
    public let remainingPaise: Int64
    /// Percentage used in integer basis points (`10_000 = 100.00%`, `7_500 = 75.00%`).
    public let percentageUsedBasisPoints: Int64
    public let averageDailySpendingPaise: Int64
    public let recommendedDailyAllowancePaise: Int64
    public let daysElapsed: Int
    public let daysRemaining: Int
    public let totalDays: Int
    public let status: BudgetHealthStatus

    public init(
        budgetID: UUID,
        period: BudgetPeriod,
        category: ExpenseCategory?,
        limitPaise: Int64,
        spentPaise: Int64,
        remainingPaise: Int64,
        percentageUsedBasisPoints: Int64,
        averageDailySpendingPaise: Int64,
        recommendedDailyAllowancePaise: Int64,
        daysElapsed: Int,
        daysRemaining: Int,
        totalDays: Int,
        status: BudgetHealthStatus
    ) {
        self.budgetID = budgetID
        self.period = period
        self.category = category
        self.limitPaise = limitPaise
        self.spentPaise = spentPaise
        self.remainingPaise = remainingPaise
        self.percentageUsedBasisPoints = percentageUsedBasisPoints
        self.averageDailySpendingPaise = averageDailySpendingPaise
        self.recommendedDailyAllowancePaise = recommendedDailyAllowancePaise
        self.daysElapsed = daysElapsed
        self.daysRemaining = daysRemaining
        self.totalDays = totalDays
        self.status = status
    }

    public var overspentPaise: Int64 {
        remainingPaise < 0 ? -remainingPaise : 0
    }

    /// Integer whole percent (e.g., `75` for `75.00%`).
    public var percentageUsedWhole: Int64 {
        percentageUsedBasisPoints / 100
    }
}

/// Aggregated spending totals for a calendar bucket (day, week, or month).
public struct PeriodSpendingBucket: Equatable, Hashable, Sendable {
    public let period: DatePeriod
    public let trueSpendPaise: Int64
    public let cashPaidPaise: Int64
    public let transactionCount: Int

    public init(
        period: DatePeriod,
        trueSpendPaise: Int64,
        cashPaidPaise: Int64,
        transactionCount: Int
    ) {
        self.period = period
        self.trueSpendPaise = trueSpendPaise
        self.cashPaidPaise = cashPaidPaise
        self.transactionCount = transactionCount
    }
}

/// Aggregated spending total for a single `ExpenseCategory`.
public struct CategorySpendingTotal: Equatable, Hashable, Sendable {
    public let category: ExpenseCategory
    public let trueSpendPaise: Int64
    public let cashPaidPaise: Int64
    public let transactionCount: Int
    /// Share of total TrueSpend in basis points (`10_000 = 100.00%`).
    public let shareBasisPoints: Int64

    public init(
        category: ExpenseCategory,
        trueSpendPaise: Int64,
        cashPaidPaise: Int64,
        transactionCount: Int,
        shareBasisPoints: Int64
    ) {
        self.category = category
        self.trueSpendPaise = trueSpendPaise
        self.cashPaidPaise = cashPaidPaise
        self.transactionCount = transactionCount
        self.shareBasisPoints = shareBasisPoints
    }
}

/// Output of `ReportAggregator` covering daily, weekly, monthly, and category breakdowns.
public struct SpendingReport: Equatable, Hashable, Sendable {
    public let period: DatePeriod
    public let totalTrueSpendPaise: Int64
    public let totalCashPaidPaise: Int64
    public let frontedForOthersPaise: Int64
    public let averageDailySpendingPaise: Int64
    public let highestSpendingDay: PeriodSpendingBucket?
    public let transactionCount: Int
    public let dailyBuckets: [PeriodSpendingBucket]
    public let weeklyBuckets: [PeriodSpendingBucket]
    public let monthlyBuckets: [PeriodSpendingBucket]
    public let categoryTotals: [CategorySpendingTotal]

    public init(
        period: DatePeriod,
        totalTrueSpendPaise: Int64,
        totalCashPaidPaise: Int64,
        frontedForOthersPaise: Int64,
        averageDailySpendingPaise: Int64,
        highestSpendingDay: PeriodSpendingBucket?,
        transactionCount: Int,
        dailyBuckets: [PeriodSpendingBucket],
        weeklyBuckets: [PeriodSpendingBucket],
        monthlyBuckets: [PeriodSpendingBucket],
        categoryTotals: [CategorySpendingTotal]
    ) {
        self.period = period
        self.totalTrueSpendPaise = totalTrueSpendPaise
        self.totalCashPaidPaise = totalCashPaidPaise
        self.frontedForOthersPaise = frontedForOthersPaise
        self.averageDailySpendingPaise = averageDailySpendingPaise
        self.highestSpendingDay = highestSpendingDay
        self.transactionCount = transactionCount
        self.dailyBuckets = dailyBuckets
        self.weeklyBuckets = weeklyBuckets
        self.monthlyBuckets = monthlyBuckets
        self.categoryTotals = categoryTotals
    }
}

// MARK: - Insight Output Types

public enum InsightKind: String, Codable, Equatable, Hashable, Sendable {
    case spendingTrend
    case topCategory
    case budgetApproaching
    case budgetExceeded
    case dailyPaceWarning
    case highSpendingDay
    case consistentlyUnderBudget
    case insufficientHistory
    case outstandingReceivables
    case frontedCashGap
}

public enum InsightSeverity: String, Codable, Equatable, Hashable, Sendable {
    case positive
    case informational
    case warning
    case alert
}

/// Deterministic, offline financial insight produced by `InsightGenerator`.
public struct SpendingInsight: Equatable, Hashable, Sendable {
    public let id: String
    public let kind: InsightKind
    public let severity: InsightSeverity
    public let title: String
    public let explanation: String
    public let amountPaise: Int64?
    public let percentageBasisPoints: Int64?
    public let calculationBasis: String
    public let suggestedAction: String?

    public init(
        id: String,
        kind: InsightKind,
        severity: InsightSeverity,
        title: String,
        explanation: String,
        amountPaise: Int64? = nil,
        percentageBasisPoints: Int64? = nil,
        calculationBasis: String,
        suggestedAction: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.severity = severity
        self.title = title
        self.explanation = explanation
        self.amountPaise = amountPaise
        self.percentageBasisPoints = percentageBasisPoints
        self.calculationBasis = calculationBasis
        self.suggestedAction = suggestedAction
    }
}
