import Foundation

/// Estimated cadence detected from recurring local expense observations.
public enum RecurringFrequency: String, Codable, Equatable, Hashable, Sendable {
    case weekly
    case monthly

    public var displayName: String {
        switch self {
        case .weekly: return "Weekly"
        case .monthly: return "Monthly"
        }
    }
}

/// Read-only candidate recurring expense pattern detected from active local transaction history.
/// Clearly labeled as a potential pattern; never modifies or fabricates SwiftData records.
public struct RecurringExpensePattern: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let displayTitle: String
    public let normalizedTitle: String
    public let category: ExpenseCategory
    public let frequency: RecurringFrequency
    public let typicalAmountPaise: Int64
    public let occurrenceCount: Int
    public let averageIntervalDays: Int
    public let lastObservedDate: Date
    public let nextEstimatedDate: Date?
    public let disclaimer: String
}

/// Deterministic, integer-paise recurring expense detector operating strictly on active
/// `ExpenseSnapshot` history (excluding voided and archived expenses).
///
/// ### Detection Rules
/// - Groups active spending items (`userShare > 0`) by `(category, normalizedTitle)`.
/// - Uses integer basis-point amount tolerance (`±15%` = `1_500` bps) around the cluster median
///   to avoid false positives from unrelated purchases with wildly varying amounts.
/// - **Weekly**: Requires at least `3` matching occurrences with `>= 70%` of consecutive gaps in `5...9` days.
/// - **Monthly**: Requires at least `2` matching occurrences with `>= 70%` of consecutive gaps in `26...35` days.
public enum RecurringExpenseDetector {

    public static let amountToleranceBasisPoints: Int64 = 1_500 // ±15%
    public static let minWeeklyObservations = 3
    public static let minMonthlyObservations = 2
    public static let weeklyGapRange = 5...9
    public static let monthlyGapRange = 26...35

    private struct NormalizedEntry {
        let id: UUID
        let originalTitle: String
        let normalizedTitle: String
        let category: ExpenseCategory
        let date: Date
        let userSharePaise: Int64
    }

    private struct BucketKey: Hashable {
        let category: ExpenseCategory
        let normalizedTitle: String
    }

