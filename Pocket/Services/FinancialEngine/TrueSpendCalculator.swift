import Foundation

/// Pure Swift calculator separating the user's actual personal consumption (**TrueSpend**)
/// from cash fronted for friends and peer receivables/payables.
///
/// ### Period vs. Balance Horizon Policy
/// - **Period Spending (`personalExpensePaise`, `sharedUserSharePaise`, `trueSpendPaise`,
///   `cashPaidByUserPaise`)**: When `period` is provided, counts only active expenses inside
///   `[period.startDate, period.endDate)`.
/// - **Outstanding Balances (`totalReceivablesPaise`, `totalPayablesPaise`,
///   `netOutstandingBalancePaise`)**: Evaluated cumulatively across all active shared expenses
///   and confirmed settlements occurring before `period.endDate` (including obligations created
///   before `period.startDate`), so settling a prior-period bill inside the current period
///   correctly brings the balance toward zero rather than reversing it into a fake payable.
///
/// ### Voided, Archived & Settlement Rules
/// - **Voided (`isVoided == true`)**: Excluded from both period spending totals and cumulative
///   balances (`excludedTransactionCount` counts excluded items inside `period`, or all excluded
///   items when `period == nil`). Settlements targeting a voided expense are ignored.
/// - **Archived (`isArchived == true && !isVoided`)**: Excluded from active-period spending
///   (`personalExpensePaise`, `sharedUserSharePaise`, `cashPaidByUserPaise`), **but included in
///   cumulative receivables and payables** so archiving never silently settles or erases unpaid debt.
/// - Settlements with `isVoided == true` or `status != .settled` are ignored.
/// - Confirmed settlements never alter `personalExpensePaise`, `sharedUserSharePaise`,
///   `trueSpendPaise`, or `cashPaidByUserPaise`.
public enum TrueSpendCalculator {

