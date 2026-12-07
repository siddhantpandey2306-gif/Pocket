import SwiftUI
import SwiftData

/// Detailed view of a single budget showing TrueSpend usage, pace metrics,
/// optional category breakdown, contributing active expenses, and Edit/Delete actions.
public struct BudgetDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel = BudgetsViewModel()
    @State private var preferences = PocketPreferencesStore.shared
    @State private var detail: BudgetDetailState?
    @State private var errorMessage: String?
    @State private var isPresentingEditSheet = false
    @State private var isConfirmingDelete = false

    private let budgetID: UUID
    private let onChanged: (() -> Void)?

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    public init(budgetID: UUID, onChanged: (() -> Void)? = nil) {
        self.budgetID = budgetID
        self.onChanged = onChanged
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PocketSpacing.md) {
                if let errorMessage {
                    errorCard(errorMessage)
                }

                if let detail {
                    summaryCard(detail)
                    paceMetricsCard(detail.summary)

                    if !detail.categoryBreakdown.isEmpty {
                        categoryBreakdownCard(detail.categoryBreakdown)
                    }

                    contributingExpensesSection(detail)
                    actionsSection
                } else if errorMessage == nil {
                    notFoundCard
                }
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .navigationTitle("Budget Details")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isPresentingEditSheet) {
            AddEditBudgetView(mode: .edit(budgetID)) {
                loadDetail()
                onChanged?()
            }
        }
        .confirmationDialog(
            "Delete this budget?",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Budget", role: .destructive) {
                performDelete()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Deleting this budget removes only the spending limit. Your expenses and settlements will not be affected.")
        }
        .task {
            loadDetail()
        }
        .onChange(of: preferences.weekStart) { _, _ in
            loadDetail()
        }
    }

    // MARK: - Cards

    private func summaryCard(_ detail: BudgetDetailState) -> some View {
        let summary = detail.summary
        let status = mappedStatus(summary.status)
        let paceFraction: Double? = summary.totalDays > 0
            ? Double(summary.daysElapsed) / Double(summary.totalDays)
            : nil

        return PocketCard(style: .elevated) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.sm) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(PocketColors.softMint)
                            .frame(width: 44, height: 44)

                        Image(systemName: summary.category?.symbolName ?? PocketIcons.Navigation.budget)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(PocketColors.primary)
                            .accessibilityHidden(true)
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                        Text(scopeTitle(summary))
                            .pocketText(.screenTitle, color: PocketColors.textPrimary)
                        Text("\(detail.periodTitle) • \(detail.isActive ? "Active" : "Inactive")")
                            .pocketText(.caption, color: PocketColors.textSecondary)
                    }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: PocketSpacing.sm) {
                        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                            Text("Spent \(CurrencyFormatter.format(summary.spentPaise))")
                                .pocketText(.heroAmount, color: PocketColors.textPrimary)
                            Text("of \(CurrencyFormatter.format(summary.limitPaise)) limit")
                                .pocketText(.secondary, color: PocketColors.textSecondary)
                        }
                        Spacer(minLength: PocketSpacing.xs)
                        remainingColumn(summary, status: status, alignment: .trailing)
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                        Text("Spent \(CurrencyFormatter.format(summary.spentPaise))")
                            .pocketText(.heroAmount, color: PocketColors.textPrimary)
                        Text("of \(CurrencyFormatter.format(summary.limitPaise)) limit")
                            .pocketText(.secondary, color: PocketColors.textSecondary)
                        remainingColumn(summary, status: status, alignment: .leading)
                    }
                }

                PocketProgressBar(
                    usedPaise: summary.spentPaise,
                    limitPaise: summary.limitPaise,
                    paceMarker: paceFraction,
                    status: status,
                    showsStatusPill: true,
                    accessibilityTitle: scopeTitle(summary)
                )
            }
        }
    }

    private func remainingColumn(
        _ summary: BudgetSummary,
        status: PocketProgressStatus,
        alignment: HorizontalAlignment = .trailing
    ) -> some View {
        VStack(alignment: alignment, spacing: PocketSpacing.xxs) {
            if summary.remainingPaise >= 0 {
                Text(CurrencyFormatter.format(summary.remainingPaise))
                    .pocketText(.cardMetric, color: status.textColor)
                Text("remaining")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            } else {
                Text(CurrencyFormatter.format(summary.overspentPaise))
                    .pocketText(.cardMetric, color: PocketColors.dangerText)
                Text("over budget")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
    }

    private func paceMetricsCard(_ summary: BudgetSummary) -> some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Pace & allowance")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                metricRow(label: "Percentage used", value: "\(summary.percentageUsedWhole)%")
                Divider().overlay(PocketColors.border)
                metricRow(label: "Average daily spend", value: CurrencyFormatter.format(summary.averageDailySpendingPaise))
                Divider().overlay(PocketColors.border)
                metricRow(label: "Recommended daily allowance", value: CurrencyFormatter.format(summary.recommendedDailyAllowancePaise))
                Divider().overlay(PocketColors.border)
                metricRow(label: "Period progress", value: "Day \(summary.daysElapsed) of \(summary.totalDays)")
            }
        }
    }

    private func categoryBreakdownCard(_ categories: [CategorySpendingTotal]) -> some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Spending by category")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                ForEach(Array(categories.enumerated()), id: \.element.category) { index, item in
                    HStack(spacing: PocketSpacing.sm) {
                        Image(systemName: item.category.symbolName)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(PocketColors.primary)
                            .frame(width: 28, height: 28)
                            .background(PocketColors.softMint)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .accessibilityHidden(true)

                        Text(item.category.displayName)
                            .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)

                        Spacer(minLength: PocketSpacing.xs)

                        VStack(alignment: .trailing, spacing: PocketSpacing.xxs) {
                            Text(CurrencyFormatter.format(item.trueSpendPaise))
                                .pocketText(.rowAmount, color: PocketColors.textPrimary)
                            Text("\(item.shareBasisPoints / 100)%")
                                .pocketText(.caption, color: PocketColors.textSecondary)
                        }
                    }

                    if index < categories.count - 1 {
                        Divider().overlay(PocketColors.border)
                    }
                }
            }
        }
    }

    private func contributingExpensesSection(_ detail: BudgetDetailState) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Contributing expenses (\(detail.contributingExpenses.count))")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            if detail.contributingExpenses.isEmpty {
                PocketCard(style: .standard) {
                    Text("No active expenses count toward this budget in the current period.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                }
            } else {
                PocketCard(style: .standard, padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(detail.contributingExpenses.enumerated()), id: \.element.id) { index, item in
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: PocketSpacing.sm) {
                                    contributingExpenseLeadingBlock(item)

                                    Spacer(minLength: PocketSpacing.xs)

                                    contributingExpenseAmountBlock(item, alignment: .trailing)
                                }

                                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                                    contributingExpenseLeadingBlock(item)
                                    contributingExpenseAmountBlock(item, alignment: .leading)
                                }
                            }
                            .padding(.horizontal, PocketSpacing.md)
                            .padding(.vertical, PocketSpacing.sm)
                            .pocketAccessibleElement(
                                label: item.title,
                                value: "\(CurrencyFormatter.formatSpoken(item.userSpendingPaise)), \(item.category.displayName), \(Self.dateFormatter.string(from: item.date))"
                            )

                            if index < detail.contributingExpenses.count - 1 {
                                Divider().overlay(PocketColors.border).padding(.leading, 52)
                            }
                        }
                    }
                }
            }
        }
    }

    private func contributingExpenseLeadingBlock(_ item: BudgetContributingExpenseItem) -> some View {
        HStack(spacing: PocketSpacing.sm) {
            Image(systemName: item.category.symbolName)
                .font(.body.weight(.semibold))
                .foregroundStyle(PocketColors.primary)
                .frame(width: 32, height: 32)
                .background(PocketColors.softMint)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text(item.title)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                    .lineLimit(2)
                Text("\(item.category.displayName) • \(Self.dateFormatter.string(from: item.date))")
                    .pocketText(.caption, color: PocketColors.textSecondary)
                    .lineLimit(2)
            }
        }
    }

    private func contributingExpenseAmountBlock(_ item: BudgetContributingExpenseItem, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: PocketSpacing.xxs) {
            Text(CurrencyFormatter.format(item.userSpendingPaise))
                .pocketText(.rowAmount, color: PocketColors.textPrimary)
            if item.isShared {
                Text("Your share of \(CurrencyFormatter.format(item.fullBillPaise))")
                    .pocketText(.microBadge, color: PocketColors.textSecondary)
            }
        }
    }

    private var actionsSection: some View {
        VStack(spacing: PocketSpacing.sm) {
            PocketButton(
                "Edit Budget",
                systemImage: PocketIcons.Action.edit,
                variant: .secondary
            ) {
                isPresentingEditSheet = true
            }

            PocketButton(
                "Delete Budget",
                systemImage: PocketIcons.Action.delete,
                variant: .destructive
            ) {
                isConfirmingDelete = true
            }
        }
    }

    private func metricRow(label: String, value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(label)
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                Spacer(minLength: PocketSpacing.xs)
                Text(value)
                    .pocketText(.rowAmount, color: PocketColors.textPrimary)
            }

            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text(label)
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                Text(value)
                    .pocketText(.rowAmount, color: PocketColors.textPrimary)
            }
        }
        .pocketAccessibleElement(label: label, value: value)
    }

    private func scopeTitle(_ summary: BudgetSummary) -> String {
        if let category = summary.category {
            return "\(category.displayName) budget"
        }
        return "\(summary.period.displayName) overall budget"
    }

    private func mappedStatus(_ health: BudgetHealthStatus) -> PocketProgressStatus {
        switch health {
        case .healthy: return .healthy
        case .approaching: return .approaching
        case .exceeded: return .exceeded
        }
    }

    private var notFoundCard: some View {
        PocketCard(style: .standard) {
            Text("This budget is no longer available.")
                .pocketText(.secondary, color: PocketColors.textSecondary)
        }
    }

    private func errorCard(_ message: String) -> some View {
        PocketCard(style: .standard) {
            Text(message)
                .pocketText(.secondary, color: PocketColors.dangerText)
        }
    }

    private func loadDetail() {
        do {
            viewModel.updateCalendar(preferences.calendar())
            detail = try viewModel.loadDetail(budgetID: budgetID, from: modelContext)
            errorMessage = nil
        } catch {
            errorMessage = "Unable to load budget details."
        }
    }

    private func performDelete() {
        do {
            try viewModel.deleteBudget(id: budgetID, in: modelContext)
            onChanged?()
            dismiss()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "Could not delete budget."
        }
    }
}
