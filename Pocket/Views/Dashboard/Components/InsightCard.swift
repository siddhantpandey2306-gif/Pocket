import SwiftUI

/// Displays one deterministic `SpendingInsight` from `InsightGenerator` when valid data
/// exists, or a calm neutral empty state when no insight applies.
public struct InsightCard: View {
    private let insight: SpendingInsight?
    private let onOpenInsights: (() -> Void)?

    public init(
        insight: SpendingInsight?,
        onOpenInsights: (() -> Void)? = nil
    ) {
        self.insight = insight
        self.onOpenInsights = onOpenInsights
    }

    public var body: some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.xs) {
                    Text("Insight")
                        .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                        .pocketAccessibilityHeading()

                    Spacer(minLength: PocketSpacing.xs)

                    if let onOpenInsights, insight != nil {
                        Button(action: onOpenInsights) {
                            HStack(spacing: PocketSpacing.xxs) {
                                Text("View all")
                                    .pocketText(.caption, color: PocketColors.receivableText)
                                Image(systemName: PocketIcons.Action.chevronForward)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(PocketColors.receivableText)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: PocketSpacing.minTouchTarget)
                        }
                        .accessibilityLabel("View all insights")
                        .accessibilityIdentifier(PocketAccessibilityID.actionOpenInsights)
                    }
                }

                if let insight {
                    insightContent(insight)
                } else {
                    emptyState
                }
            }
        }
    }

    private func insightContent(_ insight: SpendingInsight) -> some View {
        let style = style(for: insight.severity)

        return VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            HStack(alignment: .top, spacing: PocketSpacing.sm) {
                Image(systemName: style.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(style.accentColor)
                    .frame(width: 32, height: 32)
                    .background(style.tintColor)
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

            Text(insight.calculationBasis)
                .pocketText(.caption, color: PocketColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .pocketAccessibleElement(
            label: insight.title,
            value: insight.explanation
        )
    }

    private var emptyState: some View {
        HStack(spacing: PocketSpacing.sm) {
            Image(systemName: PocketIcons.Status.insight)
                .font(.body.weight(.semibold))
                .foregroundStyle(PocketColors.textSecondary)
                .frame(width: 32, height: 32)
                .background(PocketColors.surfaceSecondary)
                .clipShape(Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text("No insights yet")
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                Text("Insights appear automatically once you have spending or budget activity.")
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func style(
        for severity: InsightSeverity
    ) -> (symbol: String, accentColor: Color, tintColor: Color) {
        switch severity {
        case .positive:
            return (PocketIcons.Status.trueSpend, PocketColors.receivableText, PocketColors.softMint)
        case .informational:
            return (PocketIcons.Status.insight, PocketColors.receivableText, PocketColors.softMint)
        case .warning:
            return (PocketIcons.Status.budgetApproaching, PocketColors.warningText, PocketColors.amberTint)
        case .alert:
            return (PocketIcons.Status.budgetExceeded, PocketColors.dangerText, PocketColors.coralTint)
        }
    }
}
