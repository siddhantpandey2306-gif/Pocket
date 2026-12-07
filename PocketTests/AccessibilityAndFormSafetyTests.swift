import XCTest
@testable import Pocket

final class AccessibilityAndFormSafetyTests: XCTestCase {

    // MARK: - PocketFormDirtyState

    private struct SampleFormSnapshot: Equatable {
        var title: String
        var amountText: String
        var note: String
    }

    func testFormDirtyStateTracksCreationEditsAndSaveReset() {
        let initial = SampleFormSnapshot(title: "", amountText: "", note: "")
        var tracker = PocketFormDirtyState(baseline: initial)

        XCTAssertFalse(tracker.isDirty)

        tracker.update(SampleFormSnapshot(title: "Metro Pass", amountText: "", note: ""))
        XCTAssertTrue(tracker.isDirty)

        // Reverting back to baseline returns to clean state.
        tracker.update(initial)
        XCTAssertFalse(tracker.isDirty)

        tracker.update(SampleFormSnapshot(title: "Metro Pass", amountText: "150.00", note: "Card recharge"))
        XCTAssertTrue(tracker.isDirty)

        tracker.markSaved()
        XCTAssertFalse(tracker.isDirty)
    }

    func testFormDirtyStateResetBaselineAfterAsyncEditLoadRemainsClean() {
        var tracker = PocketFormDirtyState(
            baseline: SampleFormSnapshot(title: "", amountText: "", note: "")
        )
        let loadedRecord = SampleFormSnapshot(
            title: "Internet Bill",
            amountText: "799.00",
            note: "Monthly fiber"
        )

        tracker.resetBaseline(to: loadedRecord)
        XCTAssertFalse(tracker.isDirty)

        tracker.update(SampleFormSnapshot(title: "Internet Bill", amountText: "899.00", note: "Monthly fiber"))
        XCTAssertTrue(tracker.isDirty)

        tracker.update(loadedRecord)
        XCTAssertFalse(tracker.isDirty)
    }

    // MARK: - Safe Int64.min Formatting & Spoken Helpers

    func testCurrencyFormatterMagnitudeHandlesNegativeAndInt64MinSafely() {
        XCTAssertEqual(CurrencyFormatter.formatMagnitude(-12550), "₹125.50")
        XCTAssertEqual(CurrencyFormatter.formatMagnitude(-25000, trimZeroPaise: true), "₹250")
        XCTAssertEqual(CurrencyFormatter.formatMagnitude(50000, showPlusSign: true), "+₹500.00")

        let intMinFormatted = CurrencyFormatter.formatMagnitude(Int64.min)
        XCTAssertTrue(intMinFormatted.hasPrefix("₹"))
        XCTAssertTrue(intMinFormatted.hasSuffix(".08"))

        XCTAssertEqual(CurrencyFormatter.clampedAbsolutePaise(-12550), 12550)
        XCTAssertEqual(CurrencyFormatter.clampedAbsolutePaise(12550), 12550)
        XCTAssertEqual(CurrencyFormatter.clampedAbsolutePaise(0), 0)
        XCTAssertEqual(CurrencyFormatter.clampedAbsolutePaise(Int64.min), Int64.max)
    }

    func testEditableDecimalStringPreservesExactPaiseWithoutNegationTrap() {
        XCTAssertEqual(CurrencyFormatter.editableDecimalString(from: 25000, trimZeroPaise: true), "250")
        XCTAssertEqual(CurrencyFormatter.editableDecimalString(from: 25000, trimZeroPaise: false), "250.00")
        XCTAssertEqual(CurrencyFormatter.editableDecimalString(from: 12505), "125.05")
        XCTAssertEqual(CurrencyFormatter.editableDecimalString(from: -12550), "125.50")

        let minDecimal = CurrencyFormatter.editableDecimalString(from: Int64.min)
        XCTAssertEqual(minDecimal, "92233720368547758.08")
    }

    func testSpokenMagnitudeAndAccessibilitySummariesHandleBoundaries() {
        XCTAssertEqual(CurrencyFormatter.formatSpokenMagnitude(0), "0 rupees")
        XCTAssertEqual(CurrencyFormatter.formatSpokenMagnitude(-12550), "125 rupees and 50 paise")

        let spokenMin = CurrencyFormatter.formatSpokenMagnitude(Int64.min)
        XCTAssertTrue(spokenMin.contains("rupees"))
        XCTAssertTrue(spokenMin.hasSuffix("8 paise"))

        XCTAssertEqual(
            PocketAccessibility.spokenBalance(friendName: "Aarav", netPaise: 50000),
            "Aarav owes you 500 rupees"
        )
        XCTAssertEqual(
            PocketAccessibility.spokenBalance(friendName: "Aarav", netPaise: -50000),
            "You owe Aarav 500 rupees"
        )
        XCTAssertTrue(
            PocketAccessibility.spokenBalance(friendName: "Aarav", netPaise: Int64.min)
                .hasPrefix("You owe Aarav ")
        )

        XCTAssertEqual(
            PocketAccessibility.spokenBudgetSummary(title: "Food", usedPaise: 50000, limitPaise: 40000),
            "Food: 500 rupees spent of 400 rupees budget, over by 100 rupees"
        )
    }

    // MARK: - Accessibility Identifiers

