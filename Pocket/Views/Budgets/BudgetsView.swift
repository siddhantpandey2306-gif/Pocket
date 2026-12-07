import SwiftUI
import SwiftData

/// Pocket Budget Planner screen displaying Weekly/Monthly overall and category budgets.
public struct BudgetsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var viewModel = BudgetsViewModel()
    @State private var preferences = PocketPreferencesStore.shared
    @State private var isPresentingCreateSheet = false

    private let refreshToken: Int
    private let onDataChanged: (() -> Void)?

    public init(refreshToken: Int = 0, onDataChanged: (() -> Void)? = nil) {
        self.refreshToken = refreshToken
        self.onDataChanged = onDataChanged
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PocketSpacing.md) {
                periodSelector

                if let errorMessage = viewModel.errorMessage {
                    errorCard(errorMessage)
                }

                if let overview = viewModel.overview {
                    overviewCard(overview)
                }

                if viewModel.overallBudget == nil && viewModel.categoryBudgets.isEmpty {
                    emptyStateCard
                } else {
                    if let overall = viewModel.overallBudget {
                        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                            Text("Overall budget")
                                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                                .pocketAccessibilityHeading()

                            budgetLinkRow(overall)
                        }
                    }

                    if !viewModel.categoryBudgets.isEmpty {
                        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                            Text("Category budgets")
                                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                                .pocketAccessibilityHeading()

                            ForEach(viewModel.categoryBudgets) { item in
                                budgetLinkRow(item)
                            }
                        }
                    }
                }

                if !viewModel.inactiveBudgets.isEmpty {
                    inactiveBudgetsSection
                }
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .navigationTitle("Budgets")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isPresentingCreateSheet = true
                } label: {
                    Image(systemName: PocketIcons.Action.add)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(PocketColors.primary)
                        .frame(minWidth: PocketSpacing.minTouchTarget, minHeight: PocketSpacing.minTouchTarget)
                }
                .accessibilityLabel("Create budget")
                .accessibilityIdentifier(PocketAccessibilityID.actionAddBudget)
            }
        }
        .sheet(isPresented: $isPresentingCreateSheet) {
            AddEditBudgetView(mode: .create(defaultPeriod: viewModel.selectedPeriod)) {
                viewModel.refresh(using: modelContext)
                onDataChanged?()
            }
        }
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
            viewModel.updateCalendar(preferences.calendar())
            viewModel.refresh(using: modelContext)
        }
        .onChange(of: viewModel.selectedPeriod) { _, _ in
            withAnimation(PocketTheme.standardAnimation(reduceMotion: reduceMotion)) {
                viewModel.recomputeSelection()
            }
        }
    }

    // MARK: - Sections

    private var periodSelector: some View {
        Picker("Budget period", selection: $viewModel.selectedPeriod) {
            ForEach(BudgetPeriod.allCases, id: \.self) { period in
                Text(period.displayName)
                    .tag(period)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Budget period")
        .accessibilityIdentifier(PocketAccessibilityID.pickerBudgetsPeriod)
    }

    private func overviewCard(_ overview: BudgetDashboardOverview) -> some View {
        let progressStatus = mappedStatus(overview.status)
        let paceFraction: Double? = overview.totalDays > 0
            ? Double(overview.daysElapsed) / Double(overview.totalDays)
            : nil

        return PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.xs) {
                    Text(overview.isOverallBudgetConfigured ? "\(overview.period.displayName) overall" : "Combined category budgets")
                        .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    Spacer(minLength: PocketSpacing.xs)
                    Text(overview.periodTitle)
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }

                if !overview.isOverallBudgetConfigured {
                    Text("Combined total across \(overview.activeBudgetCount) category budget\(overview.activeBudgetCount == 1 ? "" : "s") — not a single overall spending limit.")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: PocketSpacing.sm) {
                        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                            Text(CurrencyFormatter.format(overview.totalSpentPaise))
                                .pocketText(.heroAmount, color: PocketColors.textPrimary)
                            Text("spent of \(CurrencyFormatter.format(overview.totalLimitPaise))")
                                .pocketText(.secondary, color: PocketColors.textSecondary)
                        }
                        Spacer(minLength: PocketSpacing.xs)
                        remainingBlock(overview, status: progressStatus, alignment: .trailing)
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                        Text(CurrencyFormatter.format(overview.totalSpentPaise))
                            .pocketText(.heroAmount, color: PocketColors.textPrimary)
                        Text("spent of \(CurrencyFormatter.format(overview.totalLimitPaise))")
                            .pocketText(.secondary, color: PocketColors.textSecondary)
                        remainingBlock(overview, status: progressStatus, alignment: .leading)
                    }
                }

                PocketProgressBar(
                    usedPaise: overview.totalSpentPaise,
                    limitPaise: overview.totalLimitPaise,
                    paceMarker: paceFraction,
                    status: progressStatus,
                    showsStatusPill: true,
                    accessibilityTitle: "\(overview.period.displayName) budget overview"
                )
            }
        }
    }

    private func remainingBlock(
        _ overview: BudgetDashboardOverview,
        status: PocketProgressStatus,
        alignment: HorizontalAlignment = .trailing
    ) -> some View {
        VStack(alignment: alignment, spacing: PocketSpacing.xxs) {
            if overview.remainingPaise >= 0 {
                Text(CurrencyFormatter.format(overview.remainingPaise))
                    .pocketText(.rowAmount, color: status.textColor)
                Text("remaining")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            } else {
                Text(CurrencyFormatter.format(overview.overspentPaise))
                    .pocketText(.rowAmount, color: PocketColors.dangerText)
                Text("over budget")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
    }

    private func budgetLinkRow(_ item: BudgetRowItem) -> some View {
        NavigationLink {
            BudgetDetailView(budgetID: item.id) {
                viewModel.refresh(using: modelContext)
                onDataChanged?()
            }
        } label: {
            BudgetRowCard(item: item)
        }
        .buttonStyle(.plain)
    }

    private var inactiveBudgetsSection: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Button {
                withAnimation(PocketTheme.standardAnimation(reduceMotion: reduceMotion)) {
                    viewModel.showInactiveBudgets.toggle()
                }
            } label: {
                HStack {
                    Text("Inactive budgets (\(viewModel.inactiveBudgets.count))")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                    Spacer()
                    Image(systemName: viewModel.showInactiveBudgets ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PocketColors.textSecondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: PocketSpacing.minTouchTarget)
            }

            if viewModel.showInactiveBudgets {
                ForEach(viewModel.inactiveBudgets) { item in
                    budgetLinkRow(item)
                }
            }
        }
    }

    private var emptyStateCard: some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.sm) {
                    Image(systemName: PocketIcons.Navigation.budget)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(PocketColors.primary)
                        .frame(width: 36, height: 36)
                        .background(PocketColors.softMint)
                        .clipShape(Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                        Text("No \(viewModel.selectedPeriod.displayName.lowercased()) budgets yet")
                            .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                        Text("Set an overall or category spending limit to track TrueSpend progress.")
                            .pocketText(.secondary, color: PocketColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                PocketButton(
                    "Create Budget",
                    systemImage: PocketIcons.Action.add,
                    variant: .primary
                ) {
                    isPresentingCreateSheet = true
                }
            }
        }
    }

    private func errorCard(_ message: String) -> some View {
        PocketCard(style: .standard) {
            HStack(spacing: PocketSpacing.sm) {
                Image(systemName: PocketIcons.Status.budgetApproaching)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(PocketColors.warningText)
                    .accessibilityHidden(true)
                Text(message)
                    .pocketText(.secondary, color: PocketColors.textPrimary)
            }
        }
    }

    private func mappedStatus(_ health: BudgetHealthStatus) -> PocketProgressStatus {
        switch health {
        case .healthy: return .healthy
        case .approaching: return .approaching
        case .exceeded: return .exceeded
        }
    }
}

