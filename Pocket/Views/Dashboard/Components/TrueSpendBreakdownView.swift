import SwiftUI

/// Compact breakdown distinguishing personal consumption (Personal + Shared User Share)
/// from total cash paid out of pocket (`cashPaidByUserPaise`).
public struct TrueSpendBreakdownView: View {
    private let personalExpensePaise: Int64
    private let sharedUserSharePaise: Int64
    private let cashPaidByUserPaise: Int64
    private let trueSpendPaise: Int64
    private let onSeeDetails: (() -> Void)?

    public init(summary: TrueSpendSummary, onSeeDetails: (() -> Void)? = nil) {
        self.personalExpensePaise = summary.personalExpensePaise
        self.sharedUserSharePaise = summary.sharedUserSharePaise
        self.cashPaidByUserPaise = summary.cashPaidByUserPaise
        self.trueSpendPaise = summary.trueSpendPaise
        self.onSeeDetails = onSeeDetails
    }

    public var body: some View {
        PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.xs) {
                    Text("TrueSpend breakdown")
                        .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                        .pocketAccessibilityHeading()

                    Spacer(minLength: PocketSpacing.xs)

                    if let onSeeDetails {
                        Button(action: onSeeDetails) {
                            HStack(spacing: PocketSpacing.xxs) {
                                Text("Explain")
                                    .pocketText(.caption, color: PocketColors.receivableText)
                                Image(systemName: PocketIcons.Action.chevronForward)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(PocketColors.receivableText)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: PocketSpacing.minTouchTarget)
                        }
                        .accessibilityLabel("Explain TrueSpend")
                        .accessibilityIdentifier(PocketAccessibilityID.actionOpenTrueSpend)
                    }
                }

                VStack(spacing: PocketSpacing.xs) {
                    metricRow(
                        title: "Personal spending",
                        amountPaise: personalExpensePaise,
                        accentColor: PocketColors.textPrimary
                    )

                    Divider()
                        .overlay(PocketColors.primary.opacity(0.15))

                    metricRow(
                        title: "Shared expense share",
                        amountPaise: sharedUserSharePaise,
                        accentColor: PocketColors.textPrimary
                    )

                    Divider()
                        .overlay(PocketColors.primary.opacity(0.15))

                    metricRow(
                        title: "Cash paid by you",
                        amountPaise: cashPaidByUserPaise,
                        accentColor: PocketColors.textSecondary
                    )
                }

                Text(explanationText)
                    .pocketText(.caption, color: PocketColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func metricRow(
        title: String,
        amountPaise: Int64,
        accentColor: Color
    ) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: PocketSpacing.sm) {
                Text(title)
                    .pocketText(.secondary, color: PocketColors.textPrimary)
                Spacer(minLength: PocketSpacing.xs)
                Text(CurrencyFormatter.format(amountPaise))
                    .pocketText(.rowAmount, color: accentColor)
            }

            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text(title)
                    .pocketText(.secondary, color: PocketColors.textPrimary)
                Text(CurrencyFormatter.format(amountPaise))
                    .pocketText(.rowAmount, color: accentColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .pocketAccessibleElement(
            label: title,
            value: CurrencyFormatter.formatSpoken(amountPaise)
        )
    }

    private var explanationText: String {
        if cashPaidByUserPaise > trueSpendPaise {
            let fronted = cashPaidByUserPaise - trueSpendPaise
            return "Includes only your share of shared bills. \(CurrencyFormatter.format(fronted)) paid for others is excluded from personal spending."
        } else {
            return "TrueSpend counts your personal expenses plus your own share of shared bills, separate from cash paid for others."
        }
    }
}
