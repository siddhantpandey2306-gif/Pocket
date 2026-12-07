import SwiftUI
import SwiftData

/// Main Groups & Bill Splitting hub connecting shared groups, friends, shared expense creation,
/// simplified group balances, and user-relative settlements.
public struct GroupsView: View {
    @Environment(\.modelContext) private var modelContext

    @State private var viewModel = GroupsViewModel()
    @State private var isPresentingCreateGroup = false
    @State private var isPresentingAddSharedExpense = false

    private let refreshToken: Int
    private let onDataChanged: (() -> Void)?

    public init(refreshToken: Int = 0, onDataChanged: (() -> Void)? = nil) {
        self.refreshToken = refreshToken
        self.onDataChanged = onDataChanged
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PocketSpacing.md) {
                if let errorMessage = viewModel.errorMessage {
                    errorBanner(errorMessage)
                }

                overallBalancesCard
                quickActionsRow

                if viewModel.activeGroups.isEmpty {
                    emptyGroupsCard
                } else {
                    activeGroupsSection
                }

                if !viewModel.archivedGroups.isEmpty {
                    archivedGroupsSection
                }
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .navigationTitle("Groups")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: PocketSpacing.xs) {
                    NavigationLink {
                        RemindersView(refreshToken: refreshToken) {
                            viewModel.refresh(using: modelContext)
                            onDataChanged?()
                        }
                    } label: {
                        Image(systemName: PocketIcons.Status.reminder)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(PocketColors.primary)
                            .frame(minWidth: PocketSpacing.minTouchTarget, minHeight: PocketSpacing.minTouchTarget)
                    }
                    .accessibilityLabel("Payment reminders")
                    .accessibilityIdentifier(PocketAccessibilityID.actionOpenReminders)

                    Button {
                        isPresentingCreateGroup = true
                    } label: {
                        Image(systemName: PocketIcons.Action.add)
                            .font(.title3)
                            .foregroundStyle(PocketColors.primary)
                            .frame(minWidth: PocketSpacing.minTouchTarget, minHeight: PocketSpacing.minTouchTarget)
                    }
                    .accessibilityLabel("Create group")
                    .accessibilityIdentifier(PocketAccessibilityID.actionAddGroup)
                }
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
        .onChange(of: refreshToken) { _, _ in
            viewModel.refresh(using: modelContext)
        }
        .sheet(isPresented: $isPresentingCreateGroup) {
            CreateEditGroupView(mode: .create) { _ in
                viewModel.refresh(using: modelContext)
                onDataChanged?()
            }
        }
        .sheet(isPresented: $isPresentingAddSharedExpense) {
            AddSharedExpenseView { _ in
                viewModel.refresh(using: modelContext)
                onDataChanged?()
            }
        }
    }

    // MARK: - Overview Sections

    private var overallBalancesCard: some View {
        PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        sharedBalancesHeading
                        Spacer()
                        friendsNavigationLink
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                        sharedBalancesHeading
                        friendsNavigationLink
                    }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PocketSpacing.md) {
                        overallReceivableMetric
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Divider()

                        overallPayableMetric
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                        overallReceivableMetric
                        Divider()
                        overallPayableMetric
                    }
                }
            }
        }
    }

    private var sharedBalancesHeading: some View {
        Text("Shared Balances")
            .pocketText(.sectionHeader, color: PocketColors.textPrimary)
            .pocketAccessibilityHeading()
    }

    private var friendsNavigationLink: some View {
        NavigationLink {
            FriendsView {
                viewModel.refresh(using: modelContext)
                onDataChanged?()
            }
        } label: {
            HStack(spacing: 4) {
                Text("Friends (\(viewModel.activeFriends.count))")
                    .pocketText(.caption, color: PocketColors.receivableText)
                Image(systemName: PocketIcons.Action.chevronForward)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(PocketColors.receivableText)
            }
            .frame(minHeight: PocketSpacing.minTouchTarget)
        }
        .accessibilityLabel("View all \(viewModel.activeFriends.count) friends")
        .accessibilityIdentifier(PocketAccessibilityID.actionOpenFriends)
    }

    private var overallReceivableMetric: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text("Owed to you")
                .pocketText(.caption, color: PocketColors.textSecondary)
            Text(CurrencyFormatter.format(viewModel.totalReceivablePaise))
                .pocketText(.cardMetric, color: PocketColors.receivableText)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
        }
        .pocketAccessibleElement(
            label: "Total owed to you",
            value: CurrencyFormatter.formatSpoken(viewModel.totalReceivablePaise)
        )
    }

    private var overallPayableMetric: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text("You owe")
                .pocketText(.caption, color: PocketColors.textSecondary)
            Text(CurrencyFormatter.format(viewModel.totalPayablePaise))
                .pocketText(.cardMetric, color: PocketColors.warningText)
                .minimumScaleFactor(0.8)
                .lineLimit(1)
        }
        .pocketAccessibleElement(
            label: "Total you owe",
            value: CurrencyFormatter.formatSpoken(viewModel.totalPayablePaise)
        )
    }

    private var quickActionsRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: PocketSpacing.xs) {
                splitBillButton
                newGroupButton
            }

            VStack(spacing: PocketSpacing.xs) {
                splitBillButton
                newGroupButton
            }
        }
    }

    private var splitBillButton: some View {
        PocketButton("Split a Bill", systemImage: PocketIcons.Action.addSimple) {
            isPresentingAddSharedExpense = true
        }
        .accessibilityIdentifier(PocketAccessibilityID.actionAddSharedExpense)
    }

    private var newGroupButton: some View {
        PocketButton("New Group", systemImage: PocketIcons.Navigation.groups, variant: .secondary) {
            isPresentingCreateGroup = true
        }
    }

    private var activeGroupsSection: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Active Groups (\(viewModel.activeGroups.count))")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            ForEach(viewModel.activeGroups) { group in
                NavigationLink {
                    GroupDetailView(groupID: group.id) {
                        viewModel.refresh(using: modelContext)
                        onDataChanged?()
                    }
                } label: {
                    groupRowCard(group)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var archivedGroupsSection: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Button {
                viewModel.showArchivedGroups.toggle()
            } label: {
                HStack {
                    Text("Archived Groups (\(viewModel.archivedGroups.count))")
                        .pocketText(.sectionHeader, color: PocketColors.textSecondary)
                    Spacer()
                    Image(systemName: viewModel.showArchivedGroups ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PocketColors.textSecondary)
                }
                .frame(minHeight: PocketSpacing.minTouchTarget)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Archived groups, \(viewModel.archivedGroups.count)")

            if viewModel.showArchivedGroups {
                ForEach(viewModel.archivedGroups) { group in
                    NavigationLink {
                        GroupDetailView(groupID: group.id) {
                            viewModel.refresh(using: modelContext)
                            onDataChanged?()
                        }
                    } label: {
                        groupRowCard(group)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func groupRowCard(_ group: GroupListItem) -> some View {
        PocketCard {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: PocketSpacing.sm) {
                    groupIdentityBlock(group)

                    Spacer(minLength: PocketSpacing.xs)

                    VStack(alignment: .trailing, spacing: PocketSpacing.xxs) {
                        groupNetPill(group.userNetBalancePaise, alignment: .trailing)
                        Image(systemName: PocketIcons.Action.chevronForward)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(PocketColors.textSecondary)
                            .accessibilityHidden(true)
                    }
                }

                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                    groupIdentityBlock(group)
                    HStack {
                        groupNetPill(group.userNetBalancePaise, alignment: .leading)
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
            label: "\(group.name), \(group.memberCount + 1) participants",
            value: PocketAccessibility.spokenBalance(friendName: group.name, netPaise: group.userNetBalancePaise),
            hint: "Opens group details and balances"
        )
    }

    private func groupIdentityBlock(_ group: GroupListItem) -> some View {
        HStack(spacing: PocketSpacing.sm) {
            Image(systemName: group.symbolName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(PocketColors.primary)
                .frame(width: 44, height: 44)
                .background(PocketColors.softMint)
                .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                HStack(spacing: PocketSpacing.xs) {
                    Text(group.name)
                        .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                        .lineLimit(2)

                    if group.isArchived {
                        Text("Archived")
                            .pocketText(.microBadge, color: PocketColors.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(PocketColors.surfaceSecondary)
                            .clipShape(Capsule())
                    }
                }

                Text("\(group.memberCount + 1) participants · Total \(CurrencyFormatter.format(group.totalExpensesPaise))")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
    }

    @ViewBuilder
    private func groupNetPill(_ netPaise: Int64, alignment: HorizontalAlignment = .trailing) -> some View {
        if netPaise > 0 {
            VStack(alignment: alignment, spacing: 2) {
                Text("Owed to you")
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

    private var emptyGroupsCard: some View {
        PocketCard {
            VStack(spacing: PocketSpacing.sm) {
                PocketSymbol(PocketIcons.Navigation.groups, size: .hero, color: PocketColors.primary)
                    .accessibilityHidden(true)

                Text("No Groups Yet")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)

                Text("Create a group for roommates, trips, or shared dinners, or split a bill directly with any friend.")
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                    .multilineTextAlignment(.center)

                PocketButton("Create First Group", systemImage: PocketIcons.Action.addSimple) {
                    isPresentingCreateGroup = true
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

// MARK: - Create / Edit Group Sheet

public struct CreateEditGroupView: View {
    public enum Mode: Identifiable {
        case create
        case edit(GroupDetailState)

        public var id: String {
            switch self {
            case .create: return "create"
            case let .edit(detail): return "edit-\(detail.id.uuidString)"
            }
        }
    }

    private struct FormSnapshot: Equatable {
        let nameText: String
        let selectedSymbol: String
        let selectedFriendIDs: [UUID]
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var viewModel = GroupsViewModel()
    @State private var nameText: String
    @State private var selectedSymbol: String
    @State private var selectedFriendIDs: [UUID]
    @State private var validationError: String?
    @State private var isPresentingAddFriend = false
    @State private var dirtyState: PocketFormDirtyState<FormSnapshot>
    @State private var isShowingDiscardConfirmation = false
    @State private var isSaving = false

    private let mode: Mode
    private let onSaved: ((FriendGroup) -> Void)?

    public init(mode: Mode, onSaved: ((FriendGroup) -> Void)? = nil) {
        self.mode = mode
        self.onSaved = onSaved

        let initialName: String
        let initialSymbol: String
        let initialFriendIDs: [UUID]

        switch mode {
        case .create:
            initialName = ""
            initialSymbol = PocketIcons.Navigation.groups
            initialFriendIDs = []
        case let .edit(detail):
            initialName = detail.name
            initialSymbol = detail.symbolName
            initialFriendIDs = detail.members.map(\.id)
        }

        _nameText = State(initialValue: initialName)
        _selectedSymbol = State(initialValue: initialSymbol)
        _selectedFriendIDs = State(initialValue: initialFriendIDs)
        _dirtyState = State(
            initialValue: PocketFormDirtyState(
                baseline: FormSnapshot(
                    nameText: initialName,
                    selectedSymbol: initialSymbol,
                    selectedFriendIDs: initialFriendIDs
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
                            Text("Group Details")
                                .pocketText(.sectionHeader, color: PocketColors.textPrimary)

                            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                                Text("Group Name")
                                    .pocketText(.caption, color: PocketColors.textSecondary)
                                TextField("e.g. Goa Trip, Flat 402", text: $nameText)
                                    .padding(PocketSpacing.sm)
                                    .background(PocketColors.surfaceSecondary)
                                    .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                                    .accessibilityLabel("Group name")
                                    .accessibilityIdentifier(PocketAccessibilityID.formTitleField)
                            }

                            Text("Icon")
                                .pocketText(.caption, color: PocketColors.textSecondary)

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: PocketSpacing.xs)], spacing: PocketSpacing.xs) {
                                ForEach(GroupSymbolCatalog.options, id: \.symbol) { option in
                                    let isSelected = selectedSymbol == option.symbol
                                    Button {
                                        selectedSymbol = option.symbol
                                    } label: {
                                        VStack(spacing: PocketSpacing.xxs) {
                                            Image(systemName: option.symbol)
                                                .font(.title3.weight(.semibold))
                                                .foregroundStyle(isSelected ? PocketColors.onPrimary : PocketColors.primary)
                                                .frame(width: 40, height: 40)
                                                .background(isSelected ? PocketColors.primary : PocketColors.softMint)
                                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                            Text(option.label)
                                                .pocketText(.caption, color: isSelected ? PocketColors.receivableText : PocketColors.textSecondary)
                                        }
                                        .frame(maxWidth: .infinity, minHeight: PocketSpacing.minTouchTarget)
                                        .padding(.vertical, PocketSpacing.xxs)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(option.label) icon")
                                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                                }
                            }
                        }
                    }

                    PocketCard {
                        VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                            HStack {
                                Text("Members (\(selectedFriendIDs.count) friends + You)")
                                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)

                                Spacer()

                                Button {
                                    isPresentingAddFriend = true
                                } label: {
                                    Label("Add Friend", systemImage: PocketIcons.Action.addSimple)
                                        .pocketText(.caption, color: PocketColors.receivableText)
                                }
                                .frame(minHeight: PocketSpacing.minTouchTarget)
                            }

                            if availableFriends.isEmpty {
                                Text("Add at least one friend to create a shared group.")
                                    .pocketText(.secondary, color: PocketColors.textSecondary)
                            } else {
                                ForEach(availableFriends) { friend in
                                    let isSelected = selectedFriendIDs.contains(friend.id)
                                    Button {
                                        toggleMember(id: friend.id)
                                    } label: {
                                        HStack(spacing: PocketSpacing.sm) {
                                            FriendAvatarBadge(name: friend.name, tint: friend.avatarTint, size: 34)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(friend.isArchived ? "\(friend.name) (Archived)" : friend.name)
                                                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                                                if !friend.handleNote.isEmpty {
                                                    Text(friend.handleNote)
                                                        .pocketText(.caption, color: PocketColors.textSecondary)
                                                }
                                            }
                                            Spacer()
                                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                .font(.title3)
                                                .foregroundStyle(isSelected ? PocketColors.primary : PocketColors.textSecondary)
                                        }
                                        .frame(minHeight: PocketSpacing.minTouchTarget)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(friend.name)
                                    .accessibilityValue(isSelected ? "Selected" : "Not selected")
                                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                                }
                            }
                        }
                    }

                    PocketButton(
                        isEditing ? "Save Group" : "Create Group",
                        systemImage: PocketIcons.Status.settled,
                        isDisabled: isSaving
                    ) {
                        saveGroup()
                    }
                    .accessibilityIdentifier(PocketAccessibilityID.formSaveButton)
                }
                .padding(.horizontal, PocketSpacing.screenHorizontal)
                .padding(.vertical, PocketSpacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .pocketCanvasBackground()
            .navigationTitle(isEditing ? "Edit Group" : "New Group")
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
                viewModel.refresh(using: modelContext)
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
            .sheet(isPresented: $isPresentingAddFriend) {
                AddEditFriendView(mode: .create) { newFriend in
                    viewModel.refresh(using: modelContext)
                    if !selectedFriendIDs.contains(newFriend.id) {
                        selectedFriendIDs.append(newFriend.id)
                    }
                }
            }
        }
    }

    private var currentSnapshot: FormSnapshot {
        FormSnapshot(
            nameText: nameText,
            selectedSymbol: selectedSymbol,
            selectedFriendIDs: selectedFriendIDs
        )
    }

    private var isEditing: Bool {
        if case .edit = mode { return true }
        return false
    }

    private var availableFriends: [FriendListItem] {
        let alreadyMemberArchived = viewModel.archivedFriends.filter { selectedFriendIDs.contains($0.id) }
        return viewModel.activeFriends + alreadyMemberArchived
    }

    private func toggleMember(id: UUID) {
        if let index = selectedFriendIDs.firstIndex(of: id) {
            selectedFriendIDs.remove(at: index)
        } else {
            selectedFriendIDs.append(id)
        }
    }

    private func saveGroup() {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        validationError = nil
        do {
            switch mode {
            case .create:
                let created = try viewModel.createGroup(
                    name: nameText,
                    symbolName: selectedSymbol,
                    memberFriendIDs: selectedFriendIDs,
                    in: modelContext
                )
                dirtyState.markSaved()
                onSaved?(created)
                dismiss()

            case let .edit(detail):
                try viewModel.updateGroup(
                    id: detail.id,
                    name: nameText,
                    symbolName: selectedSymbol,
                    memberFriendIDs: selectedFriendIDs,
                    in: modelContext
                )
                let targetID = detail.id
                let desc = FetchDescriptor<FriendGroup>(predicate: #Predicate { $0.id == targetID })
                if let updated = try modelContext.fetch(desc).first {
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

// MARK: - Group Detail View

public struct GroupDetailView: View {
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
                return "Marking \(CurrencyFormatter.format(item.amountPaise)) with \(item.friendName) as settled updates confirmed balances and TrueSpend."
            case let .cancel(item):
                return "Cancelling this pending \(CurrencyFormatter.format(item.amountPaise)) settlement leaves confirmed balances unchanged."
            }
        }
    }

    @Environment(\.modelContext) private var modelContext

    @State private var viewModel = GroupsViewModel()
    @State private var detail: GroupDetailState?
    @State private var errorMessage: String?

    @State private var isPresentingEditGroup = false
    @State private var isPresentingAddSharedExpense = false
    @State private var settlementSheetConfig: SettlementSheetConfig?
    @State private var isConfirmingArchive = false
    @State private var pendingSettlementAction: PendingSettlementAction?
    @State private var isProcessingSettlementAction = false

    private let groupID: UUID
    private let onChanged: (() -> Void)?

    private struct SettlementSheetConfig: Identifiable {
        let id = UUID()
        let friendID: UUID?
        let direction: SettlementDirection
        let amountPaise: Int64?
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    public init(groupID: UUID, onChanged: (() -> Void)? = nil) {
        self.groupID = groupID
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
                    heroSummaryCard(detail)
                    actionButtonsRow(detail)
                    memberBalancesSection(detail)
                    suggestedTransfersSection(detail)
                    settlementsSection(detail)
                    expensesSection(detail)
                    archiveButton(detail)
                } else {
                    PocketCard {
                        Text("This group could not be loaded.")
                            .pocketText(.secondary, color: PocketColors.textSecondary)
                    }
                }
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .navigationTitle(detail?.name ?? "Group")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if detail != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") {
                        isPresentingEditGroup = true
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
        .sheet(isPresented: $isPresentingEditGroup) {
            if let detail {
                CreateEditGroupView(mode: .edit(detail)) { _ in
                    reload()
                    onChanged?()
                }
            }
        }
        .sheet(isPresented: $isPresentingAddSharedExpense) {
            if let detail {
                AddSharedExpenseView(initialGroupID: detail.id) { _ in
                    reload()
                    onChanged?()
                }
            }
        }
        .sheet(item: $settlementSheetConfig) { config in
            RecordSettlementSheet(
                initialFriendID: config.friendID,
                initialDirection: config.direction,
                initialAmountPaise: config.amountPaise,
                initialGroupID: groupID
            ) {
                reload()
                onChanged?()
            }
        }
        .confirmationDialog(
            detail?.isArchived == true ? "Unarchive Group?" : "Archive Group?",
            isPresented: $isConfirmingArchive,
            titleVisibility: .visible
        ) {
            if let detail {
                Button(detail.isArchived ? "Unarchive Group" : "Archive Group") {
                    toggleArchive(detail)
                }
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            Text(
                detail?.isArchived == true
                    ? "Restore this group to your active groups list."
                    : "Archiving hides this group from active lists while preserving all shared expenses, settlements, and member balance history."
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

    // MARK: - Sections

    private func heroSummaryCard(_ detail: GroupDetailState) -> some View {
        PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.sm) {
                    Image(systemName: detail.symbolName)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(PocketColors.primary)
                        .frame(width: 48, height: 48)
                        .background(PocketColors.surface)
                        .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
                        .accessibilityHidden(true)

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
                        Text("\(detail.members.count + 1) participants · \(detail.expenses.count) shared bills")
                            .pocketText(.caption, color: PocketColors.textSecondary)
                    }
                }

                Divider()

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PocketSpacing.md) {
                        heroTotalExpensesMetric(detail)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        heroNetBalanceMetric(detail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                        heroTotalExpensesMetric(detail)
                        heroNetBalanceMetric(detail)
                    }
                }

                if detail.groupBalanceZeroSumPaise == 0 && !detail.memberBalances.isEmpty {
                    HStack(spacing: PocketSpacing.xxs) {
                        Image(systemName: PocketIcons.Status.settled)
                            .font(.caption)
                            .foregroundStyle(PocketColors.primary)
                            .accessibilityHidden(true)
                        Text("Group balances reconcile to ₹0.00 across all members.")
                            .pocketText(.caption, color: PocketColors.textSecondary)
                    }
                }
            }
        }
    }

    private func heroTotalExpensesMetric(_ detail: GroupDetailState) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text("Total Group Expenses")
                .pocketText(.caption, color: PocketColors.textSecondary)
            Text(CurrencyFormatter.format(detail.totalGroupExpensesPaise))
                .pocketText(.cardMetric, color: PocketColors.textPrimary)
        }
        .pocketAccessibleElement(
            label: "Total group expenses",
            value: CurrencyFormatter.formatSpoken(detail.totalGroupExpensesPaise)
        )
    }

    private func heroNetBalanceMetric(_ detail: GroupDetailState) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text("Your Net Balance")
                .pocketText(.caption, color: PocketColors.textSecondary)
            Text(userNetFormatted(detail.userNetBalancePaise))
                .pocketText(.cardMetric, color: userNetColor(detail.userNetBalancePaise))
        }
        .pocketAccessibleElement(
            label: "Your net balance",
            value: PocketAccessibility.spokenBalance(friendName: detail.name, netPaise: detail.userNetBalancePaise)
        )
    }

    private func actionButtonsRow(_ detail: GroupDetailState) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: PocketSpacing.xs) {
                    addGroupExpenseButton(detail)
                    settleGroupUpButton(detail)
                }

                VStack(spacing: PocketSpacing.xs) {
                    addGroupExpenseButton(detail)
                    settleGroupUpButton(detail)
                }
            }

            if detail.isArchived {
                Text("Unarchive this group to add new shared expenses. You can still settle existing balances.")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
    }

    private func addGroupExpenseButton(_ detail: GroupDetailState) -> some View {
        PocketButton("Add Expense", systemImage: PocketIcons.Action.addSimple, isDisabled: detail.isArchived) {
            isPresentingAddSharedExpense = true
        }
    }

    private func settleGroupUpButton(_ detail: GroupDetailState) -> some View {
        PocketButton("Settle Up", systemImage: PocketIcons.Status.settled, variant: .secondary) {
            let defaultFriend = detail.members.first?.id
            settlementSheetConfig = SettlementSheetConfig(
                friendID: defaultFriend,
                direction: detail.userNetBalancePaise < 0 ? .userPaidFriend : .friendPaidUser,
                amountPaise: nil
            )
        }
        .accessibilityIdentifier(PocketAccessibilityID.actionRecordSettlement)
    }

    private func memberBalancesSection(_ detail: GroupDetailState) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Member Balances")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            PocketCard {
                VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                    ForEach(detail.memberBalances) { member in
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: PocketSpacing.sm) {
                                memberIdentityBlock(member)
                                Spacer()
                                memberBalanceAmount(member)
                            }

                            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                                memberIdentityBlock(member)
                                memberBalanceAmount(member)
                            }
                        }
                        .frame(minHeight: PocketSpacing.minTouchTarget)
                        .pocketAccessibleElement(
                            label: member.displayName,
                            value: memberSpokenBalance(member)
                        )
                    }
                }
            }
        }
    }

    private func memberIdentityBlock(_ member: GroupMemberBalanceItem) -> some View {
        HStack(spacing: PocketSpacing.sm) {
            FriendAvatarBadge(
                name: member.displayName,
                tint: member.avatarTint ?? .green,
                size: 34
            )

            Text(member.displayName)
                .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
        }
    }

    @ViewBuilder
    private func memberBalanceAmount(_ member: GroupMemberBalanceItem) -> some View {
        if member.netBalancePaise > 0 {
            Text("Owed \(CurrencyFormatter.format(member.netBalancePaise))")
                .pocketText(.rowAmount, color: PocketColors.receivableText)
        } else if member.netBalancePaise < 0 {
            Text("Owes \(CurrencyFormatter.formatMagnitude(member.netBalancePaise))")
                .pocketText(.rowAmount, color: PocketColors.warningText)
        } else {
            Text("Settled")
                .pocketText(.caption, color: PocketColors.textSecondary)
        }
    }

    private func memberSpokenBalance(_ member: GroupMemberBalanceItem) -> String {
        if member.netBalancePaise > 0 {
            return "Owed \(CurrencyFormatter.formatSpoken(member.netBalancePaise))"
        } else if member.netBalancePaise < 0 {
            return "Owes \(CurrencyFormatter.formatSpokenMagnitude(member.netBalancePaise))"
        }
        return "Settled"
    }

    private func suggestedTransfersSection(_ detail: GroupDetailState) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Suggested Settlements")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            if detail.suggestedTransfers.isEmpty {
                PocketCard {
                    Text("Everyone in this group is currently settled.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                }
            } else {
                ForEach(detail.suggestedTransfers) { transfer in
                    PocketCard {
                        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                            HStack(spacing: PocketSpacing.xs) {
                                Text("Suggested")
                                    .pocketText(.microBadge, color: PocketColors.receivableText)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(PocketColors.softMint)
                                    .clipShape(Capsule())

                                Spacer()

                                Text(CurrencyFormatter.format(transfer.amountPaise))
                                    .pocketText(.rowAmount, color: PocketColors.textPrimary)
                            }

                            Text("\(transfer.fromName) pays \(transfer.toName)")
                                .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)

                            if transfer.isRecordableByUser,
                               let friendID = transfer.counterpartyFriendID,
                               let direction = transfer.userDirection {
                                PocketButton("Record Settlement", systemImage: PocketIcons.Status.settled, variant: .secondary) {
                                    settlementSheetConfig = SettlementSheetConfig(
                                        friendID: friendID,
                                        direction: direction,
                                        amountPaise: transfer.amountPaise
                                    )
                                }
                            } else {
                                Text("Between friends only (informational suggestion — recorded settlements track payments involving you).")
                                    .pocketText(.caption, color: PocketColors.textSecondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private func settlementsSection(_ detail: GroupDetailState) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Recorded Settlements")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            if detail.settlements.isEmpty {
                PocketCard {
                    Text("No settlements recorded for this group yet.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                }
            } else {
                ForEach(detail.settlements) { settlement in
                    PocketCard {
                        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .top) {
                                    groupSettlementMetadataBlock(settlement)

                                    Spacer(minLength: PocketSpacing.xs)

                                    groupSettlementAmountBlock(settlement, alignment: .trailing)
                                }

                                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                                    groupSettlementMetadataBlock(settlement)
                                    groupSettlementAmountBlock(settlement, alignment: .leading)
                                }
                            }
                            .pocketAccessibleElement(
                                label: "\(settlement.friendName), \(settlement.direction.displayName)",
                                value: "\(CurrencyFormatter.formatSpoken(settlement.amountPaise)), \(settlement.status.displayName), \(Self.dateFormatter.string(from: settlement.date))"
                            )

                            if settlement.status == .pending {
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: PocketSpacing.xs) {
                                        confirmGroupSettlementButton(settlement)
                                        cancelGroupSettlementButton(settlement)
                                    }

                                    VStack(spacing: PocketSpacing.xs) {
                                        confirmGroupSettlementButton(settlement)
                                        cancelGroupSettlementButton(settlement)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func groupSettlementMetadataBlock(_ settlement: GroupSettlementRowItem) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text(settlement.friendName)
                .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
            Text("\(settlement.direction.displayName) · \(Self.dateFormatter.string(from: settlement.date))")
                .pocketText(.caption, color: PocketColors.textSecondary)
            if !settlement.note.isEmpty {
                Text(settlement.note)
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
    }

    private func groupSettlementAmountBlock(_ settlement: GroupSettlementRowItem, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: PocketSpacing.xxs) {
            Text(CurrencyFormatter.format(settlement.amountPaise))
                .pocketText(.rowAmount, color: PocketColors.textPrimary)
            settlementStatusPill(settlement.status)
        }
    }

    private func confirmGroupSettlementButton(_ settlement: GroupSettlementRowItem) -> some View {
        PocketButton(
            "Confirm Settled",
            systemImage: PocketIcons.Status.settled,
            variant: .secondary,
            isDisabled: isProcessingSettlementAction
        ) {
            pendingSettlementAction = .confirm(settlement)
        }
    }

    private func cancelGroupSettlementButton(_ settlement: GroupSettlementRowItem) -> some View {
        PocketButton(
            "Cancel",
            systemImage: PocketIcons.Action.close,
            variant: .outline,
            isDisabled: isProcessingSettlementAction
        ) {
            pendingSettlementAction = .cancel(settlement)
        }
    }

    private func expensesSection(_ detail: GroupDetailState) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text("Group Expense History")
                .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                .pocketAccessibilityHeading()

            if detail.expenses.isEmpty {
                PocketCard {
                    Text("No shared bills recorded in this group yet.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                }
            } else {
                ForEach(detail.expenses) { expense in
                    NavigationLink {
                        ExpenseDetailView(expenseID: expense.id) {
                            reload()
                            onChanged?()
                        }
                    } label: {
                        PocketCard {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: PocketSpacing.sm) {
                                    groupExpenseLeadingBlock(expense)

                                    Spacer(minLength: PocketSpacing.xs)

                                    groupExpenseAmountBlock(expense, alignment: .trailing)
                                }

                                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                                    groupExpenseLeadingBlock(expense)
                                    groupExpenseAmountBlock(expense, alignment: .leading)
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

    private func groupExpenseLeadingBlock(_ expense: GroupExpenseRowItem) -> some View {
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

    private func groupExpenseAmountBlock(_ expense: GroupExpenseRowItem, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: PocketSpacing.xxs) {
            Text(CurrencyFormatter.format(expense.fullAmountPaise))
                .pocketText(.rowAmount, color: PocketColors.textPrimary)
            Text("Your share \(CurrencyFormatter.format(expense.userSharePaise))")
                .pocketText(.caption, color: PocketColors.textSecondary)
        }
    }

    private func archiveButton(_ detail: GroupDetailState) -> some View {
        PocketButton(
            detail.isArchived ? "Unarchive Group" : "Archive Group",
            systemImage: "archivebox",
            variant: .outline
        ) {
            isConfirmingArchive = true
        }
    }

    // MARK: - Formatting & Actions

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

    private func userNetFormatted(_ netPaise: Int64) -> String {
        if netPaise > 0 {
            return "+\(CurrencyFormatter.format(netPaise))"
        } else if netPaise < 0 {
            return CurrencyFormatter.format(netPaise)
        }
        return "Settled"
    }

    private func userNetColor(_ netPaise: Int64) -> Color {
        if netPaise > 0 { return PocketColors.receivableText }
        if netPaise < 0 { return PocketColors.warningText }
        return PocketColors.textPrimary
    }

    private func reload() {
        errorMessage = nil
        do {
            detail = try viewModel.loadGroupDetail(groupID: groupID, from: modelContext)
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

    private func toggleArchive(_ detail: GroupDetailState) {
        errorMessage = nil
        do {
            try viewModel.setGroupArchived(id: detail.id, isArchived: !detail.isArchived, in: modelContext)
            reload()
            onChanged?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
