import XCTest
import SwiftData
@testable import Pocket

@MainActor
final class HomeViewModelTests: XCTestCase {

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

    func testInitialEmptyStateAndDefaults() {
        let refDate = makeDate(year: 2026, month: 4, day: 15)
        let viewModel = HomeViewModel(referenceDate: refDate, calendar: gregorianUTC)

        XCTAssertEqual(viewModel.selectedPeriod, .month)

        viewModel.apply(expenses: [], settlements: [], budgets: [], asOf: refDate)

        XCTAssertEqual(viewModel.state.trueSpendSummary.trueSpendPaise, 0)
        XCTAssertEqual(viewModel.state.trueSpendSummary.personalExpensePaise, 0)
        XCTAssertEqual(viewModel.state.trueSpendSummary.sharedUserSharePaise, 0)
        XCTAssertEqual(viewModel.state.trueSpendSummary.cashPaidByUserPaise, 0)
        XCTAssertEqual(viewModel.state.trueSpendSummary.totalReceivablesPaise, 0)
        XCTAssertEqual(viewModel.state.trueSpendSummary.totalPayablesPaise, 0)
        XCTAssertNil(viewModel.state.periodChange)
        XCTAssertNil(viewModel.state.featuredBudget)
        XCTAssertTrue(viewModel.state.recentExpenses.isEmpty)
        XCTAssertNil(viewModel.state.primaryInsight)
        XCTAssertFalse(viewModel.state.hasAnyExpenses)
        XCTAssertFalse(viewModel.state.hasAnyFriendsOrBalances)
        XCTAssertFalse(viewModel.state.hasAnyBudgets)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testWeekMonthSwitchAndCrossPeriodSettlement() {
        let cal = gregorianUTC
        let janDate = makeDate(year: 2026, month: 1, day: 30)
        let febDate = makeDate(year: 2026, month: 2, day: 2)
        let febLaterInMonth = makeDate(year: 2026, month: 2, day: 18)

        let janBill = ExpenseSnapshot(
            title: "Jan Dinner",
            amountPaise: 100_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: janDate,
            paidByUser: true,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 50_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 50_000)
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
        let febCoffee = ExpenseSnapshot(
            title: "Coffee",
            amountPaise: 25_000,
            category: .foodAndDining,
            expenseType: .personal,
            date: febLaterInMonth,
            paidByUser: true
        )

        let viewModel = HomeViewModel(selectedPeriod: .month, referenceDate: febLaterInMonth, calendar: cal)
        viewModel.apply(
            expenses: [janBill, febCoffee],
            settlements: [febSettlement],
            budgets: [],
            knownFriendCount: 1,
            asOf: febLaterInMonth
        )

        // Month view: Feb spending = ₹250, Jan bill already settled so receivables/payables = ₹0
        XCTAssertEqual(viewModel.state.trueSpendSummary.trueSpendPaise, 25_000)
        XCTAssertEqual(viewModel.state.trueSpendSummary.totalReceivablesPaise, 0)
        XCTAssertEqual(viewModel.state.trueSpendSummary.totalPayablesPaise, 0)
        XCTAssertNotNil(viewModel.state.periodChange) // Compares Feb ₹250 vs Jan ₹500 -> Down 50%
        XCTAssertEqual(viewModel.state.periodChange?.direction, .decreased)
        XCTAssertEqual(viewModel.state.periodChange?.percentageBasisPoints, 5_000)

        // Switch to Week containing Feb 18 (Feb 15..21): Coffee is inside, receivables still 0
        viewModel.selectPeriod(.week, asOf: febLaterInMonth)
        XCTAssertEqual(viewModel.selectedPeriod, .week)
        XCTAssertEqual(viewModel.state.trueSpendSummary.trueSpendPaise, 25_000)
        XCTAssertNil(viewModel.state.periodChange) // Previous week had ₹0
    }

    func testRecentActivityCapsAtFiveAndShowsUserShareForSharedBills() {
        let cal = gregorianUTC
        let baseDate = makeDate(year: 2026, month: 4, day: 10)

        var expenses: [ExpenseSnapshot] = []
        for day in 1...5 {
            expenses.append(
                ExpenseSnapshot(
                    title: "Personal \(day)",
                    amountPaise: Int64(day * 10_000),
                    category: .shopping,
                    expenseType: .personal,
                    date: makeDate(year: 2026, month: 4, day: day)
                )
            )
        }
        let newestSharedByFriend = ExpenseSnapshot(
            title: "Friend Paid Dinner",
            amountPaise: 90_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: baseDate,
            paidByUser: false,
            paidByFriendID: friendA,
            splits: [
                ExpenseSplitSnapshot(participantIsUser: true, sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendA, participantDisplayName: "Aarav", sharePaise: 30_000),
                ExpenseSplitSnapshot(participantIsUser: false, friendID: friendB, participantDisplayName: "Neha", sharePaise: 30_000)
            ]
        )
        expenses.append(newestSharedByFriend)

        let viewModel = HomeViewModel(referenceDate: baseDate, calendar: cal)
        viewModel.apply(expenses: expenses, settlements: [], budgets: [], asOf: baseDate)

        XCTAssertEqual(viewModel.state.recentExpenses.count, 5)
        XCTAssertEqual(viewModel.state.recentExpenses.first?.title, "Friend Paid Dinner")
        XCTAssertEqual(viewModel.state.recentExpenses.first?.userSpendingPaise, 30_000)
        XCTAssertEqual(viewModel.state.recentExpenses.first?.totalBillPaise, 90_000)
        XCTAssertEqual(viewModel.state.recentExpenses.first?.paidByUser, false)
    }

    func testSwiftDataRefreshIntegration() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Expense.self,
            ExpenseSplit.self,
            Friend.self,
            FriendGroup.self,
            Settlement.self,
            Budget.self,
            PaymentReminder.self,
            configurations: config
        )
        let context = ModelContext(container)

