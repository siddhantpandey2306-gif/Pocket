import SwiftUI
import SwiftData

/// Modal sheet for recording a user-relative settlement (`friendPaidUser` or `userPaidFriend`)
/// as either `Settled` (confirmed) or `Pending` (unconfirmed).
public struct RecordSettlementSheet: View {
    private struct FormSnapshot: Equatable {
        let selectedFriendID: UUID?
        let selectedDirection: SettlementDirection
        let amountText: String
        let selectedStatus: SettlementStatus
        let selectedDate: Date
        let selectedGroupID: UUID?
        let noteText: String
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel = GroupsViewModel()
    @State private var selectedFriendID: UUID?
    @State private var selectedDirection: SettlementDirection
    @State private var amountText: String
    @State private var selectedStatus: SettlementStatus = .pending
    @State private var selectedDate: Date = Date()
    @State private var selectedGroupID: UUID?
    @State private var noteText: String = ""
    @State private var validationError: String?
    @State private var isConfirmingSettledPayment = false
    @State private var dirtyState: PocketFormDirtyState<FormSnapshot>
    @State private var hasInitializedBaseline = false
    @State private var isShowingDiscardConfirmation = false
    @State private var isSaving = false

    private let relatedExpenseID: UUID?
    private let onSaved: (() -> Void)?

