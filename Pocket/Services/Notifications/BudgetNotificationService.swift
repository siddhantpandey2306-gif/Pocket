import Foundation
import UserNotifications

/// Abstraction over local notification delivery so budget threshold checks can be
/// tested deterministically without requiring live `UNUserNotificationCenter` permissions.
public protocol BudgetNotificationDispatching: Sendable {
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorizationIfNeeded() async -> Bool
    /// Delivers a local notification and returns `true` if scheduled/delivered.
    func deliverNotification(identifier: String, title: String, body: String) async -> Bool
    func cancelPendingBudgetNotifications() async
    func pendingBudgetNotificationIdentifiers() async -> Set<String>
}

public extension BudgetNotificationDispatching {
    func cancelPendingBudgetNotifications() async {}
    func pendingBudgetNotificationIdentifiers() async -> Set<String> { [] }
}

/// Production local notification dispatcher backed strictly by Apple `UserNotifications`.
public struct LocalBudgetNotificationDispatcher: BudgetNotificationDispatching {
    public init() {}

    public func authorizationStatus() async -> UNAuthorizationStatus {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

    public func requestAuthorizationIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    public func deliverNotification(identifier: String, title: String, body: String) async -> Bool {
        let status = await authorizationStatus()
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            return false
        }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(request)
            return true
        } catch {
            return false
        }
    }

    public func cancelPendingBudgetNotifications() async {
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        let pendingTargetIDs = requests
            .map(\.identifier)
            .filter { $0.hasPrefix("pocket.budget.") }
        if !pendingTargetIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: pendingTargetIDs)
        }

        let delivered = await center.deliveredNotifications()
        let deliveredTargetIDs = delivered
            .map(\.request.identifier)
            .filter { $0.hasPrefix("pocket.budget.") }
        if !deliveredTargetIDs.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: deliveredTargetIDs)
        }
    }

    public func pendingBudgetNotificationIdentifiers() async -> Set<String> {
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return Set(requests.map(\.identifier).filter { $0.hasPrefix("pocket.budget.") })
    }
}

/// Represents a local alert decision generated from `BudgetEvaluator` output.
public struct BudgetAlertEvent: Equatable, Sendable {
    public let budgetID: UUID
    public let threshold: BudgetHealthStatus
    public let notificationIdentifier: String
    public let title: String
    public let body: String
}

