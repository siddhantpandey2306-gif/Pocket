import Foundation

/// Pure Swift balance and closed-group debt-simplification engine.
///
/// - Confirmed settlements (`SettlementStatus.settled`) adjust net balances.
/// - Payment-reported-but-unconfirmed (`SettlementStatus.pending`) or disputed records are
///   tracked separately in `unconfirmedReportedPaise` and never clear confirmed debts.
/// - Cancelled (`SettlementStatus.cancelled`) or voided records are ignored.
/// - Debt simplification produces deterministic suggested `SettlementTransfer` items
///   without mutating or creating persisted transactions.
public enum BalanceEngine {

    // MARK: - Per-Friend Balances (Relative to Current User)

    /// Calculates each friend's net balance relative to the current user.
    ///
    /// Positive `confirmedNetPaise` = friend owes the current user.
    /// Negative `confirmedNetPaise` = current user owes the friend.
    public static func calculateFriendBalances(
        expenses: [ExpenseSnapshot],
        settlements: [SettlementSnapshot],
        friendNames: [UUID: String] = [:],
        groupID: UUID? = nil
    ) throws -> [FriendBalance] {
        var seenExpenseIDs = Set<UUID>()
        var seenSettlementIDs = Set<UUID>()

        var confirmedNets: [UUID: Int64] = [:]
        var unconfirmedNets: [UUID: Int64] = [:]
        var resolvedNames = friendNames

        for expense in expenses {
            guard seenExpenseIDs.insert(expense.id).inserted else { continue }
            guard !expense.isExcludedFromBalances else { continue }
            if let groupID, expense.groupID != groupID { continue }

            let userShare = try ExpenseValidator.validateActiveExpense(expense)
            guard expense.expenseType == .shared else { continue }

            for split in expense.splits {
                if let fid = split.friendID, !split.participantDisplayName.isEmpty, resolvedNames[fid] == nil {
                    resolvedNames[fid] = split.participantDisplayName
                }

                if !split.participantIsUser && expense.paidByUser {
                    guard let fid = split.friendID else {
                        throw FinancialEngineError.invalidExpenseConfiguration(
                            "Shared expense \(expense.id) split \(split.id) is missing friendID."
                        )
                    }
                    let current = confirmedNets[fid] ?? 0
                    confirmedNets[fid] = try CheckedPaiseMath.add(
                        current,
                        split.sharePaise,
                        context: "friend owes user"
                    )
                }
            }

            if !expense.paidByUser, userShare > 0, let payerFriendID = expense.paidByFriendID {
                let current = confirmedNets[payerFriendID] ?? 0
                confirmedNets[payerFriendID] = try CheckedPaiseMath.subtract(
                    current,
                    userShare,
                    context: "user owes friend"
                )
            }
        }

        for settlement in settlements {
            guard seenSettlementIDs.insert(settlement.id).inserted else { continue }
            guard !settlement.isVoided, settlement.status != .cancelled else { continue }
            if let groupID, settlement.groupID != groupID { continue }
            guard settlement.amountPaise >= 0 else {
                throw FinancialEngineError.invalidTotalAmount(settlement.amountPaise)
            }
            guard let fid = settlement.friendID else { continue }

            if !settlement.friendName.isEmpty, resolvedNames[fid] == nil {
                resolvedNames[fid] = settlement.friendName
            }

            let delta: Int64
            switch settlement.direction {
            case .friendPaidUser:
                delta = try CheckedPaiseMath.subtract(0, settlement.amountPaise, context: "friendPaidUser delta")
            case .userPaidFriend:
                delta = settlement.amountPaise
            }

            switch settlement.status {
            case .settled:
                let current = confirmedNets[fid] ?? 0
                confirmedNets[fid] = try CheckedPaiseMath.add(
                    current,
                    delta,
                    context: "confirmed settlement net"
                )
            case .pending:
                let current = unconfirmedNets[fid] ?? 0
                unconfirmedNets[fid] = try CheckedPaiseMath.add(
                    current,
                    delta,
                    context: "unconfirmed settlement report"
                )
            case .cancelled:
                break
            }
        }

        let allFriendIDs = Set(confirmedNets.keys).union(unconfirmedNets.keys)
        return allFriendIDs
            .map { fid in
                FriendBalance(
                    friendID: fid,
                    friendName: resolvedNames[fid] ?? "Friend",
                    confirmedNetPaise: confirmedNets[fid] ?? 0,
                    unconfirmedReportedPaise: unconfirmedNets[fid] ?? 0
                )
            }
            .sorted { lhs, rhs in
                let leftAbs = lhs.confirmedNetPaise == Int64.min ? Int64.max : abs(lhs.confirmedNetPaise)
                let rightAbs = rhs.confirmedNetPaise == Int64.min ? Int64.max : abs(rhs.confirmedNetPaise)
                if leftAbs != rightAbs {
                    return leftAbs > rightAbs
                }
                if lhs.friendName != rhs.friendName {
                    return lhs.friendName < rhs.friendName
                }
                return lhs.friendID.uuidString < rhs.friendID.uuidString
            }
    }