        let refDate = makeDate(year: 2026, month: 4, day: 12)
        let aarav = Friend(name: "Aarav", isDemoProfile: false)
        context.insert(aarav)

        let dinner = Expense(
            title: "Flatmate Dinner",
            amountPaise: 120_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: refDate,
            paidByUser: true
        )
        let userSplit = ExpenseSplit(
            expense: dinner,
            participantIsUser: true,
            participantDisplayName: "You",
            sharePaise: 60_000
        )
        let friendSplit = ExpenseSplit(
            expense: dinner,
            participantIsUser: false,
            friend: aarav,
            participantDisplayName: "Aarav",
            sharePaise: 60_000
        )
        dinner.splits = [userSplit, friendSplit]
        context.insert(dinner)

        let budget = Budget(period: .monthly, category: nil, limitPaise: 100_000, isActive: true)
        context.insert(budget)

        try context.save()

        let viewModel = HomeViewModel(selectedPeriod: .month, referenceDate: refDate, calendar: gregorianUTC)
        viewModel.refresh(using: context, asOf: refDate)

        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.state.trueSpendSummary.trueSpendPaise, 60_000)
        XCTAssertEqual(viewModel.state.trueSpendSummary.cashPaidByUserPaise, 120_000)
        XCTAssertEqual(viewModel.state.trueSpendSummary.totalReceivablesPaise, 60_000)
        XCTAssertEqual(viewModel.state.featuredBudget?.spentPaise, 60_000)
        XCTAssertEqual(viewModel.state.featuredBudget?.remainingPaise, 40_000)
        XCTAssertEqual(viewModel.state.featuredBudget?.status, .healthy)
        XCTAssertEqual(viewModel.state.recentExpenses.count, 1)
    }

    func testInvalidExpenseSetsErrorMessageWithoutCrashing() {
        let refDate = makeDate(year: 2026, month: 4, day: 12)
        let invalid = ExpenseSnapshot(
            title: "Corrupted Dual Payer",
            amountPaise: 50_000,
            expenseType: .personal,
            date: refDate,
            paidByUser: true,
            paidByFriendID: friendA
        )

        let viewModel = HomeViewModel(referenceDate: refDate, calendar: gregorianUTC)
        viewModel.apply(expenses: [invalid], settlements: [], budgets: [], asOf: refDate)

        XCTAssertNotNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.state.trueSpendSummary.trueSpendPaise, 0)
    }

    func testMonthSelectorDoesNotSubstituteCategoryOrWeeklyBudget() {
        let refDate = makeDate(year: 2026, month: 4, day: 12)
        let foodCategoryBudget = BudgetSnapshot(period: .monthly, category: .foodAndDining, limitPaise: 40_000, isActive: true)
        let weeklyOverallBudget = BudgetSnapshot(period: .weekly, category: nil, limitPaise: 25_000, isActive: true)

        let viewModel = HomeViewModel(selectedPeriod: .month, referenceDate: refDate, calendar: gregorianUTC)
        viewModel.apply(
            expenses: [],
            settlements: [],
            budgets: [foodCategoryBudget, weeklyOverallBudget],
            asOf: refDate
        )

        XCTAssertNil(viewModel.state.featuredBudget)
        XCTAssertTrue(viewModel.state.hasAnyBudgets)
    }

    func testWeekSelectorDoesNotSubstituteMonthlyOrCategoryBudget() {
        let refDate = makeDate(year: 2026, month: 4, day: 12)
        let monthlyOverallBudget = BudgetSnapshot(period: .monthly, category: nil, limitPaise: 100_000, isActive: true)
        let weeklyCategoryBudget = BudgetSnapshot(period: .weekly, category: .transport, limitPaise: 15_000, isActive: true)

        let viewModel = HomeViewModel(selectedPeriod: .week, referenceDate: refDate, calendar: gregorianUTC)
        viewModel.apply(
            expenses: [],
            settlements: [],
            budgets: [monthlyOverallBudget, weeklyCategoryBudget],
            asOf: refDate
        )

        XCTAssertNil(viewModel.state.featuredBudget)
        XCTAssertTrue(viewModel.state.hasAnyBudgets)

        // Switching to Month picks the monthly overall budget, never the category budget.
        viewModel.selectPeriod(.month, asOf: refDate)
        XCTAssertEqual(viewModel.state.featuredBudget?.budgetID, monthlyOverallBudget.id)
        XCTAssertNil(viewModel.state.featuredBudget?.category)
    }

    func testSelectorMatchesExactPeriodOverallBudgetAndIgnoresInactive() {
        let refDate = makeDate(year: 2026, month: 4, day: 12)
        let inactiveMonthly = BudgetSnapshot(period: .monthly, category: nil, limitPaise: 90_000, isActive: false)
        let categoryMonthly = BudgetSnapshot(period: .monthly, category: .foodAndDining, limitPaise: 30_000, isActive: true)
        let activeMonthly = BudgetSnapshot(period: .monthly, category: nil, limitPaise: 120_000, isActive: true)
        let activeWeekly = BudgetSnapshot(period: .weekly, category: nil, limitPaise: 35_000, isActive: true)

        let viewModel = HomeViewModel(selectedPeriod: .month, referenceDate: refDate, calendar: gregorianUTC)
        viewModel.apply(
            expenses: [],
            settlements: [],
            budgets: [inactiveMonthly, categoryMonthly, activeMonthly, activeWeekly],
            asOf: refDate
        )

        XCTAssertEqual(viewModel.state.featuredBudget?.budgetID, activeMonthly.id)

        viewModel.selectPeriod(.week, asOf: refDate)
        XCTAssertEqual(viewModel.state.featuredBudget?.budgetID, activeWeekly.id)
    }
}
