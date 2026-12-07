import XCTest
import SwiftData
@testable import Pocket

@MainActor
final class GroupsViewModelTests: XCTestCase {

    private var gregorianUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        gregorianUTC.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    // MARK: - Group & Friend Management

    func testCreateGroupAndMemberValidation() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()

        let aarav = try viewModel.createFriend(name: "Aarav", handleNote: "Flatmate", avatarTint: .green, in: context)

        XCTAssertThrowsError(
            try viewModel.createGroup(
                name: "   ",
                symbolName: PocketIcons.Navigation.groups,
                memberFriendIDs: [aarav.id],
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .emptyGroupName)
        }

        XCTAssertThrowsError(
            try viewModel.createGroup(
                name: "Flat 402",
                symbolName: PocketIcons.Category.rentAndUtilities,
                memberFriendIDs: [],
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .groupRequiresAtLeastOneFriend)
        }

        let created = try viewModel.createGroup(
            name: "Flat 402",
            symbolName: PocketIcons.Category.rentAndUtilities,
            memberFriendIDs: [aarav.id, aarav.id],
            in: context
        )

        XCTAssertEqual(created.name, "Flat 402")
        XCTAssertEqual(created.members.count, 1)
        XCTAssertEqual(viewModel.activeGroups.count, 1)
        XCTAssertEqual(viewModel.activeGroups.first?.memberCount, 1)
    }

    func testFriendArchivingPreservesHistoricalExpenseAndBalance() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 10)

        let meera = try viewModel.createFriend(name: "Meera", handleNote: "", avatarTint: .sage, in: context)

        _ = try viewModel.createSharedExpense(
            title: "Train Tickets",
            amountText: "1000",
            category: .transport,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: [.currentUser, .friend(meera.id)],
            splitMode: .equal,
            in: context
        )

        try viewModel.setFriendArchived(id: meera.id, isArchived: true, in: context)

        XCTAssertTrue(viewModel.activeFriends.isEmpty)
        XCTAssertEqual(viewModel.archivedFriends.count, 1)
        XCTAssertEqual(viewModel.archivedFriends.first?.confirmedNetPaise, 50_000)
        XCTAssertEqual(viewModel.totalReceivablePaise, 50_000)

        let detail = try XCTUnwrap(viewModel.loadFriendDetail(friendID: meera.id, from: context))
        XCTAssertTrue(detail.isArchived)
        XCTAssertEqual(detail.confirmedNetPaise, 50_000)
        XCTAssertEqual(detail.sharedExpenses.count, 1)

        try viewModel.setFriendArchived(id: meera.id, isArchived: false, in: context)
        XCTAssertEqual(viewModel.activeFriends.count, 1)
        XCTAssertTrue(viewModel.archivedFriends.isEmpty)
    }

    // MARK: - Split Modes & Validation

    func testEqualSplitWithDeterministicRemainderDistribution() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 12)

        let a = try viewModel.createFriend(name: "A", handleNote: "", avatarTint: .green, in: context)
        let b = try viewModel.createFriend(name: "B", handleNote: "", avatarTint: .amber, in: context)

        let expense = try viewModel.createSharedExpense(
            title: "Snacks",
            amountText: "100",
            category: .foodAndDining,
            date: refDate,
            paymentMethod: .cash,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: [.currentUser, .friend(a.id), .friend(b.id)],
            splitMode: .equal,
            in: context
        )

        let shares = expense.splits.map(\.sharePaise)
        XCTAssertEqual(shares.reduce(0, +), 10_000)
        XCTAssertEqual(expense.splits.first(where: { $0.participantIsUser })?.sharePaise, 3_334)
        XCTAssertEqual(expense.splits.filter { !$0.participantIsUser }.map(\.sharePaise), [3_333, 3_333])
    }

    func testCustomExactSplitValidAndInvalidTotals() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 12)

        let a = try viewModel.createFriend(name: "Aarav", handleNote: "", avatarTint: .green, in: context)
        let b = try viewModel.createFriend(name: "Diya", handleNote: "", avatarTint: .coral, in: context)
        let participants: [LedgerParticipant] = [.currentUser, .friend(a.id), .friend(b.id)]

        XCTAssertThrowsError(
            try viewModel.createSharedExpense(
                title: "Dinner",
                amountText: "1500",
                category: .foodAndDining,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                groupID: nil,
                payer: .currentUser,
                participants: participants,
                splitMode: .exact,
                customAmountTexts: [
                    .currentUser: "700",
                    .friend(a.id): "400",
                    .friend(b.id): "300"
                ],
                in: context
            )
        ) { error in
            guard case .invalidSplitAmounts = error as? GroupsFormError else {
                return XCTFail("Expected invalidSplitAmounts, got \(error)")
            }
        }

        let expense = try viewModel.createSharedExpense(
            title: "Dinner",
            amountText: "1500",
            category: .foodAndDining,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: participants,
            splitMode: .exact,
            customAmountTexts: [
                .currentUser: "700",
                .friend(a.id): "500",
                .friend(b.id): "300"
            ],
            in: context
        )

        XCTAssertEqual(expense.splits.first(where: { $0.participantIsUser })?.sharePaise, 70_000)
        XCTAssertEqual(expense.splits.first(where: { $0.friend?.id == a.id })?.sharePaise, 50_000)
        XCTAssertEqual(expense.splits.first(where: { $0.friend?.id == b.id })?.sharePaise, 30_000)
    }

    func testPercentageSplitValidDecimalBasisPointsAndInvalidTotalRejection() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 12)

        let a = try viewModel.createFriend(name: "Aarav", handleNote: "", avatarTint: .green, in: context)
        let b = try viewModel.createFriend(name: "Diya", handleNote: "", avatarTint: .coral, in: context)
        let participants: [LedgerParticipant] = [.currentUser, .friend(a.id), .friend(b.id)]

        XCTAssertThrowsError(
            try viewModel.createSharedExpense(
                title: "Groceries",
                amountText: "1500",
                category: .groceries,
                date: refDate,
                paymentMethod: .card,
                notes: "",
                groupID: nil,
                payer: .currentUser,
                participants: participants,
                splitMode: .percentage,
                percentageTexts: [
                    .currentUser: "50",
                    .friend(a.id): "25",
                    .friend(b.id): "15"
                ],
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .invalidPercentageTotal(actualPercentString: "90.00"))
        }

        XCTAssertThrowsError(
            try viewModel.createSharedExpense(
                title: "Groceries",
                amountText: "1500",
                category: .groceries,
                date: refDate,
                paymentMethod: .card,
                notes: "",
                groupID: nil,
                payer: .currentUser,
                participants: participants,
                splitMode: .percentage,
                percentageTexts: [
                    .currentUser: "50.123",
                    .friend(a.id): "25",
                    .friend(b.id): "24.877"
                ],
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .invalidPercentageInput)
        }

        let expense = try viewModel.createSharedExpense(
            title: "Groceries",
            amountText: "1500",
            category: .groceries,
            date: refDate,
            paymentMethod: .card,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: participants,
            splitMode: .percentage,
            percentageTexts: [
                .currentUser: "33.34",
                .friend(a.id): "33.33",
                .friend(b.id): "33.33"
            ],
            in: context
        )

        XCTAssertEqual(expense.splits.map(\.sharePaise).reduce(0, +), 150_000)
        XCTAssertEqual(expense.splits.first?.splitType, .percentage)
    }

    func testWeightedSharesSplitDeterministic() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 12)

        let a = try viewModel.createFriend(name: "Aarav", handleNote: "", avatarTint: .green, in: context)
        let b = try viewModel.createFriend(name: "Diya", handleNote: "", avatarTint: .coral, in: context)
        let participants: [LedgerParticipant] = [.currentUser, .friend(a.id), .friend(b.id)]

        let expense = try viewModel.createSharedExpense(
            title: "Cab",
            amountText: "1000",
            category: .transport,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: participants,
            splitMode: .shares,
            shareWeights: [
                .currentUser: 2,
                .friend(a.id): 1,
                .friend(b.id): 1
            ],
            in: context
        )

        XCTAssertEqual(expense.splits.first(where: { $0.participantIsUser })?.sharePaise, 50_000)
        XCTAssertEqual(expense.splits.first(where: { $0.friend?.id == a.id })?.sharePaise, 25_000)
        XCTAssertEqual(expense.splits.first(where: { $0.friend?.id == b.id })?.sharePaise, 25_000)
        XCTAssertEqual(expense.splits.first?.splitType, .exact)
    }

    func testPayerAndGroupParticipantValidation() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 12)

        let member = try viewModel.createFriend(name: "Rohan", handleNote: "", avatarTint: .forest, in: context)
        let outsider = try viewModel.createFriend(name: "Kabir", handleNote: "", avatarTint: .stone, in: context)
        let group = try viewModel.createGroup(
            name: "Trip",
            symbolName: PocketIcons.Category.transport,
            memberFriendIDs: [member.id],
            in: context
        )

        // Too few participants
        XCTAssertThrowsError(
            try viewModel.createSharedExpense(
                title: "Toll",
                amountText: "200",
                category: .transport,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                groupID: group.id,
                payer: .currentUser,
                participants: [.currentUser],
                splitMode: .equal,
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .insufficientParticipants)
        }

        // Duplicate participants
        XCTAssertThrowsError(
            try viewModel.createSharedExpense(
                title: "Toll",
                amountText: "200",
                category: .transport,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                groupID: group.id,
                payer: .currentUser,
                participants: [.currentUser, .friend(member.id), .friend(member.id)],
                splitMode: .equal,
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .duplicateParticipants)
        }

        // Payer not in participants
        XCTAssertThrowsError(
            try viewModel.createSharedExpense(
                title: "Toll",
                amountText: "200",
                category: .transport,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                groupID: group.id,
                payer: .friend(outsider.id),
                participants: [.currentUser, .friend(member.id)],
                splitMode: .equal,
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .payerMustBeParticipant)
        }

        // Participant not in selected group
        XCTAssertThrowsError(
            try viewModel.createSharedExpense(
                title: "Toll",
                amountText: "200",
                category: .transport,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                groupID: group.id,
                payer: .currentUser,
                participants: [.currentUser, .friend(outsider.id)],
                splitMode: .equal,
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .participantNotInGroup("Kabir"))
        }
    }

    // MARK: - Group Zero-Sum Balances & Archiving

    func testGroupZeroSumBalancesAndSuggestedTransfers() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 14)

        let aarav = try viewModel.createFriend(name: "Aarav", handleNote: "", avatarTint: .green, in: context)
        let diya = try viewModel.createFriend(name: "Diya", handleNote: "", avatarTint: .coral, in: context)
        let group = try viewModel.createGroup(
            name: "Weekend Getaway",
            symbolName: PocketIcons.Category.transport,
            memberFriendIDs: [aarav.id, diya.id],
            in: context
        )

        let allThree: [LedgerParticipant] = [.currentUser, .friend(aarav.id), .friend(diya.id)]

        // User pays ₹900 (₹300 each): user +₹600, Aarav -₹300, Diya -₹300
        _ = try viewModel.createSharedExpense(
            title: "Hotel",
            amountText: "900",
            category: .other,
            date: refDate,
            paymentMethod: .card,
            notes: "",
            groupID: group.id,
            payer: .currentUser,
            participants: allThree,
            splitMode: .equal,
            in: context
        )

        // Aarav pays ₹600 (₹200 each): user +₹400, Aarav +₹100, Diya -₹500
        _ = try viewModel.createSharedExpense(
            title: "Fuel",
            amountText: "600",
            category: .transport,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: group.id,
            payer: .friend(aarav.id),
            participants: allThree,
            splitMode: .equal,
            in: context
        )

        let detail = try XCTUnwrap(viewModel.loadGroupDetail(groupID: group.id, from: context))
        XCTAssertEqual(detail.totalGroupExpensesPaise, 150_000)
        XCTAssertEqual(detail.groupBalanceZeroSumPaise, 0)
        XCTAssertEqual(detail.userNetBalancePaise, 40_000)

        let userBalance = detail.memberBalances.first(where: { $0.participant == .currentUser })?.netBalancePaise
        let aaravBalance = detail.memberBalances.first(where: { $0.participant == .friend(aarav.id) })?.netBalancePaise
        let diyaBalance = detail.memberBalances.first(where: { $0.participant == .friend(diya.id) })?.netBalancePaise
        XCTAssertEqual(userBalance, 40_000)
        XCTAssertEqual(aaravBalance, 10_000)
        XCTAssertEqual(diyaBalance, -50_000)

        // Suggested transfers include Diya -> User (recordable) and Diya -> Aarav (informational friend-to-friend).
        let toUser = detail.suggestedTransfers.first(where: { $0.toParticipant == .currentUser })
        let toAarav = detail.suggestedTransfers.first(where: { $0.toParticipant == .friend(aarav.id) })
        XCTAssertEqual(toUser?.amountPaise, 40_000)
        XCTAssertEqual(toUser?.isRecordableByUser, true)
        XCTAssertEqual(toAarav?.amountPaise, 10_000)
        XCTAssertEqual(toAarav?.isRecordableByUser, false)
    }

    func testArchivedGroupBehaviorPreservesHistoryAndBalances() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 14)

        let aarav = try viewModel.createFriend(name: "Aarav", handleNote: "", avatarTint: .green, in: context)
        let group = try viewModel.createGroup(
            name: "Old Apartment",
            symbolName: PocketIcons.Category.rentAndUtilities,
            memberFriendIDs: [aarav.id],
            in: context
        )

        _ = try viewModel.createSharedExpense(
            title: "Wifi Bill",
            amountText: "800",
            category: .rentAndUtilities,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: group.id,
            payer: .currentUser,
            participants: [.currentUser, .friend(aarav.id)],
            splitMode: .equal,
            in: context
        )

        try viewModel.setGroupArchived(id: group.id, isArchived: true, in: context)
        XCTAssertTrue(viewModel.activeGroups.isEmpty)
        XCTAssertEqual(viewModel.archivedGroups.count, 1)
        XCTAssertEqual(viewModel.archivedGroups.first?.userNetBalancePaise, 40_000)

        let detail = try XCTUnwrap(viewModel.loadGroupDetail(groupID: group.id, from: context))
        XCTAssertTrue(detail.isArchived)
        XCTAssertEqual(detail.expenses.count, 1)
        XCTAssertEqual(detail.groupBalanceZeroSumPaise, 0)
    }

    // MARK: - Settlements & TrueSpend Integration

    func testSettlementConfirmationAndCancellationSemantics() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 15)

        let friend = try viewModel.createFriend(name: "Neha", handleNote: "", avatarTint: .amber, in: context)

        // User pays ₹1,000 for 2 equal people -> Neha owes ₹500
        _ = try viewModel.createSharedExpense(
            title: "Concert",
            amountText: "1000",
            category: .entertainment,
            date: refDate,
            paymentMethod: .card,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: [.currentUser, .friend(friend.id)],
            splitMode: .equal,
            in: context
        )

        // Record pending settlement for ₹500: confirmed balance must stay ₹500 until confirmed.
        let pendingSettlement = try viewModel.recordSettlement(
            friendID: friend.id,
            direction: .friendPaidUser,
            amountText: "500",
            status: .pending,
            date: refDate,
            note: "Sent via UPI",
            in: context
        )

        XCTAssertEqual(viewModel.activeFriends.first?.confirmedNetPaise, 50_000)
        XCTAssertEqual(viewModel.activeFriends.first?.unconfirmedPendingPaise, 50_000)

        // Confirm pending settlement -> balance settles cleanly to ₹0.
        try viewModel.confirmPendingSettlement(id: pendingSettlement.id, in: context)
        XCTAssertEqual(pendingSettlement.status, .settled)
        XCTAssertNotNil(pendingSettlement.settledAt)
        XCTAssertEqual(viewModel.activeFriends.first?.confirmedNetPaise, 0)
        XCTAssertEqual(viewModel.activeFriends.first?.unconfirmedPendingPaise, 0)

        // Cannot cancel or re-confirm an already settled record.
        XCTAssertThrowsError(try viewModel.cancelPendingSettlement(id: pendingSettlement.id, in: context)) { error in
            XCTAssertEqual(error as? GroupsFormError, .settlementAlreadyFinalized)
        }

        // Another pending settlement that gets cancelled must never change balances.
        let secondPending = try viewModel.recordSettlement(
            friendID: friend.id,
            direction: .friendPaidUser,
            amountText: "200",
            status: .pending,
            date: refDate,
            in: context
        )
        try viewModel.cancelPendingSettlement(id: secondPending.id, in: context)
        XCTAssertEqual(secondPending.status, .cancelled)
        XCTAssertEqual(viewModel.activeFriends.first?.confirmedNetPaise, 0)
        XCTAssertEqual(viewModel.activeFriends.first?.unconfirmedPendingPaise, 0)

        // Recording settlements must never create extra Expense entries.
        let allExpenses = try context.fetch(FetchDescriptor<Expense>())
        XCTAssertEqual(allExpenses.count, 1)
    }

    func testSharedExpenseAndSettlementIntegrateWithTrueSpend() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)

        let groupsVM = GroupsViewModel()
        let trueSpendVM = TrueSpendViewModel(referenceDate: refDate, calendar: gregorianUTC)

        let f1 = try groupsVM.createFriend(name: "Aarav", handleNote: "", avatarTint: .green, in: context)
        let f2 = try groupsVM.createFriend(name: "Diya", handleNote: "", avatarTint: .coral, in: context)

        // User pays ₹1,500 equally for 3 people -> Personal TrueSpend = ₹500, Cash Paid = ₹1,500, Receivable = ₹1,000
        _ = try groupsVM.createSharedExpense(
            title: "Team Lunch",
            amountText: "1500",
            category: .foodAndDining,
            date: refDate,
            paymentMethod: .card,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: [.currentUser, .friend(f1.id), .friend(f2.id)],
            splitMode: .equal,
            in: context
        )

        trueSpendVM.refresh(using: context)
        XCTAssertEqual(trueSpendVM.state.summary.trueSpendPaise, 50_000)
        XCTAssertEqual(trueSpendVM.state.summary.cashPaidByUserPaise, 150_000)
        XCTAssertEqual(trueSpendVM.state.summary.totalReceivablesPaise, 100_000)
        XCTAssertEqual(trueSpendVM.state.summary.totalPayablesPaise, 0)

        // Aarav settles ₹500 -> TrueSpend stays ₹500, Receivables drop to ₹500.
        _ = try groupsVM.recordSettlement(
            friendID: f1.id,
            direction: .friendPaidUser,
            amountText: "500",
            status: .settled,
            date: refDate,
            in: context
        )

        trueSpendVM.refresh(using: context)
        XCTAssertEqual(trueSpendVM.state.summary.trueSpendPaise, 50_000)
        XCTAssertEqual(trueSpendVM.state.summary.totalReceivablesPaise, 50_000)
    }

    // MARK: - Phase 8.1 Audit Tests

    func testThreeFriendGroupPartialAndFullSettlementsPreserveFriendToFriendAndZeroSum() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 16)

        let f1 = try viewModel.createFriend(name: "Aarav", handleNote: "", avatarTint: .green, in: context)
        let f2 = try viewModel.createFriend(name: "Bhavna", handleNote: "", avatarTint: .amber, in: context)
        let f3 = try viewModel.createFriend(name: "Chirag", handleNote: "", avatarTint: .coral, in: context)

        let group = try viewModel.createGroup(
            name: "Road Trip",
            symbolName: PocketIcons.Category.transport,
            memberFriendIDs: [f1.id, f2.id, f3.id],
            in: context
        )

        let allFour: [LedgerParticipant] = [
            .currentUser,
            .friend(f1.id),
            .friend(f2.id),
            .friend(f3.id)
        ]

        // Expense 1: User pays ₹1,200 equally (₹300 each) -> User +900, A -300, B -300, C -300
        _ = try viewModel.createSharedExpense(
            title: "Villa",
            amountText: "1200",
            category: .rentAndUtilities,
            date: refDate,
            paymentMethod: .card,
            notes: "",
            groupID: group.id,
            payer: .currentUser,
            participants: allFour,
            splitMode: .equal,
            in: context
        )

        // Expense 2: Aarav pays ₹800 equally (₹200 each) -> User +700, A +300, B -500, C -500
        _ = try viewModel.createSharedExpense(
            title: "Fuel",
            amountText: "800",
            category: .transport,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: group.id,
            payer: .friend(f1.id),
            participants: allFour,
            splitMode: .equal,
            in: context
        )

        // Expense 3: Bhavna pays ₹400 equally (₹100 each) -> User +600, A +200, B -200, C -600
        _ = try viewModel.createSharedExpense(
            title: "Dinner",
            amountText: "400",
            category: .foodAndDining,
            date: refDate,
            paymentMethod: .cash,
            notes: "",
            groupID: group.id,
            payer: .friend(f2.id),
            participants: allFour,
            splitMode: .equal,
            in: context
        )

        var detail = try XCTUnwrap(viewModel.loadGroupDetail(groupID: group.id, from: context))
        XCTAssertEqual(detail.totalGroupExpensesPaise, 240_000)
        XCTAssertEqual(detail.groupBalanceZeroSumPaise, 0)
        XCTAssertEqual(detail.memberBalances.first(where: { $0.participant == .currentUser })?.netBalancePaise, 60_000)
        XCTAssertEqual(detail.memberBalances.first(where: { $0.participant == .friend(f1.id) })?.netBalancePaise, 20_000)
        XCTAssertEqual(detail.memberBalances.first(where: { $0.participant == .friend(f2.id) })?.netBalancePaise, -20_000)
        XCTAssertEqual(detail.memberBalances.first(where: { $0.participant == .friend(f3.id) })?.netBalancePaise, -60_000)

        // Friend-to-friend suggestion (B -> A ₹200) must remain non-recordable informational.
        let friendToFriend = detail.suggestedTransfers.filter { !$0.isRecordableByUser }
        XCTAssertEqual(friendToFriend.count, 1)
        XCTAssertEqual(friendToFriend.first?.amountPaise, 20_000)

        // Partial settlement: Chirag pays User ₹250 -> User +350, C -350; A (+200) and B (-200) unchanged!
        _ = try viewModel.recordSettlement(
            friendID: f3.id,
            direction: .friendPaidUser,
            amountText: "250",
            status: .settled,
            date: refDate,
            groupID: group.id,
            in: context
        )

        detail = try XCTUnwrap(viewModel.loadGroupDetail(groupID: group.id, from: context))
        XCTAssertEqual(detail.groupBalanceZeroSumPaise, 0)
        XCTAssertEqual(detail.memberBalances.first(where: { $0.participant == .currentUser })?.netBalancePaise, 35_000)
        XCTAssertEqual(detail.memberBalances.first(where: { $0.participant == .friend(f3.id) })?.netBalancePaise, -35_000)
        XCTAssertEqual(detail.memberBalances.first(where: { $0.participant == .friend(f1.id) })?.netBalancePaise, 20_000)
        XCTAssertEqual(detail.memberBalances.first(where: { $0.participant == .friend(f2.id) })?.netBalancePaise, -20_000)

        // Full settlement of remaining ₹350 from Chirag -> User 0, C 0; A (+200) and B (-200) still intact!
        _ = try viewModel.recordSettlement(
            friendID: f3.id,
            direction: .friendPaidUser,
            amountText: "350",
            status: .settled,
            date: refDate,
            groupID: group.id,
            in: context
        )

        detail = try XCTUnwrap(viewModel.loadGroupDetail(groupID: group.id, from: context))
        XCTAssertEqual(detail.groupBalanceZeroSumPaise, 0)
        XCTAssertEqual(detail.memberBalances.first(where: { $0.participant == .currentUser })?.netBalancePaise, 0)
        XCTAssertEqual(detail.memberBalances.first(where: { $0.participant == .friend(f3.id) })?.netBalancePaise, 0)
        XCTAssertEqual(detail.memberBalances.first(where: { $0.participant == .friend(f1.id) })?.netBalancePaise, 20_000)
        XCTAssertEqual(detail.memberBalances.first(where: { $0.participant == .friend(f2.id) })?.netBalancePaise, -20_000)
    }

    func testSettlementLifecycleCancelledConfirmationRejectedAndPendingIsolation() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 16)

        let friend = try viewModel.createFriend(name: "Neha", handleNote: "", avatarTint: .amber, in: context)

        _ = try viewModel.createSharedExpense(
            title: "Cab",
            amountText: "600",
            category: .transport,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: [.currentUser, .friend(friend.id)],
            splitMode: .equal,
            in: context
        )

        // Cannot directly create a new settlement already marked cancelled.
        XCTAssertThrowsError(
            try viewModel.recordSettlement(
                friendID: friend.id,
                direction: .friendPaidUser,
                amountText: "300",
                status: .cancelled,
                date: refDate,
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .cannotRecordCancelledSettlement)
        }

        // Cancelled pending settlement cannot later be confirmed.
        let cancelledPending = try viewModel.recordSettlement(
            friendID: friend.id,
            direction: .friendPaidUser,
            amountText: "300",
            status: .pending,
            date: refDate,
            in: context
        )
        try viewModel.cancelPendingSettlement(id: cancelledPending.id, in: context)
        XCTAssertEqual(viewModel.activeFriends.first?.confirmedNetPaise, 30_000)

        XCTAssertThrowsError(try viewModel.confirmPendingSettlement(id: cancelledPending.id, in: context)) { error in
            XCTAssertEqual(error as? GroupsFormError, .settlementAlreadyFinalized)
        }

        // Confirming once reduces balance once; repeated confirmation is rejected.
        let validPending = try viewModel.recordSettlement(
            friendID: friend.id,
            direction: .friendPaidUser,
            amountText: "300",
            status: .pending,
            date: refDate,
            in: context
        )
        try viewModel.confirmPendingSettlement(id: validPending.id, in: context)
        XCTAssertEqual(viewModel.activeFriends.first?.confirmedNetPaise, 0)

        XCTAssertThrowsError(try viewModel.confirmPendingSettlement(id: validPending.id, in: context)) { error in
            XCTAssertEqual(error as? GroupsFormError, .settlementAlreadyFinalized)
        }
    }

    func testArchiveAndVoidRulesForSharedExpensesFriendsAndGroups() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 16)

        let groupsVM = GroupsViewModel()
        let trueSpendVM = TrueSpendViewModel(referenceDate: refDate, calendar: gregorianUTC)

        let aarav = try groupsVM.createFriend(name: "Aarav", handleNote: "", avatarTint: .green, in: context)
        let group = try groupsVM.createGroup(
            name: "Flat",
            symbolName: PocketIcons.Category.rentAndUtilities,
            memberFriendIDs: [aarav.id],
            in: context
        )

        // Active ₹900 expense, split among 3? Here 2 people: ₹450 each -> Receivable ₹450
        let archivedExpense = try groupsVM.createSharedExpense(
            title: "Internet",
            amountText: "900",
            category: .rentAndUtilities,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: group.id,
            payer: .currentUser,
            participants: [.currentUser, .friend(aarav.id)],
            splitMode: .equal,
            in: context
        )

        // Voided ₹400 expense -> must be excluded from both spending AND balances.
        let voidedExpense = try groupsVM.createSharedExpense(
            title: "Duplicate",
            amountText: "400",
            category: .other,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: group.id,
            payer: .currentUser,
            participants: [.currentUser, .friend(aarav.id)],
            splitMode: .equal,
            in: context
        )
        voidedExpense.isVoided = true
        archivedExpense.isArchived = true
        try context.save()

        groupsVM.refresh(using: context)
        trueSpendVM.refresh(using: context)

        // Archived shared expense excluded from spending, preserves receivable ₹450; voided excluded from both.
        XCTAssertEqual(trueSpendVM.state.summary.trueSpendPaise, 0)
        XCTAssertEqual(trueSpendVM.state.summary.totalReceivablesPaise, 45_000)
        XCTAssertEqual(groupsVM.activeFriends.first?.confirmedNetPaise, 45_000)

        let detail = try XCTUnwrap(groupsVM.loadGroupDetail(groupID: group.id, from: context))
        XCTAssertEqual(detail.totalGroupExpensesPaise, 0)
        XCTAssertEqual(detail.userNetBalancePaise, 45_000)
        XCTAssertEqual(detail.groupBalanceZeroSumPaise, 0)
        XCTAssertEqual(detail.expenses.count, 1) // Only archived (non-voided) appears in historical list

        // Archived friend cannot be added to new shared expense or new group until restored.
        try groupsVM.setFriendArchived(id: aarav.id, isArchived: true, in: context)

        XCTAssertThrowsError(
            try groupsVM.createSharedExpense(
                title: "Water",
                amountText: "200",
                category: .rentAndUtilities,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                groupID: nil,
                payer: .currentUser,
                participants: [.currentUser, .friend(aarav.id)],
                splitMode: .equal,
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .archivedFriendInNewExpense("Aarav"))
        }

        XCTAssertThrowsError(
            try groupsVM.createGroup(
                name: "New Group",
                symbolName: PocketIcons.Navigation.groups,
                memberFriendIDs: [aarav.id],
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .archivedFriendInNewExpense("Aarav"))
        }

        // Archived group rejects new shared expenses until unarchived.
        try groupsVM.setFriendArchived(id: aarav.id, isArchived: false, in: context)
        try groupsVM.setGroupArchived(id: group.id, isArchived: true, in: context)

        XCTAssertThrowsError(
            try groupsVM.createSharedExpense(
                title: "Maintenance",
                amountText: "500",
                category: .rentAndUtilities,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                groupID: group.id,
                payer: .currentUser,
                participants: [.currentUser, .friend(aarav.id)],
                splitMode: .equal,
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .archivedGroupCannotAddExpense)
        }
    }

    func testSplitNegativeValuesAndOverflowRejectedSafely() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 16)

        let friend = try viewModel.createFriend(name: "Aarav", handleNote: "", avatarTint: .green, in: context)
        let participants: [LedgerParticipant] = [.currentUser, .friend(friend.id)]

        // Negative custom amount rejected
        XCTAssertThrowsError(
            try viewModel.createSharedExpense(
                title: "Test",
                amountText: "100",
                category: .other,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                groupID: nil,
                payer: .currentUser,
                participants: participants,
                splitMode: .exact,
                customAmountTexts: [.currentUser: "-50", .friend(friend.id): "150"],
                in: context
            )
        ) { error in
            guard case .invalidSplitAmounts = error as? GroupsFormError else {
                return XCTFail("Expected invalidSplitAmounts, got \(error)")
            }
        }

        // Negative percentage rejected
        XCTAssertThrowsError(
            try viewModel.createSharedExpense(
                title: "Test",
                amountText: "100",
                category: .other,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                groupID: nil,
                payer: .currentUser,
                participants: participants,
                splitMode: .percentage,
                percentageTexts: [.currentUser: "-10", .friend(friend.id): "110"],
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .invalidPercentageInput)
        }

        // Zero or negative share weight rejected
        XCTAssertThrowsError(
            try viewModel.createSharedExpense(
                title: "Test",
                amountText: "100",
                category: .other,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                groupID: nil,
                payer: .currentUser,
                participants: participants,
                splitMode: .shares,
                shareWeights: [.currentUser: 0, .friend(friend.id): 2],
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .nonPositiveShareWeight)
        }

        // Overflow in weighted/percentage multiplication handled safely with error, not crash
        XCTAssertThrowsError(
            try viewModel.createSharedExpense(
                title: "Overflow Test",
                amountText: "9223372036854775",
                category: .other,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                groupID: nil,
                payer: .currentUser,
                participants: participants,
                splitMode: .percentage,
                percentageTexts: [.currentUser: "50", .friend(friend.id): "50"],
                in: context
            )
        ) { error in
            guard case .invalidSplitAmounts = error as? GroupsFormError else {
                return XCTFail("Expected safe overflow mapping, got \(error)")
            }
        }
    }

    func testSettlementSaveFailureRollsBackPendingStatusAndPreservesBalances() throws {
        struct MockSaveFailure: Error {}

        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let viewModel = GroupsViewModel()
        let refDate = makeDate(year: 2026, month: 4, day: 18)

        let friend = try viewModel.createFriend(name: "Kabir", handleNote: "", avatarTint: .green, in: context)
        _ = try viewModel.createSharedExpense(
            title: "Cab",
            amountText: "1000",
            category: .transport,
            date: refDate,
            paymentMethod: .upi,
            notes: "",
            groupID: nil,
            payer: .currentUser,
            participants: [.currentUser, .friend(friend.id)],
            splitMode: .equal,
            in: context
        )

        let pending = try viewModel.recordSettlement(
            friendID: friend.id,
            direction: .friendPaidUser,
            amountText: "300",
            status: .pending,
            date: refDate,
            note: "UPI queued",
            in: context
        )

        let failingViewModel = GroupsViewModel { _ in
            throw MockSaveFailure()
        }

        // 1. Failing confirmation must revert in-memory status/settledAt back to .pending.
        XCTAssertThrowsError(
            try failingViewModel.confirmPendingSettlement(id: pending.id, in: context)
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .persistenceFailed)
        }
        XCTAssertEqual(pending.status, .pending)
        XCTAssertNil(pending.settledAt)
        XCTAssertEqual(failingViewModel.totalReceivablePaise, 50_000)
        XCTAssertEqual(
            failingViewModel.activeFriends.first(where: { $0.id == friend.id })?.unconfirmedPendingPaise,
            30_000
        )

        // 2. Failing cancellation must also revert back to .pending.
        XCTAssertThrowsError(
            try failingViewModel.cancelPendingSettlement(id: pending.id, in: context)
        ) { error in
            XCTAssertEqual(error as? GroupsFormError, .persistenceFailed)
        }
        XCTAssertEqual(pending.status, .pending)
        XCTAssertNil(pending.settledAt)
        XCTAssertEqual(failingViewModel.totalReceivablePaise, 50_000)

        // 3. Subsequent healthy confirmation applies the settlement cleanly once.
        try viewModel.confirmPendingSettlement(id: pending.id, in: context)
        XCTAssertEqual(pending.status, .settled)
        XCTAssertNotNil(pending.settledAt)
        XCTAssertEqual(viewModel.totalReceivablePaise, 20_000)
    }
}
