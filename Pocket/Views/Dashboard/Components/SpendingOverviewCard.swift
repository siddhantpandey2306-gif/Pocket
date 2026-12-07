import SwiftUI

/// Prominent, minimal hero card displaying TrueSpend for the selected Week or Month,
/// along with a period-over-period change pill when valid prior-period data exists.
public struct SpendingOverviewCard: View {
    private let trueSpendPaise: Int64
    private let periodTitle: String
    private let periodChange: PeriodSpendingChange?

    public init(
        trueSpendPaise: Int64,
        periodTitle: String,
        periodChange: PeriodSpendingChange?
    ) {
        self.trueSpendPaise = trueSpendPaise
        self.periodTitle = periodTitle
        self.periodChange = periodChange
    }

    public var body: some View {
        PocketCard(style: .elevated) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: PocketSpacing.xs) {
                        titleLabel
                        Spacer(minLength: PocketSpacing.xs)
                        trueSpendTag
                    }
                    VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                        titleLabel
                        trueSpendTag
                    }
                }

                Text(CurrencyFormatter.format(trueSpendPaise))
                    .pocketText(.heroAmount, color: PocketColors.textPrimary)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: PocketSpacing.sm) {
                        periodLabel
                        Spacer(minLength: PocketSpacing.xs)
                        if let periodChange {
                            changeBadge(periodChange)
                        }
                    }
                    VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                        periodLabel
                        if let periodChange {
                            changeBadge(periodChange)
                        }
                    }
                }
            }
        }
        .pocketAccessibleElement(
            label: "Your spending for \(periodTitle)",
            value: spokenValueSummary
        )
    }

    private var titleLabel: some View {
        Text("Your spending")
            .pocketText(.sectionHeader, color: PocketColors.textPrimary)
    }

    private var trueSpendTag: some View {
        HStack(spacing: PocketSpacing.xxs) {
            Image(systemName: PocketIcons.Status.trueSpend)
                .font(.caption.weight(.semibold))
                .foregroundStyle(PocketColors.receivableText)
                .accessibilityHidden(true)
            Text("TrueSpend")
                .pocketText(.caption, color: PocketColors.textPrimary)
        }
        .padding(.horizontal, PocketSpacing.xs)
        .padding(.vertical, PocketSpacing.xxs)
        .background(PocketColors.softMint)
        .clipShape(Capsule())
    }

    private var periodLabel: some View {
        Text(periodTitle)
            .pocketText(.secondary, color: PocketColors.textSecondary)
    }

    private func changeBadge(_ change: PeriodSpendingChange) -> some View {
        let style = badgeStyle(for: change.direction)
        return HStack(spacing: PocketSpacing.xxs) {
            Image(systemName: style.symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(style.accentColor)
                .accessibilityHidden(true)

            Text(changeDescription(change))
                .pocketText(.caption, color: PocketColors.textPrimary)
        }
        .padding(.horizontal, PocketSpacing.xs)
        .padding(.vertical, PocketSpacing.xxs)
        .background(style.tintColor)
        .clipShape(Capsule())
    }

    private func badgeStyle(
        for direction: PeriodSpendingChange.Direction
    ) -> (symbol: String, accentColor: Color, tintColor: Color) {
        switch direction {
        case .increased:
            return ("arrow.up.right", PocketColors.dangerText, PocketColors.coralTint)
        case .decreased:
            return ("arrow.down.left", PocketColors.receivableText, PocketColors.greenTint)
        case .unchanged:
            return ("equal", PocketColors.textSecondary, PocketColors.surfaceSecondary)
        }
    }

    private func changeDescription(_ change: PeriodSpendingChange) -> String {
        switch change.direction {
        case .unchanged:
            return "Same \(change.comparisonLabel)"
        case .increased, .decreased:
            let verb = change.direction == .increased ? "Up" : "Down"
            let pctText: String
            if change.percentageBasisPoints > 0 && change.percentageBasisPoints < 100 {
                pctText = "<1%"
            } else {
                pctText = "\(change.percentageBasisPoints / 100)%"
            }
            return "\(verb) \(pctText) \(change.comparisonLabel)"
        }
    }

    private var spokenValueSummary: String {
        let base = CurrencyFormatter.formatSpoken(trueSpendPaise)
        guard let periodChange else { return base }
        return "\(base), \(changeDescription(periodChange))"
    }
}
