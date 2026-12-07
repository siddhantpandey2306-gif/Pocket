import Foundation
import Observation
import SwiftData

/// Split modes available in the Add Shared Expense flow, backed by `SplitCalculator`.
public enum SharedSplitMode: String, CaseIterable, Identifiable, Sendable {
    case equal = "Equal"
    case exact = "Custom"
    case percentage = "Percent"
    case shares = "Shares"

    public var id: String { rawValue }

    public var persistedSplitType: SplitType {
        switch self {
        case .equal: return .equal
        case .exact, .shares: return .exact
        case .percentage: return .percentage
        }
    }
}

/// Validation and persistence errors surfaced by `GroupsViewModel`.
public enum GroupsFormError: LocalizedError, Equatable, Sendable {
    case emptyGroupName
    case groupRequiresAtLeastOneFriend
    case emptyFriendName
    case emptyExpenseTitle
    case invalidAmount
    case nonPositiveAmount
    case insufficientParticipants
    case duplicateParticipants
    case participantNotInGroup(String)
    case archivedFriendInNewExpense(String)
    case archivedGroupCannotAddExpense
    case payerMustBeParticipant
    case invalidSplitAmounts(String)
    case invalidPercentageInput
    case invalidPercentageTotal(actualPercentString: String)
    case nonPositiveShareWeight
    case invalidSettlementAmount
    case cannotRecordCancelledSettlement
    case recordNotFound
    case settlementAlreadyFinalized
    case persistenceFailed

    public var errorDescription: String? {
        switch self {
        case .emptyGroupName:
            return "Please enter a group name."
        case .groupRequiresAtLeastOneFriend:
            return "Add at least one friend to the group."
        case .emptyFriendName:
            return "Please enter a friend name."
        case .emptyExpenseTitle:
            return "Please enter an expense title."
        case .invalidAmount:
            return "Enter a valid amount (for example, 1500 or 1500.50)."
        case .nonPositiveAmount:
            return "Amount must be greater than ₹0.00."
        case .insufficientParticipants:
            return "A shared expense requires at least two participants."
        case .duplicateParticipants:
            return "Each participant can only appear once in a split."
        case let .participantNotInGroup(name):
            return "\(name) does not belong to the selected group."
        case let .archivedFriendInNewExpense(name):
            return "\(name) is archived. Restore this friend before adding them to a new expense or group."
        case .archivedGroupCannotAddExpense:
            return "This group is archived. Unarchive it before adding new shared expenses."
        case .payerMustBeParticipant:
            return "The payer must be one of the participants in the shared expense."
        case let .invalidSplitAmounts(message):
            return message
        case .invalidPercentageInput:
            return "Enter valid percentages with up to two decimal places (for example, 33.33)."
        case let .invalidPercentageTotal(actual):
            return "Percentages must total 100.00% (currently \(actual)%)."
        case .nonPositiveShareWeight:
            return "Each participant's share weight must be a positive whole number."
        case .invalidSettlementAmount:
            return "Settlement amount must be greater than ₹0.00."
        case .cannotRecordCancelledSettlement:
            return "New settlements must be recorded as Pending or Settled."
        case .recordNotFound:
            return "The requested record could not be found."
        case .settlementAlreadyFinalized:
            return "Only pending settlements can be confirmed or cancelled."
        case .persistenceFailed:
            return "Unable to save changes to your local Pocket store."
        }
    }
}

/// Curated SF Symbol choices for local friend groups.
public enum GroupSymbolCatalog {
    public static let options: [(symbol: String, label: String)] = [
        (PocketIcons.Navigation.groups, "Group"),
        (PocketIcons.Category.rentAndUtilities, "Home"),
        (PocketIcons.Category.foodAndDining, "Dining"),
        (PocketIcons.Category.groceries, "Groceries"),
        (PocketIcons.Category.transport, "Travel"),
        (PocketIcons.Category.entertainment, "Outings"),
        (PocketIcons.Category.education, "Campus")
    ]
}

// MARK: - Display Models

public struct FriendListItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let handleNote: String
    public let avatarTint: AvatarTint
    public let isArchived: Bool
    public let isDemoProfile: Bool
    /// Positive = friend owes user; negative = user owes friend; zero = settled.
    public let confirmedNetPaise: Int64
    public let unconfirmedPendingPaise: Int64
}

public struct GroupListItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let symbolName: String
    public let isArchived: Bool
    public let memberCount: Int
    public let totalExpensesPaise: Int64
    /// Net balance relative to the current user inside this group.
    public let userNetBalancePaise: Int64
}

public struct GroupMemberBalanceItem: Identifiable, Equatable, Sendable {
    public let participant: LedgerParticipant
    public let displayName: String
    public let avatarTint: AvatarTint?
    /// Positive = net creditor (owed by group); negative = net debtor (owes group).
    public let netBalancePaise: Int64

    public var id: String {
        switch participant {
        case .currentUser: return "user"
        case let .friend(uuid): return uuid.uuidString
        }
    }