    // MARK: - Closed-Group Net Balances & Zero-Sum Invariant

    /// Computes closed-group net positions across all participants (`currentUser` and `.friend(UUID)`)
    /// using user-relative `SettlementSnapshot` records.
    public static func calculateGroupNetBalances(
        expenses: [ExpenseSnapshot],
        settlements: [SettlementSnapshot] = [],
        groupID: UUID? = nil
    ) throws -> [LedgerParticipant: Int64] {
        var seenSettlementIDs = Set<UUID>()
        var converted: [GroupSettlementSnapshot] = []
        converted.reserveCapacity(settlements.count)

        for settlement in settlements {
            guard seenSettlementIDs.insert(settlement.id).inserted else { continue }
            guard !settlement.isVoided, settlement.status == .settled else { continue }
            guard settlement.amountPaise >= 0 else {
                throw FinancialEngineError.invalidTotalAmount(settlement.amountPaise)
            }
            if let groupSettlement = settlement.asGroupSettlement() {
                converted.append(groupSettlement)
            }
        }

        return try calculateGroupNetBalances(
            expenses: expenses,
            groupSettlements: converted,
            groupID: groupID
        )
    }

    /// Computes closed-group net positions across all participants (`currentUser` and `.friend(UUID)`)
    /// using participant-to-participant `GroupSettlementSnapshot` records (supporting direct
    /// friend-to-friend transfers as well as user-involved settlements).
    ///
    /// Positive net balance = net creditor; negative net balance = net debtor.
    /// Enforces `sum(netBalances.values) == 0`.
    public static func calculateGroupNetBalances(
        expenses: [ExpenseSnapshot],
        groupSettlements: [GroupSettlementSnapshot],
        groupID: UUID? = nil
    ) throws -> [LedgerParticipant: Int64] {
        var seenExpenseIDs = Set<UUID>()
        var seenSettlementIDs = Set<UUID>()
        var netBalances: [LedgerParticipant: Int64] = [:]

        for expense in expenses {
            guard seenExpenseIDs.insert(expense.id).inserted else { continue }
            guard !expense.isExcludedFromBalances else { continue }
            if let groupID, expense.groupID != groupID { continue }

            _ = try ExpenseValidator.validateActiveExpense(expense)
            guard expense.expenseType == .shared else { continue }

            guard let payer = expense.payerParticipant else {
                throw FinancialEngineError.invalidExpenseConfiguration(
                    "Shared expense \(expense.id) has no identifiable payer."
                )
            }

            // Credit payer with the full amount paid out of pocket.
            let currentPayerBalance = netBalances[payer] ?? 0
            netBalances[payer] = try CheckedPaiseMath.add(
                currentPayerBalance,
                expense.amountPaise,
                context: "group payer credit"
            )

            // Debit each participant by their exact split share.
            for split in expense.splits {
                guard let participant = split.participant else {
                    throw FinancialEngineError.invalidExpenseConfiguration(
                        "Split \(split.id) in expense \(expense.id) is missing participant identity."
                    )
                }

                let currentBalance = netBalances[participant] ?? 0
                netBalances[participant] = try CheckedPaiseMath.subtract(
                    currentBalance,
                    split.sharePaise,
                    context: "group participant debit"
                )
            }
        }

        // Apply confirmed, non-voided, non-disputed group settlements once each.
        for settlement in groupSettlements {
            guard seenSettlementIDs.insert(settlement.id).inserted else { continue }
            guard !settlement.isVoided, !settlement.isDisputed, settlement.status == .settled else { continue }
            if let groupID, settlement.groupID != groupID { continue }
            guard settlement.amountPaise >= 0 else {
                throw FinancialEngineError.invalidTotalAmount(settlement.amountPaise)
            }
            guard settlement.fromParticipant != settlement.toParticipant else {
                throw FinancialEngineError.invalidExpenseConfiguration(
                    "Group settlement \(settlement.id) cannot have identical payer and recipient."
                )
            }

            let payerBalance = netBalances[settlement.fromParticipant] ?? 0
            netBalances[settlement.fromParticipant] = try CheckedPaiseMath.add(
                payerBalance,
                settlement.amountPaise,
                context: "group settlement payer credit"
            )

            let receiverBalance = netBalances[settlement.toParticipant] ?? 0
            netBalances[settlement.toParticipant] = try CheckedPaiseMath.subtract(
                receiverBalance,
                settlement.amountPaise,
                context: "group settlement receiver debit"
            )
        }

        let totalSum = try CheckedPaiseMath.sum(Array(netBalances.values), context: "group zero-sum check")
        guard totalSum == 0 else {
            throw FinancialEngineError.nonZeroGroupBalanceSum(actualSumPaise: totalSum)
        }

        return netBalances
    }

