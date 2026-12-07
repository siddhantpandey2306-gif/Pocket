import Foundation

/// Granularity options for date range filtering, budgets, and reports.
public enum DatePeriodKind: String, Codable, CaseIterable, Sendable {
    case day
    case week
    case month
    case custom
}

/// Calendar-aware half-open date interval `[startDate, endDate)` supporting
/// day, week, month, and custom user-selected ranges.
///
/// Uses `Calendar` and `DateComponents` exclusively so month lengths, year
/// rollovers, leap years, and DST/time-zone transitions are always respected.
public struct DatePeriod: Equatable, Hashable, Sendable {
    public let kind: DatePeriodKind
    /// Inclusive start of the period (start of day in the active calendar).
    public let startDate: Date
    /// Exclusive upper bound (`startOfDay` of the day immediately following the period).
    public let endDate: Date

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    private static let monthYearFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return formatter
    }()

    private static let shortRangeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("d MMM")
        return formatter
    }()

    // MARK: - Factory Methods

    /// Creates a `DatePeriod` anchored around `referenceDate` for `.day`, `.week`, or `.month`.
    /// For `.custom`, creates a single-day range unless `custom(from:to:calendar:)` is used.
    public static func current(
        _ kind: DatePeriodKind,
        containing referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> DatePeriod {
        switch kind {
        case .day:
            return day(containing: referenceDate, calendar: calendar)
        case .week:
            return week(containing: referenceDate, calendar: calendar)
        case .month:
            return month(containing: referenceDate, calendar: calendar)
        case .custom:
            return custom(from: referenceDate, to: referenceDate, calendar: calendar)
        }
    }

    public static func day(containing date: Date = Date(), calendar: Calendar = .current) -> DatePeriod {
        if let interval = calendar.dateInterval(of: .day, for: date) {
            return DatePeriod(kind: .day, startDate: interval.start, endDate: interval.end)
        }
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: DateComponents(day: 1), to: start) ?? start
        return DatePeriod(kind: .day, startDate: start, endDate: end)
    }

    public static func week(containing date: Date = Date(), calendar: Calendar = .current) -> DatePeriod {
        if let interval = calendar.dateInterval(of: .weekOfYear, for: date) {
            return DatePeriod(kind: .week, startDate: interval.start, endDate: interval.end)
        }
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: DateComponents(day: 7), to: start) ?? start
        return DatePeriod(kind: .week, startDate: start, endDate: end)
    }

    public static func month(containing date: Date = Date(), calendar: Calendar = .current) -> DatePeriod {
        if let interval = calendar.dateInterval(of: .month, for: date) {
            return DatePeriod(kind: .month, startDate: interval.start, endDate: interval.end)
        }
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: DateComponents(month: 1), to: start) ?? start
        return DatePeriod(kind: .month, startDate: start, endDate: end)
    }

    /// Creates a normalized inclusive-calendar-day custom period `[startOfDay(from), startOfDay(to + 1 day))`.
    /// If `to` precedes `from`, the bounds are swapped cleanly.
    public static func custom(
        from firstDate: Date,
        to secondDate: Date,
        calendar: Calendar = .current
    ) -> DatePeriod {
        let earlier = min(firstDate, secondDate)
        let later = max(firstDate, secondDate)

        let start = calendar.startOfDay(for: earlier)
        let laterDayStart = calendar.startOfDay(for: later)
        let end = calendar.date(byAdding: DateComponents(day: 1), to: laterDayStart) ?? laterDayStart

        return DatePeriod(kind: .custom, startDate: start, endDate: end)
    }

    // MARK: - Queries & Navigation

    /// Half-open membership check: `startDate <= date && date < endDate`.
    public func contains(_ date: Date) -> Bool {
        date >= startDate && date < endDate
    }

    /// Inclusive final calendar day inside this period.
    public func inclusiveEndDate(calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: DateComponents(day: -1), to: endDate) ?? startDate
    }

    /// Total number of calendar days in `[startDate, endDate)`.
    public func totalDays(calendar: Calendar = .current) -> Int {
        max(1, calendar.dateComponents([.day], from: startDate, to: endDate).day ?? 1)
    }

    /// Number of days elapsed up to and including `referenceDate` (clamped to `0...totalDays`).
    public func elapsedDays(asOf referenceDate: Date = Date(), calendar: Calendar = .current) -> Int {
        let total = totalDays(calendar: calendar)
        if referenceDate < startDate {
            return 0
        }
        if referenceDate >= endDate {
            return total
        }
        let refDayStart = calendar.startOfDay(for: referenceDate)
        let daysFromStart = calendar.dateComponents([.day], from: startDate, to: refDayStart).day ?? 0
        return min(total, max(1, daysFromStart + 1))
    }

    /// Returns the immediately preceding period of the same `kind` (or equal day span for `.custom`).
    public func previous(calendar: Calendar = .current) -> DatePeriod {
        shift(by: -1, calendar: calendar)
    }

    /// Returns the immediately following period of the same `kind` (or equal day span for `.custom`).
    public func next(calendar: Calendar = .current) -> DatePeriod {
        shift(by: 1, calendar: calendar)
    }

    /// Enumerates the start-of-day `Date` for every calendar day in this period.
    public func days(calendar: Calendar = .current) -> [Date] {
        var result: [Date] = []
        var cursor = startDate
        while cursor < endDate {
            result.append(cursor)
            guard let nextDay = calendar.date(byAdding: DateComponents(day: 1), to: cursor),
                  nextDay > cursor else {
                break
            }
            cursor = nextDay
        }
        return result
    }

    /// Human-readable period label formatted in the user's locale and time zone.
    public func displayTitle(calendar: Calendar = .current) -> String {
        switch kind {
        case .day:
            if calendar.isDateInToday(startDate) { return "Today" }
            if calendar.isDateInYesterday(startDate) { return "Yesterday" }
            return Self.dayFormatter.string(from: startDate)
        case .week, .custom:
            let lastDay = inclusiveEndDate(calendar: calendar)
            if calendar.isDate(startDate, inSameDayAs: lastDay) {
                return Self.dayFormatter.string(from: startDate)
            }
            let startText = Self.shortRangeFormatter.string(from: startDate)
            let endText = Self.shortRangeFormatter.string(from: lastDay)
            return "\(startText) – \(endText)"
        case .month:
            return Self.monthYearFormatter.string(from: startDate)
        }
    }

    // MARK: - Private Stepping

    private func shift(by step: Int, calendar: Calendar) -> DatePeriod {
        switch kind {
        case .day:
            let anchor = calendar.date(byAdding: DateComponents(day: step), to: startDate) ?? startDate
            return .day(containing: anchor, calendar: calendar)
        case .week:
            let anchor = calendar.date(byAdding: DateComponents(weekOfYear: step), to: startDate) ?? startDate
            return .week(containing: anchor, calendar: calendar)
        case .month:
            let anchor = calendar.date(byAdding: DateComponents(month: step), to: startDate) ?? startDate
            return .month(containing: anchor, calendar: calendar)
        case .custom:
            let span = totalDays(calendar: calendar)
            let newStart = calendar.date(byAdding: DateComponents(day: span * step), to: startDate) ?? startDate
            let newEnd = calendar.date(byAdding: DateComponents(day: span * step), to: endDate) ?? endDate
            return DatePeriod(kind: .custom, startDate: newStart, endDate: newEnd)
        }
    }
}