    public var amountOwedByMemberPaise: Int64 {
        netBalancePaise < 0 ? -netBalancePaise : 0
    }

    public var amountOwedToMemberPaise: Int64 {
        netBalancePaise > 0 ? netBalancePaise : 0
    }
}

public struct GroupSuggestedTransferItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let fromParticipant: LedgerParticipant
    public let toParticipant: LedgerParticipant
    public let fromName: String
    public let toName: String
    public let amountPaise: Int64
    /// Only transfers involving `.currentUser` can be recorded with the existing `Settlement` model.
    public let isRecordableByUser: Bool

    public var userDirection: SettlementDirection? {
        switch (fromParticipant, toParticipant) {
        case (.currentUser, .friend): return .userPaidFriend
        case (.friend, .currentUser): return .friendPaidUser
        default: return nil
        }
    }

    public var counterpartyFriendID: UUID? {
        switch (fromParticipant, toParticipant) {
        case let (.currentUser, .friend(fid)): return fid
        case let (.friend(fid), .currentUser): return fid
        default: return nil
        }
    }
}

public struct GroupSettlementRowItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let friendID: UUID?
    public let friendName: String
    public let amountPaise: Int64
    public let direction: SettlementDirection
    public let status: SettlementStatus
    public let date: Date
    public let note: String
    public let relatedExpenseTitle: String?
}

public struct GroupExpenseRowItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let category: ExpenseCategory
    public let date: Date
    public let fullAmountPaise: Int64
    public let userSharePaise: Int64
    public let paidByName: String
    public let isArchived: Bool
}

public struct GroupDetailState: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let symbolName: String
    public let isArchived: Bool
    public let members: [FriendListItem]
    public let totalGroupExpensesPaise: Int64
    public let userNetBalancePaise: Int64
    public let memberBalances: [GroupMemberBalanceItem]
    public let groupBalanceZeroSumPaise: Int64
    public let suggestedTransfers: [GroupSuggestedTransferItem]
    public let expenses: [GroupExpenseRowItem]
    public let settlements: [GroupSettlementRowItem]
}

public struct FriendDetailState: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let handleNote: String
    public let avatarTint: AvatarTint
    public let isArchived: Bool
    public let confirmedNetPaise: Int64
    public let unconfirmedPendingPaise: Int64
    public let sharedExpenses: [GroupExpenseRowItem]
    public let settlements: [GroupSettlementRowItem]
}

/// Coordinates SwiftData CRUD, `SplitCalculator`, and `BalanceEngine` for Groups, Friends,
/// Shared Bill Splitting, and User-Relative Settlements.
@MainActor
@Observable
public final class GroupsViewModel {

    public var showArchivedGroups: Bool = false
    public var showArchivedFriends: Bool = false

    public private(set) var activeGroups: [GroupListItem] = []
    public private(set) var archivedGroups: [GroupListItem] = []
    public private(set) var activeFriends: [FriendListItem] = []
    public private(set) var archivedFriends: [FriendListItem] = []
    public private(set) var totalReceivablePaise: Int64 = 0
    public private(set) var totalPayablePaise: Int64 = 0
    public private(set) var errorMessage: String?

    private let persistHandler: @MainActor (ModelContext) throws -> Void

    public init() {
        self.persistHandler = { try $0.save() }
    }

    init(persistHandler: @escaping @MainActor (ModelContext) throws -> Void) {
        self.persistHandler = persistHandler
    }

    // MARK: - Refresh Overview

