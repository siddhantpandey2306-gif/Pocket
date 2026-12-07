import SwiftUI

/// Visual variants for `PocketButton`.
public enum PocketButtonVariant {
    /// Solid Pocket Green fill with white label (primary actions).
    case primary
    /// Soft Mint fill with Forest text and subtle primary border (secondary actions).
    case secondary
    /// Surface fill with hairline border (neutral/cancel/filter actions).
    case outline
    /// Accessible tinted Coral surface with high-contrast Forest text and Coral accent icon.
    case destructive
}

/// Reusable Pocket button enforcing a 44pt minimum touch target, Dynamic Type wrapping,
/// consistent SF Symbol weighting, and Reduce Motion support.
public struct PocketButton: View {
    private let title: String
    private let systemImage: String?
    private let variant: PocketButtonVariant
    private let isFullWidth: Bool
    private let isDisabled: Bool
    private let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    public init(
        _ title: String,
        systemImage: String? = nil,
        variant: PocketButtonVariant = .primary,
        isFullWidth: Bool = true,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.variant = variant
        self.isFullWidth = isFullWidth
        self.isDisabled = isDisabled
        self.action = action
    }

    public var body: some View {
        let effectivelyEnabled = isEnabled && !isDisabled

        Button(action: action) {
            HStack(spacing: PocketSpacing.xs) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(iconColor)
                        .accessibilityHidden(true)
                }

                Text(title)
                    .font(.body.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, PocketSpacing.md)
            .padding(.vertical, PocketSpacing.sm)
            .frame(maxWidth: isFullWidth ? .infinity : nil, minHeight: PocketSpacing.minTouchTarget)
        }
        .buttonStyle(PocketPressableButtonStyle(variant: variant, isEnabled: effectivelyEnabled))
        .disabled(isDisabled)
    }

    private var foregroundColor: Color {
        switch variant {
        case .primary:
            return PocketColors.onPrimary
        case .secondary, .outline, .destructive:
            return PocketColors.textPrimary
        }
    }

    private var iconColor: Color {
        switch variant {
        case .primary:
            return PocketColors.onPrimary
        case .secondary:
            return PocketColors.receivableText
        case .outline:
            return PocketColors.textPrimary
        case .destructive:
            return PocketColors.dangerText
        }
    }
}

private struct PocketPressableButtonStyle: ButtonStyle {
    let variant: PocketButtonVariant
    let isEnabled: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous)

        configuration.label
            .background(backgroundColor(isPressed: configuration.isPressed))
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(borderColor, lineWidth: PocketSpacing.borderWidth)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.92 : 1.0) : 0.48)
            .scaleEffect(scaleAmount(isPressed: configuration.isPressed))
            .animation(PocketTheme.standardAnimation(reduceMotion: reduceMotion), value: configuration.isPressed)
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        switch variant {
        case .primary:
            return isPressed ? PocketColors.primary.opacity(0.88) : PocketColors.primary
        case .secondary:
            return isPressed ? PocketColors.softMint.opacity(0.8) : PocketColors.softMint
        case .outline:
            return isPressed ? PocketColors.surfaceSecondary : PocketColors.surface
        case .destructive:
            return isPressed ? PocketColors.coral.opacity(0.24) : PocketColors.coralTint
        }
    }

    private var borderColor: Color {
        switch variant {
        case .primary:
            return .clear
        case .secondary:
            return PocketColors.primary.opacity(0.28)
        case .outline:
            return PocketColors.border
        case .destructive:
            return PocketColors.coral.opacity(0.35)
        }
    }

    private func scaleAmount(isPressed: Bool) -> CGFloat {
        guard !reduceMotion, isPressed else { return 1.0 }
        return 0.985
    }
}
