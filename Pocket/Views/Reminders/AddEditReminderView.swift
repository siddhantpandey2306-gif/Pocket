import SwiftUI
import SwiftData

/// Create or edit a local `PaymentReminder` with integer-paise validation,
/// optional friend/group/expense associations, and opt-in local notification scheduling.
public struct AddEditReminderView: View {
    public enum Mode: Identifiable {
        case create(
            initialFriendID: UUID? = nil,
            initialGroupID: UUID? = nil,
            initialExpenseID: UUID? = nil,
            initialAmountPaise: Int64? = nil
        )
        case edit(UUID)

        public var id: String {
            switch self {
            case .create: return "create"
            case let .edit(reminderID): return "edit-\(reminderID.uuidString)"
            }
        }
    }

    private struct FormSnapshot: Equatable {
        let titleText: String
        let amountText: String
        let scheduledDate: Date
        let repeatRule: ReminderRepeatRule
        let selectedFriendID: UUID?
        let selectedGroupID: UUID?
        let selectedExpenseID: UUID?
        let noteText: String
        let enableNotification: Bool
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel = RemindersViewModel()
    @State private var titleText: String = ""
    @State private var amountText: String = ""
    @State private var scheduledDate: Date = Date()
    @State private var repeatRule: ReminderRepeatRule = .none
    @State private var selectedFriendID: UUID?
    @State private var selectedGroupID: UUID?
    @State private var selectedExpenseID: UUID?
    @State private var loadedSettlementID: UUID?
    @State private var noteText: String = ""
    @State private var enableNotification: Bool = true

    @State private var availableExpenses: [(id: UUID, title: String)] = []
    @State private var validationError: String?
    @State private var isSaving: Bool = false
    @State private var didLoadInitial: Bool = false
    @State private var dirtyState = PocketFormDirtyState(
        baseline: FormSnapshot(
            titleText: "",
            amountText: "",
            scheduledDate: Date(),
            repeatRule: .none,
            selectedFriendID: nil,
            selectedGroupID: nil,
            selectedExpenseID: nil,
            noteText: "",
            enableNotification: true
        )
    )
    @State private var isShowingDiscardConfirmation = false

    private let mode: Mode
    private let onSaved: ((String?) -> Void)?

