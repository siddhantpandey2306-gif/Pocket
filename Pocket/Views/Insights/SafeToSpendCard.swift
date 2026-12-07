import SwiftUI

/// Dedicated reusable Safe-to-Spend spending estimate card strictly backed by an active
/// overall budget (`category == nil`). Never substitutes category budgets or fabricates predictions.
public struct SafeToSpendCard: View {
    private let forecast: SafeToSpendForecast?
    private let emptyReason: String
    private let onOpenBudgets: (() -> Void)?

    public init(
        forecast: SafeToSpendForecast?,
        emptyReason: String,
        onOpenBudgets: (() -> Void)? = nil
    ) {
        self.forecast = forecast
        self.emptyReason = emptyReason
        self.onOpenBudgets = onOpenBudgets
    }

    public var body: some View {
        PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.xs) {
                    Text("Estimated Safe-to-Spend")
                        .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                        .pocketAccessibilityHeading()

                    Spacer(minLength: PocketSpacing.xs)

                    if let forecast {
                        statusBadge(forecast)
                    }
                }

                if let forecast {
                    forecastContent(forecast)
                } else {
                    emptyStateContent
                }
            }
        }
        .accessibilityIdentifier(PocketAccessibilityID.cardSafeToSpend)
    }

    private func forecastContent(_ forecast: SafeToSpendForecast) -> some View {
        let progressStatus: PocketProgressStatus
        switch forecast.status {
        case .healthy: progressStatus = .healthy
        case .approaching: progressStatus = .approaching
        case .exceeded: progressStatus = .exceeded
        }

        let paceFraction: Double? = forecast.totalDays > 0
            ? Double(forecast.daysElapsed) / Double(forecast.totalDays)
            : nil

        return VStack(alignment: .leading, spacing: PocketSpacing.sm) {
            if forecast.remainingPaise < 0 {
                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("₹0.00 / day")
                        .pocketText(.heroAmount, color: PocketColors.dangerText)
                    Text("Budget exceeded by \(CurrencyFormatter.format(forecast.overspentPaise))")
                        .pocketText(.bodyEmphasized, color: PocketColors.dangerText)
                }
            } else {
                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("\(CurrencyFormatter.format(forecast.recommendedDailyAllowancePaise)) / day")
                        .pocketText(.heroAmount, color: PocketColors.textPrimary)
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)

                    Text(
                        forecast.isFinalDay
                            ? "Final day of period — \(CurrencyFormatter.format(forecast.remainingPaise)) remaining"
                            : "\(CurrencyFormatter.format(forecast.remainingPaise)) left across \(forecast.daysRemaining) day\(forecast.daysRemaining == 1 ? "" : "s")"
                    )
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                }
            }

            PocketProgressBar(
                usedPaise: forecast.spentPaise,
                limitPaise: forecast.limitPaise,
                paceMarker: paceFraction,
                status: progressStatus,
                showsStatusPill: false,
                accessibilityTitle: "Overall \(forecast.period.displayName.lowercased()) budget"
            )

            ViewThatFits(in: .horizontal) {
                HStack(spacing: PocketSpacing.md) {
                    metricColumn(
                        label: "Current pace",
                        value: "\(CurrencyFormatter.format(forecast.averageDailySpendingPaise))/day",
                        color: forecast.isExceedingPace ? PocketColors.warningText : PocketColors.textPrimary
                    )
                    Spacer(minLength: PocketSpacing.xs)
                    metricColumn(
                        label: "Remaining budget",
                        value: forecast.remainingPaise >= 0
                            ? CurrencyFormatter.format(forecast.remainingPaise)
                            : "-\(CurrencyFormatter.format(forecast.overspentPaise))",
                        color: forecast.remainingPaise >= 0 ? PocketColors.receivableText : PocketColors.dangerText
                    )
                    Spacer(minLength: PocketSpacing.xs)
                    metricColumn(
                        label: "Days left",
                        value: forecast.isFinalDay ? "Final day" : "\(forecast.daysRemaining) of \(forecast.totalDays)",
                        color: PocketColors.textPrimary
                    )
                }

                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                    metricColumn(
                        label: "Current pace",
                        value: "\(CurrencyFormatter.format(forecast.averageDailySpendingPaise))/day",
                        color: forecast.isExceedingPace ? PocketColors.warningText : PocketColors.textPrimary
                    )
                    metricColumn(
                        label: "Remaining budget",
                        value: forecast.remainingPaise >= 0
                            ? CurrencyFormatter.format(forecast.remainingPaise)
                            : "-\(CurrencyFormatter.format(forecast.overspentPaise))",
                        color: forecast.remainingPaise >= 0 ? PocketColors.receivableText : PocketColors.dangerText
                    )
                    metricColumn(
                        label: "Days left",
                        value: forecast.isFinalDay ? "Final day" : "\(forecast.daysRemaining) of \(forecast.totalDays)",
                        color: PocketColors.textPrimary
                    )
                }
            }

            Text("Spending estimate based on your \(forecast.period.displayName.lowercased()) overall budget (\(forecast.periodTitle)) — not a guaranteed forecast.")
                .pocketText(.caption, color: PocketColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .pocketAccessibleElement(
            label: "Estimated Safe-to-Spend",
            value: forecast.remainingPaise < 0
                ? "Zero rupees per day. Budget exceeded by \(CurrencyFormatter.formatSpoken(forecast.overspentPaise))."
                : "\(CurrencyFormatter.formatSpoken(forecast.recommendedDailyAllowancePaise)) per day across \(forecast.daysRemaining) remaining days."
        )
    }

    private var emptyStateContent: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.sm) {
            Text(emptyReason)
                .pocketText(.secondary, color: PocketColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if let onOpenBudgets {
                PocketButton("Manage Budgets", systemImage: PocketIcons.Navigation.budget, variant: .secondary) {
                    onOpenBudgets()
                }
                .accessibilityIdentifier(PocketAccessibilityID.actionOpenBudgets)
            }
        }
    }

    private func metricColumn(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .pocketText(.caption, color: PocketColors.textSecondary)
            Text(value)
                .pocketText(.rowAmount, color: color)
        }
    }

    private func statusBadge(_ forecast: SafeToSpendForecast) -> some View {
        let label: String
        let textColor: Color
        let bgColor: Color

        if forecast.status == .exceeded || forecast.remainingPaise < 0 {
            label = "Budget exceeded"
            textColor = PocketColors.dangerText
            bgColor = PocketColors.coralTint
        } else if forecast.isExceedingPace {
            label = "Exceeding pace"
            textColor = PocketColors.warningText
            bgColor = PocketColors.amberTint
        } else if forecast.isFinalDay {
            label = "Final day"
            textColor = PocketColors.receivableText
            bgColor = PocketColors.softMint
        } else {
            label = "On track"
            textColor = PocketColors.receivableText
            bgColor = PocketColors.softMint
        }

        return Text(label)
            .pocketText(.microBadge, color: textColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(bgColor)
            .clipShape(Capsule())
    }
}
