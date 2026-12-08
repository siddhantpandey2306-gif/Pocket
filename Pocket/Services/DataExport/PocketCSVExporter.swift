import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// User-selectable datasets available for local CSV export.
public enum PocketCSVExportDataset: String, CaseIterable, Identifiable, Sendable {
    case expenses
    case budgets
    case friendsAndGroups
    case settlements
    case paymentReminders

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .expenses: return "Expenses"
        case .budgets: return "Budgets"
        case .friendsAndGroups: return "Friends & Groups"
        case .settlements: return "Settlements"
        case .paymentReminders: return "Payment Reminders"
        }
    }

    public var subtitle: String {
        switch self {
        case .expenses:
            return "Personal and shared bills showing both full bill total and your TrueSpend share"
        case .budgets:
            return "Weekly and monthly spending limits in integer paise and INR"
        case .friendsAndGroups:
            return "Local friends, groups, and group memberships"
        case .settlements:
            return "Pending, settled, and cancelled balance adjustments"
        case .paymentReminders:
            return "Scheduled, completed, and cancelled local reminders"
        }
    }

    public var symbolName: String {
        switch self {
        case .expenses: return PocketIcons.Navigation.activity
        case .budgets: return PocketIcons.Navigation.budget
        case .friendsAndGroups: return PocketIcons.Navigation.groups
        case .settlements: return PocketIcons.Status.settled
        case .paymentReminders: return PocketIcons.Status.reminder
        }
    }

    public var defaultFilename: String {
        let base: String
        switch self {
        case .expenses: base = "Pocket-Expenses"
        case .budgets: base = "Pocket-Budgets"
        case .friendsAndGroups: base = "Pocket-Friends-And-Groups"
        case .settlements: base = "Pocket-Settlements"
        case .paymentReminders: base = "Pocket-Payment-Reminders"
        }
        return base
    }
}

/// Result returned when generating a CSV export from SwiftData.
public struct PocketCSVExportResult: Equatable, Sendable {
    public let dataset: PocketCSVExportDataset
    public let rowCount: Int
    public let csvContent: String
    public let suggestedFilename: String
}

/// Native SwiftUI `FileDocument` for exporting UTF-8 CSV data via `.fileExporter`.
public struct PocketCSVFileDocument: FileDocument, Sendable {
    public static var readableContentTypes: [UTType] { [.commaSeparatedText] }

    public let content: String

    public init(content: String) {
        self.content = content
    }

    public init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.content = text
    }

    /// Produces a regular-file `FileWrapper` containing the UTF-8 encoded CSV payload.
    public func encodedFileWrapper() -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(content.utf8))
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        encodedFileWrapper()
    }
}

/// Pure, integer-paise CSV exporter generating RFC 4180 compliant exports from user-owned local data.
public enum PocketCSVExporter {
    public static let expenseHeaders: [String] = [
        "id",
        "title",
        "category",
        "expense_type",
        "date",
        "payment_method",
        "currency",
        "bill_amount_inr",
        "bill_amount_paise",
        "user_share_inr",
        "user_share_paise",
        "paid_by",
        "group_name",
        "notes",
        "is_voided",
        "is_archived",
        "created_at"
    ]

    public static let budgetHeaders: [String] = [
        "id",
        "period",
        "scope",
        "category",
        "currency",
        "limit_inr",
        "limit_paise",
        "is_active",
        "created_at",
        "updated_at"
    ]

    public static let friendsAndGroupsHeaders: [String] = [
        "record_type",
        "id",
        "name",
        "details",
        "avatar_or_symbol",
        "member_names",
        "is_archived",
        "is_demo_profile",
        "created_at"
    ]

    public static let settlementHeaders: [String] = [
        "id",
        "date",
        "direction",
        "status",
        "currency",
        "amount_inr",
        "amount_paise",
        "friend_name",
        "group_name",
        "related_expense_title",
        "note",
        "settled_at",
        "created_at"
    ]

    public static let reminderHeaders: [String] = [
        "id",
        "title",
        "status",
        "scheduled_date",
        "repeat_rule",
        "currency",
        "amount_inr",
        "amount_paise",
        "friend_name",
        "group_name",
        "related_expense_title",
        "note",
        "created_at",
        "updated_at"
    ]

    // MARK: - RFC 4180 Escaping & Formatting

