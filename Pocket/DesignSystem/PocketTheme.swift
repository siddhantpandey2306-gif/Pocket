import SwiftUI

/// Unified namespace and view modifiers for Pocket's design system.
public enum PocketTheme {
    public static let colors = PocketColors.self
    public static let typography = PocketTypography.self
    public static let spacing = PocketSpacing.self
    public static let icons = PocketIcons.self

    /// Standard spring transition that falls back to a gentle fade when Reduce Motion is enabled.
    public static func standardAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.32, dampingFraction: 0.86)
    }
}

// MARK: - Shared Surface Modifiers

private struct PocketCanvasBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(PocketColors.background.ignoresSafeArea())
    }
}

public extension View {
    /// Applies Pocket's warm stone-tinted canvas background (`#F8F9F7` light / `#111714` dark).
    func pocketCanvasBackground() -> some View {
        modifier(PocketCanvasBackgroundModifier())
    }
}
