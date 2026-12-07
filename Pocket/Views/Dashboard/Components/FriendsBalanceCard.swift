import SwiftUI

/// Compact summary of receivables, payables, and net outstanding friend balance.
public struct FriendsBalanceCard: View {
    private let receivablePaise: Int64
    private let payablePaise: Int64
    private let netOutstandingPaise: Int64
    private let hasAnyFriendsOrBalances: Bool
    private let onOpenGroups: (() -> Void)?

    public init(
        summary: TrueSpendSummary,
        hasAnyFriendsOrBalances: Bool,
        onOpenGroups: (() -> Void)? = nil
    ) {
        self.receivablePaise = summary.totalReceivablesPaise
        self.payablePaise = summary.totalPayablesPaise
        self.netOutstandingPaise = summary.netOutstandingBalancePaise
        self.hasAnyFriendsOrBalances = hasAnyFriendsOrBalances
        self.onOpenGroups = onOpenGroups
    }

    public var body: some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.xs) {
                    Text("Friends & balances")
                        .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                        .pocketAccessibilityHeading()

                    Spacer(minLength: PocketSpacing.xs)

                    if let onOpenGroups {
                        Button(action: onOpenGroups) {
                            HStack(spacing: PocketSpacing.xxs) {
                                Text("Groups")
                                    .pocketText(.caption, color: PocketColors.receivableText)
                                Image(systemName: PocketIcons.Action.chevronForward)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(PocketColors.receivableText)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: PocketSpacing.minTouchTarget)
                        }
                        .accessibilityLabel("Open Groups and Friends")
                        .accessibilityIdentifier(PocketAccessibilityID.actionOpenGroups)
                    }
                }

                if hasAnyFriendsOrBalances {
                    populatedBalances
                } else {
                    emptyState
                }
            }
        }
    }

    private var populatedBalances: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.sm) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: PocketSpacing.sm) {
                    balanceTile(
                        title: "Receivable",
                        subtitle: "Owed to you",
                        amountPaise: receivablePaise,
                        symbol: PocketIcons.Status.pendingReceivable,
                        accentColor: PocketColors.receivableText,
                        tintColor: PocketColors.softMint
                    )

                    balanceTile(
                        title: "Payable",
                        subtitle: "You owe",
                        amountPaise: payablePaise,
                        symbol: PocketIcons.Status.pendingPayable,
                        accentColor: PocketColors.warningText,
                        tintColor: PocketColors.amberTint
                    )
                }

                VStack(spacing: PocketSpacing.xs) {
                    balanceTile(
                        title: "Receivable",
                        subtitle: "Owed to you",
                        amountPaise: receivablePaise,
                        symbol: PocketIcons.Status.pendingReceivable,
                        accentColor: PocketColors.receivableText,
                        tintColor: PocketColors.softMint
                    )

                    balanceTile(
                        title: "Payable",
                        subtitle: "You owe",
                        amountPaise: payablePaise,
                        symbol: PocketIcons.Status.pendingPayable,
                        accentColor: PocketColors.warningText,
                        tintColor: PocketColors.amberTint
                    )
                }
            }

            HStack(spacing: PocketSpacing.xs) {
                Text("Net outstanding")
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                Spacer(minLength: PocketSpacing.xs)
                Text(netSummaryText)
                    .pocketText(.rowAmount, color: netColor)
            }
            .padding(.top, PocketSpacing.xxs)
            .pocketAccessibleElement(
                label: "Net outstanding balance",
                value: spokenNetSummary
            )
        }
    }

    private func balanceTile(
        title: String,
        subtitle: String,
        amountPaise: Int64,
        symbol: String,
        accentColor: Color,
        tintColor: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            HStack(spacing: PocketSpacing.xxs) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accentColor)
                    .accessibilityHidden(true)
                Text(title)
                    .pocketText(.caption, color: PocketColors.textPrimary)
            }

            Text(CurrencyFormatter.format(amountPaise))
                .pocketText(.cardMetric, color: PocketColors.textPrimary)
                .minimumScaleFactor(0.8)
                .lineLimit(1)

            Text(subtitle)
                .pocketText(.caption, color: PocketColors.textSecondary)
        }
        .padding(PocketSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tintColor)
        .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
        .pocketAccessibleElement(
            label: "\(title), \(subtitle)",
            value: CurrencyFormatter.formatSpoken(amountPaise)
        )
    }

    private var emptyState: some View {
        HStack(spacing: PocketSpacing.sm) {
            Image(systemName: PocketIcons.Navigation.groups)
                .font(.title3.weight(.semibold))
                .foregroundStyle(PocketColors.primary)
                .frame(width: 36, height: 36)
                .background(PocketColors.softMint)
                .clipShape(Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text("No shared balances yet")
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                Text("Add friends and split bills locally to see what you are owed or owe.")
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var netSummaryText: String {
        if netOutstandingPaise > 0 {
            return "+\(CurrencyFormatter.format(netOutstandingPaise))"
        } else if netOutstandingPaise < 0 {
            return CurrencyFormatter.format(netOutstandingPaise)
        } else {
            return "Settled (₹0.00)"
        }
    }

    private var netColor: Color {
        if netOutstandingPaise > 0 {
            return PocketColors.receivableText
        } else if netOutstandingPaise < 0 {
            return PocketColors.warningText
        } else {
            return PocketColors.textSecondary
        }
    }

    private var spokenNetSummary: String {
        if netOutstandingPaise > 0 {
            return "Net owed to you \(CurrencyFormatter.formatSpoken(netOutstandingPaise))"
        } else if netOutstandingPaise < 0 {
            return "Net you owe \(CurrencyFormatter.formatSpokenMagnitude(netOutstandingPaise))"
        } else {
            return "All balances settled"
        }
    }
}
