import SwiftUI
import SwiftData
import Charts

/// Insights & Financial Intelligence screen backed strictly by `InsightsViewModel`
/// (`ReportAggregator`, `TrueSpendCalculator`, `BudgetEvaluator`, `InsightGenerator`,
/// and `RecurringExpenseDetector`) with native Swift Charts visualizations.
public struct InsightsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var viewModel = InsightsViewModel()
    @State private var preferences = PocketPreferencesStore.shared
    @State private var showPreviousOverlay: Bool = true
    @State private var selectedPointID: String?

    private let refreshToken: Int
    private let onOpenBudgets: (() -> Void)?

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    public init(refreshToken: Int = 0, onOpenBudgets: (() -> Void)? = nil) {
        self.refreshToken = refreshToken
        self.onOpenBudgets = onOpenBudgets
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PocketSpacing.md) {
                periodSelector

                if viewModel.selectedPeriod == .custom {
                    customDateRangeCard
                }

                if let errorMessage = viewModel.errorMessage {
                    errorBanner(errorMessage)
                }

                spendingSummaryCard

                SafeToSpendCard(
                    forecast: viewModel.state.safeToSpend,
                    emptyReason: viewModel.state.safeToSpendEmptyReason,
                    onOpenBudgets: onOpenBudgets
                )

                spendingTrendCard
                smartInsightsSection
                categoryAnalysisSection
                highlightsCard
                recurringExpensesSection
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .navigationTitle("Insights")
        .navigationBarTitleDisplayMode(.large)
        .task {
            viewModel.updateCalendar(preferences.calendar())
            viewModel.refresh(using: modelContext)
        }
        .onAppear {
            viewModel.updateCalendar(preferences.calendar())
            viewModel.refresh(using: modelContext)
        }
        .refreshable {
            viewModel.updateCalendar(preferences.calendar())
            viewModel.refresh(using: modelContext)
        }
        .onChange(of: refreshToken) { _, _ in
            viewModel.updateCalendar(preferences.calendar())
            viewModel.refresh(using: modelContext)
        }
        .onChange(of: preferences.weekStart) { _, _ in
            selectedPointID = nil
            viewModel.updateCalendar(preferences.calendar())
            viewModel.refresh(using: modelContext)
        }
        .onChange(of: viewModel.selectedPeriod) { _, newOption in
            selectedPointID = nil
            withAnimation(PocketTheme.standardAnimation(reduceMotion: reduceMotion)) {
                viewModel.selectPeriod(newOption)
            }
        }
        .onChange(of: viewModel.customStartDate) { _, _ in
            selectedPointID = nil
            viewModel.recomputeCustomRange()
        }
        .onChange(of: viewModel.customEndDate) { _, _ in
            selectedPointID = nil
            viewModel.recomputeCustomRange()
        }
    }

    // MARK: - 1. Period Selector & Custom Dates

    private var periodSelector: some View {
        Picker("Insights period", selection: $viewModel.selectedPeriod) {
            ForEach(InsightsPeriodOption.allCases) { option in
                Text(option.rawValue).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Insights period")
        .accessibilityIdentifier(PocketAccessibilityID.pickerInsightsPeriod)
    }

    private var customDateRangeCard: some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Custom Range")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)

                DatePicker("From", selection: $viewModel.customStartDate, displayedComponents: .date)
                    .tint(PocketColors.primary)
                Divider().overlay(PocketColors.border)
                DatePicker("To", selection: $viewModel.customEndDate, displayedComponents: .date)
                    .tint(PocketColors.primary)
            }
        }
    }

    // MARK: - 2. Spending Summary Card

    private var spendingSummaryCard: some View {
        let summary = viewModel.state.summary

        return PocketCard(style: .elevated) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.xs) {
                    Text("Spending Summary")
                        .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                        .pocketAccessibilityHeading()

                    Spacer(minLength: PocketSpacing.xs)

                    Text(viewModel.state.activePeriod.displayTitle())
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }

                Text(CurrencyFormatter.format(summary.trueSpendPaise))
                    .pocketText(.heroAmount, color: PocketColors.textPrimary)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)

                if let change = summary.periodChange {
                    HStack(spacing: PocketSpacing.xs) {
                        periodChangePill(change)
                        Text("Previous: \(CurrencyFormatter.format(summary.previousTrueSpendPaise))")
                            .pocketText(.caption, color: PocketColors.textSecondary)
                    }
                } else {
                    Text("Previous \(viewModel.state.previousPeriod.displayTitle()): \(CurrencyFormatter.format(summary.previousTrueSpendPaise)) (comparison unavailable until prior baseline > ₹0)")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }

                Divider().overlay(PocketColors.border)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PocketSpacing.md) {
                        summaryColumn(label: "Personal", paise: summary.personalExpensePaise)
                        Spacer(minLength: PocketSpacing.xs)
                        summaryColumn(label: "Shared Share", paise: summary.sharedUserSharePaise)
                        Spacer(minLength: PocketSpacing.xs)
                        summaryColumn(label: "Cash Paid", paise: summary.cashPaidPaise)
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                        summaryColumn(label: "Personal", paise: summary.personalExpensePaise)
                        summaryColumn(label: "Shared Share", paise: summary.sharedUserSharePaise)
                        summaryColumn(label: "Cash Paid", paise: summary.cashPaidPaise)
                    }
                }
            }
        }
    }

    private func summaryColumn(label: String, paise: Int64) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .pocketText(.caption, color: PocketColors.textSecondary)
            Text(CurrencyFormatter.format(paise))
                .pocketText(.rowAmount, color: PocketColors.textPrimary)
        }
    }

    private func periodChangePill(_ change: PeriodSpendingChange) -> some View {
        let color: Color
        let bg: Color
        let prefix: String
        switch change.direction {
        case .increased:
            color = PocketColors.dangerText
            bg = PocketColors.coralTint
            prefix = "+"
        case .decreased:
            color = PocketColors.receivableText
            bg = PocketColors.softMint
            prefix = "-"
        case .unchanged:
            color = PocketColors.textSecondary
            bg = PocketColors.surfaceSecondary
            prefix = ""
        }

        let pctText = change.percentageBasisPoints < 100 && change.direction != .unchanged
            ? "<1%"
            : "\(change.percentageBasisPoints / 100)%"

        return Text("\(prefix)\(pctText) \(change.comparisonLabel)")
            .pocketText(.microBadge, color: color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(bg)
            .clipShape(Capsule())
    }

    // MARK: - 3. Native Swift Charts Trend

    private var spendingTrendCard: some View {
        let points = viewModel.state.trendPoints
        let selectedPoint = points.first { $0.id == selectedPointID }
        let canComparePrevious = viewModel.state.isPreviousOverlayAligned
            && viewModel.state.summary.previousTrueSpendPaise > 0

        return PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.xs) {
                    Text(viewModel.state.usesWeeklyChartBuckets ? "Weekly Spending Trend" : "Daily Spending Trend")
                        .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                        .pocketAccessibilityHeading()
                        .accessibilityValue(
                            (viewModel.state.hasActiveTransactionsInPeriod || viewModel.state.summary.previousTrueSpendPaise > 0)
                                ? chartAccessibilityValue(points: points, canComparePrevious: canComparePrevious)
                                : ""
                        )

                    Spacer()

                    if canComparePrevious {
                        Toggle("Compare", isOn: $showPreviousOverlay)
                            .labelsHidden()
                            .tint(PocketColors.primary)
                            .accessibilityLabel("Compare with previous period")
                    }
                }

                if canComparePrevious {
                    HStack(spacing: PocketSpacing.sm) {
                        legendDot(color: PocketColors.primary, label: "Current TrueSpend")
                        if showPreviousOverlay {
                            legendDot(color: PocketColors.amber, label: "Previous period")
                        }
                    }
                } else if let unalignedReason = viewModel.state.previousOverlayUnavailableReason,
                          viewModel.state.summary.previousTrueSpendPaise > 0 {
                    Text(unalignedReason)
                        .pocketText(.caption, color: PocketColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !viewModel.state.hasActiveTransactionsInPeriod && viewModel.state.summary.previousTrueSpendPaise == 0 {
                    Text("No spending recorded for \(viewModel.state.activePeriod.displayTitle()). Log personal or shared expenses to see trend charts.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                        .padding(.vertical, PocketSpacing.sm)
                } else {
                    Chart {
                        ForEach(points) { point in
                            // Double coordinate derived purely from validated Int64 paise for Swift Charts rendering.
                            let currentRupees = Double(point.currentTrueSpendPaise) / 100.0
                            BarMark(
                                x: .value("Period", point.label),
                                y: .value("TrueSpend", currentRupees)
                            )
                            .foregroundStyle(
                                point.id == selectedPointID
                                    ? PocketColors.forest
                                    : PocketColors.primary
                            )
                            .cornerRadius(4)
                            .accessibilityLabel(point.intervalDescription)
                            .accessibilityValue(
                                Self.trendPointAccessibilityValue(
                                    point,
                                    canComparePrevious: canComparePrevious,
                                    showPreviousOverlay: showPreviousOverlay
                                )
                            )

                            if showPreviousOverlay && canComparePrevious,
                               let prevPaise = point.previousTrueSpendPaise {
                                let previousRupees = Double(prevPaise) / 100.0
                                LineMark(
                                    x: .value("Period", point.label),
                                    y: .value("Previous", previousRupees)
                                )
                                .foregroundStyle(PocketColors.amber)
                                .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                                .interpolationMethod(.monotone)
                                .accessibilityHidden(true)
                            }
                        }
                    }
                    .frame(height: 200)
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: viewModel.selectedPeriod == .week ? 7 : 6)) { _ in
                            AxisValueLabel()
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let rupees = value.as(Double.self) {
                                    Text("₹\(Int64(rupees.rounded()))")
                                        .font(.caption2)
                                }
                            }
                        }
                    }
                    .chartOverlay { proxy in
                        GeometryReader { geo in
                            Rectangle()
                                .fill(.clear)
                                .contentShape(Rectangle())
                                .accessibilityHidden(true)
                                .gesture(
                                    SpatialTapGesture()
                                        .onEnded { value in
                                            selectPoint(at: value.location, proxy: proxy, geo: geo, points: points)
                                        }
                                )
                        }
                    }
                    .accessibilityIdentifier(PocketAccessibilityID.cardSpendingChart)

                    if let selectedPoint {
                        selectedPointTooltip(selectedPoint, canComparePrevious: canComparePrevious)
                    } else {
                        Text(
                            viewModel.state.usesWeeklyChartBuckets
                                ? "Tap any bar on the chart to inspect exact weekly totals."
                                : "Tap any bar on the chart to inspect exact daily totals."
                        )
                        .pocketText(.caption, color: PocketColors.textSecondary)
                    }
                }
            }
        }
    }

    private func selectPoint(
        at location: CGPoint,
        proxy: ChartProxy,
        geo: GeometryProxy,
        points: [SpendingTrendPoint]
    ) {
        guard let plotFrame = proxy.plotFrame else { return }
        let origin = geo[plotFrame].origin
        let xPosition = location.x - origin.x
        guard let tappedLabel: String = proxy.value(atX: xPosition) else { return }
        if let match = points.first(where: { $0.label == tappedLabel }) {
            selectedPointID = (selectedPointID == match.id) ? nil : match.id
        }
    }

    private func selectedPointTooltip(_ point: SpendingTrendPoint, canComparePrevious: Bool) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(point.intervalDescription)
                    .pocketText(.caption, color: PocketColors.textSecondary)
                Text("Current: \(CurrencyFormatter.format(point.currentTrueSpendPaise))")
                    .pocketText(.rowAmount, color: PocketColors.receivableText)
            }
            Spacer()
            if canComparePrevious {
                VStack(alignment: .trailing, spacing: 2) {
                    if let prevPaise = point.previousTrueSpendPaise {
                        if let prevInterval = point.previousIntervalDescription {
                            Text("Prior (\(prevInterval))")
                                .pocketText(.caption, color: PocketColors.textSecondary)
                        }
                        Text(CurrencyFormatter.format(prevPaise))
                            .pocketText(.caption, color: PocketColors.warningText)
                    } else {
                        Text("No matching prior date")
                            .pocketText(.caption, color: PocketColors.textSecondary)
                    }
                }
            }
        }
        .padding(PocketSpacing.xs)
        .background(PocketColors.surfaceSecondary)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .pocketText(.caption, color: PocketColors.textSecondary)
        }
    }

    private func chartAccessibilityValue(
        points: [SpendingTrendPoint],
        canComparePrevious: Bool
    ) -> String {
        let summary = viewModel.state.summary
        var segments: [String] = [
            "\(points.count) \(viewModel.state.usesWeeklyChartBuckets ? "weeks" : "days")",
            "total \(CurrencyFormatter.formatSpoken(summary.trueSpendPaise))"
        ]

        if let peak = points.max(by: { $0.currentTrueSpendPaise < $1.currentTrueSpendPaise }),
           peak.currentTrueSpendPaise > 0 {
            segments.append("highest \(peak.intervalDescription) at \(CurrencyFormatter.formatSpoken(peak.currentTrueSpendPaise))")
        }

        if canComparePrevious {
            let hasUnavailableIntervals = points.contains { $0.previousTrueSpendPaise == nil }
            if hasUnavailableIntervals {
                segments.append("prior period total \(CurrencyFormatter.formatSpoken(summary.previousTrueSpendPaise)); prior comparison unavailable for unmatched dates")
            } else {
                segments.append("prior period total \(CurrencyFormatter.formatSpoken(summary.previousTrueSpendPaise))")
            }
        } else if let unavailableReason = viewModel.state.previousOverlayUnavailableReason {
            segments.append(unavailableReason)
        }

        return segments.joined(separator: ", ")
    }

    static func trendPointAccessibilityValue(
        _ point: SpendingTrendPoint,
        canComparePrevious: Bool,
        showPreviousOverlay: Bool
    ) -> String {
        let currentText = CurrencyFormatter.formatSpoken(point.currentTrueSpendPaise)
        guard showPreviousOverlay && canComparePrevious else {
            return currentText
        }
        if let prevPaise = point.previousTrueSpendPaise {
            let priorText = CurrencyFormatter.formatSpoken(prevPaise)
            if let prevInterval = point.previousIntervalDescription, !prevInterval.isEmpty {
                return "\(currentText), prior \(prevInterval): \(priorText)"
            }
            return "\(currentText), prior period: \(priorText)"
        }
        return "\(currentText), prior period comparison unavailable"
    }

    // MARK: - 4. Smart Spending Insights

    private var smartInsightsSection: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Smart Insights")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            if viewModel.state.insights.isEmpty {
                PocketCard {
                    Text("Log expenses or configure budgets to generate deterministic spending insights.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                }
            } else {
                ForEach(viewModel.state.insights, id: \.id) { insight in
                    insightRowCard(insight)
                }
            }
        }
    }

    private func insightRowCard(_ insight: SpendingInsight) -> some View {
        let icon: String
        let accent: Color
        let tint: Color
        switch insight.severity {
        case .alert:
            icon = PocketIcons.Status.budgetExceeded
            accent = PocketColors.dangerText
            tint = PocketColors.coralTint
        case .warning:
            icon = PocketIcons.Status.budgetApproaching
            accent = PocketColors.warningText
            tint = PocketColors.amberTint
        case .positive:
            icon = PocketIcons.Status.settled
            accent = PocketColors.receivableText
            tint = PocketColors.softMint
        case .informational:
            icon = PocketIcons.Status.insight
            accent = PocketColors.receivableText
            tint = PocketColors.surfaceSecondary
        }

        return PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                HStack(alignment: .top, spacing: PocketSpacing.sm) {
                    Image(systemName: icon)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(accent)
                        .frame(width: 32, height: 32)
                        .background(tint)
                        .clipShape(Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                        Text(insight.title)
                            .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                        Text(insight.explanation)
                            .pocketText(.secondary, color: PocketColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let action = insight.suggestedAction {
                    Text("Suggestion: \(action)")
                        .pocketText(.caption, color: PocketColors.receivableText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(insight.calculationBasis)
                    .pocketText(.caption, color: PocketColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - 5. Category Intelligence

    private var categoryAnalysisSection: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Category Breakdown")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            if viewModel.state.categories.isEmpty {
                PocketCard {
                    Text("No category spending recorded during \(viewModel.state.activePeriod.displayTitle()).")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                }
            } else {
                if !viewModel.state.topThreeCategories.isEmpty {
                    PocketCard {
                        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                            Text("Top Categories")
                                .pocketText(.caption, color: PocketColors.textSecondary)

                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: PocketSpacing.xs) {
                                    ForEach(viewModel.state.topThreeCategories) { item in
                                        topCategoryTile(item)
                                    }
                                }

                                VStack(spacing: PocketSpacing.xs) {
                                    ForEach(viewModel.state.topThreeCategories) { item in
                                        topCategoryTile(item)
                                    }
                                }
                            }
                        }
                    }
                }

                ForEach(viewModel.state.categories) { item in
                    categoryDetailCard(item)
                }
            }
        }
    }

    private func topCategoryTile(_ item: CategoryIntelligenceItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(item.category.displayName, systemImage: item.category.symbolName)
                .pocketText(.caption, color: PocketColors.textPrimary)
                .lineLimit(2)
            Text(CurrencyFormatter.format(item.trueSpendPaise))
                .pocketText(.rowAmount, color: PocketColors.receivableText)
            Text("\(item.shareBasisPoints / 100)% share")
                .pocketText(.microBadge, color: PocketColors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(PocketSpacing.xs)
        .background(PocketColors.surfaceSecondary)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .pocketAccessibleElement(
            label: item.category.displayName,
            value: "\(CurrencyFormatter.formatSpoken(item.trueSpendPaise)), \(item.shareBasisPoints / 100)% share"
        )
    }

    private func categoryDetailCard(_ item: CategoryIntelligenceItem) -> some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PocketSpacing.sm) {
                        categoryIdentityBlock(item)

                        Spacer()

                        categoryTotalBlock(item, alignment: .trailing)
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                        categoryIdentityBlock(item)
                        categoryTotalBlock(item, alignment: .leading)
                    }
                }

                if let budget = item.budgetSummary {
                    let progressStatus: PocketProgressStatus = {
                        switch budget.status {
                        case .healthy: return .healthy
                        case .approaching: return .approaching
                        case .exceeded: return .exceeded
                        }
                    }()
                    PocketProgressBar(
                        usedPaise: budget.spentPaise,
                        limitPaise: budget.limitPaise,
                        status: progressStatus,
                        showsStatusPill: false,
                        accessibilityTitle: "\(item.category.displayName) budget"
                    )
                    Text("Budget: \(CurrencyFormatter.format(budget.spentPaise)) of \(CurrencyFormatter.format(budget.limitPaise)) (\(budget.percentageUsedWhole)%)")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }
            }
        }
    }

    private func categoryIdentityBlock(_ item: CategoryIntelligenceItem) -> some View {
        HStack(spacing: PocketSpacing.sm) {
            Image(systemName: item.category.symbolName)
                .font(.body.weight(.semibold))
                .foregroundStyle(PocketColors.primary)
                .frame(width: 34, height: 34)
                .background(PocketColors.softMint)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: PocketSpacing.xs) {
                    Text(item.category.displayName)
                        .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                    if item.isUnusualIncrease {
                        Text("Unusual jump")
                            .pocketText(.microBadge, color: PocketColors.dangerText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(PocketColors.coralTint)
                            .clipShape(Capsule())
                    }
                }
                Text("\(item.shareBasisPoints / 100)% of period TrueSpend · \(item.transactionCount) item\(item.transactionCount == 1 ? "" : "s")")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
    }

    private func categoryTotalBlock(_ item: CategoryIntelligenceItem, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(CurrencyFormatter.format(item.trueSpendPaise))
                .pocketText(.rowAmount, color: PocketColors.textPrimary)
            categoryDeltaCaption(item)
        }
    }

    private func categoryDeltaCaption(_ item: CategoryIntelligenceItem) -> some View {
        if let changeBps = item.changeBasisPoints {
            let sign = changeBps > 0 ? "+" : ""
            let color = changeBps > 0 ? PocketColors.dangerText : (changeBps < 0 ? PocketColors.receivableText : PocketColors.textSecondary)
            return Text("\(sign)\(changeBps / 100)% vs prior")
                .pocketText(.caption, color: color)
        } else {
            return Text("Prev ₹0 (new)")
                .pocketText(.caption, color: PocketColors.textSecondary)
        }
    }

    // MARK: - 6. Highlights

    private var highlightsCard: some View {
        let h = viewModel.state.highlights

        return PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Spending Highlights")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                if !viewModel.state.hasActiveTransactionsInPeriod {
                    Text("No active expenses in \(viewModel.state.activePeriod.displayTitle()).")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                } else {
                    highlightRow(
                        label: "Average daily spend",
                        value: "\(CurrencyFormatter.format(h.averageDailySpendingPaise))/day"
                    )

                    if let peakDay = h.highestSpendingDay {
                        Divider().overlay(PocketColors.border)
                        highlightRow(
                            label: "Highest spending day",
                            value: "\(Self.dayFormatter.string(from: peakDay.period.startDate)) · \(CurrencyFormatter.format(peakDay.trueSpendPaise))"
                        )
                    }

                    if let largestTitle = h.largestExpenseTitle {
                        Divider().overlay(PocketColors.border)
                        highlightRow(
                            label: h.largestExpenseIsShared ? "Largest expense (your share)" : "Largest expense",
                            value: "\(largestTitle) · \(CurrencyFormatter.format(h.largestExpenseSharePaise))"
                        )
                    }

                    if let freqCat = h.mostFrequentCategory {
                        Divider().overlay(PocketColors.border)
                        highlightRow(
                            label: "Most frequent category",
                            value: "\(freqCat.displayName) (\(h.mostFrequentCategoryCount)x)"
                        )
                    }
                }
            }
        }
    }

    private func highlightRow(label: String, value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(label)
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                Spacer()
                Text(value)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                Text(value)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
            }
        }
    }

    // MARK: - 7. Potential Recurring Expenses

    private var recurringExpensesSection: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Potential Recurring Expenses")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            if viewModel.state.recurringPatterns.isEmpty {
                PocketCard {
                    Text("No recurring patterns detected yet. At least 2 monthly or 3 weekly similarly priced transactions in the same category are required.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                }
            } else {
                ForEach(viewModel.state.recurringPatterns) { pattern in
                    PocketCard {
                        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: PocketSpacing.sm) {
                                    recurringPatternIdentityBlock(pattern)

                                    Spacer()

                                    Text(CurrencyFormatter.format(pattern.typicalAmountPaise))
                                        .pocketText(.rowAmount, color: PocketColors.textPrimary)
                                }

                                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                                    recurringPatternIdentityBlock(pattern)
                                    Text(CurrencyFormatter.format(pattern.typicalAmountPaise))
                                        .pocketText(.rowAmount, color: PocketColors.textPrimary)
                                }
                            }

                            Text(pattern.disclaimer)
                                .pocketText(.caption, color: PocketColors.textSecondary)
                        }
                    }
                    .pocketAccessibleElement(
                        label: pattern.displayTitle,
                        value: "\(CurrencyFormatter.formatSpoken(pattern.typicalAmountPaise)), \(pattern.frequency.displayName), \(pattern.occurrenceCount) occurrences"
                    )
                }
            }
        }
    }

    private func recurringPatternIdentityBlock(_ pattern: RecurringExpensePattern) -> some View {
        HStack(spacing: PocketSpacing.sm) {
            Image(systemName: pattern.category.symbolName)
                .font(.body.weight(.semibold))
                .foregroundStyle(PocketColors.primary)
                .frame(width: 32, height: 32)
                .background(PocketColors.softMint)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(pattern.displayTitle)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                Text("\(pattern.frequency.displayName) · \(pattern.occurrenceCount) observed (~every \(pattern.averageIntervalDays)d)")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        PocketCard {
            HStack(spacing: PocketSpacing.xs) {
                Image(systemName: PocketIcons.Status.budgetExceeded)
                    .foregroundStyle(PocketColors.dangerText)
                    .accessibilityHidden(true)
                Text(message)
                    .pocketText(.secondary, color: PocketColors.textPrimary)
            }
        }
    }
}
