import Foundation
import Observation
import SwiftUI

/// User-selected app color appearance persisted locally in `UserDefaults`.
public enum PocketAppearancePreference: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    public var symbolName: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    /// Maps to SwiftUI `ColorScheme?` (`nil` preserves the device setting).
    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Preferred first day of the calendar week for weekly period calculations and charts.
public enum PocketWeekStartPreference: String, CaseIterable, Identifiable, Codable, Sendable {
    case monday
    case sunday

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .monday: return "Monday"
        case .sunday: return "Sunday"
        }
    }

    /// `Calendar.firstWeekday` value (`1 = Sunday`, `2 = Monday`).
    public var calendarWeekday: Int {
        switch self {
        case .sunday: return 1
        case .monday: return 2
        }
    }
}

/// Explicit read-only currency configuration for Pocket Phase 11.3.
/// Pocket stores all amounts as integer paise (`Int64`, 1 INR = 100 paise) without FX conversion.
public enum PocketCurrencyInfo {
    public static let code = "INR"
    public static let symbol = "₹"
    public static let displayName = "Indian Rupee (INR)"
    public static let subunitName = "paise"
    public static let detailDescription = "All amounts are stored locally as exact integer paise (₹1 = 100 paise). Multi-currency conversion is not supported in this version so historical ledger math stays exact."
}

/// Narrowly scoped preference-aware calendar factory.
/// Preserves existing injected test calendars untouched while letting live views
/// derive `firstWeekday` cleanly from `PocketWeekStartPreference`.
public enum PocketCalendarProvider {
    public static func calendar(
        base: Calendar = .current,
        weekStart: PocketWeekStartPreference
    ) -> Calendar {
        var resolved = base
        resolved.firstWeekday = weekStart.calendarWeekday
        return resolved
    }
}

/// Offline-first preference store backed by `UserDefaults`.
/// Preferences remain separate from SwiftData financial records so data resets
/// preserve appearance and week-start choices.
@MainActor
@Observable
public final class PocketPreferencesStore {
    public static let shared = PocketPreferencesStore()

    private enum Keys {
        static let appearance = "pocket.settings.appearance.v1"
        static let weekStart = "pocket.settings.weekStart.v1"
        static let budgetNotificationsEnabled = "pocket.settings.budgetNotificationsEnabled.v1"
        static let reminderNotificationsEnabled = "pocket.settings.reminderNotificationsEnabled.v1"
        static let hasCompletedOnboarding = "pocket.onboarding.completed.v1"
    }

    private let userDefaults: UserDefaults

    public var appearance: PocketAppearancePreference {
        didSet {
            userDefaults.set(appearance.rawValue, forKey: Keys.appearance)
        }
    }

    public var weekStart: PocketWeekStartPreference {
        didSet {
            userDefaults.set(weekStart.rawValue, forKey: Keys.weekStart)
        }
    }

    public var budgetNotificationsEnabled: Bool {
        didSet {
            userDefaults.set(budgetNotificationsEnabled, forKey: Keys.budgetNotificationsEnabled)
        }
    }

    public var reminderNotificationsEnabled: Bool {
        didSet {
            userDefaults.set(reminderNotificationsEnabled, forKey: Keys.reminderNotificationsEnabled)
        }
    }

    public var hasCompletedOnboarding: Bool {
        didSet {
            userDefaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding)
        }
    }

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults

        if let rawAppearance = userDefaults.string(forKey: Keys.appearance),
           let parsedAppearance = PocketAppearancePreference(rawValue: rawAppearance) {
            self.appearance = parsedAppearance
        } else {
            self.appearance = .system
        }

        if let rawWeekStart = userDefaults.string(forKey: Keys.weekStart),
           let parsedWeekStart = PocketWeekStartPreference(rawValue: rawWeekStart) {
            self.weekStart = parsedWeekStart
        } else {
            self.weekStart = .monday
        }

        if userDefaults.object(forKey: Keys.budgetNotificationsEnabled) != nil {
            self.budgetNotificationsEnabled = userDefaults.bool(forKey: Keys.budgetNotificationsEnabled)
        } else {
            self.budgetNotificationsEnabled = true
        }

        if userDefaults.object(forKey: Keys.reminderNotificationsEnabled) != nil {
            self.reminderNotificationsEnabled = userDefaults.bool(forKey: Keys.reminderNotificationsEnabled)
        } else {
            self.reminderNotificationsEnabled = true
        }

        if userDefaults.object(forKey: Keys.hasCompletedOnboarding) != nil {
            self.hasCompletedOnboarding = userDefaults.bool(forKey: Keys.hasCompletedOnboarding)
        } else {
            self.hasCompletedOnboarding = false
        }
    }

    public func calendar(base: Calendar = .current) -> Calendar {
        PocketCalendarProvider.calendar(base: base, weekStart: weekStart)
    }
}
