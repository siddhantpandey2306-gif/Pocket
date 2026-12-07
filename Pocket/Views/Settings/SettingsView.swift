import SwiftUI
import SwiftData

/// Main Pocket Settings hub pushed from the Home header without altering the 4-tab layout.
public struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext

    @State private var viewModel: SettingsViewModel
    private let onPreferencesChanged: (() -> Void)?
    private let onDataReset: (() -> Void)?

    public init(
        preferences: PocketPreferencesStore = .shared,
        onPreferencesChanged: (() -> Void)? = nil,
        onDataReset: (() -> Void)? = nil
    ) {
        _viewModel = State(initialValue: SettingsViewModel(preferences: preferences))
        self.onPreferencesChanged = onPreferencesChanged
        self.onDataReset = onDataReset
    }

    public var body: some View {
        List {
            if let errorMessage = viewModel.errorMessage {
                Section {
                    statusBanner(errorMessage, isError: true)
                }
            }

            Section {
                NavigationLink {
                    AppearanceSettingsView(viewModel: viewModel)
                } label: {
                    settingsNavigationRow(
                        title: "Appearance",
                        subtitle: viewModel.preferences.appearance.displayName,
                        symbol: viewModel.preferences.appearance.symbolName
                    )
                }
                .accessibilityIdentifier(PocketAccessibilityID.actionOpenAppearanceSettings)

                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                    HStack(spacing: PocketSpacing.sm) {
                        settingsIconBadge("calendar")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Week Start")
                                .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                            Text("Applies to weekly budgets, summaries, and weekly chart buckets.")
                                .pocketText(.caption, color: PocketColors.textSecondary)
                        }
                    }

                    Picker("Week Start", selection: weekStartBinding) {
                        ForEach(PocketWeekStartPreference.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Week starts on")
                    .accessibilityIdentifier(PocketAccessibilityID.pickerSettingsWeekStart)
                }
                .padding(.vertical, PocketSpacing.xxs)

                HStack(spacing: PocketSpacing.sm) {
                    settingsIconBadge("indianrupeesign.circle.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Currency")
                            .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                        Text(PocketCurrencyInfo.detailDescription)
                            .pocketText(.caption, color: PocketColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: PocketSpacing.xs)
                    Text("\(PocketCurrencyInfo.code) (\(PocketCurrencyInfo.symbol))")
                        .pocketText(.rowAmount, color: PocketColors.textSecondary)
                }
                .padding(.vertical, PocketSpacing.xxs)
                .pocketAccessibleElement(
                    label: "Currency",
                    value: "\(PocketCurrencyInfo.displayName), symbol \(PocketCurrencyInfo.symbol), read-only"
                )
            } header: {
                Text("General")
                    .pocketAccessibilityHeading()
            }

            Section {
                NavigationLink {
                    NotificationSettingsView(viewModel: viewModel)
                } label: {
                    settingsNavigationRow(
                        title: "Notifications",
                        subtitle: notificationSummaryText,
                        symbol: PocketIcons.Status.reminder
                    )
                }
                .accessibilityIdentifier(PocketAccessibilityID.actionOpenNotificationSettings)
            } header: {
                Text("Alerts")
                    .pocketAccessibilityHeading()
            }

            Section {
                NavigationLink {
                    DataManagementView(viewModel: viewModel) {
                        onDataReset?()
                    }
                } label: {
                    settingsNavigationRow(
                        title: "Data Management",
                        subtitle: "\(viewModel.recordCounts.totalCount) local records · CSV export & reset",
                        symbol: "externaldrive.fill"
                    )
                }
                .accessibilityIdentifier(PocketAccessibilityID.actionOpenDataManagement)
            } header: {
                Text("Data & Backup")
                    .pocketAccessibilityHeading()
            }

            Section {
                NavigationLink {
                    AboutPocketView(preferences: viewModel.preferences)
                } label: {
                    settingsNavigationRow(
                        title: "Privacy & About Pocket",
                        subtitle: SettingsViewModel.appVersionDisplayString(),
                        symbol: "info.circle.fill"
                    )
                }
                .accessibilityIdentifier(PocketAccessibilityID.actionOpenAboutPocket)
            } header: {
                Text("About")
                    .pocketAccessibilityHeading()
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .pocketCanvasBackground()
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .task {
            await viewModel.refreshNotificationStatus()
            viewModel.refreshRecordCounts(using: modelContext)
        }
        .onAppear {
            viewModel.refreshRecordCounts(using: modelContext)
        }
    }

    private var weekStartBinding: Binding<PocketWeekStartPreference> {
        Binding(
            get: { viewModel.preferences.weekStart },
            set: { newValue in
                viewModel.setWeekStart(newValue)
                onPreferencesChanged?()
            }
        )
    }

    private var notificationSummaryText: String {
        let budgetState = viewModel.preferences.budgetNotificationsEnabled ? "Budgets On" : "Budgets Off"
        let reminderState = viewModel.preferences.reminderNotificationsEnabled ? "Reminders On" : "Reminders Off"
        return "\(budgetState) · \(reminderState)"
    }

    private func settingsNavigationRow(title: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: PocketSpacing.sm) {
            settingsIconBadge(symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                Text(subtitle)
                    .pocketText(.caption, color: PocketColors.textSecondary)
                    .lineLimit(2)
            }
        }
        .frame(minHeight: PocketSpacing.minTouchTarget)
    }

    private func settingsIconBadge(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(PocketColors.receivableText)
            .frame(width: 32, height: 32)
            .background(PocketColors.softMint)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }

    private func statusBanner(_ message: String, isError: Bool) -> some View {
        HStack(spacing: PocketSpacing.xs) {
            Image(systemName: isError ? PocketIcons.Status.budgetExceeded : PocketIcons.Status.settled)
                .foregroundStyle(isError ? PocketColors.dangerText : PocketColors.receivableText)
                .accessibilityHidden(true)
            Text(message)
                .pocketText(.secondary, color: PocketColors.textPrimary)
        }
    }
}
