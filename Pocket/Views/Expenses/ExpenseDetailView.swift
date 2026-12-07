import SwiftUI
import SwiftData

/// Detailed view of a personal or shared expense supporting safe Edit and Delete/Archive actions.
public struct ExpenseDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel = ExpensesViewModel()
    @State private var detail: ExpenseDetailState?
    @State private var errorMessage: String?
    @State private var isPresentingEditSheet = false
    @State private var isConfirmingRemoval = false

    private let expenseID: UUID
    private let onChanged: (() -> Void)?

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter
    }()

    public init(expenseID: UUID, onChanged: (() -> Void)? = nil) {
        self.expenseID = expenseID
        self.onChanged = onChanged
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PocketSpacing.md) {
                if let errorMessage {
                    errorCard(errorMessage)
                }

                if let detail {
                    summaryHeroCard(detail)
                    metadataCard(detail)

                    if !detail.splits.isEmpty {
                        participantsCard(detail)
                    }

                    if detail.settlementCount > 0 {
                        settlementHistoryNotice(detail)
                    }

                    actionsSection(detail)
                } else if errorMessage == nil {
                    notFoundCard
                }
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .navigationTitle("Expense Details")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isPresentingEditSheet) {
            AddEditExpenseView(mode: .edit(expenseID)) {
                loadDetail()
                onChanged?()
            }
        }
        .confirmationDialog(
            removalTitle,
            isPresented: $isConfirmingRemoval,
            titleVisibility: .visible
        ) {
            Button(removalConfirmButtonTitle, role: .destructive) {
                performRemoval()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(removalMessage)
        }
        .task {
            loadDetail()
        }
    }

    // MARK: - Sections

    private func summaryHeroCard(_ detail: ExpenseDetailState) -> some View {
        PocketCard(style: .elevated) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.sm) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(PocketColors.softMint)
                            .frame(width: 44, height: 44)

                        Image(systemName: detail.category.symbolName)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(PocketColors.primary)
                            .accessibilityHidden(true)
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                        HStack(spacing: PocketSpacing.xs) {
                            Text(detail.title)
                                .pocketText(.screenTitle, color: PocketColors.textPrimary)

                            if detail.isArchived {
                                Text("Archived")
                                    .pocketText(.microBadge, color: PocketColors.textSecondary)
                                    .padding(.horizontal, PocketSpacing.xs)
                                    .padding(.vertical, 2)
                                    .background(PocketColors.surfaceSecondary)
                                    .clipShape(Capsule())
                            }
                        }

                        Text(detail.expenseType == .shared ? "Shared bill" : "Personal expense")
                            .pocketText(.caption, color: PocketColors.receivableText)
                    }
                }

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text(detail.expenseType == .shared ? "Full bill amount" : "Amount")
                        .pocketText(.caption, color: PocketColors.textSecondary)

                    Text(CurrencyFormatter.format(detail.fullAmountPaise))
                        .pocketText(.heroAmount, color: PocketColors.textPrimary)
                }

                if detail.expenseType == .shared {
                    HStack(spacing: PocketSpacing.xs) {
                        Image(systemName: PocketIcons.Status.trueSpend)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PocketColors.primary)
                            .accessibilityHidden(true)

                        Text("Your share: \(CurrencyFormatter.format(detail.userSharePaise))")
                            .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                    }
                    .padding(.horizontal, PocketSpacing.sm)
                    .padding(.vertical, PocketSpacing.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PocketColors.softMint)
                    .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                }
                if detail.isArchived {
                    HStack(spacing: PocketSpacing.xs) {
                        Image(systemName: "archivebox.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PocketColors.textSecondary)
                            .accessibilityHidden(true)

                        Text("Archived: excluded from active period spending while keeping linked splits and unsettled balances intact.")
                            .pocketText(.caption, color: PocketColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, PocketSpacing.sm)
                    .padding(.vertical, PocketSpacing.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PocketColors.surfaceSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                }
            }
        }
    }

    private func metadataCard(_ detail: ExpenseDetailState) -> some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                detailRow(label: "Category", value: detail.category.displayName)
                Divider().overlay(PocketColors.border)
                detailRow(label: "Date", value: Self.dateFormatter.string(from: detail.date))
                Divider().overlay(PocketColors.border)
                detailRow(label: "Payment method", value: detail.paymentMethod.displayName)

                if let paidBy = detail.paidByName {
                    Divider().overlay(PocketColors.border)
                    detailRow(label: "Paid by", value: paidBy)
                }

                Divider().overlay(PocketColors.border)
                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Notes")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                    Text(detail.notes.isEmpty ? "No notes added." : detail.notes)
                        .pocketText(.body, color: detail.notes.isEmpty ? PocketColors.textSecondary : PocketColors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func participantsCard(_ detail: ExpenseDetailState) -> some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Participants & shares")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                ForEach(Array(detail.splits.enumerated()), id: \.element.id) { index, split in
                    HStack(spacing: PocketSpacing.sm) {
                        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                            Text(split.participantName)
                                .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                            Text(splitSubtitle(split))
                                .pocketText(.caption, color: PocketColors.textSecondary)
                        }

                        Spacer(minLength: PocketSpacing.xs)

                        Text(CurrencyFormatter.format(split.sharePaise))
                            .pocketText(.rowAmount, color: split.isUser ? PocketColors.receivableText : PocketColors.textPrimary)
                    }
                    .pocketAccessibleElement(
                        label: split.participantName,
                        value: CurrencyFormatter.formatSpoken(split.sharePaise)
                    )

                    if index < detail.splits.count - 1 {
                        Divider().overlay(PocketColors.border)
                    }
                }
            }
        }
    }

    private func settlementHistoryNotice(_ detail: ExpenseDetailState) -> some View {
        PocketCard(style: .standard) {
            HStack(spacing: PocketSpacing.sm) {
                Image(systemName: PocketIcons.Status.settled)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(PocketColors.primary)
                    .accessibilityHidden(true)

                Text("This expense has \(detail.settlementCount) linked settlement record\(detail.settlementCount == 1 ? "" : "s"). Archiving preserves financial history.")
                    .pocketText(.caption, color: PocketColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func actionsSection(_ detail: ExpenseDetailState) -> some View {
        VStack(spacing: PocketSpacing.sm) {
            PocketButton(
                "Edit Expense",
                systemImage: PocketIcons.Action.edit,
                variant: .secondary
            ) {
                isPresentingEditSheet = true
            }

            if !detail.isArchived {
                PocketButton(
                    detail.requiresArchiveInsteadOfDelete ? "Archive Expense" : "Delete Expense",
                    systemImage: PocketIcons.Action.delete,
                    variant: .destructive
                ) {
                    isConfirmingRemoval = true
                }
            }
        }
    }

    private func detailRow(label: String, value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(label)
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                Spacer(minLength: PocketSpacing.xs)
                Text(value)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
            }
            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text(label)
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                Text(value)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
            }
        }
    }

    private func splitSubtitle(_ split: ExpenseDetailSplitRow) -> String {
        if let bps = split.basisPoints {
            let whole = bps / 100
            let frac = bps % 100
            if frac == 0 {
                return "\(split.splitType.displayName) (\(whole)%)"
            }
            let fracStr = frac < 10 ? "0\(frac)" : "\(frac)"
            return "\(split.splitType.displayName) (\(whole).\(fracStr)%)"
        }
        return split.splitType.displayName
    }

    private var notFoundCard: some View {
        PocketCard(style: .standard) {
            Text("This expense is no longer available.")
                .pocketText(.secondary, color: PocketColors.textSecondary)
        }
    }

    private func errorCard(_ message: String) -> some View {
        PocketCard(style: .standard) {
            Text(message)
                .pocketText(.secondary, color: PocketColors.dangerText)
        }
    }

    // MARK: - Removal Dialog Text & Actions

    private var removalTitle: String {
        detail?.requiresArchiveInsteadOfDelete == true ? "Archive this expense?" : "Delete this expense?"
    }

    private var removalConfirmButtonTitle: String {
        detail?.requiresArchiveInsteadOfDelete == true ? "Archive" : "Delete"
    }

    private var removalMessage: String {
        if detail?.requiresArchiveInsteadOfDelete == true {
            return "Because this expense involves shared splits or settlement history, Pocket will archive it and exclude it from active totals while preserving historical records."
        }
        return "This personal expense will be permanently removed from your local ledger."
    }

    private func loadDetail() {
        do {
            detail = try viewModel.loadDetail(id: expenseID, from: modelContext)
            errorMessage = nil
        } catch {
            errorMessage = "Unable to load expense details."
        }
    }

    private func performRemoval() {
        do {
            _ = try viewModel.deleteOrArchiveExpense(id: expenseID, in: modelContext)
            onChanged?()
            dismiss()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "Could not update expense."
        }
    }
}
