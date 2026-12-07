import XCTest
import SwiftData
@testable import Pocket

@MainActor
final class CSVExportTests: XCTestCase {

    private var gregorianUTC: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int = 10) -> Date {
        gregorianUTC.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testRFC4180EscapingHandlesCommasQuotesAndNewlines() {
        XCTAssertEqual(PocketCSVExporter.escapeField("Coffee"), "Coffee")
        XCTAssertEqual(PocketCSVExporter.escapeField("Rent, May"), "\"Rent, May\"")
        XCTAssertEqual(PocketCSVExporter.escapeField("Chef's \"Special\""), "\"Chef's \"\"Special\"\"\"")
        XCTAssertEqual(PocketCSVExporter.escapeField("Line 1\nLine 2"), "\"Line 1\nLine 2\"")
        XCTAssertEqual(PocketCSVExporter.escapeField("CR\rLF"), "\"CR\rLF\"")
    }

    func testEmptyDatasetsProduceValidHeaderRowsAndZeroRowCounts() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)

        for dataset in PocketCSVExportDataset.allCases {
            let result = try PocketCSVExporter.exportDataset(dataset, from: context)
            XCTAssertEqual(result.rowCount, 0)
            XCTAssertFalse(result.csvContent.isEmpty)
            XCTAssertFalse(result.csvContent.contains("\n"), "Empty dataset export should contain header row only")
        }
    }

    func testExpensesCSVExportsFullBillAndTrueSpendUserShareInPaiseAndINR() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)

        let friend = Friend(name: "Aarav", handleNote: "aarav@upi", avatarTint: .blue)
        let group = FriendGroup(name: "Goa Trip, 2026", symbolName: PocketIcons.Navigation.groups)
        group.members = [friend]

        let personal = Expense(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            title: "Morning \"Filter\" Coffee",
            amountPaise: 18_550,
            category: .foodAndDining,
            expenseType: .personal,
            date: makeDate(year: 2026, month: 5, day: 12),
            paymentMethod: .upi,
            notes: "Café stop,\nreceipt #42",
            paidByUser: true
        )

        let sharedByUser = Expense(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            title: "Hotel Dinner",
            amountPaise: 120_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: makeDate(year: 2026, month: 5, day: 13),
            paymentMethod: .card,
            paidByUser: true,
            group: group
        )
        let userSplit1 = ExpenseSplit(
            expense: sharedByUser,
            participantIsUser: true,
            participantDisplayName: "You",
            sharePaise: 40_000
        )
        let friendSplit1 = ExpenseSplit(
            expense: sharedByUser,
            participantIsUser: false,
            friend: friend,
            participantDisplayName: "Aarav",
            sharePaise: 80_000
        )
        sharedByUser.splits = [userSplit1, friendSplit1]

        let sharedByFriend = Expense(
            id: UUID(uuidString: "33333333-3333-3333-3333-333333333333")!,
            title: "Cab to Airport",
            amountPaise: 90_000,
            category: .transport,
            expenseType: .shared,
            date: makeDate(year: 2026, month: 5, day: 14),
            paymentMethod: .cash,
            paidByUser: false,
            paidByFriend: friend,
            group: group
        )
        let userSplit2 = ExpenseSplit(
            expense: sharedByFriend,
            participantIsUser: true,
            participantDisplayName: "You",
            sharePaise: 45_000
        )
        let friendSplit2 = ExpenseSplit(
            expense: sharedByFriend,
            participantIsUser: false,
            friend: friend,
            participantDisplayName: "Aarav",
            sharePaise: 45_000
        )
        sharedByFriend.splits = [userSplit2, friendSplit2]

        context.insert(friend)
        context.insert(group)
        context.insert(personal)
        context.insert(userSplit1)
        context.insert(friendSplit1)
        context.insert(sharedByUser)
        context.insert(userSplit2)
        context.insert(friendSplit2)
        context.insert(sharedByFriend)
        try context.save()

        let result = try PocketCSVExporter.exportDataset(.expenses, from: context)
        XCTAssertEqual(result.rowCount, 3)

        // Check header columns
        XCTAssertTrue(result.csvContent.hasPrefix(PocketCSVExporter.expenseHeaders.joined(separator: ",")))
        // Personal bill: ₹185.50 (18550 paise) in both bill and user share columns, with escaped quotes & comma/newline notes
        XCTAssertTrue(result.csvContent.contains("\"Morning \"\"Filter\"\" Coffee\""))
        XCTAssertTrue(result.csvContent.contains(",INR,185.50,18550,185.50,18550,You,"))
        XCTAssertTrue(result.csvContent.contains("\"Café stop,\nreceipt #42\""))

        // Shared bill paid by user: bill ₹1200.00 (120000 paise), user TrueSpend share ₹400.00 (40000 paise)
        XCTAssertTrue(result.csvContent.contains(",INR,1200.00,120000,400.00,40000,You,\"Goa Trip, 2026\","))

        // Shared bill paid by friend: bill ₹900.00 (90000 paise), user TrueSpend share ₹450.00 (45000 paise)
        XCTAssertTrue(result.csvContent.contains(",INR,900.00,90000,450.00,45000,Aarav,\"Goa Trip, 2026\","))
    }

    func testBudgetsFriendsGroupsSettlementsAndRemindersExports() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)

        let friend = Friend(name: "Meera", handleNote: "meera@okicici", avatarTint: .purple)
        let group = FriendGroup(name: "Flatmates", symbolName: PocketIcons.Navigation.groups)
        group.members = [friend]

        let expense = Expense(
            title: "WiFi Fiber",
            amountPaise: 149_900,
            category: .rentAndUtilities,
            expenseType: .shared,
            date: makeDate(year: 2026, month: 5, day: 10)
        )
        let budget = Budget(period: .monthly, category: .foodAndDining, limitPaise: 850_000, isActive: true)
        let settlement = Settlement(
            amountPaise: 50_000,
            direction: .friendPaidUser,
            status: .settled,
            date: makeDate(year: 2026, month: 5, day: 11),
            note: "Settled via UPI",
            friend: friend,
            group: group,
            relatedExpense: expense
        )
        let reminder = PaymentReminder(
            title: "Collect WiFi share",
            amountPaise: 74_950,
            scheduledDate: makeDate(year: 2026, month: 5, day: 18),
            repeatRule: .none,
            status: .scheduled,
            friend: friend,
            group: group,
            relatedExpense: expense
        )

        context.insert(friend)
        context.insert(group)
        context.insert(expense)
        context.insert(budget)
        context.insert(settlement)
        context.insert(reminder)
        try context.save()

        let budgetsCSV = try PocketCSVExporter.exportDataset(.budgets, from: context)
        XCTAssertEqual(budgetsCSV.rowCount, 1)
        XCTAssertTrue(budgetsCSV.csvContent.contains(",Monthly,Category,Food & Dining,INR,8500.00,850000,true,"))

        let networkCSV = try PocketCSVExporter.exportDataset(.friendsAndGroups, from: context)
        XCTAssertEqual(networkCSV.rowCount, 2)
        XCTAssertTrue(networkCSV.csvContent.contains("Friend,\(friend.id.uuidString),Meera,meera@okicici,"))
        XCTAssertTrue(networkCSV.csvContent.contains("Group,\(group.id.uuidString),Flatmates,2 participants,"))

        let settlementsCSV = try PocketCSVExporter.exportDataset(.settlements, from: context)
        XCTAssertEqual(settlementsCSV.rowCount, 1)
        XCTAssertTrue(settlementsCSV.csvContent.contains(",Friend paid you,Settled,INR,500.00,50000,Meera,Flatmates,WiFi Fiber,Settled via UPI,"))

        let remindersCSV = try PocketCSVExporter.exportDataset(
            .paymentReminders,
            from: context,
            reminderNotesByID: [reminder.id: "Split 50/50"]
        )
        XCTAssertEqual(remindersCSV.rowCount, 1)
        XCTAssertTrue(remindersCSV.csvContent.contains(",Collect WiFi share,Scheduled,"))
        XCTAssertTrue(remindersCSV.csvContent.contains(",INR,749.50,74950,Meera,Flatmates,WiFi Fiber,Split 50/50,"))

        // Verify FileDocument encoding roundtrip produces identical UTF-8 output
        let document = PocketCSVFileDocument(content: remindersCSV.csvContent)
        let wrapper = try document.fileWrapper(configuration: .init(existingFile: nil))
        let decoded = wrapper.regularFileContents.flatMap { String(data: $0, encoding: .utf8) }
        XCTAssertEqual(decoded, remindersCSV.csvContent)
    }

    func testLocalTransactionDatesExportWithoutTimezoneShiftAcrossNonUTCCalendars() throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)

        var istCalendar = Calendar(identifier: .gregorian)
        let istTimeZone = TimeZone(identifier: "Asia/Kolkata") ?? TimeZone(secondsFromGMT: 19_800)!
        istCalendar.timeZone = istTimeZone

        // Midnight local IST (2026-05-12 00:00:00 +05:30) equals 2026-05-11 18:30:00 UTC.
        // Date-only ledger dates MUST preserve 2026-05-12 without shifting back to May 11.
        let istMidnight = istCalendar.date(from: DateComponents(year: 2026, month: 5, day: 12, hour: 0, minute: 0))!
        let istNightTimestamp = istCalendar.date(from: DateComponents(year: 2026, month: 5, day: 12, hour: 23, minute: 15))!

        let friend = Friend(name: "Kabir", avatarTint: .teal)
        let expense = Expense(
            title: "Late Night Metro",
            amountPaise: 5_000,
            category: .transport,
            date: istMidnight,
            paidByUser: true,
            createdAt: istNightTimestamp
        )
        let settlement = Settlement(
            amountPaise: 5_000,
            direction: .friendPaidUser,
            status: .settled,
            date: istMidnight,
            settledAt: istNightTimestamp,
            friend: friend,
            createdAt: istNightTimestamp
        )

        context.insert(friend)
        context.insert(expense)
        context.insert(settlement)
        try context.save()

        let expensesCSV = try PocketCSVExporter.exportDataset(.expenses, from: context, calendar: istCalendar)
        XCTAssertTrue(expensesCSV.csvContent.contains(",Personal,2026-05-12,UPI,INR,50.00,5000,50.00,5000,"))
        XCTAssertFalse(expensesCSV.csvContent.contains("2026-05-11"))
        XCTAssertTrue(expensesCSV.csvContent.contains("2026-05-12T23:15:00"))

        let settlementsCSV = try PocketCSVExporter.exportDataset(.settlements, from: context, calendar: istCalendar)
        XCTAssertTrue(settlementsCSV.csvContent.contains("\(settlement.id.uuidString),2026-05-12,Friend paid you,Settled,"))
        XCTAssertFalse(settlementsCSV.csvContent.contains("2026-05-11"))
    }

    func testVoidedArchivedLargeInt64UnicodeAndFileExporterCancellationHandling() async throws {
        let container = try PocketModelContainer.makeInMemory()
        let context = ModelContext(container)

        let friend = Friend(name: "Ananya 🌸", avatarTint: .green)
        let demoGroup = FriendGroup(name: "Demo Squad ₹", symbolName: PocketIcons.Navigation.groups, isDemoGroup: true)
        demoGroup.members = [friend]

        let voidedExpense = Expense(
            title: "Voided ₹100 Bill",
            amountPaise: 10_000,
            category: .other,
            expenseType: .personal,
            date: makeDate(year: 2026, month: 5, day: 15),
            notes: "Cancelled order",
            isVoided: true,
            isArchived: false
        )
        let archivedShared = Expense(
            title: "Archived Hostel Mess, चाय & Dinner",
            amountPaise: 12_000,
            category: .foodAndDining,
            expenseType: .shared,
            date: makeDate(year: 2026, month: 5, day: 16),
            isVoided: false,
            isArchived: true
        )
        let archUserSplit = ExpenseSplit(
            expense: archivedShared,
            participantIsUser: true,
            participantDisplayName: "You",
            sharePaise: 4_000
        )
        let archFriendSplit = ExpenseSplit(
            expense: archivedShared,
            participantIsUser: false,
            friend: friend,
            participantDisplayName: "Ananya 🌸",
            sharePaise: 8_000
        )
        archivedShared.splits = [archUserSplit, archFriendSplit]

        context.insert(friend)
        context.insert(demoGroup)
        context.insert(voidedExpense)
        context.insert(archUserSplit)
        context.insert(archFriendSplit)
        context.insert(archivedShared)
        try context.save()

        let expensesCSV = try PocketCSVExporter.exportDataset(.expenses, from: context, calendar: gregorianUTC)
        XCTAssertTrue(expensesCSV.csvContent.contains(",Cancelled order,true,false,"))
        XCTAssertTrue(expensesCSV.csvContent.contains("\"Archived Hostel Mess, चाय & Dinner\""))
        XCTAssertTrue(expensesCSV.csvContent.contains(",INR,120.00,12000,40.00,4000,"))
        XCTAssertTrue(expensesCSV.csvContent.contains(",false,true,"))

        let networkCSV = try PocketCSVExporter.exportDataset(.friendsAndGroups, from: context, calendar: gregorianUTC)
        XCTAssertTrue(networkCSV.csvContent.contains("Group,\(demoGroup.id.uuidString),Demo Squad ₹,2 participants,\(PocketIcons.Navigation.groups),Ananya 🌸,false,true,"))

        // Negative & extreme Int64 precision safety
        XCTAssertEqual(PocketCSVExporter.formatPaiseAsINRDecimal(-125_05), "-125.05")
        XCTAssertEqual(PocketCSVExporter.formatPaiseAsINRDecimal(Int64.max), "92233720368547758.07")
        XCTAssertEqual(PocketCSVExporter.formatPaiseAsINRDecimal(Int64.min), "-92233720368547758.08")

        // File exporter completion states: user cancellation is silent; real error sets errorMessage
        let suite = "pocket.tests.csv.vm.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let settingsVM = SettingsViewModel(preferences: PocketPreferencesStore(userDefaults: defaults))
        await settingsVM.prepareCSVExport(for: .expenses, from: context)
        XCTAssertTrue(settingsVM.isPresentingFileExporter)
        XCTAssertEqual(settingsVM.activeExportRowCount, 2)

        settingsVM.handleFileExporterCompletion(.failure(CancellationError()))
        XCTAssertFalse(settingsVM.isPresentingFileExporter)
        XCTAssertNil(settingsVM.errorMessage)

        settingsVM.handleFileExporterCompletion(.failure(NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)))
        XCTAssertNil(settingsVM.errorMessage)

        settingsVM.handleFileExporterCompletion(.failure(NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))))
        XCTAssertNotNil(settingsVM.errorMessage)

        let exportURL = FileManager.default.temporaryDirectory.appendingPathComponent("pocket-test.csv")
        settingsVM.handleFileExporterCompletion(.success(exportURL))
        XCTAssertNil(settingsVM.errorMessage)
        XCTAssertEqual(settingsVM.lastStatusMessage, "Exported Expenses CSV (2 records).")
    }
}