    public static func detect(
        in expenses: [ExpenseSnapshot],
        calendar: Calendar = .current
    ) throws -> [RecurringExpensePattern] {
        var seenIDs = Set<UUID>()
        var grouped: [BucketKey: [NormalizedEntry]] = [:]

        for expense in expenses {
            guard seenIDs.insert(expense.id).inserted else { continue }
            guard !expense.isExcludedFromSpending else { continue }

            let userShare = try ExpenseValidator.validateActiveExpense(expense)
            guard userShare > 0 else { continue }

            let normalized = normalizeTitle(expense.title)
            guard normalized.count >= 2 else { continue }

            let key = BucketKey(category: expense.category, normalizedTitle: normalized)
            grouped[key, default: []].append(
                NormalizedEntry(
                    id: expense.id,
                    originalTitle: expense.title.trimmingCharacters(in: .whitespacesAndNewlines),
                    normalizedTitle: normalized,
                    category: expense.category,
                    date: expense.date,
                    userSharePaise: userShare
                )
            )
        }

        var patterns: [RecurringExpensePattern] = []

        for (key, entries) in grouped {
            guard entries.count >= minMonthlyObservations else { continue }

            // Sort chronologically ascending by calendar date.
            let sorted = entries.sorted { $0.date < $1.date }

            // Filter to observations within ±15% of median amount so a single unrelated purchase
            // does not pollute or force a false recurring match.
            let sortedAmounts = sorted.map(\.userSharePaise).sorted()
            let anchorMedian = sortedAmounts[sortedAmounts.count / 2]
            guard anchorMedian > 0 else { continue }

            let consistentEntries = try sorted.filter { entry in
                let diff = entry.userSharePaise >= anchorMedian
                    ? try CheckedPaiseMath.subtract(entry.userSharePaise, anchorMedian, context: "recurring amount diff")
                    : try CheckedPaiseMath.subtract(anchorMedian, entry.userSharePaise, context: "recurring amount diff")
                let lhs = try CheckedPaiseMath.multiply(diff, 10_000, context: "recurring tolerance lhs")
                let rhs = try CheckedPaiseMath.multiply(anchorMedian, amountToleranceBasisPoints, context: "recurring tolerance rhs")
                return lhs <= rhs
            }

            guard consistentEntries.count >= minMonthlyObservations else { continue }

            var gaps: [Int] = []
            gaps.reserveCapacity(consistentEntries.count - 1)
            for idx in 1..<consistentEntries.count {
                let d0 = calendar.startOfDay(for: consistentEntries[idx - 1].date)
                let d1 = calendar.startOfDay(for: consistentEntries[idx].date)
                let dayGap = calendar.dateComponents([.day], from: d0, to: d1).day ?? 0
                if dayGap > 0 {
                    gaps.append(dayGap)
                }
            }

            // Require at least as many positive day-separated intervals as `consistentEntries.count - 1`
            // so same-day duplicate coffees are rejected rather than counted as intervals.
            guard gaps.count == consistentEntries.count - 1, !gaps.isEmpty else { continue }

            let sortedGaps = gaps.sorted()
            let medianGap = sortedGaps[sortedGaps.count / 2]
            let avgGap = gaps.reduce(0, +) / gaps.count

            let weeklyHits = gaps.filter { weeklyGapRange.contains($0) }.count
            let monthlyHits = gaps.filter { monthlyGapRange.contains($0) }.count

            let detectedFrequency: RecurringFrequency?
            if consistentEntries.count >= minWeeklyObservations,
               weeklyGapRange.contains(medianGap),
               weeklyHits * 10 >= gaps.count * 7 {
                detectedFrequency = .weekly
            } else if consistentEntries.count >= minMonthlyObservations,
                      monthlyGapRange.contains(medianGap),
                      monthlyHits * 10 >= gaps.count * 7 {
                detectedFrequency = .monthly
            } else {
                detectedFrequency = nil
            }

            guard let frequency = detectedFrequency else { continue }

            let clusterAmounts = consistentEntries.map(\.userSharePaise).sorted()
            let typicalAmount = clusterAmounts[clusterAmounts.count / 2]
            guard let latest = consistentEntries.last else { continue }

            let nextEstimated: Date?
            switch frequency {
            case .weekly:
                nextEstimated = calendar.date(byAdding: .day, value: 7, to: latest.date)
            case .monthly:
                nextEstimated = calendar.date(byAdding: .month, value: 1, to: latest.date)
            }

            patterns.append(
                RecurringExpensePattern(
                    id: "\(key.category.rawValue)|\(key.normalizedTitle)|\(frequency.rawValue)",
                    displayTitle: latest.originalTitle,
                    normalizedTitle: key.normalizedTitle,
                    category: key.category,
                    frequency: frequency,
                    typicalAmountPaise: typicalAmount,
                    occurrenceCount: consistentEntries.count,
                    averageIntervalDays: avgGap,
                    lastObservedDate: latest.date,
                    nextEstimatedDate: nextEstimated,
                    disclaimer: "Potential recurring expense detected from past entries — review manually."
                )
            )
        }

        return patterns.sorted { lhs, rhs in
            if lhs.typicalAmountPaise != rhs.typicalAmountPaise {
                return lhs.typicalAmountPaise > rhs.typicalAmountPaise
            }
            return lhs.displayTitle < rhs.displayTitle
        }
    }

    /// Normalizes a transaction title into a stable canonical token string by lowercasing,
    /// stripping punctuation and trailing invoice/month indices (e.g. `"#12"`, `"(Apr)"`),
    /// and collapsing spaces.
    public static func normalizeTitle(_ rawTitle: String) -> String {
        let lower = rawTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()

        // Strip trailing `#digits` or standalone receipt numbers without stripping core brand names.
        var words = lower
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        while let last = words.last, words.count > 1, last.allSatisfy(\.isNumber) {
            words.removeLast()
        }

        return words.joined(separator: " ")
    }
}