    public func refresh(using modelContext: ModelContext) {
        do {
            let groups = try modelContext.fetch(
                FetchDescriptor<FriendGroup>(sortBy: [SortDescriptor(\FriendGroup.createdAt, order: .forward)])
            )
            let friends = try modelContext.fetch(
                FetchDescriptor<Friend>(sortBy: [SortDescriptor(\Friend.name, order: .forward)])
            )
            let expenses = try modelContext.fetch(
                FetchDescriptor<Expense>(sortBy: [SortDescriptor(\Expense.date, order: .reverse)])
            )
            let settlements = try modelContext.fetch(
                FetchDescriptor<Settlement>(sortBy: [SortDescriptor(\Settlement.date, order: .reverse)])
            )

            let expenseSnapshots = expenses.map(HomeViewModel.mapExpenseSnapshot)
            let settlementSnapshots = settlements.map(HomeViewModel.mapSettlementSnapshot)

            var friendNames: [UUID: String] = [:]
            for friend in friends {
                friendNames[friend.id] = friend.name
            }

            let overallFriendBalances = try BalanceEngine.calculateFriendBalances(
                expenses: expenseSnapshots,
                settlements: settlementSnapshots,
                friendNames: friendNames,
                groupID: nil
            )
            let balanceByFriendID = Dictionary(uniqueKeysWithValues: overallFriendBalances.map { ($0.friendID, $0) })

            var receivables: Int64 = 0
            var payables: Int64 = 0
            for balance in overallFriendBalances {
                receivables = try CheckedPaiseMath.add(receivables, balance.owedToUserPaise, context: "total receivable")
                payables = try CheckedPaiseMath.add(payables, balance.userOwesPaise, context: "total payable")
            }
            totalReceivablePaise = receivables
            totalPayablePaise = payables

            let mappedFriends: [FriendListItem] = friends.map { friend in
                let bal = balanceByFriendID[friend.id]
                return FriendListItem(
                    id: friend.id,
                    name: friend.name,
                    handleNote: friend.handleNote,
                    avatarTint: friend.avatarTint,
                    isArchived: friend.isArchived,
                    isDemoProfile: friend.isDemoProfile,
                    confirmedNetPaise: bal?.confirmedNetPaise ?? 0,
                    unconfirmedPendingPaise: bal?.unconfirmedReportedPaise ?? 0
                )
            }
            activeFriends = mappedFriends.filter { !$0.isArchived }
            archivedFriends = mappedFriends.filter { $0.isArchived }

            var groupItems: [GroupListItem] = []
            for group in groups {
                let groupTotal = try Self.computeGroupExpenseTotal(
                    expenses: expenseSnapshots,
                    groupID: group.id
                )
                let groupNets = try BalanceEngine.calculateGroupNetBalances(
                    expenses: expenseSnapshots,
                    settlements: settlementSnapshots,
                    groupID: group.id
                )
                let userNet = groupNets[.currentUser] ?? 0
                groupItems.append(
                    GroupListItem(
                        id: group.id,
                        name: group.name,
                        symbolName: group.symbolName,
                        isArchived: group.isArchived,
                        memberCount: group.members.filter { !$0.isArchived }.count,
                        totalExpensesPaise: groupTotal,
                        userNetBalancePaise: userNet
                    )
                )
            }

            activeGroups = groupItems.filter { !$0.isArchived }
            archivedGroups = groupItems.filter { $0.isArchived }
            errorMessage = nil
        } catch {
            errorMessage = "Unable to calculate group and friend balances."
        }
    }

    // MARK: - Friends CRUD & Archiving

    @discardableResult
    public func createFriend(
        name: String,
        handleNote: String = "",
        avatarTint: AvatarTint = .green,
        in modelContext: ModelContext
    ) throws -> Friend {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw GroupsFormError.emptyFriendName
        }

