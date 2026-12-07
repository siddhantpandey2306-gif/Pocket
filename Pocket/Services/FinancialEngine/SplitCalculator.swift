import Foundation

/// Pure Swift integer-paise bill splitting calculator.
///
/// Guarantees that every valid split preserves `sum(sharePaise) == totalPaise`
/// without losing or fabricating a single paisa, using deterministic remainder
/// distribution and overflow-checked `Int64` arithmetic.
public enum SplitCalculator {

    /// Standard basis-point total representing `100.00%` (`10_000` bps).
    public static let fullBasisPoints: Int = 10_000

    // MARK: - 1. Equal Splitting

    /// Splits `totalPaise` equally across `participants`.
    ///
    /// Remainder paise (`totalPaise % count`) are distributed deterministically:
    /// 1 extra paisa goes to each of the first `remainder` participants in the
    /// supplied array order (e.g., ₹100 / 3 -> ₹33.34, ₹33.33, ₹33.33).
    public static func splitEqually(
        totalPaise: Int64,
        participants: [LedgerParticipant]
    ) throws -> [SplitAllocation] {
        try validateParticipants(participants)
        guard totalPaise >= 0 else {
            throw FinancialEngineError.invalidTotalAmount(totalPaise)
        }

        let count = Int64(participants.count)
        let baseShare = totalPaise / count
        let remainder = totalPaise % count

        return try participants.enumerated().map { index, participant in
            let extraPaisa: Int64 = Int64(index) < remainder ? 1 : 0
            let share = try CheckedPaiseMath.add(baseShare, extraPaisa, context: "equal split remainder")
            return SplitAllocation(participant: participant, sharePaise: share, basisPoints: nil)
        }
    }

    // MARK: - 2. Custom Amount Splitting

    /// Validates and normalizes custom exact-paise allocations so their sum equals `totalPaise`.
    public static func splitCustomAmounts(
        totalPaise: Int64,
        allocations: [(participant: LedgerParticipant, amountPaise: Int64)]
    ) throws -> [SplitAllocation] {
        try validateParticipants(allocations.map(\.participant))
        guard totalPaise >= 0 else {
            throw FinancialEngineError.invalidTotalAmount(totalPaise)
        }

        var sum: Int64 = 0
        var results: [SplitAllocation] = []
        results.reserveCapacity(allocations.count)

        for entry in allocations {
            guard entry.amountPaise >= 0 else {
                throw FinancialEngineError.negativeShareAmount(entry.amountPaise)
            }
            sum = try CheckedPaiseMath.add(sum, entry.amountPaise, context: "custom split sum")
            results.append(
                SplitAllocation(
                    participant: entry.participant,
                    sharePaise: entry.amountPaise,
                    basisPoints: nil
                )
            )
        }

        guard sum == totalPaise else {
            throw FinancialEngineError.splitTotalMismatch(expectedPaise: totalPaise, actualPaise: sum)
        }

        return results
    }

    // MARK: - 3. Percentage Splitting (Basis Points)

    /// Splits `totalPaise` by integer basis points (`10_000 = 100.00%`).
    ///
    /// Uses integer floor `(totalPaise * bps) / 10_000` and distributes leftover
    /// remainder paise via the deterministic largest-remainder method (tie-breaking
    /// by original participant index ascending) so `sum(shares) == totalPaise`.
    public static func splitByPercentageBasisPoints(
        totalPaise: Int64,
        allocations: [(participant: LedgerParticipant, basisPoints: Int)]
    ) throws -> [SplitAllocation] {
        try validateParticipants(allocations.map(\.participant))
        guard totalPaise >= 0 else {
            throw FinancialEngineError.invalidTotalAmount(totalPaise)
        }

        var totalBps = 0
        for entry in allocations {
            guard entry.basisPoints >= 0 else {
                throw FinancialEngineError.negativeBasisPoints(entry.basisPoints)
            }
            let (nextBps, overflow) = totalBps.addingReportingOverflow(entry.basisPoints)
            if overflow {
                throw FinancialEngineError.integerOverflow(operation: "basis points sum")
            }
            totalBps = nextBps
        }

        guard totalBps == fullBasisPoints else {
            throw FinancialEngineError.invalidBasisPointsTotal(actualBasisPoints: totalBps)
        }

        let weights = allocations.map { (participant: $0.participant, weight: Int64($0.basisPoints)) }
        let weightedShares = try distributeByIntegerWeights(
            totalPaise: totalPaise,
            weights: weights,
            context: "percentage split"
        )

        return zip(allocations, weightedShares).map { allocation, result in
            SplitAllocation(
                participant: result.participant,
                sharePaise: result.sharePaise,
                basisPoints: allocation.basisPoints
            )
        }
    }