    public init(
        initialFriendID: UUID? = nil,
        initialDirection: SettlementDirection = .friendPaidUser,
        initialAmountPaise: Int64? = nil,
        initialGroupID: UUID? = nil,
        relatedExpenseID: UUID? = nil,
        onSaved: (() -> Void)? = nil
    ) {
        let initialAmountText: String
        if let initialAmountPaise, initialAmountPaise > 0 {
            initialAmountText = CurrencyFormatter.editableDecimalString(from: initialAmountPaise, trimZeroPaise: true)
        } else {
            initialAmountText = ""
        }
        let initialDate = Date()

        _selectedFriendID = State(initialValue: initialFriendID)
        _selectedDirection = State(initialValue: initialDirection)
        _amountText = State(initialValue: initialAmountText)
        _selectedDate = State(initialValue: initialDate)
        _selectedGroupID = State(initialValue: initialGroupID)
        _dirtyState = State(
            initialValue: PocketFormDirtyState(
                baseline: FormSnapshot(
                    selectedFriendID: initialFriendID,
                    selectedDirection: initialDirection,
                    amountText: initialAmountText,
                    selectedStatus: .pending,
                    selectedDate: initialDate,
                    selectedGroupID: initialGroupID,
                    noteText: ""
                )
            )
        )
        self.relatedExpenseID = relatedExpenseID
        self.onSaved = onSaved
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: PocketSpacing.md) {
                    if let validationError {
                        PocketCard {
                            HStack(spacing: PocketSpacing.xs) {
                                Image(systemName: PocketIcons.Status.budgetExceeded)
                                    .foregroundStyle(PocketColors.coral)
                                    .accessibilityHidden(true)
                                Text(validationError)
                                    .pocketText(.secondary, color: PocketColors.textPrimary)
                            }
                        }
                    }

                    friendAndDirectionCard
                    amountAndStatusCard
                    contextCard

                    PocketButton(
                        selectedStatus == .pending
                            ? "Record Pending Settlement"
                            : "Confirm Payment & Settle",
                        systemImage: selectedStatus == .pending ? "clock.badge.checkmark" : PocketIcons.Status.settled,
                        isDisabled: selectedFriendID == nil || isSaving
                    ) {
                        handleSaveTap()
                    }
                    .accessibilityIdentifier(PocketAccessibilityID.formSaveButton)
                }
                .padding(.horizontal, PocketSpacing.screenHorizontal)
                .padding(.vertical, PocketSpacing.md)
            }
            .pocketDecimalKeyboardSupport()
            .pocketCanvasBackground()
            .navigationTitle("Record Settlement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        if dirtyState.isDirty {
                            isShowingDiscardConfirmation = true
                        } else {
                            dismiss()
                        }
                    }
                    .accessibilityIdentifier(PocketAccessibilityID.formCancelButton)
                }
            }
            .task {
                if !hasInitializedBaseline {
                    viewModel.refresh(using: modelContext)
                    if selectedFriendID == nil {
                        selectedFriendID = selectableFriends.first?.id
                    }
                    dirtyState.resetBaseline(to: currentSnapshot)
                    hasInitializedBaseline = true
                }
            }
            .onChange(of: currentSnapshot) { _, updated in
                guard hasInitializedBaseline else { return }
                dirtyState.update(updated)
            }
            .pocketUnsavedChangesProtection(
                hasUnsavedChanges: dirtyState.isDirty,
                isShowingDiscardConfirmation: $isShowingDiscardConfirmation
            ) {
                dismiss()
            }
            .confirmationDialog(
                "Confirm Payment Completed?",
                isPresented: $isConfirmingSettledPayment,
                titleVisibility: .visible
            ) {
                Button("Yes, Payment Happened — Mark Settled") {
                    saveSettlement()
                }
                Button("Record as Pending Instead") {
                    selectedStatus = .pending
                    saveSettlement()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Marking this settlement as Settled immediately reduces confirmed balances. Continue only if this payment has already been completed.")
            }
        }
    }

    // MARK: - Sections

    private var friendAndDirectionCard: some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Counterparty")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                if selectableFriends.isEmpty {
                    Text("Add a friend first before recording a settlement.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                } else {
                    Picker("Friend", selection: $selectedFriendID) {
                        ForEach(selectableFriends) { friend in
                            Text(friend.isArchived ? "\(friend.name) (Archived)" : friend.name)
                                .tag(UUID?.some(friend.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(minHeight: PocketSpacing.minTouchTarget)
                }

                Divider()

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Direction")
                        .pocketText(.caption, color: PocketColors.textSecondary)

                    Picker("Direction", selection: $selectedDirection) {
                        ForEach(SettlementDirection.allCases, id: \.rawValue) { direction in
                            Text(direction.displayName).tag(direction)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Settlement direction")

                    Text(directionExplanation)
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }
            }
        }
    }

    private var amountAndStatusCard: some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Amount & Status")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Amount (₹)")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                    TextField("0.00", text: $amountText)
                        .keyboardType(.decimalPad)
                        .pocketText(.cardMetric, color: PocketColors.textPrimary)
                        .padding(PocketSpacing.sm)
                        .background(PocketColors.surfaceSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                        .accessibilityLabel("Settlement amount")
                        .accessibilityIdentifier(PocketAccessibilityID.formAmountField)
                }

                Divider()

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Status")
                        .pocketText(.caption, color: PocketColors.textSecondary)

                    Picker("Status", selection: $selectedStatus) {
                        Text("Pending").tag(SettlementStatus.pending)
                        Text("Confirmed Paid").tag(SettlementStatus.settled)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Settlement status")

                    Text(
                        selectedStatus == .settled
                            ? "Requires confirmation that payment has already happened. Confirmed settlements update outstanding balances immediately and stay separate from spending."
                            : "Records a pending settlement for tracking without reducing confirmed balances until you tap Confirm Settled later."
                    )
                    .pocketText(.caption, color: PocketColors.textSecondary)
                }

                DatePicker("Date", selection: $selectedDate, displayedComponents: .date)
                    .frame(minHeight: PocketSpacing.minTouchTarget)
            }
        }
    }

    private var contextCard: some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Optional Context")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                Picker("Group", selection: $selectedGroupID) {
                    Text("No Group").tag(UUID?.none)
                    ForEach(viewModel.activeGroups) { group in
                        Label(group.name, systemImage: group.symbolName)
                            .tag(UUID?.some(group.id))
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: PocketSpacing.minTouchTarget)

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Note (Optional)")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                    TextField("e.g. UPI transfer", text: $noteText)
                        .padding(PocketSpacing.sm)
                        .background(PocketColors.surfaceSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                        .accessibilityLabel("Settlement note")
                }
            }
        }
    }

    // MARK: - Helpers

    private var selectableFriends: [FriendListItem] {
        // Keep archived friends selectable if pre-selected for settling legacy balances.
        let archivedSelected = viewModel.archivedFriends.filter { $0.id == selectedFriendID }
        return viewModel.activeFriends + archivedSelected
    }

    private var directionExplanation: String {
        switch selectedDirection {
        case .friendPaidUser:
            return "Reduces what this friend owes you."
        case .userPaidFriend:
            return "Reduces what you owe this friend."
        }
    }

    private func handleSaveTap() {
        validationError = nil
        guard selectedFriendID != nil else {
            validationError = "Please select a friend for this settlement."
            return
        }
        guard let amountPaise = CurrencyFormatter.parseToPaise(amountText), amountPaise > 0 else {
            validationError = GroupsFormError.invalidSettlementAmount.errorDescription
            return
        }

        if selectedStatus == .settled {
            isConfirmingSettledPayment = true
        } else {
            saveSettlement()
        }
    }

    private var currentSnapshot: FormSnapshot {
        FormSnapshot(
            selectedFriendID: selectedFriendID,
            selectedDirection: selectedDirection,
            amountText: amountText,
            selectedStatus: selectedStatus,
            selectedDate: selectedDate,
            selectedGroupID: selectedGroupID,
            noteText: noteText
        )
    }

    private func saveSettlement() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        validationError = nil
        guard let friendID = selectedFriendID else {
            validationError = "Please select a friend for this settlement."
            return
        }

        do {
            try viewModel.recordSettlement(
                friendID: friendID,
                direction: selectedDirection,
                amountText: amountText,
                status: selectedStatus,
                date: selectedDate,
                note: noteText,
                groupID: selectedGroupID,
                relatedExpenseID: relatedExpenseID,
                in: modelContext
            )
            dirtyState.markSaved()
            onSaved?()
            dismiss()
        } catch {
            validationError = error.localizedDescription
        }
    }
}
