import SwiftUI

/// Semantic text styles built on Apple's native SF Pro system typography.
/// Uses standard SwiftUI semantic `Font` styles so Dynamic Type scales automatically
/// from xSmall through Accessibility XXL (AX5).
public enum PocketTextStyle {
    /// Hero financial amount (TrueSpend banner, receipt total). Uses monospaced digits.
    case heroAmount
    /// Top-level screen and modal titles.
    case screenTitle
    /// Section and card headers.
    case sectionHeader
    /// Medium financial metrics and summary balances. Uses monospaced digits.
    case cardMetric
    /// Transaction row amounts and inline numbers. Uses monospaced digits.
    case rowAmount
    /// Standard body copy.
    case body
    /// Emphasized body copy (button labels, primary list titles).
    case bodyEmphasized
    /// Secondary metadata, categories, and timestamps.
    case secondary
    /// Status pills, progress captions, and percentage tags. Uses monospaced digits.
    case caption
    /// Compact micro badges.
    case microBadge

    public var font: Font {
        switch self {
        case .heroAmount:
            return .largeTitle.weight(.bold)
        case .screenTitle:
            return .title2.weight(.bold)
        case .sectionHeader:
            return .headline.weight(.semibold)
        case .cardMetric:
            return .title3.weight(.semibold)
        case .rowAmount:
            return .body.weight(.semibold)
        case .body:
            return .body
        case .bodyEmphasized:
            return .body.weight(.medium)
        case .secondary:
            return .subheadline
        case .caption:
            return .caption.weight(.medium)
        case .microBadge:
            return .caption2.weight(.semibold)
        }
    }

    /// True for styles that frequently render currency values, percentages, or counts.
    public var usesMonospacedDigits: Bool {
        switch self {
        case .heroAmount, .cardMetric, .rowAmount, .caption:
            return true
        case .screenTitle, .sectionHeader, .body, .bodyEmphasized, .secondary, .microBadge:
            return false
        }
    }
}

/// Central typography helpers for Pocket.
public enum PocketTypography {
    public static let heroAmount = PocketTextStyle.heroAmount.font
    public static let screenTitle = PocketTextStyle.screenTitle.font
    public static let sectionHeader = PocketTextStyle.sectionHeader.font
    public static let cardMetric = PocketTextStyle.cardMetric.font
    public static let rowAmount = PocketTextStyle.rowAmount.font
    public static let body = PocketTextStyle.body.font
    public static let bodyEmphasized = PocketTextStyle.bodyEmphasized.font
    public static let secondary = PocketTextStyle.secondary.font
    public static let caption = PocketTextStyle.caption.font
    public static let microBadge = PocketTextStyle.microBadge.font
}

// MARK: - View Modifiers

private struct PocketTextStyleModifier: ViewModifier {
    let style: PocketTextStyle
    let color: Color?

    func body(content: Content) -> some View {
        let styled = content
            .font(style.font)
            .foregroundStyle(color ?? PocketColors.textPrimary)

        if style.usesMonospacedDigits {
            styled.monospacedDigit()
        } else {
            styled
        }
    }
}

public extension View {
    /// Applies a Pocket SF Pro text style, semantic foreground color, and monospaced digits where needed.
    func pocketText(_ style: PocketTextStyle, color: Color? = nil) -> some View {
        modifier(PocketTextStyleModifier(style: style, color: color))
    }

    /// Ensures any financial figure uses tabular monospaced digits to prevent layout jitter.
    func pocketFinancialDigits() -> some View {
        self.monospacedDigit()
    }
}
