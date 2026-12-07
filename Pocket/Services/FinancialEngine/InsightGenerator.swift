import Foundation

/// Deterministic, offline financial insight generator.
/// Produces grounded insights strictly from `SpendingReport`, `BudgetSummary`,
/// and `TrueSpendSummary` outputs—never inventing numbers or calling external services.
///
/// ### Deterministic Thresholds
/// - **High spending day (`highSpendingDay`)**: Emitted when a period has at least 3 active
///   spending days and the highest-spending day is at least `200%` (`2x`) the average active day.
/// - **Consistently under budget (`consistentlyUnderBudget`)**: Emitted for `.healthy` budgets
///   with `daysElapsed >= 3`, `spentPaise > 0`, and utilization `<= 80%` of elapsed time pace.
/// - **Insufficient history (`insufficientHistory`)**: Emitted only when current-period spend exists
///   (`transactionCount > 0`) without a positive prior-period baseline (`previousReport == nil` or `0`),
///   preventing misleading zero-denominator percentages.
public enum InsightGenerator {

    /// Minimum active spending days required before flagging an outlier high-spending day.
    public static let minActiveDaysForSpike = 3
    /// Minimum multiplier over active-day average (`2` = 200%) for a high-spending-day alert.
    public static let highSpendingDayMultiplier: Int64 = 2
    /// Maximum utilization-to-elapsed-time ratio in percent (`80%`) for positive under-budget insight.
    public static let consistentlyUnderBudgetMaxPacePercent: Int64 = 80

