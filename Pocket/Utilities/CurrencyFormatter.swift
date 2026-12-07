import Foundation

/// Pure integer formatting and parsing utilities for Indian Rupee (`₹`) amounts
/// stored as `Int64` paise (`₹1.00 = 100 paise`).
///
/// This utility performs display formatting and input parsing only—never financial
/// business calculations—and avoids `Double` or `Float` arithmetic completely.
public enum CurrencyFormatter {

    // MARK: - Formatting

    /// Formats an integer paise value into Indian Rupee notation with Indian numbering
    /// grouping (lakhs/crores) and two decimal places for paise.
    ///
    /// Examples:
    /// - `25000` -> `"₹250.00"`
    /// - `125050` -> `"₹1,250.50"`
    /// - `123456789` -> `"₹12,34,567.89"`
    /// - `-25000` -> `"-₹250.00"`
    ///
    /// - Parameters:
    ///   - paise: Monetary amount in integer paise.
    ///   - showPlusSign: Prepends `"+"` for strictly positive amounts when `true`.
    ///   - trimZeroPaise: Omits `".00"` when paise remainder is zero if `true`.
    /// - Returns: Formatted Indian Rupee string.
    public static func format(
        _ paise: Int64,
        showPlusSign: Bool = false,
        trimZeroPaise: Bool = false
    ) -> String {
        let isNegative = paise < 0
        // Use UInt64 magnitude so even Int64.min cannot overflow on negation.
        let magnitude: UInt64 = isNegative
            ? UInt64(bitPattern: 0 &- paise)
            : UInt64(paise)

        let rupees = magnitude / 100
        let remainderPaise = magnitude % 100

        let groupedRupees = formatIndianGrouping(rupees)
        let prefix: String
        if isNegative {
            prefix = "-₹"
        } else if showPlusSign && paise > 0 {
            prefix = "+₹"
        } else {
            prefix = "₹"
        }

        if trimZeroPaise && remainderPaise == 0 {
            return "\(prefix)\(groupedRupees)"
        } else {
            let paiseString = remainderPaise < 10 ? "0\(remainderPaise)" : "\(remainderPaise)"
            return "\(prefix)\(groupedRupees).\(paiseString)"
        }
    }

    /// Formats the unsigned magnitude (`|paise|`) safely for contexts where direction is expressed
    /// in surrounding prose (e.g., `"You owe ₹500.00"`), avoiding `Int64.min` negation overflow.
    public static func formatMagnitude(
        _ paise: Int64,
        showPlusSign: Bool = false,
        trimZeroPaise: Bool = false
    ) -> String {
        let magnitude: UInt64 = paise < 0
            ? UInt64(bitPattern: 0 &- paise)
            : UInt64(paise)

        let rupees = magnitude / 100
        let remainderPaise = magnitude % 100
        let groupedRupees = formatIndianGrouping(rupees)
        let prefix = (showPlusSign && magnitude > 0) ? "+₹" : "₹"

        if trimZeroPaise && remainderPaise == 0 {
            return "\(prefix)\(groupedRupees)"
        }
        let paiseString = remainderPaise < 10 ? "0\(remainderPaise)" : "\(remainderPaise)"
        return "\(prefix)\(groupedRupees).\(paiseString)"
    }

    /// Safely returns `min(|paise|, Int64.max)` as a non-negative `Int64` without trapping on `Int64.min`.
    public static func clampedAbsolutePaise(_ paise: Int64) -> Int64 {
        if paise == Int64.min { return Int64.max }
        return paise < 0 ? -paise : paise
    }

    /// Formats an integer paise magnitude into a clean editable decimal string without `Double` conversion.
    public static func editableDecimalString(from paise: Int64, trimZeroPaise: Bool = false) -> String {
        let magnitude: UInt64 = paise < 0
            ? UInt64(bitPattern: 0 &- paise)
            : UInt64(paise)
        let rupees = magnitude / 100
        let rem = magnitude % 100
        if trimZeroPaise && rem == 0 {
            return "\(rupees)"
        }
        let remText = rem < 10 ? "0\(rem)" : "\(rem)"
        return "\(rupees).\(remText)"
    }

    /// Formats an `Int64` paise value into a natural spoken phrase for VoiceOver.
    ///
    /// Examples:
    /// - `25000` -> `"250 rupees"`
    /// - `125050` -> `"1,250 rupees and 50 paise"`
    /// - `-5000` -> `"minus 50 rupees"`
    /// - `50` -> `"50 paise"`
    public static func formatSpoken(_ paise: Int64) -> String {
        if paise == 0 {
            return "0 rupees"
        }

        let isNegative = paise < 0
        let magnitude: UInt64 = isNegative
            ? UInt64(bitPattern: 0 &- paise)
            : UInt64(paise)

        let rupees = magnitude / 100
        let remainderPaise = magnitude % 100

        var parts: [String] = []
        if rupees > 0 {
            let rupeeWord = rupees == 1 ? "rupee" : "rupees"
            parts.append("\(formatIndianGrouping(rupees)) \(rupeeWord)")
        }
        if remainderPaise > 0 {
            let paisaWord = remainderPaise == 1 ? "paisa" : "paise"
            parts.append("\(remainderPaise) \(paisaWord)")
        }

        let spokenCore = parts.joined(separator: " and ")
        return isNegative ? "minus \(spokenCore)" : spokenCore
    }

