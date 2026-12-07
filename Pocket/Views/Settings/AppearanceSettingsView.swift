import SwiftUI

/// Appearance selection screen for System, Light, or Dark color mode using Pocket semantic color tokens.
public struct AppearanceSettingsView: View {
    @Bindable var viewModel: SettingsViewModel

    public init(viewModel: SettingsViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        List {
            Section {
                ForEach(PocketAppearancePreference.allCases) { option in
                    let isSelected = viewModel.preferences.appearance == option
                    Button {
                        viewModel.setAppearance(option)
                    } label: {
                        HStack(spacing: PocketSpacing.sm) {
                            Image(systemName: option.symbolName)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(isSelected ? PocketColors.receivableText : PocketColors.textSecondary)
                                .frame(width: 32, height: 32)
                                .background(isSelected ? PocketColors.softMint : PocketColors.surfaceSecondary)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.displayName)
                                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                                Text(subtitle(for: option))
                                    .pocketText(.caption, color: PocketColors.textSecondary)
                            }

                            Spacer(minLength: PocketSpacing.xs)

                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(PocketColors.receivableText)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: PocketSpacing.minTouchTarget)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.displayName)
                    .accessibilityValue(isSelected ? "Selected" : "Not selected")
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            } header: {
                Text("Color Scheme")
                    .pocketAccessibilityHeading()
            } footer: {
                Text("System automatically follows your iPhone or iPad appearance setting. All Pocket surfaces and status accents adapt in Light and Dark mode.")
            }
            .accessibilityIdentifier(PocketAccessibilityID.pickerSettingsAppearance)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .pocketCanvasBackground()
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func subtitle(for option: PocketAppearancePreference) -> String {
        switch option {
        case .system: return "Match device Light or Dark mode"
        case .light: return "Always use Pocket Light palette"
        case .dark: return "Always use Pocket Dark palette"
        }
    }
}