    /// Generates ranked, deduplicated, deterministic `SpendingInsight` items.
    public static func generate(
        currentReport: SpendingReport,
        previousReport: SpendingReport? = nil,
        budgetSummaries: [BudgetSummary] = [],
        trueSpendSummary: TrueSpendSummary? = nil
    ) throws -> [SpendingInsight] {
        var insights: [SpendingInsight] = []

        // 1. Period-over-period TrueSpend comparison (or explicit insufficient-history notice).
        if let previousReport, previousReport.totalTrueSpendPaise > 0 {
            let delta = try CheckedPaiseMath.subtract(
                currentReport.totalTrueSpendPaise,
                previousReport.totalTrueSpendPaise,
                context: "insight period delta"
            )
            if delta != 0 {
                let absDelta = delta < 0 ? try CheckedPaiseMath.subtract(0, delta, context: "abs delta") : delta
                let scaled = try CheckedPaiseMath.multiply(absDelta, 10_000, context: "insight delta pct")
                let pctBasisPoints = scaled / previousReport.totalTrueSpendPaise
                let wholePct = pctBasisPoints / 100

                let increased = delta > 0
                let directionWord = increased ? "increased" : "decreased"
                let formattedDelta = CurrencyFormatter.format(absDelta, trimZeroPaise: true)
                let titlePercentText = pctBasisPoints < 100 ? "less than 1%" : "\(wholePct)%"
                let bodyPercentText = pctBasisPoints < 100 ? "less than 1%" : "\(wholePct)%"

                insights.append(
                    SpendingInsight(
                        id: "spending-trend-\(currentReport.period.kind.rawValue)",
                        kind: .spendingTrend,
                        severity: increased ? .warning : .positive,
                        title: increased ? "Spending up \(titlePercentText)" : "Spending down \(titlePercentText)",
                        explanation: "Your TrueSpend \(directionWord) by \(formattedDelta) (\(bodyPercentText)) compared with the previous \(currentReport.period.kind.rawValue).",
                        amountPaise: absDelta,
                        percentageBasisPoints: pctBasisPoints,
                        calculationBasis: "Current TrueSpend (\(CurrencyFormatter.format(currentReport.totalTrueSpendPaise))) vs. previous TrueSpend (\(CurrencyFormatter.format(previousReport.totalTrueSpendPaise))).",
                        suggestedAction: increased
                            ? "Review your top categories to spot optional purchases you can trim this \(currentReport.period.kind.rawValue)."
                            : "Keeping TrueSpend below your previous baseline frees up room toward your savings goals."
                    )
                )
            }
        } else if currentReport.transactionCount > 0 {
            insights.append(
                SpendingInsight(
                    id: "insufficient-history-\(currentReport.period.kind.rawValue)",
                    kind: .insufficientHistory,
                    severity: .informational,
                    title: "Building comparison baseline",
                    explanation: "Previous \(currentReport.period.kind.rawValue) has ₹0 recorded spending, so percentage trend comparisons are paused until enough history exists.",
                    amountPaise: currentReport.totalTrueSpendPaise,
                    percentageBasisPoints: nil,
                    calculationBasis: "Current period has \(currentReport.transactionCount) transaction(s); previous period baseline is ₹0.00.",
                    suggestedAction: "Continue logging expenses across consecutive periods to unlock trend percentages."
                )
            )
        }

        // 2. Highest spending category.
        if let topCategory = currentReport.categoryTotals.first, topCategory.trueSpendPaise > 0 {
            let wholeShare = topCategory.shareBasisPoints / 100
            let formattedAmount = CurrencyFormatter.format(topCategory.trueSpendPaise, trimZeroPaise: true)

            insights.append(
                SpendingInsight(
                    id: "top-category-\(topCategory.category.rawValue)",
                    kind: .topCategory,
                    severity: .informational,
                    title: "\(topCategory.category.displayName) leads spending",
                    explanation: "\(topCategory.category.displayName) is your highest spending category at \(formattedAmount) (\(wholeShare)% of TrueSpend).",
                    amountPaise: topCategory.trueSpendPaise,
                    percentageBasisPoints: topCategory.shareBasisPoints,
                    calculationBasis: "Category TrueSpend (\(formattedAmount)) divided by total TrueSpend (\(CurrencyFormatter.format(currentReport.totalTrueSpendPaise))).",
                    suggestedAction: "Consider setting a \(topCategory.category.displayName) category budget if you want tighter guardrails."
                )
            )
        }

        // 3. Unusually high single spending day (requires >= 3 active spending days and >= 2x active-day mean).
        let activeDays = currentReport.dailyBuckets.filter { $0.trueSpendPaise > 0 }
        if activeDays.count >= minActiveDaysForSpike, let highestDay = currentReport.highestSpendingDay {
            let activeMeanPaise = currentReport.totalTrueSpendPaise / Int64(activeDays.count)
            let spikeThreshold = try CheckedPaiseMath.multiply(
                activeMeanPaise,
                highSpendingDayMultiplier,
                context: "high spending day threshold"
            )
            if activeMeanPaise > 0 && highestDay.trueSpendPaise >= spikeThreshold {
                let dayLabel = highestDay.period.displayTitle()
                let spikeText = CurrencyFormatter.format(highestDay.trueSpendPaise, trimZeroPaise: true)
                let meanText = CurrencyFormatter.format(activeMeanPaise, trimZeroPaise: true)

                insights.append(
                    SpendingInsight(
                        id: "high-spending-day-\(Int64(highestDay.period.startDate.timeIntervalSince1970))",
                        kind: .highSpendingDay,
                        severity: .warning,
                        title: "High spending on \(dayLabel)",
                        explanation: "You spent \(spikeText) on \(dayLabel), more than twice your active-day average of \(meanText).",
                        amountPaise: highestDay.trueSpendPaise,
                        percentageBasisPoints: nil,
                        calculationBasis: "Single-day TrueSpend (\(spikeText)) >= 2x average across \(activeDays.count) active spending days (\(meanText)).",
                        suggestedAction: "Check that day's items to confirm whether the spike was a planned one-off or recurring purchase."
                    )
                )
            }
        }

        // 4. Budget status, pace warnings, and consistently under-budget check.
        for summary in budgetSummaries {
            let label = summary.category?.displayName ?? "\(summary.period.displayName) overall"
            let wholePct = summary.percentageUsedBasisPoints / 100

            switch summary.status {
            case .exceeded:
                let overText = CurrencyFormatter.format(summary.overspentPaise, trimZeroPaise: true)
                insights.append(
                    SpendingInsight(
                        id: "budget-exceeded-\(summary.budgetID.uuidString)",
                        kind: .budgetExceeded,
                        severity: .alert,
                        title: "\(label) budget exceeded",
                        explanation: "You are at \(wholePct)% of your \(label) budget, over by \(overText).",
                        amountPaise: summary.overspentPaise,
                        percentageBasisPoints: summary.percentageUsedBasisPoints,
                        calculationBasis: "TrueSpend (\(CurrencyFormatter.format(summary.spentPaise))) vs. budget limit (\(CurrencyFormatter.format(summary.limitPaise))).",
                        suggestedAction: "Pause non-essential \(label.lowercased()) purchases until the next period starts."
                    )
                )

            case .approaching:
                let remText = CurrencyFormatter.format(summary.remainingPaise, trimZeroPaise: true)
                insights.append(
                    SpendingInsight(
                        id: "budget-approaching-\(summary.budgetID.uuidString)",
                        kind: .budgetApproaching,
                        severity: .warning,
                        title: "\(label) budget nearing limit",
                        explanation: "You have used \(wholePct)% of your \(label) budget with \(remText) remaining.",
                        amountPaise: summary.remainingPaise,
                        percentageBasisPoints: summary.percentageUsedBasisPoints,
                        calculationBasis: "TrueSpend (\(CurrencyFormatter.format(summary.spentPaise))) is at least 75% of limit (\(CurrencyFormatter.format(summary.limitPaise))).",
                        suggestedAction: "Follow your remaining Safe-to-Spend daily estimate to stay within this limit."
                    )
                )

            case .healthy:
                if summary.limitPaise > 0,
                   summary.spentPaise > 0,
                   summary.daysElapsed >= 3,
                   summary.totalDays > 0 {
                    // Compare spent/limit <= 80% of daysElapsed/totalDays using cross-multiplication.
                    let lhs = try CheckedPaiseMath.multiply(
                        try CheckedPaiseMath.multiply(summary.spentPaise, Int64(summary.totalDays), context: "under budget lhs"),
                        100,
                        context: "under budget pct"
                    )
                    let rhs = try CheckedPaiseMath.multiply(
                        try CheckedPaiseMath.multiply(summary.limitPaise, Int64(summary.daysElapsed), context: "under budget rhs"),
                        consistentlyUnderBudgetMaxPacePercent,
                        context: "under budget pace"
                    )
                    if lhs <= rhs {
                        let remText = CurrencyFormatter.format(summary.remainingPaise, trimZeroPaise: true)
                        insights.append(
                            SpendingInsight(
                                id: "under-budget-\(summary.budgetID.uuidString)",
                                kind: .consistentlyUnderBudget,
                                severity: .positive,
                                title: "Well within \(label) budget",
                                explanation: "Your \(label) spending (\(wholePct)%) is pacing comfortably below budget with \(remText) remaining.",
                                amountPaise: summary.remainingPaise,
                                percentageBasisPoints: summary.percentageUsedBasisPoints,
                                calculationBasis: "Elapsed utilization (\(wholePct)% over \(summary.daysElapsed)/\(summary.totalDays) days) <= 80% of linear time pace.",
                                suggestedAction: "Keep your current daily rhythm—your unspent buffer carries cushion through the rest of the period."
                            )
                        )
                    }
                }
            }

            if summary.status != .exceeded,
               summary.daysRemaining > 0,
               summary.spentPaise > 0,
               summary.recommendedDailyAllowancePaise > 0,
               summary.averageDailySpendingPaise > summary.recommendedDailyAllowancePaise {
                let avgText = CurrencyFormatter.format(summary.averageDailySpendingPaise, trimZeroPaise: true)
                let allowanceText = CurrencyFormatter.format(summary.recommendedDailyAllowancePaise, trimZeroPaise: true)
                insights.append(
                    SpendingInsight(
                        id: "budget-pace-\(summary.budgetID.uuidString)",
                        kind: .dailyPaceWarning,
                        severity: .warning,
                        title: "Daily pace above allowance",
                        explanation: "Your average daily spending (\(avgText)/day) is above your recommended allowance (\(allowanceText)/day) for \(label).",
                        amountPaise: summary.averageDailySpendingPaise,
                        percentageBasisPoints: nil,
                        calculationBasis: "Average daily spend over \(summary.daysElapsed) elapsed day(s) vs. remaining budget over \(summary.daysRemaining) remaining day(s).",
                        suggestedAction: "Aim below \(allowanceText)/day over the next \(summary.daysRemaining) day(s) to finish inside your limit."
                    )
                )
            }
        }

        // 5. Outstanding receivables from friends.
        if let trueSpendSummary, trueSpendSummary.totalReceivablesPaise > 0 {
            let recText = CurrencyFormatter.format(trueSpendSummary.totalReceivablesPaise, trimZeroPaise: true)
            insights.append(
                SpendingInsight(
                    id: "outstanding-receivables",
                    kind: .outstandingReceivables,
                    severity: .informational,
                    title: "\(recText) owed to you",
                    explanation: "You have \(recText) in outstanding receivables from shared expenses.",
                    amountPaise: trueSpendSummary.totalReceivablesPaise,
                    percentageBasisPoints: nil,
                    calculationBasis: "Sum of positive net friend balances across shared expenses minus confirmed settlements.",
                    suggestedAction: "Open Groups or set a local payment reminder to follow up on open receivables."
                )
            )
        }

        // 6. Fronted cash vs. TrueSpend gap.
        if currentReport.frontedForOthersPaise > 0 {
            let frontedText = CurrencyFormatter.format(currentReport.frontedForOthersPaise, trimZeroPaise: true)
            let trueSpendText = CurrencyFormatter.format(currentReport.totalTrueSpendPaise, trimZeroPaise: true)
            insights.append(
                SpendingInsight(
                    id: "fronted-cash-gap",
                    kind: .frontedCashGap,
                    severity: .positive,
                    title: "\(frontedText) excluded from TrueSpend",
                    explanation: "TrueSpend is \(trueSpendText); \(frontedText) you paid for friends on shared bills is excluded from your personal spending.",
                    amountPaise: currentReport.frontedForOthersPaise,
                    percentageBasisPoints: nil,
                    calculationBasis: "Cash paid by user on shared bills minus user's personal split shares."
                )
            )
        }

        // Deterministic deduplication by stable `id`.
        var seenIDs = Set<String>()
        return insights.filter { seenIDs.insert($0.id).inserted }
    }
}