    /// Formats the unsigned spoken magnitude (`|paise|`) safely, including `Int64.min`.
    public static func formatSpokenMagnitude(_ paise: Int64) -> String {
        if paise == 0 { return "0 rupees" }
        let magnitude: UInt64 = paise < 0
            ? UInt64(bitPattern: 0 &- paise)
            : UInt64(paise)

        let rupees = magnitude / 100
        let remainderPaise = magnitude % 100

        var parts: [String] = []
        if rupees > 0 {
            let rupeeWord = rupees == 1 ? "rupee" : "rupees"
            parts.append("\(formatIndianGrouping(rupees)) \(rupeeWord)")
        }
        if remainderPaise > 0 {
            let paisaWord = remainderPaise == 1 ? "paisa" : "paise"
            parts.append("\(remainderPaise) \(paisaWord)")
        }
        return parts.joined(separator: " and ")
    }

    // MARK: - Input Parsing (Zero Floating-Point)

    /// Parses a user-entered Rupee string (e.g., `"1,250.50"`, `"₹250"`, `"99.5"`) into
    /// exact `Int64` paise without using floating-point conversion.
    ///
    /// - Parameter rawInput: User input string.
    /// - Returns: Non-negative or signed integer paise if valid; otherwise `nil`.
    public static func parseToPaise(_ rawInput: String) -> Int64? {
        let cleaned = rawInput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "₹", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")

        guard !cleaned.isEmpty else { return nil }

        var working = cleaned
        var isNegative = false
        if working.hasPrefix("-") {
            isNegative = true
            working.removeFirst()
        } else if working.hasPrefix("+") {
            working.removeFirst()
        }

        guard !working.isEmpty else { return nil }

        let components = working.split(separator: ".", omittingEmptySubsequences: false)
        guard components.count <= 2 else { return nil }

        let rupeePart = String(components[0])
        let paisePart = components.count == 2 ? String(components[1]) : ""

        // Require at least one digit overall and digits-only in each part.
        guard !(rupeePart.isEmpty && paisePart.isEmpty) else { return nil }
        guard rupeePart.allSatisfy(\.isNumber), paisePart.allSatisfy(\.isNumber) else { return nil }
        guard paisePart.count <= 2 else { return nil }

        let rupeesValue: Int64
        if rupeePart.isEmpty {
            rupeesValue = 0
        } else if let parsedRupees = Int64(rupeePart) {
            rupeesValue = parsedRupees
        } else {
            return nil
        }

        let normalizedPaiseString: String
        switch paisePart.count {
        case 0:
            normalizedPaiseString = "00"
        case 1:
            normalizedPaiseString = "\(paisePart)0"
        default:
            normalizedPaiseString = paisePart
        }

        guard let paiseValue = Int64(normalizedPaiseString) else { return nil }
        let (multiplied, overflowMul) = rupeesValue.multipliedReportingOverflow(by: 100)
        guard !overflowMul else { return nil }
        let (total, overflowAdd) = multiplied.addingReportingOverflow(paiseValue)
        guard !overflowAdd else { return nil }

        return isNegative ? -total : total
    }

    // MARK: - Indian Grouping Helper

    /// Applies Indian numbering commas (`12,34,567`) to an unsigned whole-rupee integer.
    private static func formatIndianGrouping(_ value: UInt64) -> String {
        let digits = String(value)
        guard digits.count > 3 else {
            return digits
        }

        let splitIndex = digits.index(digits.endIndex, offsetBy: -3)
        let lastThree = String(digits[splitIndex...])
        let prefix = String(digits[..<splitIndex])

        var prefixChunks: [String] = []
        var currentEnd = prefix.endIndex

        while currentEnd > prefix.startIndex {
            let offset = prefix.distance(from: prefix.startIndex, to: currentEnd) >= 2 ? -2 : -1
            let chunkStart = prefix.index(currentEnd, offsetBy: offset)
            prefixChunks.append(String(prefix[chunkStart..<currentEnd]))
            currentEnd = chunkStart
        }

        let groupedPrefix = prefixChunks.reversed().joined(separator: ",")
        return "\(groupedPrefix),\(lastThree)"
    }
}