/// Thread-safe, reentrancy-safe actor that evaluates `BudgetSummary` threshold transitions
/// and schedules local notifications for `.approaching` and `.exceeded` states.
///
/// ### Concurrency & Persistence Guarantees
/// - Uses `inFlightKeys` synchronously before crossing any `await` suspension point so
///   concurrent callers for the same `(budgetID, periodStart, threshold)` never duplicate
///   deliveries due to Swift actor reentrancy.
/// - Persists keys to `UserDefaults` **only** after delivery succeeds (`true`).
/// - Discards malformed keys and prunes expired period keys (`> 90` days old, max `200` keys)
///   to bound `UserDefaults` growth safely.
public actor BudgetNotificationService {
    public static let shared = BudgetNotificationService()

    private static let defaultsKey = "pocket.budget.notifiedThresholds.v1"
    private static let retentionWindowSeconds: Int64 = 90 * 24 * 60 * 60
    private static let maxRetainedKeys = 200

    private let dispatcher: BudgetNotificationDispatching
    private let userDefaults: UserDefaults
    private let calendar: Calendar

    /// Tracks keys currently awaiting `dispatcher.deliverNotification(...)` across `await` points.
    private var inFlightKeys: Set<String> = []

    public init(
        dispatcher: BudgetNotificationDispatching = LocalBudgetNotificationDispatcher(),
        userDefaults: UserDefaults = .standard,
        calendar: Calendar = .current
    ) {
        self.dispatcher = dispatcher
        self.userDefaults = userDefaults
        self.calendar = calendar
    }

    /// Evaluates active budget summaries and returns newly triggered alert events
    /// (also dispatching them locally when `dispatchNotifications == true`).
    @discardableResult
    public func evaluateAndNotifyIfNeeded(
        summaries: [BudgetSummary],
        asOf referenceDate: Date = Date(),
        periodCalendar: Calendar? = nil,
        dispatchNotifications: Bool = true
    ) async -> [BudgetAlertEvent] {
        let evaluationCalendar = periodCalendar ?? calendar
        // Prune malformed or stale period keys on entry.
        var persistedKeys = loadAndPruneKeys(asOf: referenceDate)
        var triggered: [BudgetAlertEvent] = []

        for summary in summaries {
            guard summary.status == .approaching || summary.status == .exceeded else {
                continue
            }

            let period = DatePeriod.current(
                summary.period.datePeriodKind,
                containing: referenceDate,
                calendar: evaluationCalendar
            )
            let periodTimestamp = Int64(period.startDate.timeIntervalSince1970)
            let dedupKey = Self.makeDedupKey(
                budgetID: summary.budgetID,
                periodTimestamp: periodTimestamp,
                threshold: summary.status
            )

            // Re-read persisted keys before checking so any key persisted by an overlapping
            // reentrant invocation is observed immediately.
            persistedKeys = loadAndPruneKeys(asOf: referenceDate)
            guard !persistedKeys.contains(dedupKey), !inFlightKeys.contains(dedupKey) else {
                continue
            }

            let scopeLabel = summary.category?.displayName ?? "\(summary.period.displayName) overall"
            let title: String
            let body: String

            switch summary.status {
            case .approaching:
                let remaining = CurrencyFormatter.format(max(0, summary.remainingPaise), trimZeroPaise: true)
                title = "\(scopeLabel) budget approaching limit"
                body = "You have used \(summary.percentageUsedWhole)% of your \(scopeLabel) budget (\(remaining) remaining)."
            case .exceeded:
                let over = CurrencyFormatter.format(summary.overspentPaise, trimZeroPaise: true)
                title = "\(scopeLabel) budget exceeded"
                body = "You are over your \(scopeLabel) budget by \(over)."
            case .healthy:
                continue
            }

            let identifier = Self.makeNotificationIdentifier(
                budgetID: summary.budgetID,
                periodTimestamp: periodTimestamp,
                threshold: summary.status
            )
            let event = BudgetAlertEvent(
                budgetID: summary.budgetID,
                threshold: summary.status,
                notificationIdentifier: identifier,
                title: title,
                body: body
            )

            if dispatchNotifications {
                // Claim the key synchronously BEFORE the await suspension point.
                inFlightKeys.insert(dedupKey)
                let delivered = await dispatcher.deliverNotification(
                    identifier: event.notificationIdentifier,
                    title: event.title,
                    body: event.body
                )
                inFlightKeys.remove(dedupKey)

                guard delivered else {
                    // Failed or denied delivery must not suppress future valid retries.
                    continue
                }
            }

            triggered.append(event)
            var latestPersisted = loadAndPruneKeys(asOf: referenceDate)
            latestPersisted.insert(dedupKey)
            savePrunedKeys(latestPersisted, asOf: referenceDate)
        }

        return triggered
    }

    public func clearTrackedHistory() {
        inFlightKeys.removeAll()
        userDefaults.removeObject(forKey: Self.defaultsKey)
    }

    public func cancelPendingBudgetNotifications() async {
        await dispatcher.cancelPendingBudgetNotifications()
    }

    public func pendingBudgetNotificationIdentifiers() async -> Set<String> {
        await dispatcher.pendingBudgetNotificationIdentifiers()
    }

    public func trackedKeyCount(asOf referenceDate: Date = Date()) -> Int {
        loadAndPruneKeys(asOf: referenceDate).count
    }

    // MARK: - Key Formatting & Bounded Cleanup

    private static func makeDedupKey(
        budgetID: UUID,
        periodTimestamp: Int64,
        threshold: BudgetHealthStatus
    ) -> String {
        "\(budgetID.uuidString)|\(periodTimestamp)|\(threshold.rawValue)"
    }

    private static func makeNotificationIdentifier(
        budgetID: UUID,
        periodTimestamp: Int64,
        threshold: BudgetHealthStatus
    ) -> String {
        "pocket.budget.\(budgetID.uuidString).\(periodTimestamp).\(threshold.rawValue)"
    }

    private struct ParsedKey {
        let raw: String
        let timestamp: Int64
    }

    private func loadAndPruneKeys(asOf referenceDate: Date) -> Set<String> {
        let stored = userDefaults.stringArray(forKey: Self.defaultsKey) ?? []
        let cutoffTimestamp = Int64(referenceDate.timeIntervalSince1970) - Self.retentionWindowSeconds

        var validEntries: [ParsedKey] = []
        validEntries.reserveCapacity(stored.count)

        for raw in stored {
            guard let parsed = parseKey(raw) else { continue }
            guard parsed.timestamp >= cutoffTimestamp else { continue }
            validEntries.append(parsed)
        }

        // Enforce an upper bound to prevent unlimited UserDefaults growth.
        if validEntries.count > Self.maxRetainedKeys {
            validEntries.sort { $0.timestamp > $1.timestamp }
            validEntries = Array(validEntries.prefix(Self.maxRetainedKeys))
        }

        let validSet = Set(validEntries.map(\.raw))
        if validSet.count != stored.count {
            userDefaults.set(Array(validSet).sorted(), forKey: Self.defaultsKey)
        }
        return validSet
    }

    private func savePrunedKeys(_ keys: Set<String>, asOf referenceDate: Date) {
        let cutoffTimestamp = Int64(referenceDate.timeIntervalSince1970) - Self.retentionWindowSeconds
        let validEntries = keys
            .compactMap(parseKey)
            .filter { $0.timestamp >= cutoffTimestamp }
            .sorted { $0.timestamp > $1.timestamp }
            .prefix(Self.maxRetainedKeys)

        userDefaults.set(validEntries.map(\.raw).sorted(), forKey: Self.defaultsKey)
    }

    private func parseKey(_ raw: String) -> ParsedKey? {
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 3,
              UUID(uuidString: String(parts[0])) != nil,
              let timestamp = Int64(parts[1]),
              let status = BudgetHealthStatus(rawValue: String(parts[2])),
              status == .approaching || status == .exceeded else {
            return nil
        }
        return ParsedKey(raw: raw, timestamp: timestamp)
    }
}
