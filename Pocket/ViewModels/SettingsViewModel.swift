import Foundation
import Observation
import SwiftData
import UserNotifications

/// Summary of current persisted SwiftData record counts displayed in Data Management.
public struct PocketDataRecordCounts: Equatable, Sendable {
    public let expensesCount: Int
    public let budgetsCount: Int
    public let friendsCount: Int
    public let groupsCount: Int
    public let settlementsCount: Int
    public let remindersCount: Int

    public static let zero = PocketDataRecordCounts(
        expensesCount: 0,
        budgetsCount: 0,
        friendsCount: 0,
        groupsCount: 0,
        settlementsCount: 0,
        remindersCount: 0
    )

    public var totalCount: Int {
        expensesCount + budgetsCount + friendsCount + groupsCount + settlementsCount + remindersCount
    }

    public func count(for dataset: PocketCSVExportDataset) -> Int {
        switch dataset {
        case .expenses: return expensesCount
        case .budgets: return budgetsCount
        case .friendsAndGroups: return friendsCount + groupsCount
        case .settlements: return settlementsCount
        case .paymentReminders: return remindersCount
        }
    }
}

/// Coordinates Pocket Settings state, notification preferences, CSV export preparation,
/// safe transactional data reset, and bundle version metadata.
@MainActor
@Observable
public final class SettingsViewModel {
    public let preferences: PocketPreferencesStore

    public private(set) var notificationAuthorizationStatus: UNAuthorizationStatus = .notDetermined
    public private(set) var isRefreshingNotifications: Bool = false
    public private(set) var isExporting: Bool = false
    public private(set) var isResettingData: Bool = false
    public private(set) var recordCounts: PocketDataRecordCounts = .zero

    public var isPresentingFileExporter: Bool = false
    public private(set) var exportDocument: PocketCSVFileDocument?
    public private(set) var exportFilename: String = "Pocket-Export"
    public private(set) var activeExportDataset: PocketCSVExportDataset?
    public private(set) var activeExportRowCount: Int = 0

    public private(set) var lastStatusMessage: String?
    public private(set) var errorMessage: String?

    private let budgetNotificationService: BudgetNotificationService
    private let reminderNotificationService: PaymentReminderNotificationService
    private let resetService: PocketDataResetService

    public init(
        preferences: PocketPreferencesStore = .shared,
        budgetNotificationService: BudgetNotificationService = .shared,
        reminderNotificationService: PaymentReminderNotificationService = .shared,
        resetService: PocketDataResetService? = nil
    ) {
        self.preferences = preferences
        self.budgetNotificationService = budgetNotificationService
        self.reminderNotificationService = reminderNotificationService
        self.resetService = resetService ?? PocketDataResetService(
            budgetNotificationService: budgetNotificationService,
            reminderNotificationService: reminderNotificationService
        )
    }

    // MARK: - Appearance & Calendar

    public func setAppearance(_ preference: PocketAppearancePreference) {
        preferences.appearance = preference
        errorMessage = nil
    }

    public func setWeekStart(_ preference: PocketWeekStartPreference) {
        preferences.weekStart = preference
        errorMessage = nil
    }

    public func completeOnboarding() {
        preferences.hasCompletedOnboarding = true
    }

    public func replayOnboarding() {
        preferences.hasCompletedOnboarding = false
    }

    // MARK: - Notifications

    /// Reads iOS notification permission status strictly without triggering an authorization prompt.
    public func refreshNotificationStatus() async {
        isRefreshingNotifications = true
        defer { isRefreshingNotifications = false }
        notificationAuthorizationStatus = await reminderNotificationService.currentAuthorizationStatus()
    }

    public func setBudgetNotificationsEnabled(_ enabled: Bool) async {
        errorMessage = nil
        lastStatusMessage = nil
        preferences.budgetNotificationsEnabled = enabled
        if !enabled {
            await budgetNotificationService.cancelPendingBudgetNotifications()
            lastStatusMessage = "Budget notifications disabled. Your budgets remain active."
        } else {
            await refreshNotificationStatus()
            lastStatusMessage = "Budget notifications enabled."
        }
    }

    public func setReminderNotificationsEnabled(_ enabled: Bool, in modelContext: ModelContext) async {
        errorMessage = nil
        lastStatusMessage = nil
        preferences.reminderNotificationsEnabled = enabled

        if !enabled {
            do {
                let reminders = try modelContext.fetch(FetchDescriptor<PaymentReminder>())
                for reminder in reminders where reminder.status == .scheduled {
                    await reminderNotificationService.cancelReminder(
                        id: reminder.id,
                        extraIdentifier: reminder.notificationIdentifier
                    )
                }
                await reminderNotificationService.cancelAllPendingReminderNotifications()
                lastStatusMessage = "Payment reminder notifications disabled. Existing reminders stay saved locally."
            } catch {
                errorMessage = "Updated preference, but could not inspect scheduled reminders."
            }
        } else {
            await refreshNotificationStatus()
            lastStatusMessage = "Payment reminder notifications enabled."
        }
    }

