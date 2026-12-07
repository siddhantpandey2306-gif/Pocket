import CoreGraphics

/// 4pt-grid spacing, corner radius, border, and touch-target constants for Pocket.
public enum PocketSpacing {

    // MARK: - Spacing Scale (4pt Base Grid)

    /// 4pt — Icon-to-micro-label gap, tight stacked metadata.
    public static let xxs: CGFloat = 4

    /// 8pt — Inline badge padding, compact element gap.
    public static let xs: CGFloat = 8

    /// 12pt — Inner row spacing, chip spacing.
    public static let sm: CGFloat = 12

    /// 16pt — Standard card internal padding and screen horizontal margin.
    public static let md: CGFloat = 16

    /// 24pt — Major section separation on scrollable dashboards.
    public static let lg: CGFloat = 24

    /// 32pt — Top-level hero breathing space and empty-state padding.
    public static let xl: CGFloat = 32

    // MARK: - Semantic Layout Metrics

    /// Standard internal padding for cards (`16pt`).
    public static let cardPadding: CGFloat = md

    /// Standard horizontal inset for primary scroll views (`16pt`).
    public static let screenHorizontal: CGFloat = md

    /// Standard vertical gap between stacked cards (`12pt`).
    public static let cardStackGap: CGFloat = sm

    /// Minimum interactive touch target per Apple HIG (`44pt`).
    public static let minTouchTarget: CGFloat = 44

    // MARK: - Radii & Borders

    /// Continuous corner radius for cards (`16pt`).
    public static let cardCornerRadius: CGFloat = 16

    /// Continuous corner radius for buttons and input wells (`12pt`).
    public static let controlCornerRadius: CGFloat = 12

    /// Hairline border width for crisp surface separation (`1pt`).
    public static let borderWidth: CGFloat = 1

    /// Standard progress bar track height (`8pt`).
    public static let progressBarHeight: CGFloat = 8
}
