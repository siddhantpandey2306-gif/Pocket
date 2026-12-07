import XCTest
@testable import Pocket

final class TrueSpendCalculatorTests: XCTestCase {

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

    func testPersonalExpenseUserPaid() throws {
        let expense = ExpenseSnapshot(
            title: "Campus Coffee",
            amountPaise: 25_000,
            category: .foodAndDining,
            expenseType: .personal,
            paidByUser: true
        )

        let summary = try TrueSpendCalculator.calculate(expenses: [expense])

        XCTAssertEqual(summary.personalExpensePaise, 25_000)
        XCTAssertEqual(summary.sharedUserSharePaise, 0)
        XCTAssertEqual(summary.trueSpendPaise, 25_000)
        XCTAssertEqual(summary.cashPaidByUserPaise, 25_000)
        XCTAssertEqual(summary.totalReceivablesPaise, 0)
        XCTAssertEqual(summary.totalPayablesPaise, 0)
        XCTAssertEqual(summary.netOutstandingBalancePaise, 0)
    }

    func testPersonalExpensePaidBySomeoneElse() throws {
        let expense = ExpenseSnapshot(
            title: "Lunch Treat",
            amountPaise: 25_000,
            category: .foodAndDining,
            expenseType: .personal,
            paidByUser: false
        )

        let summary = try TrueSpendCalculator.calculate(expenses: [expense])

        XCTAssertEqual(summary.personalExpensePaise, 25_000)
        XCTAssertEqual(summary.trueSpendPaise, 25_000)
        XCTAssertEqual(summary.cashPaidByUserPaise, 0)
        XCTAssertEqual(summary.totalReceivablesPaise, 0)
        XCTAssertEqual(summary.totalPayablesPaise, 0)
    }

