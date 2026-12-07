import SwiftUI
import SwiftData
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

/// Manages local notification category toggles and system notification permission status
/// without requesting permissions merely upon opening Settings.
public struct NotificationSettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL

    @Bindable var viewModel: SettingsViewModel

    public init(viewModel: SettingsViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        List {
            if let errorMessage = viewModel.errorMessage {
                Section {
                    statusRow(errorMessage, isError: true)
                }
            } else if let statusMessage = viewModel.lastStatusMessage {
                Section {
                    statusRow(statusMessage, isError: false)
                }
            }

            Section {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PocketSpacing.sm) {
                        permissionLabelBlock
                        Spacer(minLength: PocketSpacing.xs)
                        permissionStatusBadge
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                        permissionLabelBlock
                        permissionStatusBadge
                    }
                }
                .padding(.vertical, PocketSpacing.xxs)

                if viewModel.notificationAuthorizationStatus == .denied {
                    #if canImport(UIKit)
                    Button {
                        if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                            openURL(settingsURL)
                        }
                    } label: {
                        Label("Open iOS Settings", systemImage: "arrow.up.forward.app")
                            .pocketText(.bodyEmphasized, color: PocketColors.receivableText)
                            .frame(minHeight: PocketSpacing.minTouchTarget)
                    }
                    .accessibilityHint("Opens system Settings so you can allow Pocket notifications")
                    #endif
                }
            } header: {
                Text("System Permission")
                    .pocketAccessibilityHeading()
            } footer: {
                Text("Notification delivery also requires iOS permission. Pocket never prompts for notification permission just by opening Settings.")
            }

            Section {
                Toggle(isOn: budgetNotificationsBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Budget Notifications")
                            .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                        Text("Local alerts when active budgets cross approaching (75%) or over-limit thresholds.")
                            .pocketText(.caption, color: PocketColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(PocketColors.primary)
                .frame(minHeight: PocketSpacing.minTouchTarget)
                .accessibilityIdentifier(PocketAccessibilityID.toggleBudgetNotifications)

                Toggle(isOn: reminderNotificationsBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Payment Reminder Notifications")
                            .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                        Text("Scheduled local due alerts for your payment reminders. Disabling stops future alerts without deleting reminders.")
                            .pocketText(.caption, color: PocketColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(PocketColors.primary)
                .frame(minHeight: PocketSpacing.minTouchTarget)
                .accessibilityIdentifier(PocketAccessibilityID.toggleReminderNotifications)
            } header: {
                Text("Notification Categories")
                    .pocketAccessibilityHeading()
            } footer: {
                Text("All alerts are scheduled locally on your device using Apple UserNotifications with lock-screen note privacy.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .pocketCanvasBackground()
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await viewModel.refreshNotificationStatus()
        }
        .refreshable {
            await viewModel.refreshNotificationStatus()
        }
    }

    private var budgetNotificationsBinding: Binding<Bool> {
        Binding(
            get: { viewModel.preferences.budgetNotificationsEnabled },
            set: { newValue in
                Task {
                    await viewModel.setBudgetNotificationsEnabled(newValue)
                }
            }
        )
    }

    private var reminderNotificationsBinding: Binding<Bool> {
        Binding(
            get: { viewModel.preferences.reminderNotificationsEnabled },
            set: { newValue in
                Task {
                    await viewModel.setReminderNotificationsEnabled(newValue, in: modelContext)
                }
            }
        )
    }

    private var permissionLabelBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("iOS Notification Permission")
                .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
            Text(permissionGuidanceText)
                .pocketText(.caption, color: PocketColors.textSecondary)
        }
    }

    private var permissionStatusBadge: some View {
        let color: Color
        let bg: Color
        switch viewModel.notificationAuthorizationStatus {
        case .authorized, .provisional, .ephemeral:
            color = PocketColors.receivableText
            bg = PocketColors.softMint
        case .denied:
            color = PocketColors.dangerText
            bg = PocketColors.coralTint
        case .notDetermined:
            color = PocketColors.warningText
            bg = PocketColors.amberTint
        @unknown default:
            color = PocketColors.textSecondary
            bg = PocketColors.surfaceSecondary
        }

        return Text(viewModel.notificationPermissionLabel)
            .pocketText(.microBadge, color: color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(bg)
            .clipShape(Capsule())
    }

    private var permissionGuidanceText: String {
        switch viewModel.notificationAuthorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return "Pocket can deliver scheduled local alerts."
        case .denied:
            return "Enable notifications in iOS Settings to receive alerts."
        case .notDetermined:
            return "Permission will be requested only when you schedule a reminder."
        @unknown default:
            return "System permission status is currently unavailable."
        }
    }

    private func statusRow(_ message: String, isError: Bool) -> some View {
        HStack(spacing: PocketSpacing.xs) {
            Image(systemName: isError ? PocketIcons.Status.budgetExceeded : PocketIcons.Status.settled)
                .foregroundStyle(isError ? PocketColors.dangerText : PocketColors.receivableText)
                .accessibilityHidden(true)
            Text(message)
                .pocketText(.secondary, color: PocketColors.textPrimary)
        }
    }
}
