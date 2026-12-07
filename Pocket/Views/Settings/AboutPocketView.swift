import SwiftUI

/// Honest local-first privacy, architecture, and bundle version details for Pocket.
public struct AboutPocketView: View {
    @Bindable private var preferences: PocketPreferencesStore

    public init(preferences: PocketPreferencesStore = .shared) {
        self.preferences = preferences
    }

    public var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                    HStack(spacing: PocketSpacing.sm) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(PocketColors.softMint)
                                .frame(width: 48, height: 48)
                            Image(systemName: PocketIcons.Navigation.home)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(PocketColors.receivableText)
                                .accessibilityHidden(true)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Pocket")
                                .pocketText(.screenTitle, color: PocketColors.textPrimary)
                            Text("Your money. Your people. Your control.")
                                .pocketText(.secondary, color: PocketColors.receivableText)
                        }
                    }

                    Text(SettingsViewModel.appVersionDisplayString())
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }
                .padding(.vertical, PocketSpacing.xs)
                .pocketAccessibleElement(
                    label: "Pocket",
                    value: "Your money. Your people. Your control. \(SettingsViewModel.appVersionDisplayString())"
                )
            }

            Section {
                infoRow(
                    title: "Local-First Storage",
                    symbol: "internaldrive.fill",
                    description: "All expenses, budgets, friends, groups, settlements, and reminders are stored on this device using Apple SwiftData with exact integer-paise (Int64) accounting."
                )

                infoRow(
                    title: "Pocket Connect (Offline Local Demo)",
                    symbol: PocketIcons.Status.pocketConnect,
                    description: "Pocket Connect in this offline version is strictly a local/offline demonstration using on-device profiles and calculations. It does not perform live multi-device synchronization, Bluetooth discovery, or remote peer messaging."
                )

                infoRow(
                    title: "How Local Notifications Work",
                    symbol: PocketIcons.Status.reminder,
                    description: "Budget alerts and payment reminders are evaluated and scheduled locally via Apple UserNotifications. Lock-screen alerts display only titles and never expose notes or account balances."
                )

                infoRow(
                    title: "Offline Architecture & Privacy",
                    symbol: PocketIcons.Status.offline,
                    description: "This offline build does not require an account, does not include third-party analytics SDKs, and does not send your financial data to any Pocket backend."
                )
            } header: {
                Text("How Pocket Works")
                    .pocketAccessibilityHeading()
            }

            Section {
                Button {
                    preferences.hasCompletedOnboarding = false
                } label: {
                    Label("Replay Welcome Guide", systemImage: "book.pages")
                        .pocketText(.bodyEmphasized, color: PocketColors.receivableText)
                        .frame(minHeight: PocketSpacing.minTouchTarget)
                }
                .accessibilityHint("Shows the 3-screen Pocket introduction again")
                .accessibilityIdentifier(PocketAccessibilityID.actionReplayOnboarding)
            } header: {
                Text("Walkthrough")
                    .pocketAccessibilityHeading()
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .pocketCanvasBackground()
        .navigationTitle("About Pocket")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func infoRow(title: String, symbol: String, description: String) -> some View {
        HStack(alignment: .top, spacing: PocketSpacing.sm) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(PocketColors.receivableText)
                .frame(width: 32, height: 32)
                .background(PocketColors.softMint)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text(title)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                Text(description)
                    .pocketText(.caption, color: PocketColors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, PocketSpacing.xxs)
    }
}
