import SwiftUI
import SwiftData

/// Create or edit an expense using strict integer-paise validation and SwiftData persistence.
public struct AddEditExpenseView: View {
    public enum Mode: Equatable {
        case create
        case edit(UUID)
    }

    private struct FormSnapshot: Equatable {
        let title: String
        let amountText: String
        let category: ExpenseCategory
        let date: Date
        let paymentMethod: PaymentMethod
        let notes: String
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel = ExpensesViewModel()
    @State private var title: String = ""
    @State private var amountText: String = ""
    @State private var category: ExpenseCategory = .foodAndDining
    @State private var date: Date = Date()
    @State private var paymentMethod: PaymentMethod = .upi
    @State private var notes: String = ""
    @State private var isSharedExpense: Bool = false
    @State private var validationError: String?
    @State private var didLoadExisting = false
    @State private var dirtyState = PocketFormDirtyState(
        baseline: FormSnapshot(
            title: "",
            amountText: "",
            category: .foodAndDining,
            date: Date(),
            paymentMethod: .upi,
            notes: ""
        )
    )
    @State private var isShowingDiscardConfirmation = false
    @State private var isSaving = false

    private let mode: Mode
    private let onSaved: (() -> Void)?

    public init(mode: Mode, onSaved: (() -> Void)? = nil) {
        self.mode = mode
        self.onSaved = onSaved
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: PocketSpacing.md) {
                    if let validationError {
                        validationBanner(validationError)
                    }

                    amountCard

                    detailsCard

                    notesCard

                    PocketButton(
                        isEditing ? "Save Changes" : "Save Expense",
                        systemImage: PocketIcons.Status.settled,
                        variant: .primary,
                        isDisabled: isSaving
                    ) {
                        saveExpense()
                    }
                    .accessibilityIdentifier(PocketAccessibilityID.formSaveButton)
                }
                .padding(.horizontal, PocketSpacing.screenHorizontal)
                .padding(.vertical, PocketSpacing.md)
            }
            .pocketDecimalKeyboardSupport()
            .pocketCanvasBackground()
            .navigationTitle(isEditing ? "Edit Expense" : "Add Expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if dirtyState.isDirty {
                            isShowingDiscardConfirmation = true
                        } else {
                            dismiss()
                        }
                    }
                    .foregroundStyle(PocketColors.textPrimary)
                    .accessibilityIdentifier(PocketAccessibilityID.formCancelButton)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveExpense()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(PocketColors.receivableText)
                    .disabled(isSaving)
                }
            }
            .task {
                loadExistingIfNeeded()
            }
            .onChange(of: currentSnapshot) { _, updated in
                guard didLoadExisting else { return }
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

    // MARK: - Form Sections

    private var amountCard: some View {
        PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                Text("Amount (INR)")
                    .pocketText(.caption, color: PocketColors.textSecondary)

                HStack(alignment: .firstTextBaseline, spacing: PocketSpacing.xs) {
                    Text("₹")
                        .pocketText(.heroAmount, color: PocketColors.textPrimary)

                    TextField("0.00", text: $amountText)
                        .keyboardType(.decimalPad)
                        .pocketText(.heroAmount, color: PocketColors.textPrimary)
                        .disabled(isSharedExpense)
                        .accessibilityLabel("Expense amount in rupees")
                        .accessibilityIdentifier(PocketAccessibilityID.formAmountField)
                }

                if isSharedExpense {
                    Text("Bill amount is locked because this expense is split with friends.")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                } else if let previewPaise = CurrencyFormatter.parseToPaise(amountText), previewPaise > 0 {
                    Text("Stored as \(CurrencyFormatter.format(previewPaise))")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }
            }
        }
    }

    private var detailsCard: some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Title")
                        .pocketText(.caption, color: PocketColors.textSecondary)

                    TextField("e.g., Hostel Mess, Metro Pass", text: $title)
                        .textInputAutocapitalization(.words)
                        .pocketText(.body, color: PocketColors.textPrimary)
                        .frame(minHeight: PocketSpacing.minTouchTarget)
                        .accessibilityLabel("Expense title")
                        .accessibilityIdentifier(PocketAccessibilityID.formTitleField)
                }

                Divider().overlay(PocketColors.border)

                HStack {
                    Text("Category")
                        .pocketText(.body, color: PocketColors.textPrimary)
                    Spacer()
                    Picker("Category", selection: $category) {
                        ForEach(ExpenseCategory.allCases, id: \.self) { cat in
                            Label(cat.displayName, systemImage: cat.symbolName)
                                .tag(cat)
                        }
                    }
                    .tint(PocketColors.primary)
                }
                .frame(minHeight: PocketSpacing.minTouchTarget)

                Divider().overlay(PocketColors.border)

                DatePicker(
                    "Date",
                    selection: $date,
                    displayedComponents: .date
                )
                .tint(PocketColors.primary)
                .frame(minHeight: PocketSpacing.minTouchTarget)

                Divider().overlay(PocketColors.border)

                HStack {
                    Text("Payment method")
                        .pocketText(.body, color: PocketColors.textPrimary)
                    Spacer()
                    Picker("Payment method", selection: $paymentMethod) {
                        ForEach(PaymentMethod.allCases, id: \.self) { method in
                            Text(method.displayName)
                                .tag(method)
                        }
                    }
                    .tint(PocketColors.primary)
                }
                .frame(minHeight: PocketSpacing.minTouchTarget)
            }
        }
    }

    private var notesCard: some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text("Notes (optional)")
                    .pocketText(.caption, color: PocketColors.textSecondary)

                TextField("Add context or receipt note", text: $notes, axis: .vertical)
                    .lineLimit(3...6)
                    .pocketText(.body, color: PocketColors.textPrimary)
                    .frame(minHeight: PocketSpacing.minTouchTarget, alignment: .topLeading)
                    .accessibilityLabel("Expense notes")
            }
        }
    }

    private func validationBanner(_ message: String) -> some View {
        PocketCard(style: .standard) {
            HStack(spacing: PocketSpacing.sm) {
                Image(systemName: PocketIcons.Status.budgetExceeded)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(PocketColors.coral)
                    .accessibilityHidden(true)

                Text(message)
                    .pocketText(.secondary, color: PocketColors.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Actions

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var currentSnapshot: FormSnapshot {
        FormSnapshot(
            title: title,
            amountText: amountText,
            category: category,
            date: date,
            paymentMethod: paymentMethod,
            notes: notes
        )
    }

    private func loadExistingIfNeeded() {
        guard !didLoadExisting else { return }

        if case .edit(let expenseID) = mode {
            do {
                if let detail = try viewModel.loadDetail(id: expenseID, from: modelContext) {
                    title = detail.title
                    amountText = CurrencyFormatter.editableDecimalString(from: detail.fullAmountPaise)
                    category = detail.category
                    date = detail.date
                    paymentMethod = detail.paymentMethod
                    notes = detail.notes
                    isSharedExpense = (detail.expenseType == .shared) || !detail.splits.isEmpty
                } else {
                    validationError = ExpenseFormError.expenseNotFound.localizedDescription
                }
            } catch {
                validationError = ExpenseFormError.persistenceFailed.localizedDescription
            }
        }

        dirtyState.resetBaseline(to: currentSnapshot)
        didLoadExisting = true
    }

    private func saveExpense() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        validationError = nil
        do {
            switch mode {
            case .create:
                try viewModel.createPersonalExpense(
                    title: title,
                    amountText: amountText,
                    category: category,
                    date: date,
                    paymentMethod: paymentMethod,
                    notes: notes,
                    in: modelContext
                )
            case .edit(let expenseID):
                try viewModel.updateExpense(
                    id: expenseID,
                    title: title,
                    amountText: amountText,
                    category: category,
                    date: date,
                    paymentMethod: paymentMethod,
                    notes: notes,
                    in: modelContext
                )
            }

            dirtyState.markSaved()
            onSaved?()
            dismiss()
        } catch {
            validationError = (error as? LocalizedError)?.errorDescription ?? "Could not save expense."
        }
    }
}