private struct BudgetRowCard: View {
    let item: BudgetRowItem

    var body: some View {
        let status = mappedStatus(item.summary.status)
        let paceFraction: Double? = item.summary.totalDays > 0
            ? Double(item.summary.daysElapsed) / Double(item.summary.totalDays)
            : nil

        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PocketSpacing.sm) {
                        titleGroup
                        Spacer(minLength: PocketSpacing.xs)
                        amountGroup(status: status)
                        Image(systemName: PocketIcons.Action.chevronForward)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PocketColors.textSecondary)
                            .accessibilityHidden(true)
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                        titleGroup
                        amountGroup(status: status)
                    }
                }

                PocketProgressBar(
                    usedPaise: item.summary.spentPaise,
                    limitPaise: item.summary.limitPaise,
                    paceMarker: paceFraction,
                    status: status,
                    showsStatusPill: true,
                    accessibilityTitle: item.title
                )
            }
        }
        .opacity(item.isActive ? 1.0 : 0.7)
        .pocketAccessibleElement(
            label: "\(item.title), \(item.statusLabel)",
            value: PocketAccessibility.spokenBudgetSummary(
                title: item.title,
                usedPaise: item.summary.spentPaise,
                limitPaise: item.summary.limitPaise
            )
        )
    }

    private var titleGroup: some View {
        HStack(spacing: PocketSpacing.sm) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(PocketColors.softMint)
                    .frame(width: 36, height: 36)

                Image(systemName: item.symbolName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(PocketColors.primary)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text(item.title)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                Text(item.isActive ? item.statusLabel : "Inactive • \(item.summary.period.displayName)")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
    }

    private func amountGroup(status: PocketProgressStatus) -> some View {
        VStack(alignment: .trailing, spacing: PocketSpacing.xxs) {
            Text(CurrencyFormatter.format(item.summary.spentPaise))
                .pocketText(.rowAmount, color: PocketColors.textPrimary)
            Text("of \(CurrencyFormatter.format(item.summary.limitPaise))")
                .pocketText(.caption, color: PocketColors.textSecondary)
        }
    }

    private func mappedStatus(_ health: BudgetHealthStatus) -> PocketProgressStatus {
        switch health {
        case .healthy: return .healthy
        case .approaching: return .approaching
        case .exceeded: return .exceeded
        }
    }
}
