import Foundation
import UserNotifications

/// Abstraction over local notification scheduling and cancellation for payment reminders,
/// reusing Pocket's `BudgetNotificationDispatching` permission primitives cleanly.
public protocol PaymentReminderNotificationDispatching: Sendable {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorizationIfNeeded() async -> Bool
    /// Schedules or replaces a local reminder notification. Returns `true` only if scheduled.
    func scheduleNotification(
        identifier: String,
        title: String,
        body: String,
        scheduledDate: Date,
        repeatRule: ReminderRepeatRule,
        calendar: Calendar
    ) async -> Bool
    func cancelNotifications(identifiers: [String]) async
    func pendingNotificationIdentifiers() async -> Set<String>
}

/// Extends `LocalBudgetNotificationDispatcher` so budget alerts and payment reminders share
/// a single Apple `UserNotifications` permission and scheduling implementation without duplication.
extension LocalBudgetNotificationDispatcher: PaymentReminderNotificationDispatching {
    public static let shared = LocalBudgetNotificationDispatcher()

    public func scheduleNotification(
        identifier: String,
        title: String,
        body: String,
        scheduledDate: Date,
        repeatRule: ReminderRepeatRule,
        calendar: Calendar
    ) async -> Bool {
        let status = await authorizationStatus()
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            return false
        }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        var components: DateComponents
        let repeats: Bool
        switch repeatRule {
        case .none:
            components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: scheduledDate)
            repeats = false
        case .daily:
            components = calendar.dateComponents([.hour, .minute], from: scheduledDate)
            repeats = true
        case .weekly:
            components = calendar.dateComponents([.weekday, .hour, .minute], from: scheduledDate)
            repeats = true
        }
        components.timeZone = calendar.timeZone

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: repeats)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)

        do {
            try await UNUserNotificationCenter.current().add(request)
            return true
        } catch {
            return false
        }
    }

    public func cancelNotifications(identifiers: [String]) async {
        guard !identifiers.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    public func pendingNotificationIdentifiers() async -> Set<String> {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return Set(requests.map(\.identifier))
    }
}

/// Result of attempting to schedule a local payment reminder notification.
public enum ReminderScheduleOutcome: Equatable, Sendable {
    case scheduled(identifier: String)
    case permissionDenied
    case pastTriggerDate
    case schedulingFailed
    case skippedDuplicateInFlight
}