    /// Escapes a CSV cell according to RFC 4180 (quotes fields with `,`, `"`, `\n`, or `\r` and doubles quotes).
    public static func escapeField(_ value: String) -> String {
        let needsQuoting = value.contains(",")
            || value.contains("\"")
            || value.contains("\n")
            || value.contains("\r")
        guard needsQuoting else {
            return value
        }
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    public static func formatRow(_ fields: [String]) -> String {
        fields.map(escapeField).joined(separator: ",")
    }

    public static func formatISO8601(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    /// Formats date-only ledger dates (`Expense.date`, `Settlement.date`) in the active calendar's
    /// timezone as `yyyy-MM-dd` so local midnight selections never shift across calendar days.
    public static func formatLocalCalendarDate(_ date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 0
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func formatPaiseAsINRDecimal(_ paise: Int64) -> String {
        let sign = paise < 0 ? "-" : ""
        return "\(sign)\(CurrencyFormatter.editableDecimalString(from: paise, trimZeroPaise: false))"
    }

    // MARK: - SwiftData Fetch & Export

    @MainActor
    public static func exportDataset(
        _ dataset: PocketCSVExportDataset,
        from modelContext: ModelContext,
        calendar: Calendar = .current,
        reminderNotesByID: [UUID: String] = [:]
    ) throws -> PocketCSVExportResult {
        switch dataset {
        case .expenses:
            let expenses = try modelContext.fetch(
                FetchDescriptor<Expense>(sortBy: [SortDescriptor(\Expense.date, order: .reverse)])
            )
            let csv = exportExpensesCSV(expenses, calendar: calendar)
            return PocketCSVExportResult(
                dataset: dataset,
                rowCount: expenses.count,
                csvContent: csv,
                suggestedFilename: dataset.defaultFilename
            )

        case .budgets:
            let budgets = try modelContext.fetch(
                FetchDescriptor<Budget>(sortBy: [SortDescriptor(\Budget.createdAt, order: .forward)])
            )
            let csv = exportBudgetsCSV(budgets, calendar: calendar)
            return PocketCSVExportResult(
                dataset: dataset,
                rowCount: budgets.count,
                csvContent: csv,
                suggestedFilename: dataset.defaultFilename
            )

        case .friendsAndGroups:
            let friends = try modelContext.fetch(
                FetchDescriptor<Friend>(sortBy: [SortDescriptor(\Friend.name, order: .forward)])
            )
            let groups = try modelContext.fetch(
                FetchDescriptor<FriendGroup>(sortBy: [SortDescriptor(\FriendGroup.name, order: .forward)])
            )
            let csv = exportFriendsAndGroupsCSV(friends: friends, groups: groups, calendar: calendar)
            return PocketCSVExportResult(
                dataset: dataset,
                rowCount: friends.count + groups.count,
                csvContent: csv,
                suggestedFilename: dataset.defaultFilename
            )

        case .settlements:
            let settlements = try modelContext.fetch(
                FetchDescriptor<Settlement>(sortBy: [SortDescriptor(\Settlement.date, order: .reverse)])
            )
            let csv = exportSettlementsCSV(settlements, calendar: calendar)
            return PocketCSVExportResult(
                dataset: dataset,
                rowCount: settlements.count,
                csvContent: csv,
                suggestedFilename: dataset.defaultFilename
            )

        case .paymentReminders:
            let reminders = try modelContext.fetch(
                FetchDescriptor<PaymentReminder>(sortBy: [SortDescriptor(\PaymentReminder.scheduledDate, order: .forward)])
            )
            let csv = exportRemindersCSV(reminders, calendar: calendar, notesByID: reminderNotesByID)
            return PocketCSVExportResult(
                dataset: dataset,
                rowCount: reminders.count,
                csvContent: csv,
                suggestedFilename: dataset.defaultFilename
            )
        }
    }

    // MARK: - Pure Model-Array Serializers

    @MainActor
    public static func exportExpensesCSV(_ expenses: [Expense], calendar: Calendar = .current) -> String {
        let timeZone = calendar.timeZone
        var rows: [String] = [formatRow(expenseHeaders)]
        for expense in expenses {
            let snapshot = HomeViewModel.mapExpenseSnapshot(expense)
            let userSharePaise = resolvedUserSharePaise(for: expense, snapshot: snapshot)

            let paidByLabel: String
            if expense.paidByUser {
                paidByLabel = "You"
            } else {
                paidByLabel = expense.paidByFriend?.name ?? "Friend"
            }

            rows.append(
                formatRow([
                    expense.id.uuidString,
                    expense.title,
                    expense.category.displayName,
                    expense.expenseType.displayName,
                    formatLocalCalendarDate(expense.date, calendar: calendar),
                    expense.paymentMethod.displayName,
                    PocketCurrencyInfo.code,
                    formatPaiseAsINRDecimal(expense.amountPaise),
                    String(expense.amountPaise),
                    formatPaiseAsINRDecimal(userSharePaise),
                    String(userSharePaise),
                    paidByLabel,
                    expense.group?.name ?? "",
                    expense.notes,
                    expense.isVoided ? "true" : "false",
                    expense.isArchived ? "true" : "false",
                    formatISO8601(expense.createdAt, timeZone: timeZone)
                ])
            )
        }
        return rows.joined(separator: "\n")
    }

    @MainActor
    private static func resolvedUserSharePaise(for expense: Expense, snapshot: ExpenseSnapshot) -> Int64 {
        if let validated = try? ExpenseValidator.validateActiveExpense(snapshot) {
            return validated
        }
        guard expense.isShared else {
            return expense.amountPaise
        }
        var total: Int64 = 0
        for split in expense.splits where split.participantIsUser {
            total = (try? CheckedPaiseMath.add(total, split.sharePaise, context: "csv export user share")) ?? total
        }
        return total
    }

    @MainActor
    public static func exportBudgetsCSV(_ budgets: [Budget], calendar: Calendar = .current) -> String {
        let timeZone = calendar.timeZone
        var rows: [String] = [formatRow(budgetHeaders)]
        for budget in budgets {
            let scope = budget.category == nil ? "Overall" : "Category"
            let categoryName = budget.category?.displayName ?? ""
            rows.append(
                formatRow([
                    budget.id.uuidString,
                    budget.period.displayName,
                    scope,
                    categoryName,
                    PocketCurrencyInfo.code,
                    formatPaiseAsINRDecimal(budget.limitPaise),
                    String(budget.limitPaise),
                    budget.isActive ? "true" : "false",
                    formatISO8601(budget.createdAt, timeZone: timeZone),
                    formatISO8601(budget.updatedAt, timeZone: timeZone)
                ])
            )
        }
        return rows.joined(separator: "\n")
    }

    @MainActor
    public static func exportFriendsAndGroupsCSV(
        friends: [Friend],
        groups: [FriendGroup],
        calendar: Calendar = .current
    ) -> String {
        let timeZone = calendar.timeZone
        var rows: [String] = [formatRow(friendsAndGroupsHeaders)]
        for friend in friends {
            rows.append(
                formatRow([
                    "Friend",
                    friend.id.uuidString,
                    friend.name,
                    friend.handleNote,
                    friend.avatarTint.rawValue,
                    "",
                    friend.isArchived ? "true" : "false",
                    friend.isDemoProfile ? "true" : "false",
                    formatISO8601(friend.createdAt, timeZone: timeZone)
                ])
            )
        }
        for group in groups {
            let memberNames = group.members
                .map(\.name)
                .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
                .joined(separator: "; ")
            rows.append(
                formatRow([
                    "Group",
                    group.id.uuidString,
                    group.name,
                    "\(group.members.count + 1) participants",
                    group.symbolName,
                    memberNames,
                    group.isArchived ? "true" : "false",
                    group.isDemoGroup ? "true" : "false",
                    formatISO8601(group.createdAt, timeZone: timeZone)
                ])
            )
        }
        return rows.joined(separator: "\n")
    }

    @MainActor
    public static func exportSettlementsCSV(_ settlements: [Settlement], calendar: Calendar = .current) -> String {
        let timeZone = calendar.timeZone
        var rows: [String] = [formatRow(settlementHeaders)]
        for settlement in settlements {
            let friendName = settlement.friend?.name ?? settlement.counterpartyNameSnapshot
            rows.append(
                formatRow([
                    settlement.id.uuidString,
                    formatLocalCalendarDate(settlement.date, calendar: calendar),
                    settlement.direction.displayName,
                    settlement.status.displayName,
                    PocketCurrencyInfo.code,
                    formatPaiseAsINRDecimal(settlement.amountPaise),
                    String(settlement.amountPaise),
                    friendName,
                    settlement.group?.name ?? "",
                    settlement.relatedExpense?.title ?? "",
                    settlement.note,
                    settlement.settledAt.map { formatISO8601($0, timeZone: timeZone) } ?? "",
                    formatISO8601(settlement.createdAt, timeZone: timeZone)
                ])
            )
        }
        return rows.joined(separator: "\n")
    }

    @MainActor
    public static func exportRemindersCSV(
        _ reminders: [PaymentReminder],
        calendar: Calendar = .current,
        notesByID: [UUID: String] = [:]
    ) -> String {
        let timeZone = calendar.timeZone
        var rows: [String] = [formatRow(reminderHeaders)]
        for reminder in reminders {
            rows.append(
                formatRow([
                    reminder.id.uuidString,
                    reminder.title,
                    reminder.status.displayName,
                    formatISO8601(reminder.scheduledDate, timeZone: timeZone),
                    reminder.repeatRule.displayName,
                    PocketCurrencyInfo.code,
                    formatPaiseAsINRDecimal(reminder.amountPaise),
                    String(reminder.amountPaise),
                    reminder.friend?.name ?? "",
                    reminder.group?.name ?? "",
                    reminder.relatedExpense?.title ?? "",
                    notesByID[reminder.id] ?? "",
                    formatISO8601(reminder.createdAt, timeZone: timeZone),
                    formatISO8601(reminder.updatedAt, timeZone: timeZone)
                ])
            )
        }
        return rows.joined(separator: "\n")
    }
}
