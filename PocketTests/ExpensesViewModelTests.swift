import XCTest
import SwiftData
@testable import Pocket

@MainActor
final class ExpensesViewModelTests: XCTestCase {

    private var gregorianUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        gregorianUTC.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testCreateValidPersonalExpenseAndPaiseConversion() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)

        let viewModel = ExpensesViewModel(referenceDate: refDate, calendar: gregorianUTC)
        let created = try viewModel.createPersonalExpense(
            title: "  Hostel Mess  ",
            amountText: "1,250.50",
            category: .foodAndDining,
            date: refDate,
            paymentMethod: .upi,
            notes: "Monthly coupon",
            in: context
        )

        XCTAssertEqual(created.title, "Hostel Mess")
        XCTAssertEqual(created.amountPaise, 125_050)
        XCTAssertEqual(created.expenseType, .personal)
        XCTAssertEqual(viewModel.periodTrueSpendPaise, 125_050)
        XCTAssertEqual(viewModel.totalItemCount, 1)

        // Ordinary personal expenses must never create settlement records.
        let settlements = try context.fetch(FetchDescriptor<Settlement>())
        XCTAssertTrue(settlements.isEmpty)

        // Verify whole rupee conversion as well.
        let second = try viewModel.createPersonalExpense(
            title: "Metro",
            amountText: "250",
            category: .transport,
            date: refDate,
            paymentMethod: .card,
            notes: "",
            in: context
        )
        XCTAssertEqual(second.amountPaise, 25_000)
        XCTAssertEqual(viewModel.periodTrueSpendPaise, 150_050)
    }

    func testRejectsZeroNegativeAndMissingRequiredFields() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let viewModel = ExpensesViewModel(referenceDate: refDate, calendar: gregorianUTC)

        XCTAssertThrowsError(
            try viewModel.createPersonalExpense(
                title: "   ",
                amountText: "250",
                category: .other,
                date: refDate,
                paymentMethod: .cash,
                notes: "",
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? ExpenseFormError, .emptyTitle)
        }

        XCTAssertThrowsError(
            try viewModel.createPersonalExpense(
                title: "Zero Coffee",
                amountText: "0.00",
                category: .foodAndDining,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? ExpenseFormError, .nonPositiveAmount)
        }

        XCTAssertThrowsError(
            try viewModel.createPersonalExpense(
                title: "Negative",
                amountText: "-150",
                category: .foodAndDining,
                date: refDate,
                paymentMethod: .upi,
                notes: "",
                in: context
            )
        ) { error in
            XCTAssertEqual(error as? ExpenseFormError, .nonPositiveAmount)
        }

        let persisted = try context.fetch(FetchDescriptor<Expense>())
        XCTAssertTrue(persisted.isEmpty)
    }

    func testEditExistingExpenseUpdatesInPlaceWithoutDuplicating() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let viewModel = ExpensesViewModel(referenceDate: refDate, calendar: gregorianUTC)

        let created = try viewModel.createPersonalExpense(
            title: "Books",
            amountText: "500",
            category: .education,
            date: refDate,
            paymentMethod: .upi,
            notes: "Old note",
            in: context
        )

        try viewModel.updateExpense(
            id: created.id,
            title: "Textbooks",
            amountText: "650.25",
            category: .education,
            date: refDate,
            paymentMethod: .card,
            notes: "Updated note",
            in: context
        )

        let persisted = try context.fetch(FetchDescriptor<Expense>())
        XCTAssertEqual(persisted.count, 1)
        XCTAssertEqual(persisted[0].id, created.id)
        XCTAssertEqual(persisted[0].title, "Textbooks")
        XCTAssertEqual(persisted[0].amountPaise, 65_025)
        XCTAssertEqual(persisted[0].paymentMethod, .card)
        XCTAssertEqual(persisted[0].notes, "Updated note")
    }

    func testSharedExpenseDisplaysUserShareNotFullBill() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)

        let aarav = Friend(name: "Aarav", isDemoProfile: false)
        let neha = Friend(name: "Neha", isDemoProfile: false)
        context.insert(aarav)
        context.insert(neha)

        let sharedDinner = Expense(
            title: "Group Dinner",
            amountPaise: 90_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: refDate,
            paymentMethod: .upi,
            paidByUser: false,
            paidByFriend: aarav
        )
        sharedDinner.splits = [
            ExpenseSplit(expense: sharedDinner, participantIsUser: true, participantDisplayName: "You", sharePaise: 30_000),
            ExpenseSplit(expense: sharedDinner, participantIsUser: false, friend: aarav, participantDisplayName: "Aarav", sharePaise: 30_000),
            ExpenseSplit(expense: sharedDinner, participantIsUser: false, friend: neha, participantDisplayName: "Neha", sharePaise: 30_000)
        ]
        context.insert(sharedDinner)
        try context.save()

        let viewModel = ExpensesViewModel(referenceDate: refDate, calendar: gregorianUTC)
        viewModel.refresh(using: context, asOf: refDate)

        XCTAssertEqual(viewModel.periodTrueSpendPaise, 30_000)
        XCTAssertEqual(viewModel.sections.count, 1)
        let row = try XCTUnwrap(viewModel.sections.first?.items.first)
        XCTAssertEqual(row.userSpendingPaise, 30_000)
        XCTAssertEqual(row.fullBillPaise, 90_000)
        XCTAssertEqual(row.paidByUser, false)
        XCTAssertEqual(row.paidByName, "Aarav")

        let detail = try XCTUnwrap(viewModel.loadDetail(id: sharedDinner.id, from: context))
        XCTAssertEqual(detail.fullAmountPaise, 90_000)
        XCTAssertEqual(detail.userSharePaise, 30_000)
        XCTAssertEqual(detail.splits.count, 3)
        XCTAssertTrue(detail.requiresArchiveInsteadOfDelete)
    }

    func testPreservesExpenseWithSettlementHistoryViaArchive() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)

        let aarav = Friend(name: "Aarav", isDemoProfile: false)
        context.insert(aarav)

        let sharedBill = Expense(
            title: "Wi-Fi Bill",
            amountPaise: 100_000,
            category: .rentAndUtilities,
            expenseType: .shared,
            date: refDate,
            paidByUser: true
        )
        sharedBill.splits = [
            ExpenseSplit(expense: sharedBill, participantIsUser: true, participantDisplayName: "You", sharePaise: 50_000),
            ExpenseSplit(expense: sharedBill, participantIsUser: false, friend: aarav, participantDisplayName: "Aarav", sharePaise: 50_000)
        ]
        let settlement = Settlement(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .settled,
            date: refDate,
            friend: aarav,
            relatedExpense: sharedBill
        )
        context.insert(sharedBill)
        context.insert(settlement)
        try context.save()

        let viewModel = ExpensesViewModel(referenceDate: refDate, calendar: gregorianUTC)
        let outcome = try viewModel.deleteOrArchiveExpense(id: sharedBill.id, in: context)

        XCTAssertEqual(outcome, .archived)

        let persistedExpenses = try context.fetch(FetchDescriptor<Expense>())
        XCTAssertEqual(persistedExpenses.count, 1)
        XCTAssertTrue(persistedExpenses[0].isArchived)
        XCTAssertEqual(persistedExpenses[0].settlements.count, 1)
        XCTAssertEqual(viewModel.totalItemCount, 0)
        XCTAssertEqual(viewModel.periodTrueSpendPaise, 0)
    }

    func testSearchCategoryAndCustomPeriodFiltering() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let apr5 = makeDate(year: 2026, month: 4, day: 5)
        let apr12 = makeDate(year: 2026, month: 4, day: 12)

        let viewModel = ExpensesViewModel(referenceDate: apr12, calendar: gregorianUTC)
        _ = try viewModel.createPersonalExpense(
            title: "Metro Recharge",
            amountText: "300",
            category: .transport,
            date: apr5,
            paymentMethod: .upi,
            notes: "",
            in: context
        )
        _ = try viewModel.createPersonalExpense(
            title: "Campus Coffee",
            amountText: "150",
            category: .foodAndDining,
            date: apr12,
            paymentMethod: .cash,
            notes: "",
            in: context
        )

        viewModel.selectedCategory = .transport
        viewModel.recomputeFilters()
        XCTAssertEqual(viewModel.totalItemCount, 1)
        XCTAssertEqual(viewModel.filteredTrueSpendPaise, 30_000)

        viewModel.selectedCategory = nil
        viewModel.searchQuery = "coffee"
        viewModel.recomputeFilters()
        XCTAssertEqual(viewModel.totalItemCount, 1)
        XCTAssertEqual(viewModel.filteredTrueSpendPaise, 15_000)

        viewModel.clearFilters()
        viewModel.periodFilter = .custom
        viewModel.customStartDate = apr12
        viewModel.customEndDate = apr12
        viewModel.recomputeFilters()
        XCTAssertEqual(viewModel.totalItemCount, 1)
        XCTAssertEqual(viewModel.periodTrueSpendPaise, 15_000)
    }

    func testArchivingSharedExpenseWithReceivablePreservesSplitsAndDocumentsBalanceLimitation() throws {
        // Audit Scenario: ₹900 shared equally (₹300 each), user paid full ₹900 -> ₹600 receivable.
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)

        let aarav = Friend(name: "Aarav", isDemoProfile: false)
        let neha = Friend(name: "Neha", isDemoProfile: false)
        context.insert(aarav)
        context.insert(neha)

        let dinner = Expense(
            title: "Team Dinner",
            amountPaise: 90_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: refDate,
            paidByUser: true
        )
        dinner.splits = [
            ExpenseSplit(expense: dinner, participantIsUser: true, participantDisplayName: "You", sharePaise: 30_000),
            ExpenseSplit(expense: dinner, participantIsUser: false, friend: aarav, participantDisplayName: "Aarav", sharePaise: 30_000),
            ExpenseSplit(expense: dinner, participantIsUser: false, friend: neha, participantDisplayName: "Neha", sharePaise: 30_000)
        ]
        // Partial settlement from Aarav (₹300) leaving ₹300 receivable from Neha.
        let settlement = Settlement(
            amountPaise: 30_000,
            direction: .friendPaidUser,
            status: .settled,
            date: refDate,
            friend: aarav,
            relatedExpense: dinner
        )
        context.insert(dinner)
        context.insert(settlement)
        try context.save()

        let expensesVM = ExpensesViewModel(referenceDate: refDate, calendar: gregorianUTC)
        let outcome = try expensesVM.deleteOrArchiveExpense(id: dinner.id, in: context)

        XCTAssertEqual(outcome, .archived)
        XCTAssertEqual(expensesVM.totalItemCount, 0)
        XCTAssertEqual(expensesVM.periodTrueSpendPaise, 0)

        let persisted = try context.fetch(FetchDescriptor<Expense>())
        XCTAssertEqual(persisted.count, 1)
        XCTAssertTrue(persisted[0].isArchived)
        XCTAssertEqual(persisted[0].splits.count, 3)
        XCTAssertEqual(persisted[0].settlements.count, 1)

        let homeVM = HomeViewModel(selectedPeriod: .month, referenceDate: refDate, calendar: gregorianUTC)
        homeVM.refresh(using: context, asOf: refDate)
        XCTAssertTrue(homeVM.state.recentExpenses.isEmpty)
        XCTAssertEqual(homeVM.state.trueSpendSummary.trueSpendPaise, 0)
        // Archived shared bill retains the remaining ₹300 receivable after Aarav's ₹300 settlement.
        XCTAssertEqual(homeVM.state.trueSpendSummary.totalReceivablesPaise, 30_000)
        XCTAssertEqual(homeVM.state.trueSpendSummary.totalPayablesPaise, 0)
    }

    func testArchivingSharedExpenseWithPayablePreservesSplitsAndDocumentsBalanceLimitation() throws {
        // Audit Scenario: ₹900 shared equally (₹300 each), friend paid full ₹900 -> ₹300 payable.
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)

        let aarav = Friend(name: "Aarav", isDemoProfile: false)
        let neha = Friend(name: "Neha", isDemoProfile: false)
        context.insert(aarav)
        context.insert(neha)

        let dinner = Expense(
            title: "Friend Paid Dinner",
            amountPaise: 90_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: refDate,
            paidByUser: false,
            paidByFriend: aarav
        )
        dinner.splits = [
            ExpenseSplit(expense: dinner, participantIsUser: true, participantDisplayName: "You", sharePaise: 30_000),
            ExpenseSplit(expense: dinner, participantIsUser: false, friend: aarav, participantDisplayName: "Aarav", sharePaise: 30_000),
            ExpenseSplit(expense: dinner, participantIsUser: false, friend: neha, participantDisplayName: "Neha", sharePaise: 30_000)
        ]
        context.insert(dinner)
        try context.save()

        let expensesVM = ExpensesViewModel(referenceDate: refDate, calendar: gregorianUTC)
        let outcome = try expensesVM.deleteOrArchiveExpense(id: dinner.id, in: context)

        XCTAssertEqual(outcome, .archived)
        XCTAssertEqual(expensesVM.totalItemCount, 0)

        let persisted = try context.fetch(FetchDescriptor<Expense>())
        XCTAssertEqual(persisted.count, 1)
        XCTAssertTrue(persisted[0].isArchived)
        XCTAssertEqual(persisted[0].paidByFriend?.id, aarav.id)
        XCTAssertEqual(persisted[0].splits.count, 3)

        let homeVM = HomeViewModel(selectedPeriod: .month, referenceDate: refDate, calendar: gregorianUTC)
        homeVM.refresh(using: context, asOf: refDate)
        XCTAssertTrue(homeVM.state.recentExpenses.isEmpty)
        XCTAssertEqual(homeVM.state.trueSpendSummary.trueSpendPaise, 0)
        XCTAssertEqual(homeVM.state.trueSpendSummary.totalReceivablesPaise, 0)
        XCTAssertEqual(homeVM.state.trueSpendSummary.totalPayablesPaise, 30_000)
    }

    func testVoidedSharedExpenseCreatesNoOutstandingBalancesAndIsExcluded() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)
        let refDate = makeDate(year: 2026, month: 4, day: 15)

        let aarav = Friend(name: "Aarav", isDemoProfile: false)
        context.insert(aarav)

        let voidedBill = Expense(
            title: "Voided Dinner",
            amountPaise: 90_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: refDate,
            paidByUser: true,
            isVoided: true
        )
        voidedBill.splits = [
            ExpenseSplit(expense: voidedBill, participantIsUser: true, participantDisplayName: "You", sharePaise: 45_000),
            ExpenseSplit(expense: voidedBill, participantIsUser: false, friend: aarav, participantDisplayName: "Aarav", sharePaise: 45_000)
        ]
        context.insert(voidedBill)
        try context.save()

        let expensesVM = ExpensesViewModel(referenceDate: refDate, calendar: gregorianUTC)
        expensesVM.refresh(using: context, asOf: refDate)
        XCTAssertEqual(expensesVM.totalItemCount, 0)
        XCTAssertEqual(expensesVM.periodTrueSpendPaise, 0)

        let homeVM = HomeViewModel(selectedPeriod: .month, referenceDate: refDate, calendar: gregorianUTC)
        homeVM.refresh(using: context, asOf: refDate)
        XCTAssertEqual(homeVM.state.trueSpendSummary.trueSpendPaise, 0)
        XCTAssertEqual(homeVM.state.trueSpendSummary.totalReceivablesPaise, 0)
        XCTAssertEqual(homeVM.state.trueSpendSummary.totalPayablesPaise, 0)
        XCTAssertTrue(homeVM.state.recentExpenses.isEmpty)
    }
}
