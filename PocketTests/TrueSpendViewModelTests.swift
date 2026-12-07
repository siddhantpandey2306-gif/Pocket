import XCTest
import SwiftData
@testable import Pocket

@MainActor
final class TrueSpendViewModelTests: XCTestCase {

    private let friendA = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let friendB = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

    private var gregorianUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        gregorianUTC.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testEmptyState() {
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let viewModel = TrueSpendViewModel(referenceDate: refDate, calendar: gregorianUTC)
        viewModel.apply(expenses: [], settlements: [], asOf: refDate)

        XCTAssertFalse(viewModel.state.hasAnyTransactions)
        XCTAssertEqual(viewModel.state.summary.trueSpendPaise, 0)
        XCTAssertEqual(viewModel.state.summary.cashPaidByUserPaise, 0)
        XCTAssertEqual(viewModel.state.summary.totalReceivablesPaise, 0)
        XCTAssertEqual(viewModel.state.summary.totalPayablesPaise, 0)
        XCTAssertEqual(viewModel.state.summary.netOutstandingBalancePaise, 0)
        XCTAssertNil(viewModel.state.periodChange)
        XCTAssertTrue(viewModel.state.sharedExplanations.isEmpty)
        XCTAssertTrue(viewModel.state.settlementHistory.isEmpty)
    }

