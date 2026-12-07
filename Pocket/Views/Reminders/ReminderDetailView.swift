import SwiftUI
import SwiftData

/// Detailed inspection screen for a `PaymentReminder` displaying due status, notification state,
/// linked obligation metadata, and safe Complete, Cancel, Edit, and Record Settlement actions.
public struct ReminderDetailView: View {
    @Environment(\.modelContext) private var modelContext

    @State private var viewModel = RemindersViewModel()
    @State private var detail: ReminderDetailState?
    @State private var noticeMessage: String?
    @State private var errorMessage: String?

    @State private var isPresentingEdit = false
    @State private var isPresentingSettlement = false
    @State private var isConfirmingCancel = false
    @State private var isProcessingAction = false

    private let reminderID: UUID
    private let onChanged: (() -> Void)?

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    public init(reminderID: UUID, onChanged: (() -> Void)? = nil) {
        self.reminderID = reminderID
        self.onChanged = onChanged
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PocketSpacing.md) {
                if let errorMessage {
                    messageBanner(errorMessage, isError: true)
                } else if let noticeMessage {
                    messageBanner(noticeMessage, isError: false)
                }

                if let detail {
                    heroCard(detail)
                    notificationStatusCard(detail)
                    metadataCard(detail)
                    actionsSection(detail)
                } else if errorMessage == nil {
                    PocketCard {
                        Text("This reminder could not be found.")
                            .pocketText(.secondary, color: PocketColors.textSecondary)
                    }
                }
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .navigationTitle("Reminder Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let detail, detail.persistedStatus == .scheduled {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") {
                        isPresentingEdit = true
                    }
                }
            }
        }
        .task {
            await reload()
        }
        .onAppear {
            Task { await reload() }
        }
        .refreshable {
            await reload()
        }
        .sheet(isPresented: $isPresentingEdit) {
            if let detail {
                AddEditReminderView(mode: .edit(detail.id)) { notice in
                    noticeMessage = notice
                    Task {
                        await reload()
                        onChanged?()
                    }
                }
            }
        }
        .sheet(isPresented: $isPresentingSettlement) {
            if let detail, let friendID = detail.friendID {
                RecordSettlementSheet(
                    initialFriendID: friendID,
                    initialDirection: .friendPaidUser,
                    initialAmountPaise: detail.amountPaise,
                    initialGroupID: detail.groupID,
                    relatedExpenseID: detail.relatedExpenseID
                ) {
                    Task {
                        await reload()
                        onChanged?()
                    }
                }
            }
        }
        .confirmationDialog(
            "Cancel this reminder?",
            isPresented: $isConfirmingCancel,
            titleVisibility: .visible
        ) {
            Button("Cancel Reminder", role: .destructive) {
                performCancel()
            }
            Button("Keep Reminder", role: .cancel) {}
        } message: {
            Text("Cancelling removes any pending system alert without changing your expenses or settlement balances.")
        }
    }

    // MARK: - Cards

    private func heroCard(_ detail: ReminderDetailState) -> some View {
        PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(alignment: .top, spacing: PocketSpacing.xs) {
                    Text(detail.title)
                        .pocketText(.screenTitle, color: PocketColors.textPrimary)

                    Spacer(minLength: PocketSpacing.xs)

                    reminderStatusPill(detail.displayStatus)
                }

                Text(CurrencyFormatter.format(detail.amountPaise))
                    .pocketText(.heroAmount, color: PocketColors.textPrimary)
                    .minimumScaleFactor(0.8)
                    .lineLimit(1)

                Text("Due \(Self.dateTimeFormatter.string(from: detail.scheduledDate))")
                    .pocketText(.secondary, color: PocketColors.textSecondary)
            }
        }
        .pocketAccessibleElement(
            label: "\(detail.title), \(detail.displayStatus.displayName)",
            value: CurrencyFormatter.formatSpoken(detail.amountPaise)
        )
    }

    private func notificationStatusCard(_ detail: ReminderDetailState) -> some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.xs) {
                    Image(systemName: detail.isNotificationScheduled ? PocketIcons.Status.settled : PocketIcons.Status.reminder)
                        .foregroundStyle(detail.isNotificationScheduled ? PocketColors.primary : PocketColors.textSecondary)
                        .accessibilityHidden(true)

                    Text(
                        detail.persistedStatus == .scheduled
                            ? (detail.isNotificationScheduled ? "Local notification scheduled" : "No system alert scheduled")
                            : "System alerts stopped (\(detail.displayStatus.displayName))"
                    )
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                }

                Text(
                    detail.isNotificationScheduled
                        ? "Alert uses identifier \(detail.notificationIdentifier) and hides sensitive notes on the lock screen."
                        : "Reminders remain tracked inside Pocket even without an OS alert."
                )
                .pocketText(.caption, color: PocketColors.textSecondary)

                if detail.persistedStatus == .scheduled && !detail.isNotificationScheduled {
                    PocketButton(
                        "Schedule Notification",
                        systemImage: PocketIcons.Status.reminder,
                        variant: .secondary,
                        isDisabled: isProcessingAction
                    ) {
                        retryNotificationSchedule(for: detail.id)
                    }
                }
            }
        }
    }

    private func metadataCard(_ detail: ReminderDetailState) -> some View {
        PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                metadataRow(label: "Repeat", value: detail.repeatRule.displayName)

                if let friendName = detail.friendName {
                    Divider().overlay(PocketColors.border)
                    metadataRow(label: "Friend", value: friendName)
                }

                if let groupName = detail.groupName {
                    Divider().overlay(PocketColors.border)
                    metadataRow(label: "Group", value: groupName)
                }

                if let expenseTitle = detail.relatedExpenseTitle {
                    Divider().overlay(PocketColors.border)
                    metadataRow(label: "Linked Shared Bill", value: expenseTitle)
                }

                if !detail.note.isEmpty {
                    Divider().overlay(PocketColors.border)
                    VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                        Text("Note (Private inside Pocket)")
                            .pocketText(.caption, color: PocketColors.textSecondary)
                        Text(detail.note)
                            .pocketText(.body, color: PocketColors.textPrimary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func actionsSection(_ detail: ReminderDetailState) -> some View {
        if detail.persistedStatus == .scheduled {
            VStack(spacing: PocketSpacing.xs) {
                PocketButton("Mark Completed", systemImage: PocketIcons.Status.settled, isDisabled: isProcessingAction) {
                    performComplete()
                }

                if detail.friendID != nil {
                    PocketButton("Record Settlement", systemImage: PocketIcons.Navigation.groups, variant: .secondary) {
                        isPresentingSettlement = true
                    }
                    .accessibilityIdentifier(PocketAccessibilityID.actionRecordSettlement)
                }

                PocketButton("Cancel Reminder", systemImage: PocketIcons.Action.close, variant: .destructive, isDisabled: isProcessingAction) {
                    isConfirmingCancel = true
                }
            }
        }
    }

    private func metadataRow(label: String, value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(label)
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                Spacer(minLength: PocketSpacing.xs)
                Text(value)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
            }

            VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                Text(label)
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                Text(value)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
            }
        }
    }

    private func reminderStatusPill(_ status: ReminderDisplayStatus) -> some View {
        let color: Color
        let background: Color
        switch status {
        case .overdue:
            color = PocketColors.dangerText
            background = PocketColors.coralTint
        case .dueToday:
            color = PocketColors.warningText
            background = PocketColors.amberTint
        case .upcoming:
            color = PocketColors.receivableText
            background = PocketColors.softMint
        case .completed:
            color = PocketColors.receivableText
            background = PocketColors.softMint
        case .cancelled:
            color = PocketColors.textSecondary
            background = PocketColors.surfaceSecondary
        }

        return Text(status.displayName)
            .pocketText(.microBadge, color: color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(background)
            .clipShape(Capsule())
    }

    private func messageBanner(_ message: String, isError: Bool) -> some View {
        PocketCard {
            HStack(spacing: PocketSpacing.xs) {
                Image(systemName: isError ? PocketIcons.Status.budgetExceeded : PocketIcons.Status.budgetApproaching)
                    .foregroundStyle(isError ? PocketColors.dangerText : PocketColors.warningText)
                    .accessibilityHidden(true)
                Text(message)
                    .pocketText(.secondary, color: PocketColors.textPrimary)
            }
        }
    }

    // MARK: - Actions

    private func reload() async {
        errorMessage = nil
        do {
            try await viewModel.syncSettledObligations(in: modelContext)
            detail = try await viewModel.loadDetail(id: reminderID, from: modelContext)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func performComplete() {
        guard !isProcessingAction else { return }
        errorMessage = nil
        isProcessingAction = true
        Task {
            defer { isProcessingAction = false }
            do {
                try await viewModel.completeReminder(id: reminderID, in: modelContext)
                await reload()
                onChanged?()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func performCancel() {
        guard !isProcessingAction else { return }
        errorMessage = nil
        isProcessingAction = true
        Task {
            defer { isProcessingAction = false }
            do {
                try await viewModel.cancelReminder(id: reminderID, in: modelContext)
                await reload()
                onChanged?()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func retryNotificationSchedule(for id: UUID) {
        guard !isProcessingAction else { return }
        errorMessage = nil
        isProcessingAction = true
        Task {
            defer { isProcessingAction = false }
            do {
                _ = try await viewModel.rescheduleNotification(for: id, in: modelContext)
                noticeMessage = viewModel.lastScheduleNotice
                await reload()
                onChanged?()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
