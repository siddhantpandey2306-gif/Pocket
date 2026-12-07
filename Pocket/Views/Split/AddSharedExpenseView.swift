import SwiftUI
import SwiftData

/// Shared expense composer supporting optional Group membership, flexible Payer selection,
/// participant selection, and Equal / Custom / Percentage / Shares bill splitting.
public struct AddSharedExpenseView: View {
    private struct FormSnapshot: Equatable {
        let titleText: String
        let amountText: String
        let selectedCategory: ExpenseCategory
        let selectedDate: Date
        let selectedPaymentMethod: PaymentMethod
        let notesText: String
        let selectedGroupID: UUID?
        let selectedParticipants: [LedgerParticipant]
        let selectedPayer: LedgerParticipant
        let splitMode: SharedSplitMode
        let customAmountTexts: [LedgerParticipant: String]
        let percentageTexts: [LedgerParticipant: String]
        let shareWeights: [LedgerParticipant: Int64]
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel = GroupsViewModel()
    @State private var titleText: String = ""
    @State private var amountText: String = ""
    @State private var selectedCategory: ExpenseCategory = .foodAndDining
    @State private var selectedDate: Date = Date()
    @State private var selectedPaymentMethod: PaymentMethod = .upi
    @State private var notesText: String = ""

    @State private var selectedGroupID: UUID?
    @State private var selectedParticipants: [LedgerParticipant] = [.currentUser]
    @State private var selectedPayer: LedgerParticipant = .currentUser
    @State private var splitMode: SharedSplitMode = .equal

    @State private var customAmountTexts: [LedgerParticipant: String] = [:]
    @State private var percentageTexts: [LedgerParticipant: String] = [:]
    @State private var shareWeights: [LedgerParticipant: Int64] = [:]

    @State private var validationError: String?
    @State private var isPresentingAddFriend = false
    @State private var groupMembersCache: [UUID: [FriendListItem]] = [:]
    @State private var dirtyState = PocketFormDirtyState(
        baseline: FormSnapshot(
            titleText: "",
            amountText: "",
            selectedCategory: .foodAndDining,
            selectedDate: Date(),
            selectedPaymentMethod: .upi,
            notesText: "",
            selectedGroupID: nil,
            selectedParticipants: [.currentUser],
            selectedPayer: .currentUser,
            splitMode: .equal,
            customAmountTexts: [:],
            percentageTexts: [:],
            shareWeights: [:]
        )
    )
    @State private var hasInitializedBaseline = false
    @State private var isShowingDiscardConfirmation = false
    @State private var isSaving = false

    private let onSaved: ((Expense) -> Void)?