    // MARK: - Deterministic Debt Simplification

    /// Simplifies a closed-group net balance dictionary into a minimal, deterministic
    /// sequence of suggested `SettlementTransfer` records.
    ///
    /// Validates the zero-sum invariant (`sum(netBalances.values) == 0`) before matching
    /// largest debtors with largest creditors. Does not mutate any records.
    public static func simplifyDebts(
        netBalances: [LedgerParticipant: Int64]
    ) throws -> [SettlementTransfer] {
        let netSum = try CheckedPaiseMath.sum(Array(netBalances.values), context: "debt simplification zero-sum")
        guard netSum == 0 else {
            throw FinancialEngineError.nonZeroGroupBalanceSum(actualSumPaise: netSum)
        }

        var debtors: [(participant: LedgerParticipant, amountPaise: Int64)] = []
        var creditors: [(participant: LedgerParticipant, amountPaise: Int64)] = []

        for (participant, net) in netBalances {
            if net < 0 {
                let debt = try CheckedPaiseMath.subtract(0, net, context: "debt magnitude")
                debtors.append((participant: participant, amountPaise: debt))
            } else if net > 0 {
                creditors.append((participant: participant, amountPaise: net))
            }
        }

        debtors.sort { lhs, rhs in
            if lhs.amountPaise != rhs.amountPaise {
                return lhs.amountPaise > rhs.amountPaise
            }
            return lhs.participant < rhs.participant
        }

        creditors.sort { lhs, rhs in
            if lhs.amountPaise != rhs.amountPaise {
                return lhs.amountPaise > rhs.amountPaise
            }
            return lhs.participant < rhs.participant
        }

        var transfers: [SettlementTransfer] = []
        var debtorIndex = 0
        var creditorIndex = 0

        while debtorIndex < debtors.count && creditorIndex < creditors.count {
            let debtor = debtors[debtorIndex]
            let creditor = creditors[creditorIndex]
            let transferAmount = min(debtor.amountPaise, creditor.amountPaise)

            if transferAmount > 0 {
                transfers.append(
                    SettlementTransfer(
                        fromParticipant: debtor.participant,
                        toParticipant: creditor.participant,
                        amountPaise: transferAmount
                    )
                )
            }

            let remainingDebt = try CheckedPaiseMath.subtract(
                debtor.amountPaise,
                transferAmount,
                context: "remaining debt"
            )
            let remainingCredit = try CheckedPaiseMath.subtract(
                creditor.amountPaise,
                transferAmount,
                context: "remaining credit"
            )

            if remainingDebt == 0 {
                debtorIndex += 1
            } else {
                debtors[debtorIndex].amountPaise = remainingDebt
            }

            if remainingCredit == 0 {
                creditorIndex += 1
            } else {
                creditors[creditorIndex].amountPaise = remainingCredit
            }
        }

        return transfers
    }
}
