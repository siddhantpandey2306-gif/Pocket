import Foundation
import Observation
import SwiftData

/// Supported time windows for the Insights dashboard.
public enum InsightsPeriodOption: String, CaseIterable, Identifiable, Sendable {
    case week = "Week"
    case month = "Month"
    case custom = "Custom"

    public var id: String { rawValue }
}

/// Immutable chart point holding validated `Int64` paise series for current vs. prior period.
public struct SpendingTrendPoint: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let date: Date
    public let rangeEndDate: Date
    public let dayCount: Int
    public let isPartialInterval: Bool
    public let intervalDescription: String
    public let previousIntervalDescription: String?
    public let currentTrueSpendPaise: Int64
    /// `nil` when no matching calendar interval/day exists in the previous period (e.g., Day 31 vs. a 30-day month).
    public let previousTrueSpendPaise: Int64?
    public let transactionCount: Int
}

/// Safe-to-Spend estimate strictly backed by an active overall (`category == nil`) budget.
public struct SafeToSpendForecast: Equatable, Sendable {
    public let budgetID: UUID
    public let period: BudgetPeriod
    public let periodTitle: String
    public let limitPaise: Int64
    public let spentPaise: Int64
    /// Signed remaining (`limitPaise - spentPaise`). UI renders overspend separately via `overspentPaise`.
    public let remainingPaise: Int64
    public let overspentPaise: Int64
    public let daysElapsed: Int
    public let daysRemaining: Int
    public let totalDays: Int
    public let isFinalDay: Bool
    /// Non-negative daily allowance estimate (`0` when budget is already exceeded).
    public let recommendedDailyAllowancePaise: Int64
    public let averageDailySpendingPaise: Int64
    public let status: BudgetHealthStatus
    public let isExceedingPace: Bool
}

/// Category intelligence row combining current share, period-over-period delta,
/// unusual-increase flag, and optional category budget utilization.
public struct CategoryIntelligenceItem: Identifiable, Equatable, Sendable {
    public let category: ExpenseCategory
    public let trueSpendPaise: Int64
    public let shareBasisPoints: Int64
    public let transactionCount: Int
    public let previousTrueSpendPaise: Int64
    public let deltaPaise: Int64
    /// `nil` when `previousTrueSpendPaise == 0` so zero-denominator percentages are never fabricated.
    public let changeBasisPoints: Int64?
    public let isUnusualIncrease: Bool
    public let budgetSummary: BudgetSummary?

    public var id: String { category.rawValue }
}

/// Highlights distilled strictly from active period transactions.
public struct SpendingHighlightsState: Equatable, Sendable {
    public let highestSpendingDay: PeriodSpendingBucket?
    public let averageDailySpendingPaise: Int64
    public let largestExpenseTitle: String?
    public let largestExpenseSharePaise: Int64
    public let largestExpenseCategory: ExpenseCategory?
    public let largestExpenseIsShared: Bool
    public let mostFrequentCategory: ExpenseCategory?
    public let mostFrequentCategoryCount: Int
}

/// Complete period spending summary for the Insights hero card.
public struct InsightsSummaryState: Equatable, Sendable {
    public let trueSpendPaise: Int64
    public let personalExpensePaise: Int64
    public let sharedUserSharePaise: Int64
    public let cashPaidPaise: Int64
    public let previousTrueSpendPaise: Int64
    public let periodChange: PeriodSpendingChange?
}

/// Unified immutable presentation state rendered by `InsightsView`.
public struct InsightsScreenState: Equatable, Sendable {
    public let activePeriod: DatePeriod
    public let previousPeriod: DatePeriod
    public let hasActiveTransactionsInPeriod: Bool
    public let hasAnyHistoricalTransactions: Bool
    public let summary: InsightsSummaryState
    public let trendPoints: [SpendingTrendPoint]
    public let usesWeeklyChartBuckets: Bool
    public let isPreviousOverlayAligned: Bool
    public let previousOverlayUnavailableReason: String?
    public let safeToSpend: SafeToSpendForecast?
    public let safeToSpendEmptyReason: String
    public let categories: [CategoryIntelligenceItem]
    public let topThreeCategories: [CategoryIntelligenceItem]
    public let unusualIncreaseCategories: [CategoryIntelligenceItem]
    public let highlights: SpendingHighlightsState
    public let insights: [SpendingInsight]
    public let recurringPatterns: [RecurringExpensePattern]
}

