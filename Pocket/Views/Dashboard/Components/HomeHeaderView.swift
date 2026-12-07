import SwiftUI

/// Compact top header for the Pocket Home Dashboard.
/// Displays the Pocket brand identity, time-appropriate greeting, subtitle,
/// and an optional settings button only when a destination handler is supplied.
public struct HomeHeaderView: View {
    private let greeting: String
    private let onAddExpense: (() -> Void)?
    private let onSettingsTap: (() -> Void)?

    public init(
        greeting: String,
        onAddExpense: (() -> Void)? = nil,
        onSettingsTap: (() -> Void)? = nil
    ) {
        self.greeting = greeting
        self.onAddExpense = onAddExpense
        self.onSettingsTap = onSettingsTap
    }

    public var body: some View {
        HStack(alignment: .top, spacing: PocketSpacing.md) {
            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                HStack(spacing: PocketSpacing.xs) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(PocketColors.softMint)
                            .frame(width: 28, height: 28)

                        Image(systemName: PocketIcons.Navigation.home)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(PocketColors.receivableText)
                            .accessibilityHidden(true)
                    }

                    Text("POCKET")
                        .pocketText(.microBadge, color: PocketColors.receivableText)
                        .tracking(1.1)
                }

                Text(greeting)
                    .pocketText(.screenTitle, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                Text("Your money, at a glance.")
                    .pocketText(.secondary, color: PocketColors.textSecondary)
            }

            Spacer(minLength: PocketSpacing.xs)

            HStack(spacing: PocketSpacing.xs) {
                if let onAddExpense {
                    Button(action: onAddExpense) {
                        Image(systemName: PocketIcons.Action.addSimple)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(PocketColors.onPrimary)
                            .frame(width: PocketSpacing.minTouchTarget, height: PocketSpacing.minTouchTarget)
                            .background(PocketColors.primary)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("Add expense")
                    .accessibilityHint("Opens the form to log a new personal expense")
                    .accessibilityIdentifier(PocketAccessibilityID.actionAddExpense)
                }

                if let onSettingsTap {
                    Button(action: onSettingsTap) {
                        Image(systemName: PocketIcons.Navigation.settings)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(PocketColors.textPrimary)
                            .frame(width: PocketSpacing.minTouchTarget, height: PocketSpacing.minTouchTarget)
                            .background(PocketColors.surface)
                            .clipShape(Circle())
                            .overlay(
                                Circle().strokeBorder(PocketColors.border, lineWidth: PocketSpacing.borderWidth)
                            )
                    }
                    .accessibilityLabel("Settings")
                    .accessibilityHint("Opens Pocket settings and preferences")
                    .accessibilityIdentifier(PocketAccessibilityID.actionOpenSettings)
                }
            }
        }
    }
}