    func testExampleAPersonalExampleBSharedFriendPaidAndExampleCPersonal() throws {
        let refDate = makeDate(year: 2026, month: 4, day: 15)

        // Example C: ₹250 personal
        let personal = ExpenseSnapshot(
            title: "Personal Coffee",
            amountPaise: 25_000,
            category: .foodAndDining,
            expenseType: .personal,
            date: refDate,
            paidByUser: true
        )
        let vmPersonal = TrueSpendViewModel(referenceDate: refDate, calendar: gregorianUTC)
        vmPersonal.apply(expenses: [personal], settlements: [], asOf: refDate)
        XCTAssertEqual(vmPersonal.state.summary.trueSpendPaise, 25_000)
        XCTAssertEqual(vmPersonal.state.summary.cashPaidByUserPaise, 25_000)
        XCTAssertEqual(vmPersonal.state.summary.totalReceivablesPaise, 0)
        XCTAssertEqual(vmPersonal.state.summary.totalPayablesPaise, 0)

        // Example A: User pays ₹1,500 split 3 ways -> TrueSpend ₹500, Cash ₹1,500, Receivable ₹1,000
        let userPaidShared = ExpenseSnapshot(
            title: "Team Lunch",
            amountPaise: 150_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: refDate,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, participantDisplayName: "Neha", sharePaise: 50_000)
            ]
        )
        let vmA = TrueSpendViewModel(referenceDate: refDate, calendar: gregorianUTC)
        vmA.apply(expenses: [userPaidShared], settlements: [], asOf: refDate)
        XCTAssertEqual(vmA.state.summary.trueSpendPaise, 50_000)
        XCTAssertEqual(vmA.state.summary.cashPaidByUserPaise, 150_000)
        XCTAssertEqual(vmA.state.summary.totalReceivablesPaise, 100_000)
        XCTAssertEqual(vmA.state.summary.totalPayablesPaise, 0)

        let expA = try XCTUnwrap(vmA.state.sharedExplanations.first)
        XCTAssertEqual(expA.totalBillPaise, 150_000)
        XCTAssertEqual(expA.userSharePaise, 50_000)
        XCTAssertEqual(expA.amountPaidByUserPaise, 150_000)
        XCTAssertEqual(expA.remainingObligationPaise, 100_000)
        XCTAssertEqual(expA.settlementProgress, .unsettled)

        // Example B: Friend pays ₹900 split 3 ways -> TrueSpend ₹300, Cash ₹0, Payable ₹300
        let friendPaidShared = ExpenseSnapshot(
            title: "Cab Ride",
            amountPaise: 90_000,
            category: .transport,
            expenseType: .shared,
            date: refDate,
            paidByUser: false,
            paidByFriendID: friendA,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, participantDisplayName: "Neha", sharePaise: 30_000)
            ]
        )
        let vmB = TrueSpendViewModel(referenceDate: refDate, calendar: gregorianUTC)
        vmB.apply(expenses: [friendPaidShared], settlements: [], friendNames: [friendA: "Aarav"], asOf: refDate)
        XCTAssertEqual(vmB.state.summary.trueSpendPaise, 30_000)
        XCTAssertEqual(vmB.state.summary.cashPaidByUserPaise, 0)
        XCTAssertEqual(vmB.state.summary.totalReceivablesPaise, 0)
        XCTAssertEqual(vmB.state.summary.totalPayablesPaise, 30_000)

        let expB = try XCTUnwrap(vmB.state.sharedExplanations.first)
        XCTAssertEqual(expB.totalBillPaise, 90_000)
        XCTAssertEqual(expB.userSharePaise, 30_000)
        XCTAssertEqual(expB.amountPaidByUserPaise, 0)
        XCTAssertEqual(expB.remainingObligationPaise, -30_000)
    }

    func testPartialFullAndDeduplicatedSettlementsNeverChangeTrueSpend() throws {
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let sharedBill = ExpenseSnapshot(
            title: "Dinner",
            amountPaise: 150_000,
            expenseType: .shared,
            date: refDate,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, participantDisplayName: "Neha", sharePaise: 50_000)
            ]
        )
        let settlementA = SettlementSnapshot(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .settled,
            date: refDate,
            friendID: friendA,
            friendName: "Aarav",
            relatedExpenseID: sharedBill.id
        )

        // Partial settlement + duplicate snapshot must not double-count.
        let vmPartial = TrueSpendViewModel(referenceDate: refDate, calendar: gregorianUTC)
        vmPartial.apply(expenses: [sharedBill], settlements: [settlementA, settlementA], asOf: refDate)
        XCTAssertEqual(vmPartial.state.summary.trueSpendPaise, 50_000)
        XCTAssertEqual(vmPartial.state.summary.totalReceivablesPaise, 50_000)
        XCTAssertEqual(
            vmPartial.state.sharedExplanations.first?.settlementProgress,
            .partiallySettled(settledPaise: 50_000, totalObligationPaise: 100_000)
        )
        XCTAssertEqual(vmPartial.state.settlementHistory.count, 1)

        // Full settlement
        let settlementB = SettlementSnapshot(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .settled,
            date: refDate,
            friendID: friendB,
            friendName: "Neha",
            relatedExpenseID: sharedBill.id
        )
        let vmFull = TrueSpendViewModel(referenceDate: refDate, calendar: gregorianUTC)
        vmFull.apply(expenses: [sharedBill], settlements: [settlementA, settlementB], asOf: refDate)
        XCTAssertEqual(vmFull.state.summary.trueSpendPaise, 50_000)
        XCTAssertEqual(vmFull.state.summary.totalReceivablesPaise, 0)
        XCTAssertEqual(vmFull.state.sharedExplanations.first?.settlementProgress, .fullySettled)
    }

    func testCrossPeriodSettlementArchivedBalancesAndVoidedExclusion() {
        let janDate = makeDate(year: 2026, month: 1, day: 30)
        let febDate = makeDate(year: 2026, month: 2, day: 5)

        let janSettled = ExpenseSnapshot(
            title: "Jan Dinner",
            amountPaise: 100_000,
            expenseType: .shared,
            date: janDate,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 50_000)
            ]
        )
        let febSettlement = SettlementSnapshot(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .settled,
            date: febDate,
            friendID: friendA,
            relatedExpenseID: janSettled.id
        )
        let archivedUnsettled = ExpenseSnapshot(
            title: "Archived Utilities",
            amountPaise: 90_000,
            expenseType: .shared,
            date: febDate,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, sharePaise: 30_000)
            ],
            isArchived: true
        )
        let voidedShared = ExpenseSnapshot(
            title: "Voided Bill",
            amountPaise: 60_000,
            expenseType: .shared,
            date: febDate,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 30_000)
            ],
            isVoided: true
        )

        let viewModel = TrueSpendViewModel(selectedPeriod: .month, referenceDate: febDate, calendar: gregorianUTC)
        viewModel.apply(
            expenses: [janSettled, archivedUnsettled, voidedShared],
            settlements: [febSettlement],
            asOf: febDate
        )

        XCTAssertEqual(viewModel.state.summary.trueSpendPaise, 0)
        // Only archivedUnsettled's ₹600 receivable remains; janSettled is settled in Feb and voidedShared is excluded.
        XCTAssertEqual(viewModel.state.summary.totalReceivablesPaise, 60_000)
        XCTAssertEqual(viewModel.state.sharedExplanations.count, 1)
        XCTAssertEqual(viewModel.state.sharedExplanations.first?.id, archivedUnsettled.id)
        XCTAssertTrue(viewModel.state.sharedExplanations.first?.isArchived == true)
    }

    func testPeriodComparisonWeekAndMonthAndSettlementStatusLabels() throws {
        let janDate = makeDate(year: 2026, month: 1, day: 15)
        let febDate = makeDate(year: 2026, month: 2, day: 15)

        let janExpense = ExpenseSnapshot(title: "Jan Spend", amountPaise: 40_000, date: janDate)
        let febExpense = ExpenseSnapshot(title: "Feb Spend", amountPaise: 60_000, date: febDate)

        let pendingSettlement = SettlementSnapshot(amountPaise: 10_000, direction: .friendPaidUser, status: .pending, date: febDate, friendID: friendA)
        let settledSettlement = SettlementSnapshot(amountPaise: 20_000, direction: .friendPaidUser, status: .settled, date: febDate, friendID: friendA)
        let cancelledSettlement = SettlementSnapshot(amountPaise: 5_000, direction: .userPaidFriend, status: .cancelled, date: febDate, friendID: friendB)

        let viewModel = TrueSpendViewModel(selectedPeriod: .month, referenceDate: febDate, calendar: gregorianUTC)
        viewModel.apply(
            expenses: [janExpense, febExpense],
            settlements: [pendingSettlement, settledSettlement, cancelledSettlement],
            asOf: febDate
        )

        // Feb (₹600) vs Jan (₹400) -> Up 50%
        XCTAssertEqual(viewModel.state.periodChange?.direction, .increased)
        XCTAssertEqual(viewModel.state.periodChange?.percentageBasisPoints, 5_000)

        let itemsByID = Dictionary(uniqueKeysWithValues: viewModel.state.settlementHistory.map { ($0.id, $0) })
        XCTAssertEqual(itemsByID[pendingSettlement.id]?.status, .pending)
        XCTAssertEqual(itemsByID[pendingSettlement.id]?.statusLabel, "Pending")
        XCTAssertEqual(itemsByID[settledSettlement.id]?.status, .settled)
        XCTAssertEqual(itemsByID[settledSettlement.id]?.statusLabel, "Settled")
        XCTAssertEqual(itemsByID[cancelledSettlement.id]?.status, .cancelled)
        XCTAssertEqual(itemsByID[cancelledSettlement.id]?.statusLabel, "Cancelled")

        // Switch to Week containing Feb 15
        viewModel.selectPeriod(.week, asOf: febDate)
        XCTAssertEqual(viewModel.state.summary.trueSpendPaise, 60_000)
        XCTAssertNil(viewModel.state.periodChange)
    }

    func testSwiftDataRefreshIntegration() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)

        let aarav = Friend(name: "Aarav", isDemoProfile: false)
        context.insert(aarav)

        let dinner = Expense(
            title: "Dinner",
            amountPaise: 150_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: refDate,
            paidByUser: true
        )
        dinner.splits = [
            ExpenseSplit(expense: dinner, participantIsUser: true, participantDisplayName: "You", sharePaise: 50_000),
            ExpenseSplit(expense: dinner, participantIsUser: false, friend: aarav, participantDisplayName: "Aarav", sharePaise: 100_000)
        ]
        context.insert(dinner)
        try context.save()

        let viewModel = TrueSpendViewModel(referenceDate: refDate, calendar: gregorianUTC)
        viewModel.refresh(using: context, asOf: refDate)

        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.state.summary.trueSpendPaise, 50_000)
        XCTAssertEqual(viewModel.state.summary.cashPaidByUserPaise, 150_000)
        XCTAssertEqual(viewModel.state.summary.totalReceivablesPaise, 100_000)
    }
}
