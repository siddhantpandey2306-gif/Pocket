import SwiftUI

/// Displays the active budget limit, TrueSpend consumed, remaining balance,
/// `PocketProgressBar`, and status—or a helpful setup state when no budget exists.
public struct BudgetSnapshotCard: View {
    private let budgetSummary: BudgetSummary?
    private let selectedPeriod: DashboardPeriodOption
    private let onOpenBudgets: (() -> Void)?
    private let onCreateBudget: (() -> Void)?

    public init(
        budgetSummary: BudgetSummary?,
        selectedPeriod: DashboardPeriodOption = .month,
        onOpenBudgets: (() -> Void)? = nil,
        onCreateBudget: (() -> Void)? = nil
    ) {
        self.budgetSummary = budgetSummary
        self.selectedPeriod = selectedPeriod
        self.onOpenBudgets = onOpenBudgets
        self.onCreateBudget = onCreateBudget
    }

    public var body: some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                headerRow

                if let summary = budgetSummary {
                    budgetContent(summary)
                } else {
                    emptyStateContent
                }
            }
        }
    }

    private var headerRow: some View {
        HStack(spacing: PocketSpacing.xs) {
            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text(sectionTitle)
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                if let summary = budgetSummary, summary.category != nil {
                    Text("\(summary.period.displayName) category budget")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }
            }

            Spacer(minLength: PocketSpacing.xs)

            if let onOpenBudgets {
                Button(action: onOpenBudgets) {
                    HStack(spacing: PocketSpacing.xxs) {
                        Text("Manage")
                            .pocketText(.caption, color: PocketColors.receivableText)
                        Image(systemName: PocketIcons.Action.chevronForward)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PocketColors.receivableText)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: PocketSpacing.minTouchTarget)
                }
                .accessibilityLabel("Manage budgets")
                .accessibilityIdentifier(PocketAccessibilityID.actionOpenBudgets)
            }
        }
    }

    private func budgetContent(_ summary: BudgetSummary) -> some View {
        let progressStatus = mappedStatus(summary.status)
        let paceFraction: Double? = summary.totalDays > 0
            ? Double(summary.daysElapsed) / Double(summary.totalDays)
            : nil

        return VStack(alignment: .leading, spacing: PocketSpacing.sm) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: PocketSpacing.sm) {
                    spentAndLimitView(summary)
                    Spacer(minLength: PocketSpacing.xs)
                    remainingSummaryView(summary, status: progressStatus)
                }

                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                    spentAndLimitView(summary)
                    remainingSummaryView(summary, status: progressStatus)
                }
            }

            PocketProgressBar(
                usedPaise: summary.spentPaise,
                limitPaise: summary.limitPaise,
                paceMarker: paceFraction,
                status: progressStatus,
                showsStatusPill: true,
                accessibilityTitle: sectionTitle
            )
        }
    }

    private func spentAndLimitView(_ summary: BudgetSummary) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text("Spent \(CurrencyFormatter.format(summary.spentPaise))")
                .pocketText(.cardMetric, color: PocketColors.textPrimary)
            Text("of \(CurrencyFormatter.format(summary.limitPaise)) limit")
                .pocketText(.secondary, color: PocketColors.textSecondary)
        }
        .pocketAccessibleElement(
            label: "Budget spending",
            value: "\(CurrencyFormatter.formatSpoken(summary.spentPaise)) spent of \(CurrencyFormatter.formatSpoken(summary.limitPaise)) limit"
        )
    }

    private func remainingSummaryView(
        _ summary: BudgetSummary,
        status: PocketProgressStatus
    ) -> some View {
        VStack(alignment: .trailing, spacing: PocketSpacing.xxs) {
            if summary.remainingPaise >= 0 {
                Text(CurrencyFormatter.format(summary.remainingPaise))
                    .pocketText(.rowAmount, color: status.textColor)
                Text("remaining")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            } else {
                Text(CurrencyFormatter.format(summary.overspentPaise))
                    .pocketText(.rowAmount, color: PocketColors.dangerText)
                Text("over budget")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
        .pocketAccessibleElement(
            label: summary.remainingPaise >= 0 ? "Remaining budget" : "Over budget",
            value: CurrencyFormatter.formatSpoken(
                summary.remainingPaise >= 0 ? summary.remainingPaise : summary.overspentPaise
            )
        )
    }

    private var emptyStateContent: some View {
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
                    Text(emptyStateTitle)
                        .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                    Text(emptyStateSubtitle)
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let onCreateBudget {
                PocketButton(
                    "Create budget",
                    systemImage: PocketIcons.Action.add,
                    variant: .secondary,
                    action: onCreateBudget
                )
            } else {
                Text("Open the Budgets tab to create a weekly or monthly budget.")
                    .pocketText(.caption, color: PocketColors.textSecondary)
                    .padding(.horizontal, PocketSpacing.sm)
                    .padding(.vertical, PocketSpacing.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PocketColors.surfaceSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
            }
        }
    }

    private var emptyStateTitle: String {
        selectedPeriod == .month ? "No monthly budget set" : "No weekly budget set"
    }

    private var emptyStateSubtitle: String {
        selectedPeriod == .month
            ? "Set an overall monthly limit to track your TrueSpend pace."
            : "Set an overall weekly limit to track your TrueSpend pace."
    }

    private var sectionTitle: String {
        guard let summary = budgetSummary else {
            return selectedPeriod == .month ? "Monthly budget" : "Weekly budget"
        }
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
}