    // MARK: - 4. Exact Share-Based (Weight) Splitting

    /// Splits `totalPaise` proportionally according to non-negative integer share weights
    /// (e.g., `2 : 1 : 1` portions), distributing remainders deterministically so
    /// `sum(shares) == totalPaise` holds strictly.
    public static func splitByExactShares(
        totalPaise: Int64,
        shares: [(participant: LedgerParticipant, weight: Int64)]
    ) throws -> [SplitAllocation] {
        try validateParticipants(shares.map(\.participant))
        guard totalPaise >= 0 else {
            throw FinancialEngineError.invalidTotalAmount(totalPaise)
        }

        for entry in shares where entry.weight < 0 {
            throw FinancialEngineError.invalidShareWeight(entry.weight)
        }

        return try distributeByIntegerWeights(
            totalPaise: totalPaise,
            weights: shares,
            context: "weight-based split"
        )
    }

    // MARK: - Private Helpers

    private static func validateParticipants(_ participants: [LedgerParticipant]) throws {
        guard !participants.isEmpty else {
            throw FinancialEngineError.emptyParticipants
        }
        var seen = Set<LedgerParticipant>()
        for participant in participants {
            if !seen.insert(participant).inserted {
                throw FinancialEngineError.duplicateParticipant(participant)
            }
        }
    }

    /// Distributes `totalPaise` proportionally across integer weights using pure integer
    /// division and largest-remainder allocation (tie-broken by original index ascending).
    private static func distributeByIntegerWeights(
        totalPaise: Int64,
        weights: [(participant: LedgerParticipant, weight: Int64)],
        context: String
    ) throws -> [SplitAllocation] {
        let totalWeight = try CheckedPaiseMath.sum(weights.map(\.weight), context: "\(context) weight sum")
        guard totalWeight > 0 else {
            throw FinancialEngineError.zeroTotalShareWeight
        }

        var baseShares = Array(repeating: Int64(0), count: weights.count)
        var remainders: [(index: Int, remainder: Int64)] = []
        remainders.reserveCapacity(weights.count)

        var allocatedBaseSum: Int64 = 0

        for (index, entry) in weights.enumerated() {
            let numerator = try CheckedPaiseMath.multiply(
                totalPaise,
                entry.weight,
                context: "\(context) numerator"
            )
            let base = numerator / totalWeight
            let rem = numerator % totalWeight

            baseShares[index] = base
            allocatedBaseSum = try CheckedPaiseMath.add(allocatedBaseSum, base, context: "\(context) base sum")
            remainders.append((index: index, remainder: rem))
        }

        let leftoverPaise = try CheckedPaiseMath.subtract(
            totalPaise,
            allocatedBaseSum,
            context: "\(context) leftover paise"
        )

        // Sort descending by remainder, then ascending by participant index for determinism.
        let sortedForRemainder = remainders.sorted { lhs, rhs in
            if lhs.remainder != rhs.remainder {
                return lhs.remainder > rhs.remainder
            }
            return lhs.index < rhs.index
        }

        for rank in 0..<Int(leftoverPaise) {
            let targetIndex = sortedForRemainder[rank].index
            baseShares[targetIndex] = try CheckedPaiseMath.add(
                baseShares[targetIndex],
                1,
                context: "\(context) remainder allocation"
            )
        }

        return weights.enumerated().map { index, entry in
            SplitAllocation(
                participant: entry.participant,
                sharePaise: baseShares[index],
                basisPoints: nil
            )
        }
    }
}