    func testUserPaidSharedExpense() throws {
        let dinner = ExpenseSnapshot(
            title: "Team Dinner",
            amountPaise: 150_000,
            category: .foodAndDining,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, participantDisplayName: "You", sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, participantDisplayName: "Neha", sharePaise: 50_000)
            ]
        )

        let summary = try TrueSpendCalculator.calculate(expenses: [dinner])

        XCTAssertEqual(summary.personalExpensePaise, 0)
        XCTAssertEqual(summary.sharedUserSharePaise, 50_000)
        XCTAssertEqual(summary.trueSpendPaise, 50_000)
        XCTAssertEqual(summary.cashPaidByUserPaise, 150_000)
        XCTAssertEqual(summary.totalReceivablesPaise, 100_000)
        XCTAssertEqual(summary.totalPayablesPaise, 0)
        XCTAssertEqual(summary.netOutstandingBalancePaise, 100_000)
    }

    func testFriendPaidSharedExpense() throws {
        let dinner = ExpenseSnapshot(
            title: "Hostel Snacks",
            amountPaise: 90_000,
            category: .foodAndDining,
            expenseType: .shared,
            paidByUser: false,
            paidByFriendID: friendA,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, participantDisplayName: "You", sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, participantDisplayName: "Neha", sharePaise: 30_000)
            ]
        )

        let summary = try TrueSpendCalculator.calculate(expenses: [dinner])

        XCTAssertEqual(summary.sharedUserSharePaise, 30_000)
        XCTAssertEqual(summary.trueSpendPaise, 30_000)
        XCTAssertEqual(summary.cashPaidByUserPaise, 0)
        XCTAssertEqual(summary.totalReceivablesPaise, 0)
        XCTAssertEqual(summary.totalPayablesPaise, 30_000)
        XCTAssertEqual(summary.netOutstandingBalancePaise, -30_000)
    }

    func testConfirmedSettlementDoesNotChangePersonalSpending() throws {
        let dinner = ExpenseSnapshot(
            title: "Team Dinner",
            amountPaise: 150_000,
            category: .foodAndDining,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, sharePaise: 50_000)
            ]
        )

        let settlement = SettlementSnapshot(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .settled,
            friendID: friendA,
            friendName: "Aarav"
        )

        let summary = try TrueSpendCalculator.calculate(expenses: [dinner], settlements: [settlement])

        XCTAssertEqual(summary.trueSpendPaise, 50_000)
        XCTAssertEqual(summary.cashPaidByUserPaise, 150_000)
        XCTAssertEqual(summary.totalReceivablesPaise, 50_000)
        XCTAssertEqual(summary.totalPayablesPaise, 0)
        XCTAssertEqual(summary.netOutstandingBalancePaise, 50_000)
    }

    func testCrossPeriodSettlementJanuaryBillSettledInFebruary() throws {
        // Regression test:
        // Jan 30: User pays ₹1,000 (100,000 paise), split equally with Friend A.
        // Feb 2: Friend A settles ₹500 (50,000 paise).
        // February TrueSpend must NOT report that User owes Friend A ₹500; balance must be 0.
        let janDate = makeDate(year: 2026, month: 1, day: 30)
        let febDate = makeDate(year: 2026, month: 2, day: 2)
        let februaryPeriod = DatePeriod.month(containing: febDate, calendar: gregorianUTC)

        let janBill = ExpenseSnapshot(
            title: "January Dinner",
            amountPaise: 100_000,
            category: .foodAndDining,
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
            friendName: "Aarav",
            relatedExpenseID: janBill.id
        )

        let febSummary = try TrueSpendCalculator.calculate(
            expenses: [janBill],
            settlements: [febSettlement],
            in: februaryPeriod
        )

        XCTAssertEqual(febSummary.personalExpensePaise, 0)
        XCTAssertEqual(febSummary.sharedUserSharePaise, 0)
        XCTAssertEqual(febSummary.trueSpendPaise, 0)
        XCTAssertEqual(febSummary.cashPaidByUserPaise, 0)
        XCTAssertEqual(febSummary.totalReceivablesPaise, 0)
        XCTAssertEqual(febSummary.totalPayablesPaise, 0)
        XCTAssertEqual(febSummary.netOutstandingBalancePaise, 0)
    }

    func testRelatedExpenseSettlementDoesNotReverseAlreadyRepaidObligation() throws {
        let bill = ExpenseSnapshot(
            title: "Utilities",
            amountPaise: 100_000,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 50_000)
            ]
        )
        let firstSettlement = SettlementSnapshot(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .settled,
            friendID: friendA,
            relatedExpenseID: bill.id
        )
        let extraSettlementForSameBill = SettlementSnapshot(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .settled,
            friendID: friendA,
            relatedExpenseID: bill.id
        )

        let summary = try TrueSpendCalculator.calculate(
            expenses: [bill],
            settlements: [firstSettlement, extraSettlementForSameBill]
        )

        XCTAssertEqual(summary.totalReceivablesPaise, 0)
        XCTAssertEqual(summary.totalPayablesPaise, 0)
        XCTAssertEqual(summary.netOutstandingBalancePaise, 0)
    }

    func testPendingAndCancelledSettlementsIgnored() throws {
        let bill = ExpenseSnapshot(
            title: "Dinner",
            amountPaise: 100_000,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 50_000)
            ]
        )
        let pending = SettlementSnapshot(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .pending,
            friendID: friendA
        )
        let cancelled = SettlementSnapshot(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .cancelled,
            friendID: friendA
        )

        let summary = try TrueSpendCalculator.calculate(expenses: [bill], settlements: [pending, cancelled])
        XCTAssertEqual(summary.totalReceivablesPaise, 50_000)
        XCTAssertEqual(summary.totalPayablesPaise, 0)
    }

    func testMultipleSharedExpensesAndExcludedVoidedArchivedRecords() throws {
        let bill1 = ExpenseSnapshot(
            title: "Groceries",
            amountPaise: 100_000,
            category: .groceries,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 50_000)
            ]
        )
        let bill2 = ExpenseSnapshot(
            title: "Cab",
            amountPaise: 40_000,
            category: .transport,
            expenseType: .shared,
            paidByUser: false,
            paidByFriendID: friendA,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 20_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 20_000)
            ]
        )
        let voidedPersonal = ExpenseSnapshot(
            title: "Cancelled Order",
            amountPaise: 99_900,
            category: .foodAndDining,
            expenseType: .personal,
            paidByUser: true,
            isVoided: true
        )
        let archivedPersonal = ExpenseSnapshot(
            title: "Archived Order",
            amountPaise: 88_800,
            category: .shopping,
            expenseType: .personal,
            paidByUser: true,
            isArchived: true
        )

        let summary = try TrueSpendCalculator.calculate(
            expenses: [bill1, bill2, voidedPersonal, archivedPersonal]
        )

        XCTAssertEqual(summary.trueSpendPaise, 70_000)
        XCTAssertEqual(summary.cashPaidByUserPaise, 100_000)
        XCTAssertEqual(summary.totalReceivablesPaise, 30_000)
        XCTAssertEqual(summary.totalPayablesPaise, 0)
        XCTAssertEqual(summary.excludedTransactionCount, 2)
    }

    func testInconsistentPayerConfigurationsRejected() {
        // paidByUser == true with non-nil paidByFriendID
        let dualPayer = ExpenseSnapshot(
            title: "Invalid Dual Payer",
            amountPaise: 50_000,
            expenseType: .personal,
            paidByUser: true,
            paidByFriendID: friendA
        )
        XCTAssertThrowsError(try TrueSpendCalculator.calculate(expenses: [dualPayer])) { error in
            guard case .invalidExpenseConfiguration = error as? FinancialEngineError else {
                return XCTFail("Expected invalidExpenseConfiguration, got \(error)")
            }
        }

        // Friend-paid shared expense with missing paidByFriendID even when user share is 0
        let missingFriendPayer = ExpenseSnapshot(
            title: "Missing Friend Payer",
            amountPaise: 50_000,
            expenseType: .shared,
            paidByUser: false,
            paidByFriendID: nil,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 0),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 50_000)
            ]
        )
        XCTAssertThrowsError(try TrueSpendCalculator.calculate(expenses: [missingFriendPayer])) { error in
            guard case .invalidExpenseConfiguration = error as? FinancialEngineError else {
                return XCTFail("Expected invalidExpenseConfiguration, got \(error)")
            }
        }
    }

    func testDeletedFriendSplitThrowsValidationError() {
        let deletedFriendBill = ExpenseSnapshot(
            title: "Deleted Contact Split",
            amountPaise: 100_000,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: nil, participantDisplayName: "Former Friend", sharePaise: 50_000)
            ]
        )

        XCTAssertThrowsError(try TrueSpendCalculator.calculate(expenses: [deletedFriendBill])) { error in
            guard case .invalidExpenseConfiguration = error as? FinancialEngineError else {
                return XCTFail("Expected invalidExpenseConfiguration, got \(error)")
            }
        }
    }

    func testInvalidSplitTotalRejected() {
        let mismatched = ExpenseSnapshot(
            title: "Mismatch",
            amountPaise: 100_000,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 40_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 40_000)
            ]
        )

        XCTAssertThrowsError(try TrueSpendCalculator.calculate(expenses: [mismatched])) { error in
            XCTAssertEqual(
                error as? FinancialEngineError,
                .splitTotalMismatch(expectedPaise: 100_000, actualPaise: 80_000)
            )
        }
    }

    func testArchivedSharedExpenseUserPaidRetainsReceivableWhileExcludedFromSpending() throws {
        // Case 1: Archived ₹900 shared expense, 3 equal shares (₹300 each), user paid -> ₹600 receivable remains.
        let archivedDinner = ExpenseSnapshot(
            title: "Archived Dinner",
            amountPaise: 90_000,
            category: .foodAndDining,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, sharePaise: 30_000)
            ],
            isVoided: false,
            isArchived: true
        )

        let summary = try TrueSpendCalculator.calculate(expenses: [archivedDinner])

        XCTAssertEqual(summary.trueSpendPaise, 0)
        XCTAssertEqual(summary.cashPaidByUserPaise, 0)
        XCTAssertEqual(summary.totalReceivablesPaise, 60_000)
        XCTAssertEqual(summary.totalPayablesPaise, 0)
        XCTAssertEqual(summary.netOutstandingBalancePaise, 60_000)
    }

    func testArchivedSharedExpenseFriendPaidRetainsPayableWhileExcludedFromSpending() throws {
        // Case 2: Archived ₹900 shared expense, 3 equal shares, friend paid -> ₹300 payable remains.
        let archivedDinner = ExpenseSnapshot(
            title: "Archived Friend Bill",
            amountPaise: 90_000,
            category: .foodAndDining,
            expenseType: .shared,
            paidByUser: false,
            paidByFriendID: friendA,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, sharePaise: 30_000)
            ],
            isVoided: false,
            isArchived: true
        )

        let summary = try TrueSpendCalculator.calculate(expenses: [archivedDinner])

        XCTAssertEqual(summary.trueSpendPaise, 0)
        XCTAssertEqual(summary.cashPaidByUserPaise, 0)
        XCTAssertEqual(summary.totalReceivablesPaise, 0)
        XCTAssertEqual(summary.totalPayablesPaise, 30_000)
        XCTAssertEqual(summary.netOutstandingBalancePaise, -30_000)
    }

    func testArchivedExpensePartialAndFullSettlements() throws {
        let archivedBill = ExpenseSnapshot(
            title: "Archived Split",
            amountPaise: 90_000,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, sharePaise: 30_000)
            ],
            isArchived: true
        )

        let settlementA = SettlementSnapshot(
            amountPaise: 30_000,
            direction: .friendPaidUser,
            status: .settled,
            friendID: friendA,
            relatedExpenseID: archivedBill.id
        )

        // Case 3: Partially settled archived expense -> only ₹300 from Friend B remains.
        let partialSummary = try TrueSpendCalculator.calculate(
            expenses: [archivedBill],
            settlements: [settlementA]
        )
        XCTAssertEqual(partialSummary.totalReceivablesPaise, 30_000)
        XCTAssertEqual(partialSummary.totalPayablesPaise, 0)

        // Case 4: Fully settled archived expense -> zero outstanding balance.
        let settlementB = SettlementSnapshot(
            amountPaise: 30_000,
            direction: .friendPaidUser,
            status: .settled,
            friendID: friendB,
            relatedExpenseID: archivedBill.id
        )
        let fullSummary = try TrueSpendCalculator.calculate(
            expenses: [archivedBill],
            settlements: [settlementA, settlementB]
        )
        XCTAssertEqual(fullSummary.totalReceivablesPaise, 0)
        XCTAssertEqual(fullSummary.totalPayablesPaise, 0)
        XCTAssertEqual(fullSummary.netOutstandingBalancePaise, 0)
    }

    func testVoidedSharedExpenseZeroSpendingAndZeroBalancesAndUnrelatedSettlementIgnored() throws {
        // Case 5 & 6: Voided bill has 0 spending and 0 balance; unrelated settlement tied to voided bill
        // must not distort an archived bill's receivable.
        let archivedBill = ExpenseSnapshot(
            title: "Archived Valid Bill",
            amountPaise: 90_000,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, sharePaise: 30_000)
            ],
            isArchived: true
        )
        let voidedBill = ExpenseSnapshot(
            title: "Voided Bill",
            amountPaise: 60_000,
            expenseType: .shared,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 30_000)
            ],
            isVoided: true
        )
        let settlementForVoidedBill = SettlementSnapshot(
            amountPaise: 30_000,
            direction: .friendPaidUser,
            status: .settled,
            friendID: friendA,
            relatedExpenseID: voidedBill.id
        )

        let summary = try TrueSpendCalculator.calculate(
            expenses: [archivedBill, voidedBill],
            settlements: [settlementForVoidedBill]
        )

        XCTAssertEqual(summary.trueSpendPaise, 0)
        XCTAssertEqual(summary.totalReceivablesPaise, 60_000)
        XCTAssertEqual(summary.totalPayablesPaise, 0)
    }

    func testArchivedCrossPeriodSettlementAcrossMonths() throws {
        let janDate = makeDate(year: 2026, month: 1, day: 25)
        let febDate = makeDate(year: 2026, month: 2, day: 5)
        let febPeriod = DatePeriod.month(containing: febDate, calendar: gregorianUTC)

        let archivedJanBill = ExpenseSnapshot(
            title: "Jan Archived Bill",
            amountPaise: 90_000,
            expenseType: .shared,
            date: janDate,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, sharePaise: 30_000)
            ],
            isArchived: true
        )
        let febSettlementA = SettlementSnapshot(
            amountPaise: 30_000,
            direction: .friendPaidUser,
            status: .settled,
            date: febDate,
            friendID: friendA,
            relatedExpenseID: archivedJanBill.id
        )

        let febSummary = try TrueSpendCalculator.calculate(
            expenses: [archivedJanBill],
            settlements: [febSettlementA],
            in: febPeriod
        )

        XCTAssertEqual(febSummary.trueSpendPaise, 0)
        XCTAssertEqual(febSummary.totalReceivablesPaise, 30_000)
        XCTAssertEqual(febSummary.totalPayablesPaise, 0)
    }
}