    public var notificationPermissionLabel: String {
        switch notificationAuthorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return "Allowed"
        case .denied:
            return "Denied in iOS Settings"
        case .notDetermined:
            return "Not requested yet"
        @unknown default:
            return "Unavailable"
        }
    }

    // MARK: - Data Counts & CSV Export

    public func refreshRecordCounts(using modelContext: ModelContext) {
        do {
            let expenses = try modelContext.fetchCount(FetchDescriptor<Expense>())
            let budgets = try modelContext.fetchCount(FetchDescriptor<Budget>())
            let friends = try modelContext.fetchCount(FetchDescriptor<Friend>())
            let groups = try modelContext.fetchCount(FetchDescriptor<FriendGroup>())
            let settlements = try modelContext.fetchCount(FetchDescriptor<Settlement>())
            let reminders = try modelContext.fetchCount(FetchDescriptor<PaymentReminder>())
            recordCounts = PocketDataRecordCounts(
                expensesCount: expenses,
                budgetsCount: budgets,
                friendsCount: friends,
                groupsCount: groups,
                settlementsCount: settlements,
                remindersCount: reminders
            )
        } catch {
            errorMessage = "Could not load local record counts."
        }
    }

    public func prepareCSVExport(
        for dataset: PocketCSVExportDataset,
        from modelContext: ModelContext
    ) async {
        guard !isExporting else { return }
        isExporting = true
        defer { isExporting = false }

        errorMessage = nil
        lastStatusMessage = nil

        do {
            var notesByID: [UUID: String] = [:]
            if dataset == .paymentReminders {
                let reminders = try modelContext.fetch(FetchDescriptor<PaymentReminder>())
                for reminder in reminders {
                    let note = await reminderNotificationService.note(for: reminder.id)
                    if !note.isEmpty {
                        notesByID[reminder.id] = note
                    }
                }
            }

            let result = try PocketCSVExporter.exportDataset(
                dataset,
                from: modelContext,
                calendar: preferences.calendar(),
                reminderNotesByID: notesByID
            )
            exportDocument = PocketCSVFileDocument(content: result.csvContent)
            exportFilename = result.suggestedFilename
            activeExportDataset = dataset
            activeExportRowCount = result.rowCount
            isPresentingFileExporter = true
        } catch {
            errorMessage = "Could not prepare \(dataset.displayName) CSV export."
        }
    }

    public func handleFileExporterCompletion(_ result: Result<URL, Error>) {
        let label = activeExportDataset?.displayName ?? "CSV"
        let rowCount = activeExportRowCount
        isPresentingFileExporter = false

        switch result {
        case .success:
            errorMessage = nil
            lastStatusMessage = rowCount == 0
                ? "Exported \(label) header CSV (0 local records)."
                : "Exported \(label) CSV (\(rowCount) record\(rowCount == 1 ? "" : "s"))."
        case let .failure(error):
            let nsError = error as NSError
            if (nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError)
                || error is CancellationError {
                return
            }
            errorMessage = "CSV export did not complete: \(error.localizedDescription)"
        }
    }

    // MARK: - Safe Data Reset

    @discardableResult
    public func deleteAllPocketData(in modelContext: ModelContext) async -> PocketDataResetSummary? {
        guard !isResettingData else { return nil }
        isResettingData = true
        defer { isResettingData = false }

        errorMessage = nil
        lastStatusMessage = nil

        do {
            let summary = try await resetService.deleteAllPocketData(in: modelContext)
            refreshRecordCounts(using: modelContext)
            if summary.notificationCleanupVerified {
                lastStatusMessage = summary.totalDeletedRecords == 0
                    ? "Local Pocket store was already empty. Your settings were kept."
                    : "Deleted all \(summary.totalDeletedRecords) local Pocket records. Appearance and Week Start settings were kept."
            } else {
                lastStatusMessage = summary.totalDeletedRecords == 0
                    ? "Local Pocket store was empty, but some pending system notifications may still remain."
                    : "Deleted \(summary.totalDeletedRecords) local Pocket records, but some pending notifications could not be verified as removed."
                errorMessage = "Local records were removed, though one or more pending notifications remained scheduled."
            }
            return summary
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return nil
        }
    }

    // MARK: - About Metadata

    public static func appVersionDisplayString(bundle: Bundle = .main) -> String {
        let shortVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let buildNumber = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String

        switch (shortVersion, buildNumber) {
        case let (version?, build?) where !version.isEmpty && !build.isEmpty:
            return "Version \(version) (Build \(build))"
        case let (version?, _) where !version.isEmpty:
            return "Version \(version)"
        case let (_, build?) where !build.isEmpty:
            return "Build \(build)"
        default:
            return "Version 1.0 (Local Offline Build)"
        }
    }
}