    /// Computes a complete `TrueSpendSummary` over the provided immutable snapshots.
    public static func calculate(
        expenses: [ExpenseSnapshot],
        settlements: [SettlementSnapshot] = [],
        in period: DatePeriod? = nil
    ) throws -> TrueSpendSummary {
        var seenExpenseIDs = Set<UUID>()
        var seenSettlementIDs = Set<UUID>()

        var personalExpensePaise: Int64 = 0
        var sharedUserSharePaise: Int64 = 0
        var cashPaidByUserPaise: Int64 = 0
        var excludedCount = 0

        var counterpartyBalances: [UUID: Int64] = [:]
        var activeBalanceExpenseIDs = Set<UUID>()
        var excludedExpenseIDs = Set<UUID>()

        // Track remaining collectible/payable obligation per expense when a settlement explicitly
        // references `relatedExpenseID`, preventing duplicate or over-reversal on that obligation.
        var obligationRemainingByExpenseAndFriend: [UUID: [UUID: Int64]] = [:]

        for expense in expenses {
            guard seenExpenseIDs.insert(expense.id).inserted else { continue }

            // Ignore future items strictly at or after period.endDate.
            if let period, expense.date >= period.endDate {
                continue
            }

            let inSpendingPeriod = period?.contains(expense.date) ?? true

            if expense.isExcludedFromBalances {
                excludedExpenseIDs.insert(expense.id)
                if inSpendingPeriod {
                    excludedCount += 1
                }
                continue
            }

            let userShareForBill = try ExpenseValidator.validateActiveExpense(expense)

            if expense.isExcludedFromSpending {
                // Archived (non-voided) expenses are excluded from period spending totals,
                // while continuing below to preserve cumulative shared receivables/payables.
                if inSpendingPeriod {
                    excludedCount += 1
                }
            } else if inSpendingPeriod {
                if expense.paidByUser {
                    cashPaidByUserPaise = try CheckedPaiseMath.add(
                        cashPaidByUserPaise,
                        expense.amountPaise,
                        context: "cash paid by user"
                    )
                }

                switch expense.expenseType {
                case .personal:
                    personalExpensePaise = try CheckedPaiseMath.add(
                        personalExpensePaise,
                        expense.amountPaise,
                        context: "personal expense total"
                    )
                case .shared:
                    sharedUserSharePaise = try CheckedPaiseMath.add(
                        sharedUserSharePaise,
                        userShareForBill,
                        context: "shared user consumption"
                    )
                }
            }

            // Accumulate cumulative receivables/payables for all active shared expenses before period.endDate.
            if expense.expenseType == .shared {
                activeBalanceExpenseIDs.insert(expense.id)

                if expense.paidByUser {
                    for split in expense.splits where !split.participantIsUser {
                        guard let friendID = split.friendID else {
                            throw FinancialEngineError.invalidExpenseConfiguration(
                                "Shared expense \(expense.id) split \(split.id) is missing friendID."
                            )
                        }
                        let current = counterpartyBalances[friendID] ?? 0
                        counterpartyBalances[friendID] = try CheckedPaiseMath.add(
                            current,
                            split.sharePaise,
                            context: "friend receivable"
                        )
                        var perFriend = obligationRemainingByExpenseAndFriend[expense.id] ?? [:]
                        let currentObligation = perFriend[friendID] ?? 0
                        perFriend[friendID] = try CheckedPaiseMath.add(
                            currentObligation,
                            split.sharePaise,
                            context: "expense obligation receivable"
                        )
                        obligationRemainingByExpenseAndFriend[expense.id] = perFriend
                    }
                } else if userShareForBill > 0, let payerFriendID = expense.paidByFriendID {
                    let current = counterpartyBalances[payerFriendID] ?? 0
                    counterpartyBalances[payerFriendID] = try CheckedPaiseMath.subtract(
                        current,
                        userShareForBill,
                        context: "user payable"
                    )
                    var perFriend = obligationRemainingByExpenseAndFriend[expense.id] ?? [:]
                    let currentObligation = perFriend[payerFriendID] ?? 0
                    perFriend[payerFriendID] = try CheckedPaiseMath.subtract(
                        currentObligation,
                        userShareForBill,
                        context: "expense obligation payable"
                    )
                    obligationRemainingByExpenseAndFriend[expense.id] = perFriend
                }
            }
        }

        // Apply confirmed settlements occurring before period.endDate exactly once; TrueSpend is unaffected.
        for settlement in settlements {
            guard seenSettlementIDs.insert(settlement.id).inserted else { continue }
            if let period, settlement.date >= period.endDate { continue }
            guard !settlement.isVoided, settlement.status == .settled else { continue }
            guard settlement.amountPaise >= 0 else {
                throw FinancialEngineError.invalidTotalAmount(settlement.amountPaise)
            }
            guard let friendID = settlement.friendID else { continue }

            // If tied to a specific expense, skip settlements whose target expense was excluded or not active.
            if let relatedID = settlement.relatedExpenseID {
                if excludedExpenseIDs.contains(relatedID) || !activeBalanceExpenseIDs.contains(relatedID) {
                    continue
                }
            }

            let appliedAmount: Int64
            if let relatedID = settlement.relatedExpenseID {
                let remaining = obligationRemainingByExpenseAndFriend[relatedID]?[friendID] ?? 0
                switch settlement.direction {
                case .friendPaidUser:
                    // Never reverse an already-repaid obligation past zero.
                    appliedAmount = min(settlement.amountPaise, max(0, remaining))
                case .userPaidFriend:
                    appliedAmount = min(settlement.amountPaise, max(0, -remaining))
                }
                if appliedAmount > 0 {
                    var perFriend = obligationRemainingByExpenseAndFriend[relatedID] ?? [:]
                    let delta = settlement.direction == .friendPaidUser ? -appliedAmount : appliedAmount
                    perFriend[friendID] = try CheckedPaiseMath.add(remaining, delta, context: "obligation update")
                    obligationRemainingByExpenseAndFriend[relatedID] = perFriend
                }
            } else {
                appliedAmount = settlement.amountPaise
            }

            guard appliedAmount > 0 else { continue }

            let current = counterpartyBalances[friendID] ?? 0
            switch settlement.direction {
            case .friendPaidUser:
                counterpartyBalances[friendID] = try CheckedPaiseMath.subtract(
                    current,
                    appliedAmount,
                    context: "settlement friendPaidUser"
                )
            case .userPaidFriend:
                counterpartyBalances[friendID] = try CheckedPaiseMath.add(
                    current,
                    appliedAmount,
                    context: "settlement userPaidFriend"
                )
            }
        }

        let trueSpendPaise = try CheckedPaiseMath.add(
            personalExpensePaise,
            sharedUserSharePaise,
            context: "trueSpend total"
        )

        var totalReceivablesPaise: Int64 = 0
        var totalPayablesPaise: Int64 = 0
        for balance in counterpartyBalances.values {
            if balance > 0 {
                totalReceivablesPaise = try CheckedPaiseMath.add(
                    totalReceivablesPaise,
                    balance,
                    context: "total receivables"
                )
            } else if balance < 0 {
                let payable = try CheckedPaiseMath.subtract(0, balance, context: "payable magnitude")
                totalPayablesPaise = try CheckedPaiseMath.add(
                    totalPayablesPaise,
                    payable,
                    context: "total payables"
                )
            }
        }

        let netOutstandingBalancePaise = try CheckedPaiseMath.subtract(
            totalReceivablesPaise,
            totalPayablesPaise,
            context: "net outstanding balance"
        )

        return TrueSpendSummary(
            personalExpensePaise: personalExpensePaise,
            sharedUserSharePaise: sharedUserSharePaise,
            trueSpendPaise: trueSpendPaise,
            cashPaidByUserPaise: cashPaidByUserPaise,
            totalReceivablesPaise: totalReceivablesPaise,
            totalPayablesPaise: totalPayablesPaise,
            netOutstandingBalancePaise: netOutstandingBalancePaise,
            excludedTransactionCount: excludedCount
        )
    }
}