    public init(initialGroupID: UUID? = nil, onSaved: ((Expense) -> Void)? = nil) {
        _selectedGroupID = State(initialValue: initialGroupID)
        self.onSaved = onSaved
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: PocketSpacing.md) {
                    if let validationError {
                        errorBanner(validationError)
                    }

                    billDetailsCard
                    groupAndPayerCard
                    participantsCard
                    splitConfigurationCard
                    notesCard

                    PocketButton(
                        "Save Shared Expense",
                        systemImage: PocketIcons.Status.settled,
                        isDisabled: isSaving
                    ) {
                        saveSharedExpense()
                    }
                    .accessibilityIdentifier(PocketAccessibilityID.formSaveButton)
                }
                .padding(.horizontal, PocketSpacing.screenHorizontal)
                .padding(.vertical, PocketSpacing.md)
            }
            .pocketDecimalKeyboardSupport()
            .pocketCanvasBackground()
            .navigationTitle("Split a Bill")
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
                    reloadReferenceData(applyInitialDefaults: true)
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
            .sheet(isPresented: $isPresentingAddFriend) {
                AddEditFriendView(mode: .create) { newFriend in
                    reloadReferenceData(applyInitialDefaults: false)
                    let participant = LedgerParticipant.friend(newFriend.id)
                    if selectedGroupID == nil && !selectedParticipants.contains(participant) {
                        selectedParticipants.append(participant)
                        ensureSplitDefaults(for: participant)
                    }
                }
            }
        }
    }

    // MARK: - Cards

    private var billDetailsCard: some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Expense Details")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Title")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                    TextField("e.g. Dinner, Cab, Groceries", text: $titleText)
                        .padding(PocketSpacing.sm)
                        .background(PocketColors.surfaceSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                        .accessibilityLabel("Expense title")
                        .accessibilityIdentifier(PocketAccessibilityID.formTitleField)
                }

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Total Bill Amount (₹)")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                    TextField("0.00", text: $amountText)
                        .keyboardType(.decimalPad)
                        .pocketText(.cardMetric, color: PocketColors.textPrimary)
                        .padding(PocketSpacing.sm)
                        .background(PocketColors.surfaceSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                        .accessibilityLabel("Total bill amount")
                        .accessibilityIdentifier(PocketAccessibilityID.formAmountField)
                }

                Picker("Category", selection: $selectedCategory) {
                    ForEach(ExpenseCategory.allCases, id: \.rawValue) { category in
                        Label(category.displayName, systemImage: category.symbolName)
                            .tag(category)
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: PocketSpacing.minTouchTarget)

                Picker("Payment Method", selection: $selectedPaymentMethod) {
                    ForEach(PaymentMethod.allCases, id: \.rawValue) { method in
                        Text(method.displayName).tag(method)
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: PocketSpacing.minTouchTarget)

                DatePicker("Date", selection: $selectedDate, displayedComponents: .date)
                    .frame(minHeight: PocketSpacing.minTouchTarget)
            }
        }
    }

    private var groupAndPayerCard: some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Group & Payer")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Group (Optional)")
                        .pocketText(.caption, color: PocketColors.textSecondary)

                    Picker("Group", selection: groupSelectionBinding) {
                        Text("No Group (Direct Split)").tag(UUID?.none)
                        ForEach(viewModel.activeGroups) { group in
                            Label(group.name, systemImage: group.symbolName)
                                .tag(UUID?.some(group.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(minHeight: PocketSpacing.minTouchTarget)
                }

                Divider()

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("Paid By")
                        .pocketText(.caption, color: PocketColors.textSecondary)

                    Picker("Paid By", selection: $selectedPayer) {
                        ForEach(selectedParticipants, id: \.self) { participant in
                            Text(displayName(for: participant)).tag(participant)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(minHeight: PocketSpacing.minTouchTarget)

                    Text("The payer must remain included in the split participants below.")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }
            }
        }
    }

    private var participantsCard: some View {
        let availableFriends = eligibleFriendsForSelection

        return PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack {
                    Text("Participants (\(selectedParticipants.count))")
                        .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                        .pocketAccessibilityHeading()

                    Spacer()

                    if selectedGroupID == nil {
                        Button {
                            isPresentingAddFriend = true
                        } label: {
                            Label("Add Friend", systemImage: PocketIcons.Action.addSimple)
                                .pocketText(.caption, color: PocketColors.receivableText)
                        }
                        .frame(minHeight: PocketSpacing.minTouchTarget)
                    }
                }

                participantToggleRow(
                    participant: .currentUser,
                    name: "You",
                    subtitle: "Current user",
                    avatarTint: .green
                )

                if availableFriends.isEmpty {
                    Text(
                        selectedGroupID == nil
                            ? "Add at least one friend to split a bill."
                            : "This group has no members available."
                    )
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                } else {
                    ForEach(availableFriends) { friend in
                        participantToggleRow(
                            participant: .friend(friend.id),
                            name: friend.name,
                            subtitle: friend.handleNote.isEmpty ? nil : friend.handleNote,
                            avatarTint: friend.avatarTint
                        )
                    }
                }
            }
        }
    }

    private var splitConfigurationCard: some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Split Method")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                Picker("Split method", selection: $splitMode) {
                    ForEach(SharedSplitMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Split method")

                splitSummaryHeader

                ForEach(selectedParticipants, id: \.self) { participant in
                    splitInputRow(for: participant)
                }
            }
        }
    }

    private var notesCard: some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text("Notes (Optional)")
                    .pocketText(.caption, color: PocketColors.textSecondary)
                TextField("Add context for this shared bill", text: $notesText, axis: .vertical)
                    .lineLimit(2...4)
                    .padding(PocketSpacing.sm)
                    .background(PocketColors.surfaceSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
            }
        }
    }

    // MARK: - Subviews & Split Inputs

    private func participantToggleRow(
        participant: LedgerParticipant,
        name: String,
        subtitle: String?,
        avatarTint: AvatarTint
    ) -> some View {
        let isSelected = selectedParticipants.contains(participant)

        return Button {
            toggleParticipant(participant)
        } label: {
            HStack(spacing: PocketSpacing.sm) {
                FriendAvatarBadge(name: name, tint: avatarTint, size: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                    if let subtitle {
                        Text(subtitle)
                            .pocketText(.caption, color: PocketColors.textSecondary)
                    }
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? PocketColors.primary : PocketColors.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: PocketSpacing.minTouchTarget)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(isSelected ? "Included" : "Not included")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    @ViewBuilder
    private var splitSummaryHeader: some View {
        let totalPaise = CurrencyFormatter.parseToPaise(amountText) ?? 0

        switch splitMode {
        case .equal:
            Text(
                totalPaise > 0
                    ? "Splitting \(CurrencyFormatter.format(totalPaise)) equally across \(selectedParticipants.count) participants."
                    : "Enter the bill amount above to preview each equal share."
            )
            .pocketText(.caption, color: PocketColors.textSecondary)

        case .exact:
            exactSummaryRow(totalPaise: totalPaise)

        case .percentage:
            let totalBps = selectedParticipants.reduce(0) { partial, participant in
                partial + (GroupsViewModel.parsePercentageToBasisPoints(percentageTexts[participant] ?? "") ?? 0)
            }
            let remainingBps = SplitCalculator.fullBasisPoints - totalBps
            HStack {
                Text("Assigned: \(GroupsViewModel.formatBasisPointsPercent(totalBps))%")
                    .pocketText(.caption, color: PocketColors.textSecondary)
                Spacer()
                Text(
                    remainingBps == 0
                        ? "Totals 100.00%"
                        : "Remaining: \(GroupsViewModel.formatBasisPointsPercent(remainingBps))%"
                )
                .pocketText(.caption, color: remainingBps == 0 ? PocketColors.receivableText : PocketColors.warningText)
            }

        case .shares:
            let totalShares = selectedParticipants.reduce(Int64(0)) { partial, participant in
                partial + max(1, shareWeights[participant] ?? 1)
            }
            Text("Total share weights: \(totalShares). Remainder paise are distributed deterministically.")
                .pocketText(.caption, color: PocketColors.textSecondary)
        }
    }

    @ViewBuilder
    private func splitInputRow(for participant: LedgerParticipant) -> some View {
        let name = displayName(for: participant)
        let previewShares = previewShareMap()

        HStack(spacing: PocketSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                if participant == selectedPayer {
                    Text("Payer")
                        .pocketText(.microBadge, color: PocketColors.receivableText)
                }
            }

            Spacer(minLength: PocketSpacing.xs)

            switch splitMode {
            case .equal:
                Text(CurrencyFormatter.format(previewShares[participant] ?? 0))
                    .pocketText(.rowAmount, color: PocketColors.textPrimary)

            case .exact:
                TextField("0.00", text: customAmountBinding(for: participant))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .pocketText(.rowAmount, color: PocketColors.textPrimary)
                    .frame(width: 110)
                    .padding(.horizontal, PocketSpacing.xs)
                    .padding(.vertical, PocketSpacing.xs)
                    .background(PocketColors.surfaceSecondary)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityLabel("\(name) exact amount")

            case .percentage:
                HStack(spacing: 4) {
                    TextField("50", text: percentageBinding(for: participant))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .pocketText(.rowAmount, color: PocketColors.textPrimary)
                        .frame(width: 72)
                        .padding(.horizontal, PocketSpacing.xs)
                        .padding(.vertical, PocketSpacing.xs)
                        .background(PocketColors.surfaceSecondary)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .accessibilityLabel("\(name) percentage")

                    Text("%")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }

            case .shares:
                HStack(spacing: PocketSpacing.xs) {
                    let currentWeight = max(1, shareWeights[participant] ?? 1)

                    Button {
                        if currentWeight > 1 {
                            shareWeights[participant] = currentWeight - 1
                        }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(currentWeight > 1 ? PocketColors.primary : PocketColors.textSecondary)
                            .frame(minWidth: PocketSpacing.minTouchTarget, minHeight: PocketSpacing.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Decrease share weight for \(name)")

                    Text("\(currentWeight)x")
                        .pocketText(.rowAmount, color: PocketColors.textPrimary)
                        .frame(minWidth: 32)

                    Button {
                        if currentWeight < 999 {
                            shareWeights[participant] = currentWeight + 1
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(PocketColors.primary)
                            .frame(minWidth: PocketSpacing.minTouchTarget, minHeight: PocketSpacing.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Increase share weight for \(name)")

                    Text(CurrencyFormatter.format(previewShares[participant] ?? 0))
                        .pocketText(.caption, color: PocketColors.textSecondary)
                        .frame(minWidth: 72, alignment: .trailing)
                }
            }
        }
        .frame(minHeight: PocketSpacing.minTouchTarget)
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

    // MARK: - Helpers & State Sync

    private var groupSelectionBinding: Binding<UUID?> {
        Binding(
            get: { selectedGroupID },
            set: { newGroupID in
                selectedGroupID = newGroupID
                syncParticipantsForSelectedGroup()
            }
        )
    }

    private var eligibleFriendsForSelection: [FriendListItem] {
        if let groupID = selectedGroupID {
            return groupMembersCache[groupID] ?? []
        }
        return viewModel.activeFriends
    }

    private func displayName(for participant: LedgerParticipant) -> String {
        switch participant {
        case .currentUser:
            return "You"
        case let .friend(fid):
            if let active = viewModel.activeFriends.first(where: { $0.id == fid }) {
                return active.name
            }
            if let archived = viewModel.archivedFriends.first(where: { $0.id == fid }) {
                return archived.name
            }
            return "Friend"
        }
    }

    private func reloadReferenceData(applyInitialDefaults: Bool) {
        viewModel.refresh(using: modelContext)
        do {
            let groups = try modelContext.fetch(FetchDescriptor<FriendGroup>())
            var mapped: [UUID: [FriendListItem]] = [:]
            for group in groups {
                mapped[group.id] = group.members
                    .filter { !$0.isArchived }
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                    .map { friend in
                        FriendListItem(
                            id: friend.id,
                            name: friend.name,
                            handleNote: friend.handleNote,
                            avatarTint: friend.avatarTint,
                            isArchived: friend.isArchived,
                            isDemoProfile: friend.isDemoProfile,
                            confirmedNetPaise: 0,
                            unconfirmedPendingPaise: 0
                        )
                    }
            }
            groupMembersCache = mapped
        } catch {
            validationError = error.localizedDescription
        }

        if applyInitialDefaults {
            syncParticipantsForSelectedGroup()
        }
    }

    private func syncParticipantsForSelectedGroup() {
        if let groupID = selectedGroupID {
            let members = (groupMembersCache[groupID] ?? []).map { LedgerParticipant.friend($0.id) }
            selectedParticipants = [.currentUser] + members
        } else {
            let validFriends = Set(viewModel.activeFriends.map { LedgerParticipant.friend($0.id) })
            let filtered = selectedParticipants.filter { $0 == .currentUser || validFriends.contains($0) }
            selectedParticipants = filtered.contains(.currentUser) ? filtered : [.currentUser] + filtered
        }

        if !selectedParticipants.contains(selectedPayer) {
            selectedPayer = selectedParticipants.first ?? .currentUser
        }
        for participant in selectedParticipants {
            ensureSplitDefaults(for: participant)
        }
    }

    private func toggleParticipant(_ participant: LedgerParticipant) {
        if let existingIndex = selectedParticipants.firstIndex(of: participant) {
            // Keep at least 1 participant selected and ensure payer stays valid.
            if selectedParticipants.count > 1 {
                selectedParticipants.remove(at: existingIndex)
                if selectedPayer == participant {
                    selectedPayer = selectedParticipants.first ?? .currentUser
                }
            }
        } else {
            selectedParticipants.append(participant)
            ensureSplitDefaults(for: participant)
        }
    }

    private func ensureSplitDefaults(for participant: LedgerParticipant) {
        if shareWeights[participant] == nil {
            shareWeights[participant] = 1
        }
    }

    private func customAmountBinding(for participant: LedgerParticipant) -> Binding<String> {
        Binding(
            get: { customAmountTexts[participant] ?? "" },
            set: { customAmountTexts[participant] = $0 }
        )
    }

    private func percentageBinding(for participant: LedgerParticipant) -> Binding<String> {
        Binding(
            get: { percentageTexts[participant] ?? "" },
            set: { percentageTexts[participant] = $0 }
        )
    }

    @ViewBuilder
    private func exactSummaryRow(totalPaise: Int64) -> some View {
        let allocatedResult: Int64? = {
            var running: Int64 = 0
            for participant in selectedParticipants {
                let value = CurrencyFormatter.parseToPaise(customAmountTexts[participant] ?? "") ?? 0
                guard let next = try? CheckedPaiseMath.add(running, value, context: "exact preview sum") else {
                    return nil
                }
                running = next
            }
            return running
        }()

        if let allocatedPaise = allocatedResult,
           let remainingPaise = try? CheckedPaiseMath.subtract(totalPaise, allocatedPaise, context: "exact preview remaining") {
            HStack {
                Text("Allocated: \(CurrencyFormatter.format(allocatedPaise))")
                    .pocketText(.caption, color: PocketColors.textSecondary)
                Spacer()
                Text(
                    remainingPaise == 0
                        ? "Matches bill total"
                        : "Remaining: \(CurrencyFormatter.format(remainingPaise))"
                )
                .pocketText(.caption, color: remainingPaise == 0 ? PocketColors.receivableText : PocketColors.warningText)
            }
        } else {
            Text("Enter valid amounts within supported limits.")
                .pocketText(.caption, color: PocketColors.dangerText)
        }
    }

    private func previewShareMap() -> [LedgerParticipant: Int64] {
        guard let totalPaise = CurrencyFormatter.parseToPaise(amountText), totalPaise > 0, !selectedParticipants.isEmpty else {
            return [:]
        }

        switch splitMode {
        case .equal:
            guard let allocations = try? SplitCalculator.splitEqually(
                totalPaise: totalPaise,
                participants: selectedParticipants
            ) else {
                return [:]
            }
            return Dictionary(uniqueKeysWithValues: allocations.map { ($0.participant, $0.sharePaise) })

        case .shares:
            let weightPairs = selectedParticipants.map { ($0, max(1, shareWeights[$0] ?? 1)) }
            guard let allocations = try? SplitCalculator.splitByExactShares(
                totalPaise: totalPaise,
                shares: weightPairs
            ) else {
                return [:]
            }
            return Dictionary(uniqueKeysWithValues: allocations.map { ($0.participant, $0.sharePaise) })

        case .exact, .percentage:
            return [:]
        }
    }

    private var currentSnapshot: FormSnapshot {
        FormSnapshot(
            titleText: titleText,
            amountText: amountText,
            selectedCategory: selectedCategory,
            selectedDate: selectedDate,
            selectedPaymentMethod: selectedPaymentMethod,
            notesText: notesText,
            selectedGroupID: selectedGroupID,
            selectedParticipants: selectedParticipants,
            selectedPayer: selectedPayer,
            splitMode: splitMode,
            customAmountTexts: customAmountTexts,
            percentageTexts: percentageTexts,
            shareWeights: shareWeights
        )
    }

    private func saveSharedExpense() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        validationError = nil
        do {
            let expense = try viewModel.createSharedExpense(
                title: titleText,
                amountText: amountText,
                category: selectedCategory,
                date: selectedDate,
                paymentMethod: selectedPaymentMethod,
                notes: notesText,
                groupID: selectedGroupID,
                payer: selectedPayer,
                participants: selectedParticipants,
                splitMode: splitMode,
                customAmountTexts: customAmountTexts,
                percentageTexts: percentageTexts,
                shareWeights: shareWeights,
                in: modelContext
            )
            dirtyState.markSaved()
            onSaved?(expense)
            dismiss()
        } catch {
            validationError = error.localizedDescription
        }
    }
}
