import SwiftUI

/// Reusable circular initials badge for local friends using Pocket's botanical-earth palette.
public struct FriendAvatarBadge: View {
    private let name: String
    private let tint: AvatarTint
    private let size: CGFloat

    public init(name: String, tint: AvatarTint = .green, size: CGFloat = 38) {
        self.name = name
        self.tint = tint
        self.size = size
    }

    public var body: some View {
        ZStack {
            Circle()
                .fill(backgroundColor)
                .frame(width: size, height: size)

            Text(initials)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(foregroundColor)
        }
        .accessibilityHidden(true)
    }

    private var initials: String {
        let words = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)

        if let first = words.first?.first {
            if words.count > 1, let second = words.last?.first {
                return "\(first)\(second)".uppercased()
            }
            return String(first).uppercased()
        }
        return "?"
    }

    private var backgroundColor: Color {
        switch tint {
        case .green: return PocketColors.softMint
        case .forest: return PocketColors.surfaceSecondary
        case .amber: return PocketColors.amberTint
        case .coral: return PocketColors.coralTint
        case .sage: return PocketColors.greenTint
        case .stone: return PocketColors.surfaceSecondary
        }
    }

    private var foregroundColor: Color {
        switch tint {
        case .green, .sage: return PocketColors.primary
        case .forest, .stone: return PocketColors.textPrimary
        case .amber: return PocketColors.textPrimary
        case .coral: return PocketColors.textPrimary
        }
    }
}