/// Coordinates SwiftData reads and `FinancialEngine` calculators (`ReportAggregator`,
/// `TrueSpendCalculator`, `BudgetEvaluator`, `InsightGenerator`, `RecurringExpenseDetector`)
/// for the Insights & Financial Intelligence screen.
@MainActor
@Observable
public final class InsightsViewModel {

    /// Category jump threshold (`>= 50%` = `5_000` bps increase AND delta >= ₹100 = `10_000` paise).
    public static let unusualCategoryIncreaseBps: Int64 = 5_000
    public static let unusualCategoryMinDeltaPaise: Int64 = 10_000

    public var selectedPeriod: InsightsPeriodOption = .month
    public var customStartDate: Date
    public var customEndDate: Date

    public private(set) var state: InsightsScreenState
    public private(set) var errorMessage: String?

    private var cachedExpenses: [ExpenseSnapshot] = []
    private var cachedSettlements: [SettlementSnapshot] = []
    private var cachedBudgets: [BudgetSnapshot] = []
    private var lastReferenceDate: Date
    private var calendar: Calendar

    private static let shortDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("d MMM")
        return formatter
    }()

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("EEE")
        return formatter
    }()

    public init(
        selectedPeriod: InsightsPeriodOption = .month,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.selectedPeriod = selectedPeriod
        self.lastReferenceDate = referenceDate
        self.calendar = calendar
        let initialMonth = DatePeriod.month(containing: referenceDate, calendar: calendar)
        self.customStartDate = initialMonth.startDate
        self.customEndDate = initialMonth.inclusiveEndDate(calendar: calendar)
        self.state = Self.makeEmptyState(
            period: initialMonth,
            previous: initialMonth.previous(calendar: calendar),
            selectedOption: selectedPeriod
        )
    }

    // MARK: - Refresh & Filtering

    public func refresh(using modelContext: ModelContext, asOf referenceDate: Date = Date()) {
        lastReferenceDate = referenceDate
        do {
            let expenses = try modelContext.fetch(
                FetchDescriptor<Expense>(sortBy: [SortDescriptor(\Expense.date, order: .reverse)])
            )
            let settlements = try modelContext.fetch(
                FetchDescriptor<Settlement>(sortBy: [SortDescriptor(\Settlement.date, order: .reverse)])
            )
            let budgets = try modelContext.fetch(
                FetchDescriptor<Budget>(sortBy: [SortDescriptor(\Budget.createdAt, order: .forward)])
            )

            apply(
                expenses: expenses.map(HomeViewModel.mapExpenseSnapshot),
                settlements: settlements.map(HomeViewModel.mapSettlementSnapshot),
                budgets: budgets.map(HomeViewModel.mapBudgetSnapshot),
                asOf: referenceDate
            )
        } catch {
            errorMessage = "Unable to load insights from your local store."
        }
    }

    public func selectPeriod(_ option: InsightsPeriodOption, asOf referenceDate: Date? = nil) {
        selectedPeriod = option
        apply(
            expenses: cachedExpenses,
            settlements: cachedSettlements,
            budgets: cachedBudgets,
            asOf: referenceDate ?? lastReferenceDate
        )
    }

    public func recomputeCustomRange(asOf referenceDate: Date? = nil) {
        apply(
            expenses: cachedExpenses,
            settlements: cachedSettlements,
            budgets: cachedBudgets,
            asOf: referenceDate ?? lastReferenceDate
        )
    }

    public func updateCalendar(_ newCalendar: Calendar) {
        guard calendar != newCalendar else { return }
        calendar = newCalendar
        apply(
            expenses: cachedExpenses,
            settlements: cachedSettlements,
            budgets: cachedBudgets,
            asOf: lastReferenceDate
        )
    }

    /// Pure deterministic calculation pipeline suitable for direct XCTest verification.
    public func apply(
        expenses: [ExpenseSnapshot],
        settlements: [SettlementSnapshot] = [],
        budgets: [BudgetSnapshot] = [],
        asOf referenceDate: Date = Date()
    ) {
        lastReferenceDate = referenceDate
        cachedExpenses = expenses
        cachedSettlements = settlements
        cachedBudgets = budgets

        let activePeriod = resolvePeriod(asOf: referenceDate)
        let previousPeriod = activePeriod.previous(calendar: calendar)

        do {
            let currentTrueSpend = try TrueSpendCalculator.calculate(
                expenses: expenses,
                settlements: settlements,
                in: activePeriod
            )
            let currentReport = try ReportAggregator.generate(
                expenses: expenses,
                for: activePeriod,
                calendar: calendar
            )
            let previousReport = try ReportAggregator.generate(
                expenses: expenses,
                for: previousPeriod,
                calendar: calendar
            )

            let periodChange = try Self.computePeriodChange(
                currentPaise: currentReport.totalTrueSpendPaise,
                previousPaise: previousReport.totalTrueSpendPaise,
                periodKind: activePeriod.kind
            )

            let summary = InsightsSummaryState(
                trueSpendPaise: currentTrueSpend.trueSpendPaise,
                personalExpensePaise: currentTrueSpend.personalExpensePaise,
                sharedUserSharePaise: currentTrueSpend.sharedUserSharePaise,
                cashPaidPaise: currentTrueSpend.cashPaidByUserPaise,
                previousTrueSpendPaise: previousReport.totalTrueSpendPaise,
                periodChange: periodChange
            )

            let totalPeriodDays = activePeriod.totalDays(calendar: calendar)
            let useWeekly = activePeriod.kind == .custom && totalPeriodDays > 35
            let trendResult = try buildTrendPoints(
                currentReport: currentReport,
                previousReport: previousReport,
                activePeriod: activePeriod,
                previousPeriod: previousPeriod,
                useWeeklyBuckets: useWeekly
            )

            let activeBudgetSummaries = try evaluateRelevantBudgets(
                budgets: budgets,
                expenses: expenses,
                activePeriod: activePeriod,
                asOf: referenceDate
            )
            let (forecast, forecastEmptyReason) = buildSafeToSpend(
                budgetSummaries: activeBudgetSummaries,
                selectedOption: selectedPeriod,
                activePeriod: activePeriod
            )

            let categoryItems = try buildCategoryIntelligence(
                currentReport: currentReport,
                previousReport: previousReport,
                budgetSummaries: activeBudgetSummaries
            )
            let topThree = Array(categoryItems.prefix(3))
            let unusualCategories = categoryItems.filter(\.isUnusualIncrease)

            let highlights = try buildHighlights(
                expenses: expenses,
                currentReport: currentReport,
                categoryItems: categoryItems,
                in: activePeriod
            )

            let generatedInsights = try InsightGenerator.generate(
                currentReport: currentReport,
                previousReport: previousReport,
                budgetSummaries: activeBudgetSummaries,
                trueSpendSummary: currentTrueSpend
            )

            let recurring = try RecurringExpenseDetector.detect(in: expenses, calendar: calendar)

            let hasHistoricalActiveExpenses = expenses.contains { !$0.isExcludedFromSpending }

            state = InsightsScreenState(
                activePeriod: activePeriod,
                previousPeriod: previousPeriod,
                hasActiveTransactionsInPeriod: currentReport.transactionCount > 0,
                hasAnyHistoricalTransactions: hasHistoricalActiveExpenses,
                summary: summary,
                trendPoints: trendResult.points,
                usesWeeklyChartBuckets: useWeekly,
                isPreviousOverlayAligned: trendResult.isPreviousAligned,
                previousOverlayUnavailableReason: trendResult.unalignedReason,
                safeToSpend: forecast,
                safeToSpendEmptyReason: forecastEmptyReason,
                categories: categoryItems,
                topThreeCategories: topThree,
                unusualIncreaseCategories: unusualCategories,
                highlights: highlights,
                insights: generatedInsights,
                recurringPatterns: recurring
            )
            errorMessage = nil
        } catch {
            state = Self.makeEmptyState(
                period: activePeriod,
                previous: previousPeriod,
                selectedOption: selectedPeriod
            )
            errorMessage = "Some spending insights could not be calculated."
        }
    }

    // MARK: - Private Computation Builders

    private func resolvePeriod(asOf referenceDate: Date) -> DatePeriod {
        switch selectedPeriod {
        case .week:
            return DatePeriod.week(containing: referenceDate, calendar: calendar)
        case .month:
            return DatePeriod.month(containing: referenceDate, calendar: calendar)
        case .custom:
            return DatePeriod.custom(from: customStartDate, to: customEndDate, calendar: calendar)
        }
    }

    private func evaluateRelevantBudgets(
        budgets: [BudgetSnapshot],
        expenses: [ExpenseSnapshot],
        activePeriod: DatePeriod,
        asOf referenceDate: Date
    ) throws -> [BudgetSummary] {
        guard let matchingBudgetPeriod = matchingBudgetPeriod(for: selectedPeriod) else {
            return []
        }

        return try budgets
            .filter { $0.isActive && $0.period == matchingBudgetPeriod }
            .map { budget in
                try BudgetEvaluator.evaluate(
                    budget: budget,
                    expenses: expenses,
                    asOf: referenceDate,
                    periodOverride: activePeriod,
                    calendar: calendar
                )
            }
    }

    private func matchingBudgetPeriod(for option: InsightsPeriodOption) -> BudgetPeriod? {
        switch option {
        case .week: return .weekly
        case .month: return .monthly
        case .custom: return nil
        }
    }

    private func buildSafeToSpend(
        budgetSummaries: [BudgetSummary],
        selectedOption: InsightsPeriodOption,
        activePeriod: DatePeriod
    ) -> (SafeToSpendForecast?, String) {
        guard let targetBudgetPeriod = matchingBudgetPeriod(for: selectedOption) else {
            return (
                nil,
                "Switch to Week or Month to view an estimated daily Safe-to-Spend allowance."
            )
        }

        // Strictly require an active overall budget (`category == nil`).
        // Never silently substitute a category-specific budget.
        guard let overallSummary = budgetSummaries.first(where: { $0.category == nil && $0.period == targetBudgetPeriod }) else {
            return (
                nil,
                "Create an active \(targetBudgetPeriod.displayName.lowercased()) overall budget to see your daily Safe-to-Spend estimate. Category budgets are not substituted as an overall limit."
            )
        }

        let isExceedingPace = overallSummary.status != .exceeded
            && overallSummary.daysRemaining > 0
            && overallSummary.spentPaise > 0
            && overallSummary.averageDailySpendingPaise > overallSummary.recommendedDailyAllowancePaise

        let forecast = SafeToSpendForecast(
            budgetID: overallSummary.budgetID,
            period: overallSummary.period,
            periodTitle: activePeriod.displayTitle(calendar: calendar),
            limitPaise: overallSummary.limitPaise,
            spentPaise: overallSummary.spentPaise,
            remainingPaise: overallSummary.remainingPaise,
            overspentPaise: overallSummary.overspentPaise,
            daysElapsed: overallSummary.daysElapsed,
            daysRemaining: overallSummary.daysRemaining,
            totalDays: overallSummary.totalDays,
            isFinalDay: overallSummary.daysRemaining == 1,
            recommendedDailyAllowancePaise: max(0, overallSummary.recommendedDailyAllowancePaise),
            averageDailySpendingPaise: overallSummary.averageDailySpendingPaise,
            status: overallSummary.status,
            isExceedingPace: isExceedingPace
        )
        return (forecast, "")
    }

    private struct ClippedWeekSlice {
        let startDate: Date
        let inclusiveEndDate: Date
        let endWeekday: Int
        let startWeekday: Int
        let dayCount: Int
        let isPartial: Bool
        let trueSpendPaise: Int64
        let transactionCount: Int
        let label: String
        let intervalDescription: String
    }

    private func buildTrendPoints(
        currentReport: SpendingReport,
        previousReport: SpendingReport,
        activePeriod: DatePeriod,
        previousPeriod: DatePeriod,
        useWeeklyBuckets: Bool
    ) throws -> (points: [SpendingTrendPoint], isPreviousAligned: Bool, unalignedReason: String?) {
        if !useWeeklyBuckets {
            let currentBuckets = currentReport.dailyBuckets
            let previousBuckets = previousReport.dailyBuckets

            let previousByDayOfMonth: [Int: PeriodSpendingBucket]?
            if activePeriod.kind == .month {
                previousByDayOfMonth = Dictionary(
                    previousBuckets.map { (calendar.component(.day, from: $0.period.startDate), $0) },
                    uniquingKeysWith: { first, _ in first }
                )
            } else {
                previousByDayOfMonth = nil
            }

            let points: [SpendingTrendPoint] = currentBuckets.enumerated().map { index, bucket in
                let prevBucket: PeriodSpendingBucket?
                if let previousByDayOfMonth {
                    let dayOfMonth = calendar.component(.day, from: bucket.period.startDate)
                    prevBucket = previousByDayOfMonth[dayOfMonth]
                } else {
                    prevBucket = index < previousBuckets.count ? previousBuckets[index] : nil
                }

                let label: String
                if currentBuckets.count > 10 {
                    label = Self.shortDayFormatter.string(from: bucket.period.startDate)
                } else {
                    label = Self.weekdayFormatter.string(from: bucket.period.startDate)
                }
                let dayDesc = Self.shortDayFormatter.string(from: bucket.period.startDate)
                let prevDesc = prevBucket.map { Self.shortDayFormatter.string(from: $0.period.startDate) }

                return SpendingTrendPoint(
                    id: "\(index)-\(Int64(bucket.period.startDate.timeIntervalSince1970))",
                    label: label,
                    date: bucket.period.startDate,
                    rangeEndDate: bucket.period.startDate,
                    dayCount: 1,
                    isPartialInterval: false,
                    intervalDescription: dayDesc,
                    previousIntervalDescription: prevDesc,
                    currentTrueSpendPaise: bucket.trueSpendPaise,
                    previousTrueSpendPaise: prevBucket?.trueSpendPaise,
                    transactionCount: bucket.transactionCount
                )
            }
            return (points, true, nil)
        }

        // Custom range > 35 days: aggregate daily buckets into clipped calendar-week slices
        // preserving exact [startDate, endDate) bounds and partial first/last weeks.
        let currentSlices = try buildClippedWeeklySlices(from: currentReport.dailyBuckets)
        let previousSlices = try buildClippedWeeklySlices(from: previousReport.dailyBuckets)

        let isAligned = Self.areWeeklySlicesComparable(current: currentSlices, previous: previousSlices)
        let unalignedReason: String?
        if isAligned {
            unalignedReason = nil
        } else {
            let spanDays = activePeriod.totalDays(calendar: calendar)
            unalignedReason = "Previous-period overlay is hidden for this \(spanDays)-day custom range because current (\(activePeriod.displayTitle(calendar: calendar))) and prior (\(previousPeriod.displayTitle(calendar: calendar))) calendar weeks fall on different weekday boundaries. Choose a multiple of 7 days (or 35 days or fewer) for aligned comparison."
        }

        let points: [SpendingTrendPoint] = currentSlices.enumerated().map { index, slice in
            let alignedPrev: ClippedWeekSlice? = isAligned ? previousSlices[index] : nil
            return SpendingTrendPoint(
                id: "\(index)-\(Int64(slice.startDate.timeIntervalSince1970))",
                label: slice.label,
                date: slice.startDate,
                rangeEndDate: slice.inclusiveEndDate,
                dayCount: slice.dayCount,
                isPartialInterval: slice.isPartial,
                intervalDescription: slice.intervalDescription,
                previousIntervalDescription: alignedPrev?.intervalDescription,
                currentTrueSpendPaise: slice.trueSpendPaise,
                previousTrueSpendPaise: alignedPrev?.trueSpendPaise,
                transactionCount: slice.transactionCount
            )
        }

        return (points, isAligned, unalignedReason)
    }

    private func buildClippedWeeklySlices(from dailyBuckets: [PeriodSpendingBucket]) throws -> [ClippedWeekSlice] {
        guard !dailyBuckets.isEmpty else { return [] }

        var groups: [(weekPeriod: DatePeriod, days: [PeriodSpendingBucket])] = []
        for dayBucket in dailyBuckets {
            let weekPeriod = DatePeriod.week(containing: dayBucket.period.startDate, calendar: calendar)
            if let lastIndex = groups.indices.last, groups[lastIndex].weekPeriod.startDate == weekPeriod.startDate {
                groups[lastIndex].days.append(dayBucket)
            } else {
                groups.append((weekPeriod: weekPeriod, days: [dayBucket]))
            }
        }

        return try groups.map { group in
            let firstDay = group.days[0].period.startDate
            let lastDayBucket = group.days[group.days.count - 1]
            let inclusiveLastDay = lastDayBucket.period.startDate

            var sumPaise: Int64 = 0
            var txCount = 0
            for day in group.days {
                sumPaise = try CheckedPaiseMath.add(sumPaise, day.trueSpendPaise, context: "clipped weekly bucket sum")
                txCount += day.transactionCount
            }

            let isPartial = group.days.count < 7
                || firstDay > group.weekPeriod.startDate
                || lastDayBucket.period.endDate < group.weekPeriod.endDate

            let startText = Self.shortDayFormatter.string(from: firstDay)
            let endText = Self.shortDayFormatter.string(from: inclusiveLastDay)
            let label = group.days.count == 1 ? startText : "\(startText)–\(endText)"
            let intervalDescription = isPartial
                ? "\(label) (\(group.days.count)d partial)"
                : label

            return ClippedWeekSlice(
                startDate: firstDay,
                inclusiveEndDate: inclusiveLastDay,
                endWeekday: calendar.component(.weekday, from: inclusiveLastDay),
                startWeekday: calendar.component(.weekday, from: firstDay),
                dayCount: group.days.count,
                isPartial: isPartial,
                trueSpendPaise: sumPaise,
                transactionCount: txCount,
                label: label,
                intervalDescription: intervalDescription
            )
        }
    }

    private static func areWeeklySlicesComparable(
        current: [ClippedWeekSlice],
        previous: [ClippedWeekSlice]
    ) -> Bool {
        guard !current.isEmpty, current.count == previous.count else {
            return false
        }
        for (curr, prev) in zip(current, previous) {
            if curr.dayCount != prev.dayCount
                || curr.startWeekday != prev.startWeekday
                || curr.endWeekday != prev.endWeekday {
                return false
            }
        }
        return true
    }

    private func buildCategoryIntelligence(
        currentReport: SpendingReport,
        previousReport: SpendingReport,
        budgetSummaries: [BudgetSummary]
    ) throws -> [CategoryIntelligenceItem] {
        let previousByCategory = Dictionary(
            uniqueKeysWithValues: previousReport.categoryTotals.map { ($0.category, $0.trueSpendPaise) }
        )
        let budgetByCategory = Dictionary(
            budgetSummaries.compactMap { summary in
                summary.category.map { ($0, summary) }
            },
            uniquingKeysWith: { first, _ in first }
        )

        return try currentReport.categoryTotals.map { item in
            let prevPaise = previousByCategory[item.category] ?? 0
            let delta = try CheckedPaiseMath.subtract(item.trueSpendPaise, prevPaise, context: "category delta")
            let changeBps: Int64?
            if prevPaise > 0 {
                let scaled = try CheckedPaiseMath.multiply(delta, 10_000, context: "category pct delta")
                changeBps = scaled / prevPaise
            } else {
                changeBps = nil
            }

            let isUnusual = (changeBps ?? 0) >= Self.unusualCategoryIncreaseBps
                && delta >= Self.unusualCategoryMinDeltaPaise

            return CategoryIntelligenceItem(
                category: item.category,
                trueSpendPaise: item.trueSpendPaise,
                shareBasisPoints: item.shareBasisPoints,
                transactionCount: item.transactionCount,
                previousTrueSpendPaise: prevPaise,
                deltaPaise: delta,
                changeBasisPoints: changeBps,
                isUnusualIncrease: isUnusual,
                budgetSummary: budgetByCategory[item.category]
            )
        }
    }

    private func buildHighlights(
        expenses: [ExpenseSnapshot],
        currentReport: SpendingReport,
        categoryItems: [CategoryIntelligenceItem],
        in period: DatePeriod
    ) throws -> SpendingHighlightsState {
        var seenIDs = Set<UUID>()
        var largestTitle: String?
        var largestShare: Int64 = 0
        var largestCategory: ExpenseCategory?
        var largestIsShared = false

        for expense in expenses {
            guard seenIDs.insert(expense.id).inserted else { continue }
            guard !expense.isExcludedFromSpending, period.contains(expense.date) else { continue }
            let userShare = try ExpenseValidator.validateActiveExpense(expense)
            if userShare > largestShare {
                largestShare = userShare
                largestTitle = expense.title
                largestCategory = expense.category
                largestIsShared = expense.expenseType == .shared
            }
        }

        let mostFrequent = categoryItems.max { lhs, rhs in
            if lhs.transactionCount != rhs.transactionCount {
                return lhs.transactionCount < rhs.transactionCount
            }
            return lhs.trueSpendPaise < rhs.trueSpendPaise
        }

        return SpendingHighlightsState(
            highestSpendingDay: currentReport.highestSpendingDay,
            averageDailySpendingPaise: currentReport.averageDailySpendingPaise,
            largestExpenseTitle: largestTitle,
            largestExpenseSharePaise: largestShare,
            largestExpenseCategory: largestCategory,
            largestExpenseIsShared: largestIsShared,
            mostFrequentCategory: mostFrequent?.category,
            mostFrequentCategoryCount: mostFrequent?.transactionCount ?? 0
        )
    }

    private static func computePeriodChange(
        currentPaise: Int64,
        previousPaise: Int64,
        periodKind: DatePeriodKind
    ) throws -> PeriodSpendingChange? {
        guard previousPaise > 0 else {
            return nil
        }

        let delta = try CheckedPaiseMath.subtract(currentPaise, previousPaise, context: "insights period delta")
        let absDelta = delta < 0 ? try CheckedPaiseMath.subtract(0, delta, context: "insights abs delta") : delta
        let scaled = try CheckedPaiseMath.multiply(absDelta, 10_000, context: "insights pct")
        let bps = scaled / previousPaise

        let direction: PeriodSpendingChange.Direction
        if delta > 0 {
            direction = .increased
        } else if delta < 0 {
            direction = .decreased
        } else {
            direction = .unchanged
        }

        let label: String
        switch periodKind {
        case .week: label = "vs previous week"
        case .month: label = "vs previous month"
        case .day, .custom: label = "vs previous period"
        }

        return PeriodSpendingChange(
            direction: direction,
            deltaPaise: absDelta,
            percentageBasisPoints: bps,
            comparisonLabel: label
        )
    }

    private static func makeEmptyState(
        period: DatePeriod,
        previous: DatePeriod,
        selectedOption: InsightsPeriodOption
    ) -> InsightsScreenState {
        InsightsScreenState(
            activePeriod: period,
            previousPeriod: previous,
            hasActiveTransactionsInPeriod: false,
            hasAnyHistoricalTransactions: false,
            summary: InsightsSummaryState(
                trueSpendPaise: 0,
                personalExpensePaise: 0,
                sharedUserSharePaise: 0,
                cashPaidPaise: 0,
                previousTrueSpendPaise: 0,
                periodChange: nil
            ),
            trendPoints: [],
            usesWeeklyChartBuckets: false,
            isPreviousOverlayAligned: true,
            previousOverlayUnavailableReason: nil,
            safeToSpend: nil,
            safeToSpendEmptyReason: selectedOption == .custom
                ? "Switch to Week or Month to view an estimated daily Safe-to-Spend allowance."
                : "Create an active overall budget to unlock a daily Safe-to-Spend estimate.",
            categories: [],
            topThreeCategories: [],
            unusualIncreaseCategories: [],
            highlights: SpendingHighlightsState(
                highestSpendingDay: nil,
                averageDailySpendingPaise: 0,
                largestExpenseTitle: nil,
                largestExpenseSharePaise: 0,
                largestExpenseCategory: nil,
                largestExpenseIsShared: false,
                mostFrequentCategory: nil,
                mostFrequentCategoryCount: 0
            ),
            insights: [],
            recurringPatterns: []
        )
    }
}