    func testAccessibilityIdentifiersAreNonEmptyAndUnique() {
        let identifiers = [
            PocketAccessibilityID.tabHome,
            PocketAccessibilityID.tabExpenses,
            PocketAccessibilityID.tabGroups,
            PocketAccessibilityID.tabBudgets,
            PocketAccessibilityID.actionAddExpense,
            PocketAccessibilityID.actionAddBudget,
            PocketAccessibilityID.actionAddFriend,
            PocketAccessibilityID.actionAddGroup,
            PocketAccessibilityID.actionAddSharedExpense,
            PocketAccessibilityID.actionRecordSettlement,
            PocketAccessibilityID.actionAddReminder,
            PocketAccessibilityID.actionOpenReminders,
            PocketAccessibilityID.actionOpenInsights,
            PocketAccessibilityID.actionOpenTrueSpend,
            PocketAccessibilityID.actionOpenGroups,
            PocketAccessibilityID.actionOpenBudgets,
            PocketAccessibilityID.actionOpenFriends,
            PocketAccessibilityID.fieldExpensesSearch,
            PocketAccessibilityID.pickerHomePeriod,
            PocketAccessibilityID.pickerExpensesPeriod,
            PocketAccessibilityID.pickerBudgetsPeriod,
            PocketAccessibilityID.pickerTrueSpendPeriod,
            PocketAccessibilityID.pickerInsightsPeriod,
            PocketAccessibilityID.cardSpendingOverview,
            PocketAccessibilityID.cardTrueSpendBreakdown,
            PocketAccessibilityID.cardBudgetSnapshot,
            PocketAccessibilityID.cardFriendsBalance,
            PocketAccessibilityID.cardSafeToSpend,
            PocketAccessibilityID.cardSpendingChart,
            PocketAccessibilityID.cardRemindersSummary,
            PocketAccessibilityID.formTitleField,
            PocketAccessibilityID.formAmountField,
            PocketAccessibilityID.formSaveButton,
            PocketAccessibilityID.formCancelButton,
            PocketAccessibilityID.formKeyboardDone,
            PocketAccessibilityID.dialogDiscardChanges
        ]

        XCTAssertTrue(identifiers.allSatisfy { !$0.isEmpty })
        XCTAssertEqual(Set(identifiers).count, identifiers.count)
    }

    // MARK: - Chart Point Accessibility

    func testChartTrendPointAccessibilityValueHandlesComparisonsAndUnavailableDates() {
        let matchedPoint = SpendingTrendPoint(
            id: "d30",
            label: "30 May",
            date: Date(timeIntervalSince1970: 1_780_099_200),
            rangeEndDate: Date(timeIntervalSince1970: 1_780_185_599),
            dayCount: 1,
            isPartialInterval: false,
            intervalDescription: "30 May",
            previousIntervalDescription: "30 Apr",
            currentTrueSpendPaise: 55_000,
            previousTrueSpendPaise: 40_000,
            transactionCount: 2
        )

        let unmatchedPoint = SpendingTrendPoint(
            id: "d31",
            label: "31 May",
            date: Date(timeIntervalSince1970: 1_780_185_600),
            rangeEndDate: Date(timeIntervalSince1970: 1_780_271_999),
            dayCount: 1,
            isPartialInterval: false,
            intervalDescription: "31 May",
            previousIntervalDescription: nil,
            currentTrueSpendPaise: 25_000,
            previousTrueSpendPaise: nil,
            transactionCount: 1
        )

        let emptyPriorIntervalPoint = SpendingTrendPoint(
            id: "w1",
            label: "1–7 Jun",
            date: Date(timeIntervalSince1970: 1_780_272_000),
            rangeEndDate: Date(timeIntervalSince1970: 1_780_876_799),
            dayCount: 7,
            isPartialInterval: false,
            intervalDescription: "1 Jun–7 Jun",
            previousIntervalDescription: "",
            currentTrueSpendPaise: 30_000,
            previousTrueSpendPaise: 20_000,
            transactionCount: 3
        )

        let matchedSpoken = InsightsView.trendPointAccessibilityValue(
            matchedPoint,
            canComparePrevious: true,
            showPreviousOverlay: true
        )
        XCTAssertEqual(matchedSpoken, "550 rupees, prior 30 Apr: 400 rupees")

        let emptyLabelSpoken = InsightsView.trendPointAccessibilityValue(
            emptyPriorIntervalPoint,
            canComparePrevious: true,
            showPreviousOverlay: true
        )
        XCTAssertEqual(emptyLabelSpoken, "300 rupees, prior period: 200 rupees")

        let unmatchedSpoken = InsightsView.trendPointAccessibilityValue(
            unmatchedPoint,
            canComparePrevious: true,
            showPreviousOverlay: true
        )
        XCTAssertTrue(unmatchedSpoken.contains("250 rupees"))
        XCTAssertTrue(unmatchedSpoken.contains("unavailable"))
        XCTAssertFalse(unmatchedSpoken.contains("0 rupees"))

        let hiddenOverlaySpoken = InsightsView.trendPointAccessibilityValue(
            unmatchedPoint,
            canComparePrevious: true,
            showPreviousOverlay: false
        )
        XCTAssertEqual(hiddenOverlaySpoken, "250 rupees")
    }
}