    public init(mode: Mode, onSaved: ((String?) -> Void)? = nil) {
        self.mode = mode
        self.onSaved = onSaved

        if case let .create(initialFriendID, initialGroupID, initialExpenseID, initialAmountPaise) = mode {
            _selectedFriendID = State(initialValue: initialFriendID)
            _selectedGroupID = State(initialValue: initialGroupID)
            _selectedExpenseID = State(initialValue: initialExpenseID)
            if let initialAmountPaise, initialAmountPaise > 0 {
                _amountText = State(
                    initialValue: CurrencyFormatter.editableDecimalString(from: initialAmountPaise, trimZeroPaise: true)
                )
            }
        }
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: PocketSpacing.md) {
                    if let validationError {
                        errorBanner(validationError)
                    }

                    reminderDetailsCard
                    associationsCard
                    notificationAndNotesCard

                    PocketButton(
                        isEditing ? "Save Reminder" : "Create Reminder",
                        systemImage: PocketIcons.Status.reminder,
                        isDisabled: isSaving
                    ) {
                        saveReminder()
                    }
                    .accessibilityIdentifier(PocketAccessibilityID.formSaveButton)
                }
                .padding(.horizontal, PocketSpacing.screenHorizontal)
                .padding(.vertical, PocketSpacing.md)
            }
            .pocketDecimalKeyboardSupport()
            .pocketCanvasBackground()
            .navigationTitle(isEditing ? "Edit Reminder" : "New Reminder")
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
                await loadInitialDataIfNeeded()
            }
            .onChange(of: currentSnapshot) { _, updated in
                guard didLoadInitial else { return }
                dirtyState.update(updated)
            }
            .pocketUnsavedChangesProtection(
                hasUnsavedChanges: dirtyState.isDirty,
                isShowingDiscardConfirmation: $isShowingDiscardConfirmation
            ) {
                dismiss()
            }
        }
    }

    // MARK: - Cards

    private var reminderDetailsCard: some View {
        let minimumDate = Calendar.current.startOfDay(for: Date())

        return PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Reminder Details")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Title")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                    TextField("e.g. Collect Goa hotel share", text: $titleText)
                        .padding(PocketSpacing.sm)
                        .background(PocketColors.surfaceSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                        .accessibilityLabel("Reminder title")
                        .accessibilityIdentifier(PocketAccessibilityID.formTitleField)
                }

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Amount (₹)")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                    TextField("0.00", text: $amountText)
                        .keyboardType(.decimalPad)
                        .pocketText(.cardMetric, color: PocketColors.textPrimary)
                        .padding(PocketSpacing.sm)
                        .background(PocketColors.surfaceSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                        .accessibilityLabel("Reminder amount")
                        .accessibilityIdentifier(PocketAccessibilityID.formAmountField)
                }

                DatePicker(
                    "Due Date",
                    selection: $scheduledDate,
                    in: minimumDate...,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .tint(PocketColors.primary)
                .frame(minHeight: PocketSpacing.minTouchTarget)

                Picker("Repeat", selection: $repeatRule) {
                    ForEach(ReminderRepeatRule.allCases, id: \.rawValue) { rule in
                        Text(rule.displayName).tag(rule)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Repeat cadence")
            }
        }
    }

    private var associationsCard: some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Optional Obligation Link")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                Picker("Friend", selection: $selectedFriendID) {
                    Text("None").tag(UUID?.none)
                    ForEach(viewModel.activeFriends) { friend in
                        Text(friend.name).tag(UUID?.some(friend.id))
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: PocketSpacing.minTouchTarget)

                Picker("Group", selection: $selectedGroupID) {
                    Text("None").tag(UUID?.none)
                    ForEach(viewModel.activeGroups) { group in
                        Label(group.name, systemImage: group.symbolName).tag(UUID?.some(group.id))
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: PocketSpacing.minTouchTarget)

                if !availableExpenses.isEmpty {
                    Picker("Related Shared Expense", selection: $selectedExpenseID) {
                        Text("None").tag(UUID?.none)
                        ForEach(availableExpenses, id: \.id) { expense in
                            Text(expense.title).tag(UUID?.some(expense.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(minHeight: PocketSpacing.minTouchTarget)
                }

                Text("Linked reminders automatically mark Completed when settled via Settlements without creating duplicate transactions.")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
    }

    private var notificationAndNotesCard: some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Toggle("Schedule Local Notification", isOn: $enableNotification)
                    .tint(PocketColors.primary)
                    .frame(minHeight: PocketSpacing.minTouchTarget)

                Text("Lock-screen alerts show only the reminder title and never display notes or account balances.")
                    .pocketText(.caption, color: PocketColors.textSecondary)

                Divider()

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Note (Optional)")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                    TextField("Stored privately inside Pocket only", text: $noteText, axis: .vertical)
                        .lineLimit(2...4)
                        .padding(PocketSpacing.sm)
                        .background(PocketColors.surfaceSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                        .accessibilityLabel("Reminder note")
                }
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        PocketCard {
            HStack(spacing: PocketSpacing.xs) {
                Image(systemName: PocketIcons.Status.budgetExceeded)
                    .foregroundStyle(PocketColors.coral)
                    .accessibilityHidden(true)
                Text(message)
                    .pocketText(.secondary, color: PocketColors.textPrimary)
            }
        }
    }

    // MARK: - Helpers & Actions

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var currentSnapshot: FormSnapshot {
        FormSnapshot(
            titleText: titleText,
            amountText: amountText,
            scheduledDate: scheduledDate,
            repeatRule: repeatRule,
            selectedFriendID: selectedFriendID,
            selectedGroupID: selectedGroupID,
            selectedExpenseID: selectedExpenseID,
            noteText: noteText,
            enableNotification: enableNotification
        )
    }

    private func loadInitialDataIfNeeded() async {
        guard !didLoadInitial else { return }

        do {
            try await viewModel.syncSettledObligations(in: modelContext)
        } catch {
            if validationError == nil {
                validationError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
        do {
            let expenses = try modelContext.fetch(
                FetchDescriptor<Expense>(sortBy: [SortDescriptor(\Expense.date, order: .reverse)])
            )
            availableExpenses = expenses
                .filter { $0.isShared && !$0.isVoided }
                .map { ($0.id, $0.title) }
        } catch {
            availableExpenses = []
        }

        if case let .edit(reminderID) = mode {
            do {
                if let detail = try await viewModel.loadDetail(id: reminderID, from: modelContext) {
                    titleText = detail.title
                    amountText = CurrencyFormatter.editableDecimalString(from: detail.amountPaise, trimZeroPaise: true)
                    scheduledDate = detail.scheduledDate
                    repeatRule = detail.repeatRule
                    selectedFriendID = detail.friendID
                    selectedGroupID = detail.groupID
                    selectedExpenseID = detail.relatedExpenseID
                    loadedSettlementID = detail.relatedSettlementID
                    noteText = detail.note
                    enableNotification = detail.isNotificationScheduled
                } else {
                    validationError = ReminderFormError.recordNotFound.localizedDescription
                }
            } catch {
                validationError = error.localizedDescription
            }
        }

        dirtyState.resetBaseline(to: currentSnapshot)
        didLoadInitial = true
    }

    private func saveReminder() {
        guard !isSaving else { return }
        validationError = nil
        isSaving = true

        Task {
            defer { isSaving = false }
            do {
                switch mode {
                case .create:
                    _ = try await viewModel.createReminder(
                        title: titleText,
                        amountText: amountText,
                        scheduledDate: scheduledDate,
                        repeatRule: repeatRule,
                        friendID: selectedFriendID,
                        groupID: selectedGroupID,
                        relatedExpenseID: selectedExpenseID,
                        note: noteText,
                        enableNotification: enableNotification,
                        in: modelContext
                    )
                case let .edit(reminderID):
                    try await viewModel.updateReminder(
                        id: reminderID,
                        title: titleText,
                        amountText: amountText,
                        scheduledDate: scheduledDate,
                        repeatRule: repeatRule,
                        friendID: selectedFriendID,
                        groupID: selectedGroupID,
                        relatedExpenseID: selectedExpenseID,
                        relatedSettlementID: loadedSettlementID,
                        note: noteText,
                        enableNotification: enableNotification,
                        in: modelContext
                    )
                }

                dirtyState.markSaved()
                onSaved?(viewModel.lastScheduleNotice)
                dismiss()
            } catch {
                validationError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
