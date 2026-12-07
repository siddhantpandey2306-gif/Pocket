import SwiftUI
import SwiftData

/// Create or edit a weekly/monthly overall or category budget using integer-paise validation.
public struct AddEditBudgetView: View {
    public enum Mode: Equatable {
        case create(defaultPeriod: BudgetPeriod = .monthly)
        case edit(UUID)
    }

    private enum BudgetScope: String, CaseIterable, Identifiable {
        case overall = "Overall"
        case category = "Category"
        var id: String { rawValue }
    }

    private struct FormSnapshot: Equatable {
        let scope: BudgetScope
        let selectedCategory: ExpenseCategory
        let selectedPeriod: BudgetPeriod
        let amountText: String
        let isActive: Bool
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel = BudgetsViewModel()
    @State private var preferences = PocketPreferencesStore.shared
    @State private var scope: BudgetScope = .overall
    @State private var selectedCategory: ExpenseCategory = .foodAndDining
    @State private var selectedPeriod: BudgetPeriod = .monthly
    @State private var amountText: String = ""
    @State private var isActive: Bool = true
    @State private var validationError: String?
    @State private var didLoadExisting = false
    @State private var dirtyState = PocketFormDirtyState(
        baseline: FormSnapshot(
            scope: .overall,
            selectedCategory: .foodAndDining,
            selectedPeriod: .monthly,
            amountText: "",
            isActive: true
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
                    configurationCard

                    if isEditing {
                        statusCard
                    }

                    PocketButton(
                        isEditing ? "Save Changes" : "Create Budget",
                        systemImage: PocketIcons.Status.settled,
                        variant: .primary,
                        isDisabled: isSaving
                    ) {
                        saveBudget()
                    }
                    .accessibilityIdentifier(PocketAccessibilityID.formSaveButton)
                }
                .padding(.horizontal, PocketSpacing.screenHorizontal)
                .padding(.vertical, PocketSpacing.md)
            }
            .pocketDecimalKeyboardSupport()
            .pocketCanvasBackground()
            .navigationTitle(isEditing ? "Edit Budget" : "Create Budget")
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
                        saveBudget()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(PocketColors.receivableText)
                    .disabled(isSaving)
                }
            }
            .task {
                loadInitialState()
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

    // MARK: - Sections

    private var amountCard: some View {
        PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                Text("Budget Limit (INR)")
                    .pocketText(.caption, color: PocketColors.textSecondary)

                HStack(alignment: .firstTextBaseline, spacing: PocketSpacing.xs) {
                    Text("₹")
                        .pocketText(.heroAmount, color: PocketColors.textPrimary)

                    TextField("0.00", text: $amountText)
                        .keyboardType(.decimalPad)
                        .pocketText(.heroAmount, color: PocketColors.textPrimary)
                        .accessibilityLabel("Budget limit in rupees")
                        .accessibilityIdentifier(PocketAccessibilityID.formAmountField)
                }

                if let parsed = CurrencyFormatter.parseToPaise(amountText), parsed > 0 {
                    Text("Limit: \(CurrencyFormatter.format(parsed)) per \(selectedPeriod == .weekly ? "week" : "month")")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }
            }
        }
    }

    private var configurationCard: some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                    Text("Budget scope")
                        .pocketText(.caption, color: PocketColors.textSecondary)

                    Picker("Budget scope", selection: $scope) {
                        ForEach(BudgetScope.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if scope == .category {
                    Divider().overlay(PocketColors.border)

                    HStack {
                        Text("Category")
                            .pocketText(.body, color: PocketColors.textPrimary)
                        Spacer()
                        Picker("Category", selection: $selectedCategory) {
                            ForEach(ExpenseCategory.allCases, id: \.self) { category in
                                Label(category.displayName, systemImage: category.symbolName)
                                    .tag(category)
                            }
                        }
                        .tint(PocketColors.primary)
                    }
                    .frame(minHeight: PocketSpacing.minTouchTarget)
                }

                Divider().overlay(PocketColors.border)

                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                    Text("Period")
                        .pocketText(.caption, color: PocketColors.textSecondary)

                    Picker("Period", selection: $selectedPeriod) {
                        ForEach(BudgetPeriod.allCases, id: \.self) { period in
                            Text(period.displayName).tag(period)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
    }

    private var statusCard: some View {
        PocketCard(style: .standard) {
            Toggle(isOn: $isActive) {
                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Active budget")
                        .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                    Text("Inactive budgets are kept for reference without triggering alerts.")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }
            }
            .tint(PocketColors.primary)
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
            scope: scope,
            selectedCategory: selectedCategory,
            selectedPeriod: selectedPeriod,
            amountText: amountText,
            isActive: isActive
        )
    }

    private func loadInitialState() {
        guard !didLoadExisting else { return }
        viewModel.updateCalendar(preferences.calendar())

        switch mode {
        case let .create(defaultPeriod):
            selectedPeriod = defaultPeriod
        case let .edit(budgetID):
            do {
                if let detail = try viewModel.loadDetail(budgetID: budgetID, from: modelContext) {
                    selectedPeriod = detail.summary.period
                    if let category = detail.summary.category {
                        scope = .category
                        selectedCategory = category
                    } else {
                        scope = .overall
                    }
                    amountText = CurrencyFormatter.editableDecimalString(from: detail.summary.limitPaise)
                    isActive = detail.isActive
                } else {
                    validationError = BudgetFormError.budgetNotFound.localizedDescription
                }
            } catch {
                validationError = BudgetFormError.persistenceFailed.localizedDescription
            }
        }

        dirtyState.resetBaseline(to: currentSnapshot)
        didLoadExisting = true
    }

    private func saveBudget() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        validationError = nil
        viewModel.updateCalendar(preferences.calendar())
        let targetCategory: ExpenseCategory? = scope == .category ? selectedCategory : nil

        do {
            switch mode {
            case .create:
                try viewModel.createBudget(
                    period: selectedPeriod,
                    category: targetCategory,
                    amountText: amountText,
                    in: modelContext
                )
            case let .edit(budgetID):
                try viewModel.updateBudget(
                    id: budgetID,
                    period: selectedPeriod,
                    category: targetCategory,
                    amountText: amountText,
                    isActive: isActive,
                    in: modelContext
                )
            }

            dirtyState.markSaved()
            onSaved?()
            dismiss()
        } catch {
            validationError = (error as? LocalizedError)?.errorDescription ?? "Could not save budget."
        }
    }
}
