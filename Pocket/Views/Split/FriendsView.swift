import SwiftUI
import SwiftData

/// Dedicated Friends directory showing active/archived friends, confirmed balances,
/// unconfirmed pending indicators, and navigation into friend details.
public struct FriendsView: View {
    @Environment(\.modelContext) private var modelContext

    @State private var viewModel = GroupsViewModel()
    @State private var isPresentingAddFriend = false

    private let onChanged: (() -> Void)?

    public init(onChanged: (() -> Void)? = nil) {
        self.onChanged = onChanged
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PocketSpacing.md) {
                if let errorMessage = viewModel.errorMessage {
                    errorBanner(errorMessage)
                }

                summaryCard

                if viewModel.activeFriends.isEmpty {
                    emptyStateCard
                } else {
                    activeFriendsSection
                }

                if !viewModel.archivedFriends.isEmpty {
                    archivedFriendsSection
                }
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .navigationTitle("Friends")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isPresentingAddFriend = true
                } label: {
                    Image(systemName: PocketIcons.Action.add)
                        .font(.title3)
                        .foregroundStyle(PocketColors.primary)
                        .frame(minWidth: PocketSpacing.minTouchTarget, minHeight: PocketSpacing.minTouchTarget)
                }
                .accessibilityLabel("Add friend")
                .accessibilityIdentifier(PocketAccessibilityID.actionAddFriend)
            }
        }
        .task {
            viewModel.refresh(using: modelContext)
        }
        .onAppear {
            viewModel.refresh(using: modelContext)
        }
        .refreshable {
            viewModel.refresh(using: modelContext)
        }
        .sheet(isPresented: $isPresentingAddFriend) {
            AddEditFriendView(mode: .create) { _ in
                viewModel.refresh(using: modelContext)
                onChanged?()
            }
        }
    }

    // MARK: - Sections

    private var summaryCard: some View {
        PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Friend Balances")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PocketSpacing.md) {
                        summaryReceivableBlock
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Divider()

                        summaryPayableBlock
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                        summaryReceivableBlock
                        Divider()
                        summaryPayableBlock
                    }
                }

                Text("Balances reflect confirmed shared bills and settled payments. Pending settlements stay separate until confirmed.")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
    }

    private var summaryReceivableBlock: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text("Owed to you")
                .pocketText(.caption, color: PocketColors.textSecondary)
            Text(CurrencyFormatter.format(viewModel.totalReceivablePaise))
                .pocketText(.cardMetric, color: PocketColors.receivableText)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
        }
        .pocketAccessibleElement(
            label: "Owed to you",
            value: CurrencyFormatter.formatSpoken(viewModel.totalReceivablePaise)
        )
    }

    private var summaryPayableBlock: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text("You owe")
                .pocketText(.caption, color: PocketColors.textSecondary)
            Text(CurrencyFormatter.format(viewModel.totalPayablePaise))
                .pocketText(.cardMetric, color: PocketColors.warningText)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
        }
        .pocketAccessibleElement(
            label: "You owe",
            value: CurrencyFormatter.formatSpoken(viewModel.totalPayablePaise)
        )
    }

    private var activeFriendsSection: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Active Friends (\(viewModel.activeFriends.count))")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            ForEach(viewModel.activeFriends) { friend in
                NavigationLink {
                    FriendDetailView(friendID: friend.id) {
                        viewModel.refresh(using: modelContext)
                        onChanged?()
                    }
                } label: {
                    friendRowCard(friend)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var archivedFriendsSection: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Button {
                viewModel.showArchivedFriends.toggle()
            } label: {
                HStack {
                    Text("Archived Friends (\(viewModel.archivedFriends.count))")
                        .pocketText(.sectionHeader, color: PocketColors.textSecondary)
                    Spacer()
                    Image(systemName: viewModel.showArchivedFriends ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PocketColors.textSecondary)
                }
                .frame(minHeight: PocketSpacing.minTouchTarget)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Archived friends, \(viewModel.archivedFriends.count)")

            if viewModel.showArchivedFriends {
                ForEach(viewModel.archivedFriends) { friend in
                    NavigationLink {
                        FriendDetailView(friendID: friend.id) {
                            viewModel.refresh(using: modelContext)
                            onChanged?()
                        }
                    } label: {
                        friendRowCard(friend)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func friendRowCard(_ friend: FriendListItem) -> some View {
        PocketCard {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: PocketSpacing.sm) {
                    friendIdentityBlock(friend)

                    Spacer(minLength: PocketSpacing.xs)

                    friendBalanceAccessory(friend)
                }

                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                    friendIdentityBlock(friend)
                    HStack {
                        balanceLabel(for: friend.confirmedNetPaise, alignment: .leading)
                        Spacer()
                        Image(systemName: PocketIcons.Action.chevronForward)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PocketColors.textSecondary)
                            .accessibilityHidden(true)
                    }
                }
            }
            .frame(minHeight: PocketSpacing.minTouchTarget)
        }
        .pocketAccessibleElement(
            label: friend.name,
            value: PocketAccessibility.spokenBalance(friendName: friend.name, netPaise: friend.confirmedNetPaise),
            hint: "Opens friend balance and shared bill history"
        )
    }

    private func friendIdentityBlock(_ friend: FriendListItem) -> some View {
        HStack(spacing: PocketSpacing.sm) {
            FriendAvatarBadge(name: friend.name, tint: friend.avatarTint, size: 42)

            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                HStack(spacing: PocketSpacing.xs) {
                    Text(friend.name)
                        .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                        .lineLimit(2)

                    if friend.isArchived {
                        Text("Archived")
                            .pocketText(.microBadge, color: PocketColors.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(PocketColors.surfaceSecondary)
                            .clipShape(Capsule())
                    }
                }

                if !friend.handleNote.isEmpty {
                    Text(friend.handleNote)
                        .pocketText(.caption, color: PocketColors.textSecondary)
                        .lineLimit(2)
                }

                if friend.unconfirmedPendingPaise > 0 {
                    Text("Pending settlement: \(CurrencyFormatter.format(friend.unconfirmedPendingPaise))")
                        .pocketText(.caption, color: PocketColors.warningText)
                }
            }
        }
    }

    private func friendBalanceAccessory(_ friend: FriendListItem) -> some View {
        VStack(alignment: .trailing, spacing: PocketSpacing.xxs) {
            balanceLabel(for: friend.confirmedNetPaise, alignment: .trailing)

            Image(systemName: PocketIcons.Action.chevronForward)
                .font(.caption.weight(.semibold))
                .foregroundStyle(PocketColors.textSecondary)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func balanceLabel(for netPaise: Int64, alignment: HorizontalAlignment = .trailing) -> some View {
        if netPaise > 0 {
            VStack(alignment: alignment, spacing: 2) {
                Text("Owes you")
                    .pocketText(.microBadge, color: PocketColors.receivableText)
                Text(CurrencyFormatter.format(netPaise))
                    .pocketText(.rowAmount, color: PocketColors.receivableText)
            }
        } else if netPaise < 0 {
            VStack(alignment: alignment, spacing: 2) {
                Text("You owe")
                    .pocketText(.microBadge, color: PocketColors.warningText)
                Text(CurrencyFormatter.formatMagnitude(netPaise))
                    .pocketText(.rowAmount, color: PocketColors.warningText)
            }
        } else {
            Text("Settled")
                .pocketText(.caption, color: PocketColors.textSecondary)
                .padding(.horizontal, PocketSpacing.xs)
                .padding(.vertical, 4)
                .background(PocketColors.surfaceSecondary)
                .clipShape(Capsule())
        }
    }

    private var emptyStateCard: some View {
        PocketCard {
            VStack(spacing: PocketSpacing.sm) {
                PocketSymbol(PocketIcons.Navigation.groups, size: .hero, color: PocketColors.primary)
                    .accessibilityHidden(true)

                Text("No Friends Yet")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)

                Text("Add friends locally to split bills fairly and track confirmed balances.")
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                    .multilineTextAlignment(.center)

                PocketButton("Add Friend", systemImage: PocketIcons.Action.addSimple) {
                    isPresentingAddFriend = true
                }
            }
            .padding(.vertical, PocketSpacing.sm)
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
}

// MARK: - Add / Edit Friend Sheet

public struct AddEditFriendView: View {
    public enum Mode: Identifiable {
        case create
        case edit(FriendListItem)

        public var id: String {
            switch self {
            case .create: return "create"
            case let .edit(item): return "edit-\(item.id.uuidString)"
            }
        }
    }

    private struct FormSnapshot: Equatable {
        let nameText: String
        let handleNoteText: String
        let selectedTint: AvatarTint
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel = GroupsViewModel()
    @State private var nameText: String
    @State private var handleNoteText: String
    @State private var selectedTint: AvatarTint
    @State private var validationError: String?
    @State private var dirtyState: PocketFormDirtyState<FormSnapshot>
    @State private var isShowingDiscardConfirmation = false
    @State private var isSaving = false

    private let mode: Mode
    private let onSaved: ((Friend) -> Void)?

    public init(mode: Mode, onSaved: ((Friend) -> Void)? = nil) {
        self.mode = mode
        self.onSaved = onSaved

        let initialName: String
        let initialHandle: String
        let initialTint: AvatarTint

        switch mode {
        case .create:
            initialName = ""
            initialHandle = ""
            initialTint = .green
        case let .edit(friend):
            initialName = friend.name
            initialHandle = friend.handleNote
            initialTint = friend.avatarTint
        }

        _nameText = State(initialValue: initialName)
        _handleNoteText = State(initialValue: initialHandle)
        _selectedTint = State(initialValue: initialTint)
        _dirtyState = State(
            initialValue: PocketFormDirtyState(
                baseline: FormSnapshot(
                    nameText: initialName,
                    handleNoteText: initialHandle,
                    selectedTint: initialTint
                )
            )
        )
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

                    PocketCard {
                        VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                            HStack(spacing: PocketSpacing.sm) {
                                FriendAvatarBadge(
                                    name: nameText.isEmpty ? "Friend" : nameText,
                                    tint: selectedTint,
                                    size: 52
                                )

                                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                                    Text(nameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Friend Preview" : nameText)
                                        .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                                    Text("Stored locally on your device")
                                        .pocketText(.caption, color: PocketColors.textSecondary)
                                }
                            }

                            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                                Text("Name")
                                    .pocketText(.caption, color: PocketColors.textSecondary)
                                TextField("e.g. Aarav", text: $nameText)
                                    .textInputAutocapitalization(.words)
                                    .padding(PocketSpacing.sm)
                                    .background(PocketColors.surfaceSecondary)
                                    .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                                    .accessibilityLabel("Friend name")
                                    .accessibilityIdentifier(PocketAccessibilityID.formTitleField)
                            }

                            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                                Text("Note or Handle (Optional)")
                                    .pocketText(.caption, color: PocketColors.textSecondary)
                                TextField("e.g. Roommate, College", text: $handleNoteText)
                                    .padding(PocketSpacing.sm)
                                    .background(PocketColors.surfaceSecondary)
                                    .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                                    .accessibilityLabel("Friend note or handle")
                            }
                        }
                    }

                    PocketCard {
                        VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                            Text("Avatar Color")
                                .pocketText(.sectionHeader, color: PocketColors.textPrimary)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: PocketSpacing.xs)], spacing: PocketSpacing.xs) {
                                ForEach(AvatarTint.allCases, id: \.rawValue) { tint in
                                    Button {
                                        selectedTint = tint
                                    } label: {
                                        VStack(spacing: PocketSpacing.xxs) {
                                            ZStack {
                                                FriendAvatarBadge(
                                                    name: nameText.isEmpty ? "P" : nameText,
                                                    tint: tint,
                                                    size: 40
                                                )
                                                if selectedTint == tint {
                                                    Circle()
                                                        .strokeBorder(PocketColors.primary, lineWidth: 2.5)
                                                        .frame(width: 44, height: 44)
                                                }
                                            }
                                            Text(tint.rawValue.capitalized)
                                                .pocketText(.caption, color: selectedTint == tint ? PocketColors.receivableText : PocketColors.textSecondary)
                                        }
                                        .frame(maxWidth: .infinity, minHeight: PocketSpacing.minTouchTarget)
                                        .padding(.vertical, PocketSpacing.xxs)
                                        .background(selectedTint == tint ? PocketColors.softMint.opacity(0.45) : PocketColors.surfaceSecondary)
                                        .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(tint.rawValue.capitalized) avatar color")
                                    .accessibilityAddTraits(selectedTint == tint ? [.isSelected] : [])
                                }
                            }
                        }
                    }

                    PocketButton(
                        isEditing ? "Save Changes" : "Add Friend",
                        systemImage: PocketIcons.Status.settled,
                        isDisabled: isSaving
                    ) {
                        saveFriend()
                    }
                    .accessibilityIdentifier(PocketAccessibilityID.formSaveButton)
                }
                .padding(.horizontal, PocketSpacing.screenHorizontal)
                .padding(.vertical, PocketSpacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .pocketCanvasBackground()
            .navigationTitle(isEditing ? "Edit Friend" : "New Friend")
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
            .onChange(of: currentSnapshot) { _, updated in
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

    private var currentSnapshot: FormSnapshot {
        FormSnapshot(
            nameText: nameText,
            handleNoteText: handleNoteText,
            selectedTint: selectedTint
        )
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private func saveFriend() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        validationError = nil
        do {
            switch mode {
            case .create:
                let created = try viewModel.createFriend(
                    name: nameText,
                    handleNote: handleNoteText,
                    avatarTint: selectedTint,
                    in: modelContext
                )
                dirtyState.markSaved()
                onSaved?(created)
                dismiss()
            case let .edit(friend):
                try viewModel.updateFriend(
                    id: friend.id,
                    name: nameText,
                    handleNote: handleNoteText,
                    avatarTint: selectedTint,
                    in: modelContext
                )
                let targetID = friend.id
                let descriptor = FetchDescriptor<Friend>(predicate: #Predicate { $0.id == targetID })
                if let updated = try modelContext.fetch(descriptor).first {
                    dirtyState.markSaved()
                    onSaved?(updated)
                } else {
                    dirtyState.markSaved()
                }
                dismiss()
            }
        } catch {
            validationError = error.localizedDescription
        }
    }
}

// MARK: - Friend Detail View

public struct FriendDetailView: View {
    private enum PendingSettlementAction: Identifiable {
        case confirm(GroupSettlementRowItem)
        case cancel(GroupSettlementRowItem)

        var id: UUID {
            switch self {
            case let .confirm(item), let .cancel(item):
                return item.id
            }
        }

        var title: String {
            switch self {
            case .confirm: return "Confirm Settlement?"
            case .cancel: return "Cancel Pending Settlement?"
            }
        }

        var confirmButtonTitle: String {
            switch self {
            case .confirm: return "Confirm Settled"
            case .cancel: return "Cancel Settlement"
            }
        }

        var message: String {
            switch self {
            case let .confirm(item):
                return "Marking \(CurrencyFormatter.format(item.amountPaise)) as settled updates your confirmed balance and TrueSpend."
            case let .cancel(item):
                return "Cancelling this pending \(CurrencyFormatter.format(item.amountPaise)) settlement leaves confirmed balances unchanged."
            }
        }
    }

    @Environment(\.modelContext) private var modelContext

    @State private var viewModel = GroupsViewModel()
    @State private var detail: FriendDetailState?
    @State private var errorMessage: String?
    @State private var isPresentingEdit = false
    @State private var isPresentingRecordSettlement = false
    @State private var isConfirmingArchive = false
    @State private var pendingSettlementAction: PendingSettlementAction?
    @State private var isProcessingSettlementAction = false

    private let friendID: UUID
    private let onChanged: (() -> Void)?

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    public init(friendID: UUID, onChanged: (() -> Void)? = nil) {
        self.friendID = friendID
        self.onChanged = onChanged
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PocketSpacing.md) {
                if let errorMessage {
                    PocketCard {
                        HStack(spacing: PocketSpacing.xs) {
                            Image(systemName: PocketIcons.Status.budgetExceeded)
                                .foregroundStyle(PocketColors.coral)
                                .accessibilityHidden(true)
                            Text(errorMessage)
                                .pocketText(.secondary, color: PocketColors.textPrimary)
                        }
                    }
                }

                if let detail {
                    headerCard(detail)
                    actionsSection(detail)
                    settlementHistorySection(detail)
                    sharedExpensesSection(detail)
                } else {
                    PocketCard {
                        Text("This friend record could not be loaded.")
                            .pocketText(.secondary, color: PocketColors.textSecondary)
                    }
                }
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .navigationTitle(detail?.name ?? "Friend")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if detail != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isPresentingEdit = true
                    } label: {
                        Text("Edit")
                    }
                }
            }
        }
        .task {
            reload()
        }
        .onAppear {
            reload()
        }
        .refreshable {
            reload()
        }
        .sheet(isPresented: $isPresentingEdit) {
            if let detail {
                AddEditFriendView(
                    mode: .edit(
                        FriendListItem(
                            id: detail.id,
                            name: detail.name,
                            handleNote: detail.handleNote,
                            avatarTint: detail.avatarTint,
                            isArchived: detail.isArchived,
                            isDemoProfile: false,
                            confirmedNetPaise: detail.confirmedNetPaise,
                            unconfirmedPendingPaise: detail.unconfirmedPendingPaise
                        )
                    )
                ) { _ in
                    reload()
                    onChanged?()
                }
            }
        }
        .sheet(isPresented: $isPresentingRecordSettlement) {
            if let detail {
                RecordSettlementSheet(
                    initialFriendID: detail.id,
                    initialDirection: detail.confirmedNetPaise < 0 ? .userPaidFriend : .friendPaidUser,
                    initialAmountPaise: detail.confirmedNetPaise == 0 ? nil : CurrencyFormatter.clampedAbsolutePaise(detail.confirmedNetPaise),
                    initialGroupID: nil
                ) {
                    reload()
                    onChanged?()
                }
            }
        }
        .confirmationDialog(
            detail?.isArchived == true ? "Unarchive Friend?" : "Archive Friend?",
            isPresented: $isConfirmingArchive,
            titleVisibility: .visible
        ) {
            if let detail {
                Button(detail.isArchived ? "Unarchive Friend" : "Archive Friend") {
                    toggleArchive(for: detail)
                }
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            Text(
                detail?.isArchived == true
                    ? "Restore this friend to active selection lists when splitting new bills."
                    : "Archiving hides this friend from new split pickers while preserving every shared expense, settlement, and historical balance."
            )
        }
        .confirmationDialog(
            pendingSettlementAction?.title ?? "",
            isPresented: Binding(
                get: { pendingSettlementAction != nil },
                set: { if !$0 { pendingSettlementAction = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let action = pendingSettlementAction {
                switch action {
                case let .confirm(item):
                    Button(action.confirmButtonTitle) {
                        confirmSettlement(id: item.id)
                    }
                case let .cancel(item):
                    Button(action.confirmButtonTitle, role: .destructive) {
                        cancelSettlement(id: item.id)
                    }
                }
                Button("Keep Pending", role: .cancel) {
                    pendingSettlementAction = nil
                }
            }
        } message: {
            Text(pendingSettlementAction?.message ?? "")
        }
    }

    // MARK: - Subviews

    private func headerCard(_ detail: FriendDetailState) -> some View {
        PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.sm) {
                    FriendAvatarBadge(name: detail.name, tint: detail.avatarTint, size: 52)

                    VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                        HStack(spacing: PocketSpacing.xs) {
                            Text(detail.name)
                                .pocketText(.screenTitle, color: PocketColors.textPrimary)

                            if detail.isArchived {
                                Text("Archived")
                                    .pocketText(.microBadge, color: PocketColors.textSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(PocketColors.surfaceSecondary)
                                    .clipShape(Capsule())
                            }
                        }

                        if !detail.handleNote.isEmpty {
                            Text(detail.handleNote)
                                .pocketText(.secondary, color: PocketColors.textSecondary)
                        }
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text(balanceStatusHeading(detail))
                        .pocketText(.caption, color: PocketColors.textSecondary)

                    Text(CurrencyFormatter.formatMagnitude(detail.confirmedNetPaise))
                        .pocketText(.heroAmount, color: balanceColor(detail.confirmedNetPaise))
                }
                .pocketAccessibleElement(
                    label: "Confirmed balance",
                    value: PocketAccessibility.spokenBalance(friendName: detail.name, netPaise: detail.confirmedNetPaise)
                )

                if detail.unconfirmedPendingPaise > 0 {
                    HStack(spacing: PocketSpacing.xs) {
                        Image(systemName: PocketIcons.Status.budgetApproaching)
                            .foregroundStyle(PocketColors.warningText)
                            .accessibilityHidden(true)
                        Text("Pending settlements totaling \(CurrencyFormatter.format(detail.unconfirmedPendingPaise)) do not reduce your confirmed balance until marked Settled.")
                            .pocketText(.caption, color: PocketColors.textSecondary)
                    }
                }
            }
        }
    }

    private func actionsSection(_ detail: FriendDetailState) -> some View {
        VStack(spacing: PocketSpacing.xs) {
            PocketButton("Record Settlement", systemImage: PocketIcons.Status.settled) {
                isPresentingRecordSettlement = true
            }
            .accessibilityIdentifier(PocketAccessibilityID.actionRecordSettlement)

            PocketButton(
                detail.isArchived ? "Unarchive Friend" : "Archive Friend",
                systemImage: "archivebox",
                variant: .outline
            ) {
                isConfirmingArchive = true
            }
        }
    }

    private func settlementHistorySection(_ detail: FriendDetailState) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Settlements")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            if detail.settlements.isEmpty {
                PocketCard {
                    Text("No settlements recorded with \(detail.name) yet.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                }
            } else {
                ForEach(detail.settlements) { settlement in
                    PocketCard {
                        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .top) {
                                    settlementMetadataBlock(settlement)

                                    Spacer(minLength: PocketSpacing.xs)

                                    settlementAmountBlock(settlement, alignment: .trailing)
                                }

                                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                                    settlementMetadataBlock(settlement)
                                    settlementAmountBlock(settlement, alignment: .leading)
                                }
                            }
                            .pocketAccessibleElement(
                                label: settlement.direction.displayName,
                                value: "\(CurrencyFormatter.formatSpoken(settlement.amountPaise)), \(settlement.status.displayName), \(Self.dateFormatter.string(from: settlement.date))"
                            )

                            if settlement.status == .pending {
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: PocketSpacing.xs) {
                                        confirmSettlementButton(settlement)
                                        cancelSettlementButton(settlement)
                                    }

                                    VStack(spacing: PocketSpacing.xs) {
                                        confirmSettlementButton(settlement)
                                        cancelSettlementButton(settlement)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func settlementMetadataBlock(_ settlement: GroupSettlementRowItem) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text(settlement.direction.displayName)
                .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
            Text(Self.dateFormatter.string(from: settlement.date))
                .pocketText(.caption, color: PocketColors.textSecondary)
            if let relatedTitle = settlement.relatedExpenseTitle {
                Text("For: \(relatedTitle)")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
            if !settlement.note.isEmpty {
                Text(settlement.note)
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
    }

    private func settlementAmountBlock(_ settlement: GroupSettlementRowItem, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: PocketSpacing.xxs) {
            Text(CurrencyFormatter.format(settlement.amountPaise))
                .pocketText(.rowAmount, color: PocketColors.textPrimary)
            settlementStatusPill(settlement.status)
        }
    }

    private func confirmSettlementButton(_ settlement: GroupSettlementRowItem) -> some View {
        PocketButton(
            "Confirm Settled",
            systemImage: PocketIcons.Status.settled,
            variant: .secondary,
            isDisabled: isProcessingSettlementAction
        ) {
            pendingSettlementAction = .confirm(settlement)
        }
    }

    private func cancelSettlementButton(_ settlement: GroupSettlementRowItem) -> some View {
        PocketButton(
            "Cancel",
            systemImage: PocketIcons.Action.close,
            variant: .outline,
            isDisabled: isProcessingSettlementAction
        ) {
            pendingSettlementAction = .cancel(settlement)
        }
    }

    private func sharedExpensesSection(_ detail: FriendDetailState) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Shared Expense History")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            if detail.sharedExpenses.isEmpty {
                PocketCard {
                    Text("No shared bills with \(detail.name) yet.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                }
            } else {
                ForEach(detail.sharedExpenses) { expense in
                    NavigationLink {
                        ExpenseDetailView(expenseID: expense.id) {
                            reload()
                            onChanged?()
                        }
                    } label: {
                        PocketCard {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: PocketSpacing.sm) {
                                    sharedExpenseLeadingBlock(expense)

                                    Spacer(minLength: PocketSpacing.xs)

                                    sharedExpenseAmountBlock(expense, alignment: .trailing)
                                }

                                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                                    sharedExpenseLeadingBlock(expense)
                                    sharedExpenseAmountBlock(expense, alignment: .leading)
                                }
                            }
                            .frame(minHeight: PocketSpacing.minTouchTarget)
                        }
                    }
                    .buttonStyle(.plain)
                    .pocketAccessibleElement(
                        label: expense.title,
                        value: "\(CurrencyFormatter.formatSpoken(expense.fullAmountPaise)), your share \(CurrencyFormatter.formatSpoken(expense.userSharePaise)), paid by \(expense.paidByName)",
                        hint: "Opens expense details"
                    )
                }
            }
        }
    }

    private func sharedExpenseLeadingBlock(_ expense: GroupExpenseRowItem) -> some View {
        HStack(spacing: PocketSpacing.sm) {
            Image(systemName: expense.category.symbolName)
                .font(.body.weight(.semibold))
                .foregroundStyle(PocketColors.primary)
                .frame(width: 36, height: 36)
                .background(PocketColors.softMint)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                HStack(spacing: PocketSpacing.xs) {
                    Text(expense.title)
                        .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                        .lineLimit(2)
                    if expense.isArchived {
                        Text("Archived")
                            .pocketText(.microBadge, color: PocketColors.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(PocketColors.surfaceSecondary)
                            .clipShape(Capsule())
                    }
                }
                Text("Paid by \(expense.paidByName) · \(Self.dateFormatter.string(from: expense.date))")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
    }

    private func sharedExpenseAmountBlock(_ expense: GroupExpenseRowItem, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: PocketSpacing.xxs) {
            Text(CurrencyFormatter.format(expense.fullAmountPaise))
                .pocketText(.rowAmount, color: PocketColors.textPrimary)
            Text("Your share \(CurrencyFormatter.format(expense.userSharePaise))")
                .pocketText(.caption, color: PocketColors.textSecondary)
        }
    }

    private func settlementStatusPill(_ status: SettlementStatus) -> some View {
        let color: Color
        let background: Color
        switch status {
        case .settled:
            color = PocketColors.receivableText
            background = PocketColors.softMint
        case .pending:
            color = PocketColors.warningText
            background = PocketColors.amberTint
        case .cancelled:
            color = PocketColors.textSecondary
            background = PocketColors.surfaceSecondary
        }

        return Text(status.displayName)
            .pocketText(.microBadge, color: color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(background)
            .clipShape(Capsule())
    }

    private func balanceStatusHeading(_ detail: FriendDetailState) -> String {
        if detail.confirmedNetPaise > 0 {
            return "\(detail.name) owes you (Confirmed)"
        } else if detail.confirmedNetPaise < 0 {
            return "You owe \(detail.name) (Confirmed)"
        } else {
            return "Confirmed balance settled"
        }
    }

    private func balanceColor(_ netPaise: Int64) -> Color {
        if netPaise > 0 { return PocketColors.receivableText }
        if netPaise < 0 { return PocketColors.warningText }
        return PocketColors.textPrimary
    }

    // MARK: - Actions

    private func reload() {
        errorMessage = nil
        do {
            detail = try viewModel.loadFriendDetail(friendID: friendID, from: modelContext)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func confirmSettlement(id: UUID) {
        guard !isProcessingSettlementAction else { return }
        isProcessingSettlementAction = true
        defer { isProcessingSettlementAction = false }

        pendingSettlementAction = nil
        errorMessage = nil
        do {
            try viewModel.confirmPendingSettlement(id: id, in: modelContext)
            reload()
            onChanged?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func cancelSettlement(id: UUID) {
        guard !isProcessingSettlementAction else { return }
        isProcessingSettlementAction = true
        defer { isProcessingSettlementAction = false }

        pendingSettlementAction = nil
        errorMessage = nil
        do {
            try viewModel.cancelPendingSettlement(id: id, in: modelContext)
            reload()
            onChanged?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func toggleArchive(for detail: FriendDetailState) {
        errorMessage = nil
        do {
            try viewModel.setFriendArchived(id: detail.id, isArchived: !detail.isArchived, in: modelContext)
            reload()
            onChanged?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
