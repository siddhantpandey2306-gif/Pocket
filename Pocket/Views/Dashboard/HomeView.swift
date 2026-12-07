import SwiftUI
import SwiftData

/// Vertically scrollable Pocket Home Dashboard.
///
/// Reads local SwiftData records through `HomeViewModel`, preserves offline-first
/// independence, and exposes optional navigation hooks so future phases can connect
/// without creating placeholder buttons or dead links today.
public struct HomeView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var viewModel = HomeViewModel()
    @State private var preferences = PocketPreferencesStore.shared

    private let refreshToken: Int
    private let onAddExpense: (() -> Void)?
    private let onOpenTrueSpend: (() -> Void)?
    private let onOpenActivity: (() -> Void)?
    private let onOpenBudgets: (() -> Void)?
    private let onCreateBudget: (() -> Void)?
    private let onOpenGroups: (() -> Void)?
    private let onOpenInsights: (() -> Void)?
    private let onOpenSettings: (() -> Void)?
    private let onSelectExpense: ((RecentExpenseItem) -> Void)?

    public init(
        refreshToken: Int = 0,
        onAddExpense: (() -> Void)? = nil,
        onOpenTrueSpend: (() -> Void)? = nil,
        onOpenActivity: (() -> Void)? = nil,
        onOpenBudgets: (() -> Void)? = nil,
        onCreateBudget: (() -> Void)? = nil,
        onOpenGroups: (() -> Void)? = nil,
        onOpenInsights: (() -> Void)? = nil,
        onOpenSettings: (() -> Void)? = nil,
        onSelectExpense: ((RecentExpenseItem) -> Void)? = nil
    ) {
        self.refreshToken = refreshToken
        self.onAddExpense = onAddExpense
        self.onOpenTrueSpend = onOpenTrueSpend
        self.onOpenActivity = onOpenActivity
        self.onOpenBudgets = onOpenBudgets
        self.onCreateBudget = onCreateBudget
        self.onOpenGroups = onOpenGroups
        self.onOpenInsights = onOpenInsights
        self.onOpenSettings = onOpenSettings
        self.onSelectExpense = onSelectExpense
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PocketSpacing.md) {
                HomeHeaderView(
                    greeting: viewModel.timeOfDayGreeting(),
                    onAddExpense: onAddExpense,
                    onSettingsTap: onOpenSettings
                )

                periodSelector

                if let errorMessage = viewModel.errorMessage {
                    errorBanner(errorMessage)
                }

                SpendingOverviewCard(
                    trueSpendPaise: viewModel.state.trueSpendSummary.trueSpendPaise,
                    periodTitle: viewModel.state.activePeriod.displayTitle(),
                    periodChange: viewModel.state.periodChange
                )
                .accessibilityIdentifier(PocketAccessibilityID.cardSpendingOverview)

                TrueSpendBreakdownView(
                    summary: viewModel.state.trueSpendSummary,
                    onSeeDetails: onOpenTrueSpend
                )
                .accessibilityIdentifier(PocketAccessibilityID.cardTrueSpendBreakdown)

                BudgetSnapshotCard(
                    budgetSummary: viewModel.state.featuredBudget,
                    selectedPeriod: viewModel.selectedPeriod,
                    onOpenBudgets: onOpenBudgets,
                    onCreateBudget: onCreateBudget
                )
                .accessibilityIdentifier(PocketAccessibilityID.cardBudgetSnapshot)

                FriendsBalanceCard(
                    summary: viewModel.state.trueSpendSummary,
                    hasAnyFriendsOrBalances: viewModel.state.hasAnyFriendsOrBalances,
                    onOpenGroups: onOpenGroups
                )
                .accessibilityIdentifier(PocketAccessibilityID.cardFriendsBalance)

                InsightCard(
                    insight: viewModel.state.primaryInsight,
                    onOpenInsights: onOpenInsights
                )

                RecentActivitySection(
                    items: viewModel.state.recentExpenses,
                    onSeeAll: onOpenActivity,
                    onSelectExpense: onSelectExpense
                )
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .task {
            syncCalendarAndRefresh()
        }
        .onAppear {
            syncCalendarAndRefresh()
        }
        .refreshable {
            syncCalendarAndRefresh()
        }
        .onChange(of: viewModel.selectedPeriod) { _, newPeriod in
            withAnimation(PocketTheme.standardAnimation(reduceMotion: reduceMotion)) {
                viewModel.selectPeriod(newPeriod)
            }
        }
        .onChange(of: refreshToken) { _, _ in
            syncCalendarAndRefresh()
        }
        .onChange(of: preferences.weekStart) { _, _ in
            syncCalendarAndRefresh()
        }
    }

    private func syncCalendarAndRefresh() {
        viewModel.updateCalendar(preferences.calendar())
        viewModel.refresh(using: modelContext)
    }

    private var periodSelector: some View {
        Picker("Spending period", selection: $viewModel.selectedPeriod) {
            ForEach(DashboardPeriodOption.allCases) { option in
                Text(option.rawValue)
                    .tag(option)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Spending period")
        .accessibilityIdentifier(PocketAccessibilityID.pickerHomePeriod)
    }

    private func errorBanner(_ message: String) -> some View {
        PocketCard(style: .standard) {
            HStack(spacing: PocketSpacing.sm) {
                Image(systemName: PocketIcons.Status.budgetApproaching)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(PocketColors.warningText)
                    .accessibilityHidden(true)

                Text(message)
                    .pocketText(.secondary, color: PocketColors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

#if DEBUG
#Preview("Empty First-Run State") {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try? ModelContainer(
        for: Expense.self,
        ExpenseSplit.self,
        Friend.self,
        FriendGroup.self,
        Settlement.self,
        Budget.self,
        PaymentReminder.self,
        configurations: config
    )

    return Group {
        if let container {
            HomeView()
                .modelContainer(container)
        } else {
            HomeView()
        }
    }
}
#endif
