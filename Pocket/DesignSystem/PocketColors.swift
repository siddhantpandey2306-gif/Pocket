import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Central color palette for Pocket.
/// Light appearance is the primary design, with semantic dark-mode equivalents
/// prepared so every surface and ink token adapts cleanly.
public enum PocketColors {

    // MARK: - Fixed Brand Swatches

    /// Primary brand accent: #328C67
    public static let brandGreen = Color(hex: 0x328C67)

    /// Deep forest ink: #263C32
    public static let brandForest = Color(hex: 0x263C32)

    /// Soft mint surface highlight: #E8F2EC
    public static let brandSoftMint = Color(hex: 0xE8F2EC)

    /// Warm stone-tinted light canvas: #F8F9F7
    public static let brandBackground = Color(hex: 0xF8F9F7)

    /// Caution / approaching limit amber: #E5A85B
    public static let brandAmber = Color(hex: 0xE5A85B)

    /// Over-budget / attention coral: #D97757
    public static let brandCoral = Color(hex: 0xD97757)

    // MARK: - Adaptive Semantic Brand & Status Colors

    /// Primary interactive accent and healthy progress fill.
    /// Light: #328C67 | Dark: #43A67D
    public static let primary = adaptiveColor(lightHex: 0x328C67, darkHex: 0x43A67D)

    /// Primary high-emphasis ink (headings, hero currency figures, body titles).
    /// Light: #263C32 | Dark: #ECF2EE
    public static let forest = adaptiveColor(lightHex: 0x263C32, darkHex: 0xECF2EE)

    /// Tinted botanical container background (TrueSpend callouts, selected chips).
    /// Light: #E8F2EC | Dark: #1D3329
    public static let softMint = adaptiveColor(lightHex: 0xE8F2EC, darkHex: 0x1D3329)

    /// Primary screen canvas background.
    /// Light: #F8F9F7 | Dark: #111714
    public static let background = adaptiveColor(lightHex: 0xF8F9F7, darkHex: 0x111714)

    /// Caution / approaching budget limit accent.
    /// Light: #E5A85B | Dark: #EAB56F
    public static let amber = adaptiveColor(lightHex: 0xE5A85B, darkHex: 0xEAB56F)

    /// Over-budget / destructive / overdue attention accent.
    /// Light: #D97757 | Dark: #E3896B
    public static let coral = adaptiveColor(lightHex: 0xD97757, darkHex: 0xE3896B)

    // MARK: - Adaptive Surfaces, Text & Borders

    /// Elevated card and sheet container surface.
    /// Light: #FFFFFF | Dark: #18211D
    public static let surface = adaptiveColor(lightHex: 0xFFFFFF, darkHex: 0x18211D)

    /// Nested subtle wells, progress bar tracks, and secondary controls.
    /// Light: #F0F3F0 | Dark: #222E28
    public static let surfaceSecondary = adaptiveColor(lightHex: 0xF0F3F0, darkHex: 0x222E28)

    /// Primary readable text color (alias of semantic `forest`).
    public static let textPrimary = forest

    /// Secondary metadata, timestamps, and subtitles.
    /// Light: #53655C | Dark: #A3B5AC
    public static let textSecondary = adaptiveColor(lightHex: 0x53655C, darkHex: 0xA3B5AC)

    /// Hairline 1pt border and subtle divider ink.
    /// Light: #DCE3DE | Dark: #2D3D35
    public static let border = adaptiveColor(lightHex: 0xDCE3DE, darkHex: 0x2D3D35)

    /// High-contrast label color for primary buttons filled with `primary`.
    public static let onPrimary = Color.white

    /// Accessible tinted badge fills (paired with `textPrimary` and full-saturation icon).
    public static let amberTint = amber.opacity(0.16)
    public static let coralTint = coral.opacity(0.16)
    public static let greenTint = primary.opacity(0.14)

    // MARK: - Accessible Semantic Foreground Text Colors (WCAG AA >= 4.5:1)

    /// High-contrast readable text accent for receivables, healthy status, and positive metrics.
    /// Light: #1E6B4B (~6.5:1 on white) | Dark: #6FD1A7
    public static let receivableText = adaptiveColor(lightHex: 0x1E6B4B, darkHex: 0x6FD1A7)

    /// High-contrast readable text accent for pending, approaching-limit, payable, and due-today metrics.
    /// Light: #8A5300 (~6.9:1 on white, ~6.2:1 on amberTint) | Dark: #F5C478
    public static let warningText = adaptiveColor(lightHex: 0x8A5300, darkHex: 0xF5C478)

    /// High-contrast readable text accent for exceeded budgets, overdue reminders, and error/danger labels.
    /// Light: #A93F21 (~7.1:1 on white, ~6.3:1 on coralTint) | Dark: #F29A7E
    public static let dangerText = adaptiveColor(lightHex: 0xA93F21, darkHex: 0xF29A7E)

    // MARK: - Helpers

    private static func adaptiveColor(lightHex: UInt32, darkHex: UInt32) -> Color {
        #if canImport(UIKit)
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: darkHex)
                : UIColor(hex: lightHex)
        })
        #elseif canImport(AppKit)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? NSColor(hex: darkHex) : NSColor(hex: lightHex)
        })
        #else
        return Color(hex: lightHex)
        #endif
    }
}

// MARK: - File-Private Hex Initializers

private extension Color {
    init(hex: UInt32) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1.0)
    }
}

#if canImport(UIKit)
private extension UIColor {
    convenience init(hex: UInt32) {
        let red = CGFloat((hex >> 16) & 0xFF) / 255.0
        let green = CGFloat((hex >> 8) & 0xFF) / 255.0
        let blue = CGFloat(hex & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue, alpha: 1.0)
    }
}
#elseif canImport(AppKit)
private extension NSColor {
    convenience init(hex: UInt32) {
        let red = CGFloat((hex >> 16) & 0xFF) / 255.0
        let green = CGFloat((hex >> 8) & 0xFF) / 255.0
        let blue = CGFloat(hex & 0xFF) / 255.0
        self.init(srgbRed: red, green: green, blue: blue, alpha: 1.0)
    }
}
#endif
