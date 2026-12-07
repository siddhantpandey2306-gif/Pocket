import XCTest
@testable import Pocket

final class BalanceEngineTests: XCTestCase {

    private let friendA = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let friendB = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    private let friendC = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
    private let group1 = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
    private let group2 = UUID(uuidString: "10000000-0000-0000-0000-000000000002")!

    func testOneFriendOwesUser() throws {
        let bill = ExpenseSnapshot(
            title: "Wi-Fi",
            amountPaise: 100_000,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 50_000)
            ]
        )

        let balances = try BalanceEngine.calculateFriendBalances(expenses: [bill], settlements: [])
        XCTAssertEqual(balances.count, 1)
        XCTAssertEqual(balances[0].confirmedNetPaise, 50_000)
        XCTAssertEqual(balances[0].owedToUserPaise, 50_000)
        XCTAssertEqual(balances[0].userOwesPaise, 0)
    }

    func testUserOwesOneFriendAndUserPaidFriendSettlement() throws {
        let bill = ExpenseSnapshot(
            title: "Cab",
            amountPaise: 60_000,
            expenseType: .shared,
            paidByUser: false,
            paidByFriendID: friendA,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 30_000)
            ]
        )
        let partialRepayment = SettlementSnapshot(
            amountPaise: 12_500,
            direction: .userPaidFriend,
            status: .settled,
            friendID: friendA,
            friendName: "Aarav"
        )

        let balances = try BalanceEngine.calculateFriendBalances(expenses: [bill], settlements: [partialRepayment])
        XCTAssertEqual(balances.count, 1)
        XCTAssertEqual(balances[0].confirmedNetPaise, -17_500)
        XCTAssertEqual(balances[0].userOwesPaise, 17_500)
        XCTAssertEqual(balances[0].isSettled, false)
    }

    func testMultipleFriendsPartialAndConfirmedSettlementDeduplicated() throws {
        let bill = ExpenseSnapshot(
            title: "Pizza",
            amountPaise: 120_000,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 40_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 40_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, participantDisplayName: "Neha", sharePaise: 40_000)
            ]
        )
        let confirmed = SettlementSnapshot(
            amountPaise: 40_000,
            direction: .friendPaidUser,
            status: .settled,
            friendID: friendA,
            friendName: "Aarav"
        )
        let partialNeha = SettlementSnapshot(
            amountPaise: 15_000,
            direction: .friendPaidUser,
            status: .settled,
            friendID: friendB,
            friendName: "Neha"
        )

        let balances = try BalanceEngine.calculateFriendBalances(
            expenses: [bill],
            settlements: [confirmed, confirmed, partialNeha]
        )

        let aarav = balances.first { $0.friendID == friendA }
        let neha = balances.first { $0.friendID == friendB }

        XCTAssertEqual(aarav?.confirmedNetPaise, 0)
        XCTAssertEqual(aarav?.isSettled, true)
        XCTAssertEqual(neha?.confirmedNetPaise, 25_000)
    }

    func testCancelledAndVoidedSettlementsIgnored() throws {
        let bill = ExpenseSnapshot(
            title: "Groceries",
            amountPaise: 100_000,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 50_000)
            ]
        )
        let cancelled = SettlementSnapshot(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .cancelled,
            friendID: friendA
        )
        let voided = SettlementSnapshot(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .settled,
            friendID: friendA,
            isVoided: true
        )

        let balances = try BalanceEngine.calculateFriendBalances(expenses: [bill], settlements: [cancelled, voided])
        XCTAssertEqual(balances[0].confirmedNetPaise, 50_000)
    }

    func testUnconfirmedPaymentReportTrackedSeparately() throws {
        let bill = ExpenseSnapshot(
            title: "Dinner",
            amountPaise: 100_000,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 50_000)
            ]
        )
        let pendingReport = SettlementSnapshot(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .pending,
            friendID: friendA,
            friendName: "Aarav"
        )

        let balances = try BalanceEngine.calculateFriendBalances(expenses: [bill], settlements: [pendingReport])

        XCTAssertEqual(balances[0].confirmedNetPaise, 50_000)
        XCTAssertEqual(balances[0].unconfirmedReportedPaise, -50_000)
        XCTAssertEqual(balances[0].isSettled, false)
        XCTAssertEqual(balances[0].hasUnconfirmedReport, true)
    }

    func testMultipleGroupFiltering() throws {
        let group1Bill = ExpenseSnapshot(
            title: "Room Rent",
            amountPaise: 200_000,
            expenseType: .shared,
            paidByUser: true,
            groupID: group1,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 100_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 100_000)
            ]
        )
        let group2Bill = ExpenseSnapshot(
            title: "Trip Cab",
            amountPaise: 80_000,
            expenseType: .shared,
            paidByUser: false,
            paidByFriendID: friendB,
            groupID: group2,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 40_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, participantDisplayName: "Neha", sharePaise: 40_000)
            ]
        )

        let g1Balances = try BalanceEngine.calculateFriendBalances(
            expenses: [group1Bill, group2Bill],
            settlements: [],
            groupID: group1
        )
        XCTAssertEqual(g1Balances.count, 1)
        XCTAssertEqual(g1Balances[0].friendID, friendA)
        XCTAssertEqual(g1Balances[0].confirmedNetPaise, 100_000)
    }

    func testConfirmedGroupFriendToFriendSettlementAndDisputedIgnored() throws {
        // A owes B ₹500; B owes C ₹500 -> A pays C ₹500 directly via GroupSettlementSnapshot.
        let billPaidByB = ExpenseSnapshot(
            title: "B paid for A",
            amountPaise: 50_000,
            expenseType: .shared,
            paidByUser: false,
            paidByFriendID: friendB,
            groupID: group1,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 50_000)
            ]
        )
        let billPaidByC = ExpenseSnapshot(
            title: "C paid for B",
            amountPaise: 50_000,
            expenseType: .shared,
            paidByUser: false,
            paidByFriendID: friendC,
            groupID: group1,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, sharePaise: 50_000)
            ]
        )
        let directConfirmed = GroupSettlementSnapshot(
            amountPaise: 50_000,
            fromParticipant: .friend(friendA),
            toParticipant: .friend(friendC),
            status: .settled,
            groupID: group1
        )
        let disputedTransfer = GroupSettlementSnapshot(
            amountPaise: 25_000,
            fromParticipant: .friend(friendC),
            toParticipant: .friend(friendA),
            status: .settled,
            groupID: group1,
            isDisputed: true
        )

        let netBalances = try BalanceEngine.calculateGroupNetBalances(
            expenses: [billPaidByB, billPaidByC],
            groupSettlements: [directConfirmed, directConfirmed, disputedTransfer],
            groupID: group1
        )

        XCTAssertEqual(netBalances.values.reduce(0, +), 0)
        XCTAssertEqual(netBalances[.friend(friendA)] ?? 0, 0)
        XCTAssertEqual(netBalances[.friend(friendB)] ?? 0, 0)
        XCTAssertEqual(netBalances[.friend(friendC)] ?? 0, 0)
    }

    func testComplexDebtSimplificationWithUserAndFriends() throws {
        // User paid ₹1,200 split 4 ways (₹300 each): User +300*3=+900; A=-300; B=-300; C=-300
        // Friend A paid ₹400 for User & A (₹200 each): A +200, User -200 -> User=+700, A=-100, B=-300, C=-300
        let bill1 = ExpenseSnapshot(
            title: "Airbnb",
            amountPaise: 120_000,
            expenseType: .shared,
            paidByUser: true,
            groupID: group1,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendC, sharePaise: 30_000)
            ]
        )
        let bill2 = ExpenseSnapshot(
            title: "Breakfast",
            amountPaise: 40_000,
            expenseType: .shared,
            paidByUser: false,
            paidByFriendID: friendA,
            groupID: group1,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 20_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 20_000)
            ]
        )

        let netBalances = try BalanceEngine.calculateGroupNetBalances(expenses: [bill1, bill2], groupID: group1)
        XCTAssertEqual(netBalances.values.reduce(0, +), 0)

        let transfers = try BalanceEngine.simplifyDebts(netBalances: netBalances)
        XCTAssertEqual(transfers.count, 3)
        XCTAssertEqual(transfers.reduce(0) { $0 + $1.amountPaise }, 70_000)
        XCTAssertTrue(transfers.allSatisfy { $0.toParticipant == .currentUser })
    }

    func testInvalidNonZeroSumAndDeletedFriendRejected() {
        XCTAssertThrowsError(
            try BalanceEngine.simplifyDebts(netBalances: [.currentUser: 10_000, .friend(friendA): -5_000])
        ) { error in
            XCTAssertEqual(error as? FinancialEngineError, .nonZeroGroupBalanceSum(actualSumPaise: 5_000))
        }

        let deletedFriendBill = ExpenseSnapshot(
            title: "Deleted Friend",
            amountPaise: 50_000,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 25_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: nil, sharePaise: 25_000)
            ]
        )
        XCTAssertThrowsError(try BalanceEngine.calculateFriendBalances(expenses: [deletedFriendBill], settlements: [])) { error in
            guard case .invalidExpenseConfiguration = error as? FinancialEngineError else {
                return XCTFail("Expected invalidExpenseConfiguration")
            }
        }
        XCTAssertThrowsError(try BalanceEngine.calculateGroupNetBalances(expenses: [deletedFriendBill])) { error in
            guard case .invalidExpenseConfiguration = error as? FinancialEngineError else {
                return XCTFail("Expected invalidExpenseConfiguration")
            }
        }
    }

    func testArchivedSharedExpensesRetainBalancesAndZeroSumWhileVoidedIgnored() throws {
        let archivedUserPaid = ExpenseSnapshot(
            title: "Archived User Paid",
            amountPaise: 90_000,
            expenseType: .shared,
            paidByUser: true,
            groupID: group1,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, participantDisplayName: "Neha", sharePaise: 30_000)
            ],
            isArchived: true
        )
        let voidedBill = ExpenseSnapshot(
            title: "Voided Bill",
            amountPaise: 60_000,
            expenseType: .shared,
            paidByUser: false,
            paidByFriendID: friendC,
            groupID: group1,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendC, participantDisplayName: "Kabir", sharePaise: 30_000)
            ],
            isVoided: true
        )

        let friendBalances = try BalanceEngine.calculateFriendBalances(
            expenses: [archivedUserPaid, voidedBill],
            settlements: [],
            groupID: group1
        )

        XCTAssertEqual(friendBalances.count, 2)
        XCTAssertEqual(friendBalances.first { $0.friendID == friendA }?.confirmedNetPaise, 30_000)
        XCTAssertEqual(friendBalances.first { $0.friendID == friendB }?.confirmedNetPaise, 30_000)
        XCTAssertNil(friendBalances.first { $0.friendID == friendC })

        let groupNets = try BalanceEngine.calculateGroupNetBalances(
            expenses: [archivedUserPaid, voidedBill],
            settlements: [],
            groupID: group1
        )
        XCTAssertEqual(groupNets.values.reduce(0, +), 0)
        XCTAssertEqual(groupNets[.currentUser], 60_000)
        XCTAssertEqual(groupNets[.friend(friendA)], -30_000)
        XCTAssertEqual(groupNets[.friend(friendB)], -30_000)
        XCTAssertNil(groupNets[.friend(friendC)])
    }
}