        let now = Date()
        let friend = Friend(
            name: trimmed,
            handleNote: handleNote.trimmingCharacters(in: .whitespacesAndNewlines),
            avatarTint: avatarTint,
            isDemoProfile: false,
            isArchived: false,
            createdAt: now,
            updatedAt: now
        )
        modelContext.insert(friend)
        try saveContext(modelContext)
        refresh(using: modelContext)
        return friend
    }

    public func updateFriend(
        id: UUID,
        name: String,
        handleNote: String,
        avatarTint: AvatarTint,
        in modelContext: ModelContext
    ) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw GroupsFormError.emptyFriendName
        }
        guard let friend = try fetchFriend(id: id, from: modelContext) else {
            throw GroupsFormError.recordNotFound
        }

        friend.name = trimmed
        friend.handleNote = handleNote.trimmingCharacters(in: .whitespacesAndNewlines)
        friend.avatarTint = avatarTint
        friend.updatedAt = Date()
        try saveContext(modelContext)
        refresh(using: modelContext)
    }

    public func setFriendArchived(id: UUID, isArchived: Bool, in modelContext: ModelContext) throws {
        guard let friend = try fetchFriend(id: id, from: modelContext) else {
            throw GroupsFormError.recordNotFound
        }
        friend.isArchived = isArchived
        friend.updatedAt = Date()
        try saveContext(modelContext)
        refresh(using: modelContext)
    }

    // MARK: - Groups CRUD & Archiving

    @discardableResult
    public func createGroup(
        name: String,
        symbolName: String,
        memberFriendIDs: [UUID],
        in modelContext: ModelContext
    ) throws -> FriendGroup {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw GroupsFormError.emptyGroupName
        }
        let uniqueMemberIDs = Array(NSOrderedSet(array: memberFriendIDs)) as? [UUID] ?? memberFriendIDs
        guard !uniqueMemberIDs.isEmpty else {
            throw GroupsFormError.groupRequiresAtLeastOneFriend
        }

        let allFriends = try modelContext.fetch(FetchDescriptor<Friend>())
        let friendsByID = Dictionary(uniqueKeysWithValues: allFriends.map { ($0.id, $0) })
        let members = try uniqueMemberIDs.compactMap { id -> Friend? in
            guard let friend = friendsByID[id] else { return nil }
            if friend.isArchived {
                throw GroupsFormError.archivedFriendInNewExpense(friend.name)
            }
            return friend
        }
        guard !members.isEmpty else {
            throw GroupsFormError.groupRequiresAtLeastOneFriend
        }

        let now = Date()
        let group = FriendGroup(
            name: trimmed,
            symbolName: symbolName,
            isDemoGroup: false,
            isArchived: false,
            createdAt: now,
            updatedAt: now
        )
        group.members = members
        modelContext.insert(group)
        try saveContext(modelContext)
        refresh(using: modelContext)
        return group
    }

    public func updateGroup(
        id: UUID,
        name: String,
        symbolName: String,
        memberFriendIDs: [UUID],
        in modelContext: ModelContext
    ) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw GroupsFormError.emptyGroupName
        }
        guard let group = try fetchGroup(id: id, from: modelContext) else {
            throw GroupsFormError.recordNotFound
        }

        let allFriends = try modelContext.fetch(FetchDescriptor<Friend>())
        let friendsByID = Dictionary(uniqueKeysWithValues: allFriends.map { ($0.id, $0) })
        let uniqueMemberIDs = Array(NSOrderedSet(array: memberFriendIDs)) as? [UUID] ?? memberFriendIDs
        let members = uniqueMemberIDs.compactMap { friendsByID[$0] }
        guard !members.isEmpty else {
            throw GroupsFormError.groupRequiresAtLeastOneFriend
        }

        group.name = trimmed
        group.symbolName = symbolName
        group.members = members
        group.updatedAt = Date()
        try saveContext(modelContext)
        refresh(using: modelContext)
    }

    public func setGroupArchived(id: UUID, isArchived: Bool, in modelContext: ModelContext) throws {
        guard let group = try fetchGroup(id: id, from: modelContext) else {
            throw GroupsFormError.recordNotFound
        }
        group.isArchived = isArchived
        group.updatedAt = Date()
        try saveContext(modelContext)
        refresh(using: modelContext)
    }

    // MARK: - Shared Bill Splitting (Uses SplitCalculator)

    /// Validates inputs, computes deterministic integer-paise splits via `SplitCalculator`,
    /// and persists a shared `Expense` with its `[ExpenseSplit]` records.
    @discardableResult
    public func createSharedExpense(
        title: String,
        amountText: String,
        category: ExpenseCategory,
        date: Date,
        paymentMethod: PaymentMethod,
        notes: String,
        groupID: UUID?,
        payer: LedgerParticipant,
        participants: [LedgerParticipant],
        splitMode: SharedSplitMode,
        customAmountTexts: [LedgerParticipant: String] = [:],
        percentageTexts: [LedgerParticipant: String] = [:],
        shareWeights: [LedgerParticipant: Int64] = [:],
        in modelContext: ModelContext
    ) throws -> Expense {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            throw GroupsFormError.emptyExpenseTitle
        }
        guard let totalPaise = CurrencyFormatter.parseToPaise(amountText) else {
            throw GroupsFormError.invalidAmount
        }
        guard totalPaise > 0 else {
            throw GroupsFormError.nonPositiveAmount
        }

        // Enforce at least two unique participants.
        guard participants.count >= 2 else {
            throw GroupsFormError.insufficientParticipants
        }
        var seenParticipants = Set<LedgerParticipant>()
        for participant in participants {
            if !seenParticipants.insert(participant).inserted {
                throw GroupsFormError.duplicateParticipants
            }
        }

        // Enforce payer is one of the split participants.
        guard seenParticipants.contains(payer) else {
            throw GroupsFormError.payerMustBeParticipant
        }

        // Fetch referenced friends and optional group.
        let allFriends = try modelContext.fetch(FetchDescriptor<Friend>())
        let friendsByID = Dictionary(uniqueKeysWithValues: allFriends.map { ($0.id, $0) })

        for participant in participants {
            if case let .friend(fid) = participant {
                guard let friend = friendsByID[fid] else {
                    throw GroupsFormError.recordNotFound
                }
                if friend.isArchived {
                    throw GroupsFormError.archivedFriendInNewExpense(friend.name)
                }
            }
        }

        let targetGroup: FriendGroup?
        if let groupID {
            guard let group = try fetchGroup(id: groupID, from: modelContext) else {
                throw GroupsFormError.recordNotFound
            }
            if group.isArchived {
                throw GroupsFormError.archivedGroupCannotAddExpense
            }
            let groupMemberIDs = Set(group.members.map(\.id))
            for participant in participants {
                if case let .friend(fid) = participant, !groupMemberIDs.contains(fid) {
                    let friendName = friendsByID[fid]?.name ?? "Selected friend"
                    throw GroupsFormError.participantNotInGroup(friendName)
                }
            }
            targetGroup = group
        } else {
            targetGroup = nil
        }

        // Compute deterministic integer-paise allocations using SplitCalculator.
        let allocations: [SplitAllocation]
        do {
            switch splitMode {
            case .equal:
                allocations = try SplitCalculator.splitEqually(
                    totalPaise: totalPaise,
                    participants: participants
                )

            case .exact:
                var exactPairs: [(participant: LedgerParticipant, amountPaise: Int64)] = []
                for participant in participants {
                    let raw = customAmountTexts[participant] ?? ""
                    guard let paise = CurrencyFormatter.parseToPaise(raw) else {
                        throw GroupsFormError.invalidSplitAmounts("Enter a valid exact amount for every participant.")
                    }
                    guard paise >= 0 else {
                        throw GroupsFormError.invalidSplitAmounts("Split amounts cannot be negative.")
                    }
                    exactPairs.append((participant, paise))
                }
                allocations = try SplitCalculator.splitCustomAmounts(
                    totalPaise: totalPaise,
                    allocations: exactPairs
                )

            case .percentage:
                var bpsPairs: [(participant: LedgerParticipant, basisPoints: Int)] = []
                var runningBps = 0
                for participant in participants {
                    let raw = percentageTexts[participant] ?? ""
                    guard let bps = Self.parsePercentageToBasisPoints(raw) else {
                        throw GroupsFormError.invalidPercentageInput
                    }
                    let (nextBps, overflow) = runningBps.addingReportingOverflow(bps)
                    if overflow {
                        throw GroupsFormError.invalidSplitAmounts("Total percentage exceeds supported limits.")
                    }
                    runningBps = nextBps
                    bpsPairs.append((participant, bps))
                }
                guard runningBps == SplitCalculator.fullBasisPoints else {
                    throw GroupsFormError.invalidPercentageTotal(
                        actualPercentString: Self.formatBasisPointsPercent(runningBps)
                    )
                }
                allocations = try SplitCalculator.splitByPercentageBasisPoints(
                    totalPaise: totalPaise,
                    allocations: bpsPairs
                )

            case .shares:
                var weightPairs: [(participant: LedgerParticipant, weight: Int64)] = []
                for participant in participants {
                    let weight = shareWeights[participant] ?? 0
                    guard weight > 0 else {
                        throw GroupsFormError.nonPositiveShareWeight
                    }
                    weightPairs.append((participant, weight))
                }
                allocations = try SplitCalculator.splitByExactShares(
                    totalPaise: totalPaise,
                    shares: weightPairs
                )
            }
        } catch let error as GroupsFormError {
            throw error
        } catch let engineError as FinancialEngineError {
            throw Self.mapEngineError(engineError)
        }

        let paidByUser: Bool
        let paidByFriend: Friend?
        switch payer {
        case .currentUser:
            paidByUser = true
            paidByFriend = nil
        case let .friend(fid):
            guard let friend = friendsByID[fid] else {
                throw GroupsFormError.recordNotFound
            }
            paidByUser = false
            paidByFriend = friend
        }

        let now = Date()
        let expense = Expense(
            title: trimmedTitle,
            amountPaise: totalPaise,
            category: category,
            expenseType: .shared,
            date: date,
            paymentMethod: paymentMethod,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            paidByUser: paidByUser,
            paidByFriend: paidByFriend,
            group: targetGroup,
            createdAt: now,
            updatedAt: now
        )

        var splitModels: [ExpenseSplit] = []
        splitModels.reserveCapacity(allocations.count)

        for allocation in allocations {
            switch allocation.participant {
            case .currentUser:
                splitModels.append(
                    ExpenseSplit(
                        expense: expense,
                        participantIsUser: true,
                        friend: nil,
                        participantDisplayName: "You",
                        sharePaise: allocation.sharePaise,
                        splitType: splitMode.persistedSplitType,
                        basisPoints: allocation.basisPoints,
                        createdAt: now,
                        updatedAt: now
                    )
                )
            case let .friend(fid):
                guard let friend = friendsByID[fid] else {
                    throw GroupsFormError.recordNotFound
                }
                splitModels.append(
                    ExpenseSplit(
                        expense: expense,
                        participantIsUser: false,
                        friend: friend,
                        participantDisplayName: friend.name,
                        sharePaise: allocation.sharePaise,
                        splitType: splitMode.persistedSplitType,
                        basisPoints: allocation.basisPoints,
                        createdAt: now,
                        updatedAt: now
                    )
                )
            }
        }

        expense.splits = splitModels
        modelContext.insert(expense)
        try saveContext(modelContext)
        refresh(using: modelContext)
        return expense
    }

    // MARK: - User-Relative Settlements

    @discardableResult
    public func recordSettlement(
        friendID: UUID,
        direction: SettlementDirection,
        amountText: String,
        status: SettlementStatus,
        date: Date = Date(),
        note: String = "",
        groupID: UUID? = nil,
        relatedExpenseID: UUID? = nil,
        in modelContext: ModelContext
    ) throws -> Settlement {
        guard status != .cancelled else {
            throw GroupsFormError.cannotRecordCancelledSettlement
        }
        guard let amountPaise = CurrencyFormatter.parseToPaise(amountText), amountPaise > 0 else {
            throw GroupsFormError.invalidSettlementAmount
        }
        guard let friend = try fetchFriend(id: friendID, from: modelContext) else {
            throw GroupsFormError.recordNotFound
        }

        let targetGroup: FriendGroup?
        if let groupID {
            targetGroup = try fetchGroup(id: groupID, from: modelContext)
        } else {
            targetGroup = nil
        }

        let targetExpense: Expense?
        if let relatedExpenseID {
            let targetID = relatedExpenseID
            let desc = FetchDescriptor<Expense>(predicate: #Predicate<Expense> { $0.id == targetID })
            targetExpense = try modelContext.fetch(desc).first
        } else {
            targetExpense = nil
        }

        let now = Date()
        let settlement = Settlement(
            amountPaise: amountPaise,
            direction: direction,
            status: status,
            date: date,
            settledAt: status == .settled ? date : nil,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            friend: friend,
            counterpartyNameSnapshot: friend.name,
            group: targetGroup,
            relatedExpense: targetExpense,
            createdAt: now,
            updatedAt: now
        )
        modelContext.insert(settlement)
        try saveContext(modelContext)
        refresh(using: modelContext)
        return settlement
    }

    public func confirmPendingSettlement(id: UUID, in modelContext: ModelContext) throws {
        guard let settlement = try fetchSettlement(id: id, from: modelContext) else {
            throw GroupsFormError.recordNotFound
        }
        guard settlement.status == .pending else {
            throw GroupsFormError.settlementAlreadyFinalized
        }
        let previousStatus = settlement.status
        let previousSettledAt = settlement.settledAt
        let previousUpdatedAt = settlement.updatedAt

        let now = Date()
        settlement.status = .settled
        settlement.settledAt = now
        settlement.updatedAt = now
        do {
            try saveContext(modelContext)
        } catch {
            settlement.status = previousStatus
            settlement.settledAt = previousSettledAt
            settlement.updatedAt = previousUpdatedAt
            refresh(using: modelContext)
            throw error
        }
        refresh(using: modelContext)
    }

    public func cancelPendingSettlement(id: UUID, in modelContext: ModelContext) throws {
        guard let settlement = try fetchSettlement(id: id, from: modelContext) else {
            throw GroupsFormError.recordNotFound
        }
        guard settlement.status == .pending else {
            throw GroupsFormError.settlementAlreadyFinalized
        }
        let previousStatus = settlement.status
        let previousUpdatedAt = settlement.updatedAt

        settlement.status = .cancelled
        settlement.updatedAt = Date()
        do {
            try saveContext(modelContext)
        } catch {
            settlement.status = previousStatus
            settlement.updatedAt = previousUpdatedAt
            refresh(using: modelContext)
            throw error
        }
        refresh(using: modelContext)
    }

    // MARK: - Detail Loaders

    public func loadGroupDetail(groupID: UUID, from modelContext: ModelContext) throws -> GroupDetailState? {
        guard let group = try fetchGroup(id: groupID, from: modelContext) else {
            return nil
        }

        let allFriends = try modelContext.fetch(FetchDescriptor<Friend>())
        let friendsByID = Dictionary(uniqueKeysWithValues: allFriends.map { ($0.id, $0) })
        let friendNames = friendsByID.mapValues(\.name)

        let expenses = try modelContext.fetch(
            FetchDescriptor<Expense>(sortBy: [SortDescriptor(\Expense.date, order: .reverse)])
        )
        let settlements = try modelContext.fetch(
            FetchDescriptor<Settlement>(sortBy: [SortDescriptor(\Settlement.date, order: .reverse)])
        )

        let expenseSnapshots = expenses.map(HomeViewModel.mapExpenseSnapshot)
        let settlementSnapshots = settlements.map(HomeViewModel.mapSettlementSnapshot)

        let totalGroupExpenses = try Self.computeGroupExpenseTotal(expenses: expenseSnapshots, groupID: groupID)
        let groupNets = try BalanceEngine.calculateGroupNetBalances(
            expenses: expenseSnapshots,
            settlements: settlementSnapshots,
            groupID: groupID
        )
        let zeroSum = try CheckedPaiseMath.sum(Array(groupNets.values), context: "group detail zero sum")
        let suggested = try BalanceEngine.simplifyDebts(netBalances: groupNets)

        // Include all group members plus any historical participants in groupNets.
        var participantSet = Set<LedgerParticipant>([.currentUser])
        for member in group.members {
            participantSet.insert(.friend(member.id))
        }
        for key in groupNets.keys {
            participantSet.insert(key)
        }

        let memberBalances: [GroupMemberBalanceItem] = participantSet
            .map { participant in
                let displayName: String
                let tint: AvatarTint?
                switch participant {
                case .currentUser:
                    displayName = "You"
                    tint = .green
                case let .friend(fid):
                    displayName = friendsByID[fid]?.name ?? "Friend"
                    tint = friendsByID[fid]?.avatarTint
                }
                return GroupMemberBalanceItem(
                    participant: participant,
                    displayName: displayName,
                    avatarTint: tint,
                    netBalancePaise: groupNets[participant] ?? 0
                )
            }
            .sorted { lhs, rhs in
                if lhs.participant == .currentUser { return true }
                if rhs.participant == .currentUser { return false }
                return lhs.displayName < rhs.displayName
            }

        let suggestedItems: [GroupSuggestedTransferItem] = suggested.enumerated().map { idx, transfer in
            let fromName = Self.participantName(transfer.fromParticipant, friendNames: friendNames)
            let toName = Self.participantName(transfer.toParticipant, friendNames: friendNames)
            let recordable = (transfer.fromParticipant == .currentUser || transfer.toParticipant == .currentUser)
            return GroupSuggestedTransferItem(
                id: "\(idx)-\(transfer.fromParticipant)-\(transfer.toParticipant)",
                fromParticipant: transfer.fromParticipant,
                toParticipant: transfer.toParticipant,
                fromName: fromName,
                toName: toName,
                amountPaise: transfer.amountPaise,
                isRecordableByUser: recordable
            )
        }

        let groupExpenses: [GroupExpenseRowItem] = try expenses
            .filter { $0.group?.id == groupID && !$0.isVoided }
            .map { expense in
                let snapshot = HomeViewModel.mapExpenseSnapshot(expense)
                let userShare = try ExpenseValidator.validateActiveExpense(snapshot)
                return GroupExpenseRowItem(
                    id: expense.id,
                    title: expense.title,
                    category: expense.category,
                    date: expense.date,
                    fullAmountPaise: expense.amountPaise,
                    userSharePaise: userShare,
                    paidByName: expense.paidByUser ? "You" : (expense.paidByFriend?.name ?? "Friend"),
                    isArchived: expense.isArchived
                )
            }

        let groupSettlements: [GroupSettlementRowItem] = settlements
            .filter { $0.group?.id == groupID }
            .map { settlement in
                GroupSettlementRowItem(
                    id: settlement.id,
                    friendID: settlement.friend?.id,
                    friendName: settlement.friend?.name ?? settlement.counterpartyNameSnapshot,
                    amountPaise: settlement.amountPaise,
                    direction: settlement.direction,
                    status: settlement.status,
                    date: settlement.date,
                    note: settlement.note,
                    relatedExpenseTitle: settlement.relatedExpense?.title
                )
            }

        let memberItems: [FriendListItem] = group.members
            .sorted { $0.name < $1.name }
            .map { member in
                FriendListItem(
                    id: member.id,
                    name: member.name,
                    handleNote: member.handleNote,
                    avatarTint: member.avatarTint,
                    isArchived: member.isArchived,
                    isDemoProfile: member.isDemoProfile,
                    confirmedNetPaise: -(groupNets[.friend(member.id)] ?? 0),
                    unconfirmedPendingPaise: 0
                )
            }

        return GroupDetailState(
            id: group.id,
            name: group.name,
            symbolName: group.symbolName,
            isArchived: group.isArchived,
            members: memberItems,
            totalGroupExpensesPaise: totalGroupExpenses,
            userNetBalancePaise: groupNets[.currentUser] ?? 0,
            memberBalances: memberBalances,
            groupBalanceZeroSumPaise: zeroSum,
            suggestedTransfers: suggestedItems,
            expenses: groupExpenses,
            settlements: groupSettlements
        )
    }

    public func loadFriendDetail(friendID: UUID, from modelContext: ModelContext) throws -> FriendDetailState? {
        guard let friend = try fetchFriend(id: friendID, from: modelContext) else {
            return nil
        }

        let expenses = try modelContext.fetch(
            FetchDescriptor<Expense>(sortBy: [SortDescriptor(\Expense.date, order: .reverse)])
        )
        let settlements = try modelContext.fetch(
            FetchDescriptor<Settlement>(sortBy: [SortDescriptor(\Settlement.date, order: .reverse)])
        )

        let expenseSnapshots = expenses.map(HomeViewModel.mapExpenseSnapshot)
        let settlementSnapshots = settlements.map(HomeViewModel.mapSettlementSnapshot)

        let balances = try BalanceEngine.calculateFriendBalances(
            expenses: expenseSnapshots,
            settlements: settlementSnapshots,
            friendNames: [friend.id: friend.name]
        )
        let targetBalance = balances.first { $0.friendID == friendID }

        let sharedWithFriend: [GroupExpenseRowItem] = try expenses
            .filter { expense in
                guard expense.isShared && !expense.isVoided else { return false }
                let paidByThisFriend = !expense.paidByUser && expense.paidByFriend?.id == friendID
                let splitIncludesFriend = expense.splits.contains { $0.friend?.id == friendID }
                return paidByThisFriend || splitIncludesFriend
            }
            .map { expense in
                let snapshot = HomeViewModel.mapExpenseSnapshot(expense)
                let userShare = try ExpenseValidator.validateActiveExpense(snapshot)
                return GroupExpenseRowItem(
                    id: expense.id,
                    title: expense.title,
                    category: expense.category,
                    date: expense.date,
                    fullAmountPaise: expense.amountPaise,
                    userSharePaise: userShare,
                    paidByName: expense.paidByUser ? "You" : (expense.paidByFriend?.name ?? "Friend"),
                    isArchived: expense.isArchived
                )
            }

        let friendSettlements: [GroupSettlementRowItem] = settlements
            .filter { $0.friend?.id == friendID }
            .map { settlement in
                GroupSettlementRowItem(
                    id: settlement.id,
                    friendID: friend.id,
                    friendName: friend.name,
                    amountPaise: settlement.amountPaise,
                    direction: settlement.direction,
                    status: settlement.status,
                    date: settlement.date,
                    note: settlement.note,
                    relatedExpenseTitle: settlement.relatedExpense?.title
                )
            }

        return FriendDetailState(
            id: friend.id,
            name: friend.name,
            handleNote: friend.handleNote,
            avatarTint: friend.avatarTint,
            isArchived: friend.isArchived,
            confirmedNetPaise: targetBalance?.confirmedNetPaise ?? 0,
            unconfirmedPendingPaise: targetBalance?.unconfirmedReportedPaise ?? 0,
            sharedExpenses: sharedWithFriend,
            settlements: friendSettlements
        )
    }

    // MARK: - Pure Parsing & Formatting Helpers (Zero Float/Double)

    /// Parses a percentage string (e.g. `"33.33"`, `"50"`, `"12.5%"`) into integer basis points
    /// (`10_000 = 100.00%`) without floating-point arithmetic.
    public static func parsePercentageToBasisPoints(_ rawInput: String) -> Int? {
        let cleaned = rawInput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty, !cleaned.hasPrefix("-") else { return nil }

        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return nil }

        let wholePart = String(parts[0])
        let fracPart = parts.count == 2 ? String(parts[1]) : ""
        guard !(wholePart.isEmpty && fracPart.isEmpty) else { return nil }
        guard wholePart.allSatisfy(\.isNumber), fracPart.allSatisfy(\.isNumber) else { return nil }
        guard fracPart.count <= 2 else { return nil }

        let wholeVal = wholePart.isEmpty ? 0 : (Int(wholePart) ?? -1)
        guard wholeVal >= 0, wholeVal <= 100 else { return nil }

        let normalizedFrac: String
        switch fracPart.count {
        case 0: normalizedFrac = "00"
        case 1: normalizedFrac = "\(fracPart)0"
        default: normalizedFrac = fracPart
        }
        guard let fracVal = Int(normalizedFrac) else { return nil }

        let bps = wholeVal * 100 + fracVal
        return bps <= SplitCalculator.fullBasisPoints ? bps : nil
    }

    public static func formatBasisPointsPercent(_ bps: Int) -> String {
        let whole = bps / 100
        let frac = bps % 100
        let fracText = frac < 10 ? "0\(frac)" : "\(frac)"
        return "\(whole).\(fracText)"
    }

    // MARK: - Private Helpers

    private static func computeGroupExpenseTotal(expenses: [ExpenseSnapshot], groupID: UUID) throws -> Int64 {
        var total: Int64 = 0
        for expense in expenses where expense.groupID == groupID && !expense.isExcludedFromSpending {
            total = try CheckedPaiseMath.add(total, expense.amountPaise, context: "group expense total")
        }
        return total
    }

    private static func participantName(_ participant: LedgerParticipant, friendNames: [UUID: String]) -> String {
        switch participant {
        case .currentUser: return "You"
        case let .friend(fid): return friendNames[fid] ?? "Friend"
        }
    }

    private static func mapEngineError(_ error: FinancialEngineError) -> GroupsFormError {
        switch error {
        case .emptyParticipants:
            return .insufficientParticipants
        case .duplicateParticipant:
            return .duplicateParticipants
        case .invalidTotalAmount:
            return .nonPositiveAmount
        case .negativeShareAmount:
            return .invalidSplitAmounts("Split amounts cannot be negative.")
        case let .splitTotalMismatch(expected, actual):
            return .invalidSplitAmounts(
                "Split shares total \(CurrencyFormatter.format(actual)) instead of \(CurrencyFormatter.format(expected))."
            )
        case let .invalidBasisPointsTotal(actual):
            return .invalidPercentageTotal(actualPercentString: formatBasisPointsPercent(actual))
        case .negativeBasisPoints:
            return .invalidPercentageInput
        case .invalidShareWeight, .zeroTotalShareWeight:
            return .nonPositiveShareWeight
        default:
            return .invalidSplitAmounts("Unable to validate split amounts.")
        }
    }

    private func fetchFriend(id: UUID, from modelContext: ModelContext) throws -> Friend? {
        let targetID = id
        return try modelContext.fetch(FetchDescriptor<Friend>(predicate: #Predicate<Friend> { $0.id == targetID })).first
    }

    private func fetchGroup(id: UUID, from modelContext: ModelContext) throws -> FriendGroup? {
        let targetID = id
        return try modelContext.fetch(FetchDescriptor<FriendGroup>(predicate: #Predicate<FriendGroup> { $0.id == targetID })).first
    }

    private func fetchSettlement(id: UUID, from modelContext: ModelContext) throws -> Settlement? {
        let targetID = id
        return try modelContext.fetch(FetchDescriptor<Settlement>(predicate: #Predicate<Settlement> { $0.id == targetID })).first
    }

    private func saveContext(_ modelContext: ModelContext) throws {
        do {
            try persistHandler(modelContext)
        } catch {
            throw GroupsFormError.persistenceFailed
        }
    }
}
