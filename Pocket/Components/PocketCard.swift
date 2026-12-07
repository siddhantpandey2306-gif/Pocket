import SwiftUI

/// Visual style variants for `PocketCard`.
public enum PocketCardStyle {
    /// Standard crisp white (light) / elevated charcoal (dark) card with hairline border.
    case standard
    /// Soft Mint tinted card for TrueSpend summaries and highlighted callouts.
    case highlighted
    /// Standard card with a subtle ambient shadow for primary focal containers.
    case elevated
}

/// Reusable surface container following Pocket's 16pt continuous radius and 1pt border system.
public struct PocketCard<Content: View>: View {
    private let style: PocketCardStyle
    private let padding: CGFloat
    private let content: Content

    @Environment(\.colorScheme) private var colorScheme

    public init(
        style: PocketCardStyle = .standard,
        padding: CGFloat = PocketSpacing.cardPadding,
        @ViewBuilder content: () -> Content
    ) {
        self.style = style
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(backgroundColor)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(borderColor, lineWidth: PocketSpacing.borderWidth)
            )
            .shadow(
                color: shadowColor,
                radius: style == .elevated ? 8 : 0,
                x: 0,
                y: style == .elevated ? 2 : 0
            )
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: PocketSpacing.cardCornerRadius, style: .continuous)
    }

    private var backgroundColor: Color {
        switch style {
        case .standard, .elevated:
            return PocketColors.surface
        case .highlighted:
            return PocketColors.softMint
        }
    }

    private var borderColor: Color {
        switch style {
        case .standard, .elevated:
            return PocketColors.border
        case .highlighted:
            return PocketColors.primary.opacity(0.24)
        }
    }

    private var shadowColor: Color {
        guard style == .elevated, colorScheme == .light else {
            return .clear
        }
        return PocketColors.brandForest.opacity(0.05)
    }
}
