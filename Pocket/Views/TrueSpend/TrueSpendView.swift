import SwiftUI
import SwiftData

/// Dedicated TrueSpend screen explaining personal consumption, cash paid out of pocket,
/// receivables, payables, shared-bill breakdowns, and separate settlement history.
public struct TrueSpendView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var viewModel = TrueSpendViewModel()
    @State private var preferences = PocketPreferencesStore.shared

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    private let refreshToken: Int

    public init(refreshToken: Int = 0) {
        self.refreshToken = refreshToken
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PocketSpacing.md) {
                periodSelector

                if let errorMessage = viewModel.errorMessage {
                    errorCard(errorMessage)
                }

                if viewModel.state.hasAnyTransactions {
                    heroSummaryCard
                    flowRelationshipCard
                    balancePositionsCard
                    sharedBillsExplanationSection
                    settlementHistorySection
                } else {
                    emptyStateCard
                }
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .navigationTitle("TrueSpend")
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
            viewModel.updateCalendar(preferences.calendar())
            viewModel.refresh(using: modelContext)
        }
        .onChange(of: viewModel.selectedPeriod) { _, newOption in
            withAnimation(PocketTheme.standardAnimation(reduceMotion: reduceMotion)) {
                viewModel.selectPeriod(newOption)
            }
        }
    }

    // MARK: - Sections

    private var periodSelector: some View {
        Picker("TrueSpend period", selection: $viewModel.selectedPeriod) {
            ForEach(DashboardPeriodOption.allCases) { option in
                Text(option.rawValue).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("TrueSpend period")
        .accessibilityIdentifier(PocketAccessibilityID.pickerTrueSpendPeriod)
    }

    private var heroSummaryCard: some View {
        let summary = viewModel.state.summary

        return PocketCard(style: .elevated) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.xs) {
                    Text("Personal TrueSpend")
                        .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    Spacer(minLength: PocketSpacing.xs)
                    Text(viewModel.state.activePeriod.displayTitle())
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }

                Text(CurrencyFormatter.format(summary.trueSpendPaise))
                    .pocketText(.heroAmount, color: PocketColors.textPrimary)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)

                if let change = viewModel.state.periodChange {
                    periodChangeBadge(change)
                }

                Text("Your real personal consumption: personal expenses plus only your assigned share of shared bills.")
                    .pocketText(.caption, color: PocketColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .pocketAccessibleElement(
            label: "Personal TrueSpend for \(viewModel.state.activePeriod.displayTitle())",
            value: CurrencyFormatter.formatSpoken(summary.trueSpendPaise)
        )
    }

    private var flowRelationshipCard: some View {
        let summary = viewModel.state.summary

        return PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("How your money breaks down")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                metricDefinitionRow(
                    title: "Personal expenses",
                    subtitle: "Spent solely for yourself",
                    amountPaise: summary.personalExpensePaise,
                    color: PocketColors.textPrimary
                )
                Divider().overlay(PocketColors.primary.opacity(0.15))

                metricDefinitionRow(
                    title: "Your share of shared bills",
                    subtitle: "Only your slice of split expenses",
                    amountPaise: summary.sharedUserSharePaise,
                    color: PocketColors.textPrimary
                )
                Divider().overlay(PocketColors.primary.opacity(0.15))

                metricDefinitionRow(
                    title: "Cash paid by you",
                    subtitle: "Out-of-pocket payments (includes fronted amounts)",
                    amountPaise: summary.cashPaidByUserPaise,
                    color: PocketColors.textSecondary
                )
            }
        }
    }

    private var balancePositionsCard: some View {
        let summary = viewModel.state.summary

        return PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Outstanding balances")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                metricDefinitionRow(
                    title: "Receivable",
                    subtitle: "Money friends owe you (including unsettled archived bills)",
                    amountPaise: summary.totalReceivablesPaise,
                    color: PocketColors.receivableText
                )
                Divider().overlay(PocketColors.border)

                metricDefinitionRow(
                    title: "Payable",
                    subtitle: "Money you owe friends for bills they paid",
                    amountPaise: summary.totalPayablesPaise,
                    color: PocketColors.warningText
                )
                Divider().overlay(PocketColors.border)

                metricDefinitionRow(
                    title: "Net position",
                    subtitle: "Receivables minus payables (settlements do not change TrueSpend)",
                    amountPaise: summary.netOutstandingBalancePaise,
                    color: summary.netOutstandingBalancePaise >= 0 ? PocketColors.receivableText : PocketColors.warningText,
                    showPlusSign: true
                )
            }
        }
    }

    private var sharedBillsExplanationSection: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Shared bill explanations")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            if viewModel.state.sharedExplanations.isEmpty {
                PocketCard(style: .standard) {
                    Text("No shared bills in this period. Personal expenses count 100% toward TrueSpend with ₹0.00 owed or receivable.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ForEach(viewModel.state.sharedExplanations) { item in
                    sharedBillCard(item)
                }
            }
        }
    }

    private func sharedBillCard(_ item: SharedExpenseExplanationItem) -> some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.sm) {
                    Image(systemName: item.category.symbolName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(PocketColors.primary)
                        .frame(width: 32, height: 32)
                        .background(PocketColors.softMint)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                        HStack(spacing: PocketSpacing.xs) {
                            Text(item.title)
                                .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                            if item.isArchived {
                                Text("Archived")
                                    .pocketText(.microBadge, color: PocketColors.textSecondary)
                                    .padding(.horizontal, PocketSpacing.xs)
                                    .padding(.vertical, 2)
                                    .background(PocketColors.surfaceSecondary)
                                    .clipShape(Capsule())
                            }
                        }
                        Text("\(Self.dateFormatter.string(from: item.date)) • Paid by \(item.paidByName)")
                            .pocketText(.caption, color: PocketColors.textSecondary)
                    }
                }

                VStack(spacing: PocketSpacing.xxs) {
                    compactPairRow("Total bill", amount: item.totalBillPaise)
                    compactPairRow("Your share (TrueSpend)", amount: item.userSharePaise, highlight: true)
                    compactPairRow("Paid by you", amount: item.amountPaidByUserPaise)
                    compactPairRow(
                        item.remainingObligationPaise >= 0 ? "Owed to you" : "You owe",
                        amount: CurrencyFormatter.clampedAbsolutePaise(item.remainingObligationPaise)
                    )
                }

                HStack(spacing: PocketSpacing.xs) {
                    Image(systemName: progressSymbol(item.settlementProgress))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(progressColor(item.settlementProgress))
                        .accessibilityHidden(true)
                    Text(item.settlementProgress.label)
                        .pocketText(.caption, color: PocketColors.textPrimary)
                }
                .padding(.horizontal, PocketSpacing.xs)
                .padding(.vertical, PocketSpacing.xxs)
                .background(PocketColors.surfaceSecondary)
                .clipShape(Capsule())

                Text(item.plainExplanation)
                    .pocketText(.caption, color: PocketColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var settlementHistorySection: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Settlement history")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            Text("Settlements adjust balances only—they are never counted as new expenses or TrueSpend. Settled reduces balances; Pending does not reduce balances yet; Cancelled is ignored.")
                .pocketText(.caption, color: PocketColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if viewModel.state.settlementHistory.isEmpty {
                PocketCard(style: .standard) {
                    Text("No settlements recorded yet.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                }
            } else {
                PocketCard(style: .standard, padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(viewModel.state.settlementHistory.enumerated()), id: \.element.id) { index, item in
                            settlementRow(item)
                            if index < viewModel.state.settlementHistory.count - 1 {
                                Divider().overlay(PocketColors.border)
                            }
                        }
                    }
                }
            }
        }
    }

    private func settlementRow(_ item: SettlementHistoryItem) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: PocketSpacing.sm) {
                settlementIdentityBlock(item)

                Spacer(minLength: PocketSpacing.xs)

                settlementAmountBlock(item, alignment: .trailing)
            }

            VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                settlementIdentityBlock(item)
                settlementAmountBlock(item, alignment: .leading)
            }
        }
        .padding(.horizontal, PocketSpacing.md)
        .padding(.vertical, PocketSpacing.sm)
        .pocketAccessibleElement(
            label: "\(item.direction.displayName), \(item.counterpartyName), \(item.statusLabel)",
            value: CurrencyFormatter.formatSpoken(item.amountPaise)
        )
    }

    private func settlementIdentityBlock(_ item: SettlementHistoryItem) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text("\(item.direction.displayName) • \(item.counterpartyName)")
                .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
            Text(settlementSubtitle(item))
                .pocketText(.caption, color: PocketColors.textSecondary)
        }
    }

    private func settlementAmountBlock(_ item: SettlementHistoryItem, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: PocketSpacing.xxs) {
            Text(CurrencyFormatter.format(item.amountPaise))
                .pocketText(.rowAmount, color: PocketColors.textPrimary)

            Text(item.statusLabel)
                .pocketText(.microBadge, color: PocketColors.textPrimary)
                .padding(.horizontal, PocketSpacing.xs)
                .padding(.vertical, 2)
                .background(statusTint(item.status))
                .clipShape(Capsule())
        }
    }

    private var emptyStateCard: some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.sm) {
                    Image(systemName: PocketIcons.Status.trueSpend)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(PocketColors.primary)
                        .frame(width: 36, height: 36)
                        .background(PocketColors.softMint)
                        .clipShape(Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                        Text("No TrueSpend activity yet")
                            .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                        Text("Log personal or shared expenses to see how your personal consumption compares with cash paid and friend balances.")
                            .pocketText(.secondary, color: PocketColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func metricDefinitionRow(
        title: String,
        subtitle: String,
        amountPaise: Int64,
        color: Color,
        showPlusSign: Bool = false
    ) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: PocketSpacing.sm) {
                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text(title)
                        .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                    Text(subtitle)
                        .pocketText(.caption, color: PocketColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: PocketSpacing.xs)
                Text(CurrencyFormatter.format(amountPaise, showPlusSign: showPlusSign))
                    .pocketText(.rowAmount, color: color)
            }

            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text(title)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                Text(CurrencyFormatter.format(amountPaise, showPlusSign: showPlusSign))
                    .pocketText(.rowAmount, color: color)
                Text(subtitle)
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
        .pocketAccessibleElement(
            label: "\(title), \(subtitle)",
            value: CurrencyFormatter.formatSpoken(amountPaise)
        )
    }

    private func compactPairRow(_ label: String, amount: Int64, highlight: Bool = false) -> some View {
        HStack {
            Text(label)
                .pocketText(.caption, color: highlight ? PocketColors.textPrimary : PocketColors.textSecondary)
            Spacer()
            Text(CurrencyFormatter.format(amount))
                .pocketText(.caption, color: highlight ? PocketColors.receivableText : PocketColors.textPrimary)
        }
    }

    private func periodChangeBadge(_ change: PeriodSpendingChange) -> some View {
        let symbol: String
        let text: String
        let tint: Color
        switch change.direction {
        case .increased:
            symbol = "arrow.up.right"
            let pct = change.percentageBasisPoints < 100 ? "less than 1%" : "\(change.percentageBasisPoints / 100)%"
            text = "Up \(pct) \(change.comparisonLabel)"
            tint = PocketColors.coralTint
        case .decreased:
            symbol = "arrow.down.left"
            let pct = change.percentageBasisPoints < 100 ? "less than 1%" : "\(change.percentageBasisPoints / 100)%"
            text = "Down \(pct) \(change.comparisonLabel)"
            tint = PocketColors.greenTint
        case .unchanged:
            symbol = "equal"
            text = "Same \(change.comparisonLabel)"
            tint = PocketColors.surfaceSecondary
        }

        return HStack(spacing: PocketSpacing.xxs) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(PocketColors.textPrimary)
                .accessibilityHidden(true)
            Text(text)
                .pocketText(.caption, color: PocketColors.textPrimary)
        }
        .padding(.horizontal, PocketSpacing.xs)
        .padding(.vertical, PocketSpacing.xxs)
        .background(tint)
        .clipShape(Capsule())
    }

    private func settlementSubtitle(_ item: SettlementHistoryItem) -> String {
        let dateText = Self.dateFormatter.string(from: item.date)
        let statusMeaning: String
        switch item.status {
        case .settled:
            statusMeaning = "Applied to balance"
        case .pending:
            statusMeaning = "Pending — balance unchanged"
        case .cancelled:
            statusMeaning = "Cancelled — ignored"
        }

        if let related = item.relatedExpenseTitle {
            return "\(dateText) • For \(related) • \(statusMeaning)"
        }
        return "\(dateText) • \(statusMeaning)"
    }

    private func statusTint(_ status: SettlementStatus) -> Color {
        switch status {
        case .settled: return PocketColors.softMint
        case .pending: return PocketColors.amberTint
        case .cancelled: return PocketColors.surfaceSecondary
        }
    }

    private func progressSymbol(_ progress: SharedObligationProgress) -> String {
        switch progress {
        case .fullySettled, .noObligation: return PocketIcons.Status.settled
        case .partiallySettled: return PocketIcons.Status.budgetApproaching
        case .unsettled: return PocketIcons.Status.pendingReceivable
        }
    }

    private func progressColor(_ progress: SharedObligationProgress) -> Color {
        switch progress {
        case .fullySettled, .noObligation: return PocketColors.receivableText
        case .partiallySettled: return PocketColors.warningText
        case .unsettled: return PocketColors.receivableText
        }
    }

    private func errorCard(_ message: String) -> some View {
        PocketCard(style: .standard) {
            Text(message)
                .pocketText(.secondary, color: PocketColors.dangerText)
        }
    }
}