/// Thread-safe, reentrancy-safe actor managing local `UserNotifications` scheduling,
/// cancellation, privacy-safe copy, and lightweight companion metadata (notes & schedule state)
/// without mutating SwiftData schemas.
public actor PaymentReminderNotificationService {
    public static let shared = PaymentReminderNotificationService()

    private static let scheduledIDsKey = "pocket.reminders.scheduledIDs.v1"
    private static let notesByIDKey = "pocket.reminders.notesByID.v1"
    private static let maxStoredEntries = 500

    private let dispatcher: PaymentReminderNotificationDispatching
    private let userDefaults: UserDefaults
    private let calendar: Calendar

    /// Guards against concurrent duplicate schedule/cancel races across `await` boundaries.
    private var inFlightIdentifiers: Set<String> = []

    public init(
        dispatcher: PaymentReminderNotificationDispatching = LocalBudgetNotificationDispatcher.shared,
        userDefaults: UserDefaults = .standard,
        calendar: Calendar = .current
    ) {
        self.dispatcher = dispatcher
        self.userDefaults = userDefaults
        self.calendar = calendar
    }

    // MARK: - Stable Identifiers & Privacy-Safe Content

    public static func stableIdentifier(for reminderID: UUID) -> String {
        "pocket.reminder.\(reminderID.uuidString)"
    }

    /// Builds concise, lock-screen-safe notification copy without leaking transaction notes,
    /// account handles, or sensitive ledger balances.
    public static func makePrivacySafeContent(title: String) -> (title: String, body: String) {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeLabel: String
        if cleaned.count > 48 {
            safeLabel = String(cleaned.prefix(45)) + "..."
        } else {
            safeLabel = cleaned.isEmpty ? "Scheduled item" : cleaned
        }

        return (
            title: "Payment reminder",
            body: "\"\(safeLabel)\" is due. Open Pocket to review details."
        )
    }

    // MARK: - Permission & Scheduling Lifecycle

    /// Read-only permission check; never prompts the user unexpectedly.
    public func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        await dispatcher.authorizationStatus()
    }

    /// Schedules or replaces a pending notification only after explicit authorization is verified.
    /// Never marks a reminder as scheduled if permission is denied or OS scheduling fails.
    @discardableResult
    public func scheduleReminder(
        id: UUID,
        title: String,
        scheduledDate: Date,
        repeatRule: ReminderRepeatRule,
        requestPermissionIfNeeded: Bool,
        asOf referenceDate: Date = Date()
    ) async -> ReminderScheduleOutcome {
        let identifier = Self.stableIdentifier(for: id)
        guard !inFlightIdentifiers.contains(identifier) else {
            return .skippedDuplicateInFlight
        }

        // Prevent scheduling a one-time notification in the past (would never fire).
        if repeatRule == .none && scheduledDate <= referenceDate {
            await dispatcher.cancelNotifications(identifiers: [identifier])
            setScheduledFlag(false, for: id)
            return .pastTriggerDate
        }

        inFlightIdentifiers.insert(identifier)
        defer { inFlightIdentifiers.remove(identifier) }

        let granted: Bool
        if requestPermissionIfNeeded {
            granted = await dispatcher.requestAuthorizationIfNeeded()
        } else {
            let status = await dispatcher.authorizationStatus()
            granted = (status == .authorized || status == .provisional || status == .ephemeral)
        }

        guard granted else {
            setScheduledFlag(false, for: id)
            return .permissionDenied
        }

        let copy = Self.makePrivacySafeContent(title: title)
        let scheduled = await dispatcher.scheduleNotification(
            identifier: identifier,
            title: copy.title,
            body: copy.body,
            scheduledDate: scheduledDate,
            repeatRule: repeatRule,
            calendar: calendar
        )

        if scheduled {
            setScheduledFlag(true, for: id)
            return .scheduled(identifier: identifier)
        } else {
            setScheduledFlag(false, for: id)
            return .schedulingFailed
        }
    }

    /// Cancels any pending or delivered local notification for the given reminder ID and clears its scheduled flag.
    public func cancelReminder(id: UUID, extraIdentifier: String? = nil) async {
        let stableID = Self.stableIdentifier(for: id)
        var targets = [stableID]
        if let extraIdentifier, !extraIdentifier.isEmpty, extraIdentifier != stableID {
            targets.append(extraIdentifier)
        }

        await dispatcher.cancelNotifications(identifiers: targets)
        setScheduledFlag(false, for: id)
    }

    /// Cancels every pending Pocket reminder notification known to the dispatcher or stored schedule flags.
    public func cancelAllPendingReminderNotifications() async {
        let pendingReminderIDs = await pendingReminderNotificationIdentifiers()
        var targets = Set(pendingReminderIDs)
        for idString in loadScheduledIDs() {
            if let uuid = UUID(uuidString: idString) {
                targets.insert(Self.stableIdentifier(for: uuid))
            }
        }
        if !targets.isEmpty {
            await dispatcher.cancelNotifications(identifiers: Array(targets).sorted())
        }
        userDefaults.set([String](), forKey: Self.scheduledIDsKey)
    }

    /// Returns any remaining pending notification identifiers scoped to Pocket payment reminders.
    public func pendingReminderNotificationIdentifiers() async -> Set<String> {
        let pending = await dispatcher.pendingNotificationIdentifiers()
        return Set(pending.filter { $0.hasPrefix("pocket.reminder.") })
    }

    /// Reconciles companion `UserDefaults` metadata with live SwiftData records and pending OS requests:
    /// - Removes orphaned notes and cancels orphaned notifications for deleted reminder IDs.
    /// - Clears scheduled flags when a one-time notification has already fired or been removed externally.
    public func reconcileMetadata(validReminderIDs: Set<UUID>, activeScheduledReminderIDs: Set<UUID>) async {
        let validStringIDs = Set(validReminderIDs.map(\.uuidString))
        let activeScheduledStrings = Set(activeScheduledReminderIDs.map(\.uuidString))

        // 1. Prune orphaned notes for deleted reminders.
        var notesMap = loadNotesMap()
        let filteredNotes = notesMap.filter { validStringIDs.contains($0.key) }
        if filteredNotes.count != notesMap.count {
            notesMap = filteredNotes
            userDefaults.set(notesMap, forKey: Self.notesByIDKey)
        }

        // 2. Prune orphaned scheduled IDs and cancel any dangling pending notifications for deleted reminders.
        var scheduledSet = loadScheduledIDs()
        var orphanedNotificationIDs: [String] = []
        for idString in scheduledSet where !validStringIDs.contains(idString) {
            if let uuid = UUID(uuidString: idString) {
                orphanedNotificationIDs.append(Self.stableIdentifier(for: uuid))
            }
        }
        if !orphanedNotificationIDs.isEmpty {
            await dispatcher.cancelNotifications(identifiers: orphanedNotificationIDs)
        }

        scheduledSet = scheduledSet.intersection(activeScheduledStrings)

        // 3. Verify remaining scheduled reminders actually exist in pending notification requests
        //    (e.g., clears one-time reminders that already fired, or after device/backup restore).
        let pendingIdentifiers = await dispatcher.pendingNotificationIdentifiers()
        let reconciled = scheduledSet.filter { idString in
            guard let uuid = UUID(uuidString: idString) else { return false }
            return pendingIdentifiers.contains(Self.stableIdentifier(for: uuid))
        }
        userDefaults.set(Array(reconciled).sorted(), forKey: Self.scheduledIDsKey)
    }

    // MARK: - Companion Metadata (Schedule State & Optional Notes)

    public func isNotificationScheduled(for id: UUID) -> Bool {
        loadScheduledIDs().contains(id.uuidString)
    }

    public func note(for id: UUID) -> String {
        loadNotesMap()[id.uuidString] ?? ""
    }

    public func saveNote(_ note: String, for id: UUID) {
        var map = loadNotesMap()
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            map.removeValue(forKey: id.uuidString)
        } else {
            if map.count >= Self.maxStoredEntries, map[id.uuidString] == nil, let firstKey = map.keys.sorted().first {
                map.removeValue(forKey: firstKey)
            }
            map[id.uuidString] = trimmed
        }
        userDefaults.set(map, forKey: Self.notesByIDKey)
    }

    public func removeMetadata(for id: UUID) {
        setScheduledFlag(false, for: id)
        var map = loadNotesMap()
        if map.removeValue(forKey: id.uuidString) != nil {
            userDefaults.set(map, forKey: Self.notesByIDKey)
        }
    }

    // MARK: - Private Storage Helpers

    private func loadScheduledIDs() -> Set<String> {
        let stored = userDefaults.stringArray(forKey: Self.scheduledIDsKey) ?? []
        return Set(stored)
    }

    private func setScheduledFlag(_ isScheduled: Bool, for id: UUID) {
        var set = loadScheduledIDs()
        if isScheduled {
            if set.count >= Self.maxStoredEntries, !set.contains(id.uuidString), let first = set.sorted().first {
                set.remove(first)
            }
            set.insert(id.uuidString)
        } else {
            set.remove(id.uuidString)
        }
        userDefaults.set(Array(set).sorted(), forKey: Self.scheduledIDsKey)
    }

    private func loadNotesMap() -> [String: String] {
        userDefaults.dictionary(forKey: Self.notesByIDKey) as? [String: String] ?? [:]
    }
}
