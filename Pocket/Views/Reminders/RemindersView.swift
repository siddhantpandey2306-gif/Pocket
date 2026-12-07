import SwiftUI
import SwiftData
import UserNotifications

/// Payment Reminders screen organizing Overdue, Due Today, Upcoming, Completed, and Cancelled
/// reminders while keeping financial balances strictly read-only.
public struct RemindersView: View {
    @Environment(\.modelContext) private var modelContext

    @State private var viewModel = RemindersViewModel()
    @State private var isPresentingAddReminder = false
    @State private var scheduleNotice: String?
    @State private var actionErrorMessage: String?
    @State private var processingReminderIDs: Set<UUID> = []
    @State private var pendingCancelItem: ReminderListItem?

    private let refreshToken: Int
    private let onDataChanged: (() -> Void)?

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    public init(refreshToken: Int = 0, onDataChanged: (() -> Void)? = nil) {
        self.refreshToken = refreshToken
        self.onDataChanged = onDataChanged
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PocketSpacing.md) {
                if let errorMessage = actionErrorMessage ?? viewModel.errorMessage {
                    noticeCard(errorMessage, isError: true)
                }

                if let scheduleNotice = scheduleNotice ?? viewModel.lastScheduleNotice {
                    noticeCard(scheduleNotice, isError: false)
                } else if viewModel.authorizationStatus == .denied {
                    noticeCard(
                        "System notifications are disabled for Pocket in iOS Settings. Reminders stay tracked locally.",
                        isError: false
                    )
                }

                summaryCard

                if !viewModel.hasAnyReminders {
                    emptyStateCard
                } else {
                    if !viewModel.overdueReminders.isEmpty {
                        reminderSection(
                            title: "Overdue (\(viewModel.overdueReminders.count))",
                            items: viewModel.overdueReminders,
                            titleColor: PocketColors.dangerText
                        )
                    }

                    if !viewModel.dueTodayReminders.isEmpty {
                        reminderSection(
                            title: "Due Today (\(viewModel.dueTodayReminders.count))",
                            items: viewModel.dueTodayReminders,
                            titleColor: PocketColors.textPrimary
                        )
                    }

                    if !viewModel.upcomingReminders.isEmpty {
                        reminderSection(
                            title: "Upcoming (\(viewModel.upcomingReminders.count))",
                            items: viewModel.upcomingReminders,
                            titleColor: PocketColors.textPrimary
                        )
                    }

                    if !viewModel.completedReminders.isEmpty {
                        reminderSection(
                            title: "Completed (\(viewModel.completedReminders.count))",
                            items: viewModel.completedReminders,
                            titleColor: PocketColors.textPrimary
                        )
                    }

                    if !viewModel.cancelledReminders.isEmpty {
                        cancelledSection
                    }
                }
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isPresentingAddReminder = true
                } label: {
                    Image(systemName: PocketIcons.Action.add)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(PocketColors.primary)
                        .frame(minWidth: PocketSpacing.minTouchTarget, minHeight: PocketSpacing.minTouchTarget)
                }
                .accessibilityLabel("Create reminder")
                .accessibilityIdentifier(PocketAccessibilityID.actionAddReminder)
            }
        }
        .task {
            await syncAndReload()
        }
        .onAppear {
            Task { await syncAndReload() }
        }
        .refreshable {
            await syncAndReload()
        }
        .onChange(of: refreshToken) { _, _ in
            Task { await syncAndReload() }
        }
        .sheet(isPresented: $isPresentingAddReminder) {
            AddEditReminderView(mode: .create()) { notice in
                scheduleNotice = notice
                Task {
                    await syncAndReload()
                    onDataChanged?()
                }
            }
        }
        .confirmationDialog(
            "Cancel Reminder?",
            isPresented: Binding(
                get: { pendingCancelItem != nil },
                set: { if !$0 { pendingCancelItem = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let item = pendingCancelItem {
                Button("Cancel Reminder", role: .destructive) {
                    Task {
                        await performCancel(item: item)
                    }
                }
                Button("Keep Reminder", role: .cancel) {
                    pendingCancelItem = nil
                }
            }
        } message: {
            if let item = pendingCancelItem {
                Text("Cancelling \"\(item.title)\" removes any scheduled alert without modifying balances or expenses.")
            }
        }
    }

    // MARK: - Sections

    private var summaryCard: some View {
        PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Payment Reminders")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: PocketSpacing.md) {
                        summaryActiveMetric
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Divider()

                        summaryOverdueMetric
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Divider()

                        summaryDueTodayMetric
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                        summaryActiveMetric
                        Divider()
                        summaryOverdueMetric
                        Divider()
                        summaryDueTodayMetric
                    }
                }

                Text("Reminders auto-complete when linked obligations are settled and never alter balances on their own.")
                    .pocketText(.caption, color: PocketColors.textSecondary)
            }
        }
        .accessibilityIdentifier(PocketAccessibilityID.cardRemindersSummary)
    }

    private var summaryActiveMetric: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text("Active")
                .pocketText(.caption, color: PocketColors.textSecondary)
            Text("\(viewModel.totalActiveCount)")
                .pocketText(.cardMetric, color: PocketColors.textPrimary)
        }
        .pocketAccessibleElement(label: "Active reminders", value: "\(viewModel.totalActiveCount)")
    }

    private var summaryOverdueMetric: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text("Overdue")
                .pocketText(.caption, color: PocketColors.textSecondary)
            Text("\(viewModel.overdueReminders.count)")
                .pocketText(.cardMetric, color: viewModel.overdueReminders.isEmpty ? PocketColors.textPrimary : PocketColors.dangerText)
        }
        .pocketAccessibleElement(label: "Overdue reminders", value: "\(viewModel.overdueReminders.count)")
    }

    private var summaryDueTodayMetric: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text("Due Today")
                .pocketText(.caption, color: PocketColors.textSecondary)
            Text("\(viewModel.dueTodayReminders.count)")
                .pocketText(.cardMetric, color: viewModel.dueTodayReminders.isEmpty ? PocketColors.textPrimary : PocketColors.warningText)
        }
        .pocketAccessibleElement(label: "Due today reminders", value: "\(viewModel.dueTodayReminders.count)")
    }

    private func reminderSection(title: String, items: [ReminderListItem], titleColor: Color) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Text(title)
                .pocketText(.sectionHeader, color: titleColor)
                .pocketAccessibilityHeading()

            ForEach(items) { item in
                reminderRowCard(item)
            }
        }
    }

    private var cancelledSection: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            Button {
                viewModel.showCancelledReminders.toggle()
            } label: {
                HStack {
                    Text("Cancelled (\(viewModel.cancelledReminders.count))")
                        .pocketText(.sectionHeader, color: PocketColors.textSecondary)
                    Spacer()
                    Image(systemName: viewModel.showCancelledReminders ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PocketColors.textSecondary)
                }
                .frame(minHeight: PocketSpacing.minTouchTarget)
            }
            .buttonStyle(.plain)

            if viewModel.showCancelledReminders {
                ForEach(viewModel.cancelledReminders) { item in
                    reminderRowCard(item)
                }
            }
        }
    }

    private func reminderRowCard(_ item: ReminderListItem) -> some View {
        let isProcessing = processingReminderIDs.contains(item.id)

        return PocketCard {
            VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                NavigationLink {
                    ReminderDetailView(reminderID: item.id) {
                        Task {
                            await syncAndReload()
                            onDataChanged?()
                        }
                    }
                } label: {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: PocketSpacing.sm) {
                            reminderLeadingBlock(item)

                            Spacer(minLength: PocketSpacing.xs)

                            reminderTrailingBlock(item, alignment: .trailing)
                        }

                        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                            reminderLeadingBlock(item)
                            reminderTrailingBlock(item, alignment: .leading)
                        }
                    }
                    .frame(minHeight: PocketSpacing.minTouchTarget)
                }
                .buttonStyle(.plain)
                .pocketAccessibleElement(
                    label: "\(item.title), \(item.displayStatus.displayName)",
                    value: CurrencyFormatter.formatSpoken(item.amountPaise),
                    hint: "Opens reminder details"
                )

                if item.persistedStatus == .scheduled {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: PocketSpacing.xs) {
                            completeReminderButton(item, isProcessing: isProcessing)
                            cancelReminderButton(item, isProcessing: isProcessing)
                        }

                        VStack(spacing: PocketSpacing.xs) {
                            completeReminderButton(item, isProcessing: isProcessing)
                            cancelReminderButton(item, isProcessing: isProcessing)
                        }
                    }
                }
            }
        }
    }

    private func reminderLeadingBlock(_ item: ReminderListItem) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            HStack(spacing: PocketSpacing.xs) {
                Text(item.title)
                    .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                    .lineLimit(2)

                statusPill(item.displayStatus)
            }

            Text(Self.dateFormatter.string(from: item.scheduledDate))
                .pocketText(.caption, color: PocketColors.textSecondary)

            if let contextLabel = contextSubtitle(item) {
                Text(contextLabel)
                    .pocketText(.caption, color: PocketColors.textSecondary)
                    .lineLimit(2)
            }
        }
    }

    private func reminderTrailingBlock(_ item: ReminderListItem, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: PocketSpacing.xxs) {
            Text(CurrencyFormatter.format(item.amountPaise))
                .pocketText(.rowAmount, color: PocketColors.textPrimary)

            HStack(spacing: 4) {
                if item.persistedStatus == .scheduled {
                    Image(systemName: item.isNotificationScheduled ? "bell.fill" : "bell.slash")
                        .font(.caption2)
                        .foregroundStyle(item.isNotificationScheduled ? PocketColors.receivableText : PocketColors.textSecondary)
                        .accessibilityHidden(true)
                }
                Image(systemName: PocketIcons.Action.chevronForward)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PocketColors.textSecondary)
                    .accessibilityHidden(true)
            }
        }
    }

    private func completeReminderButton(_ item: ReminderListItem, isProcessing: Bool) -> some View {
        PocketButton(
            "Complete",
            systemImage: PocketIcons.Status.settled,
            variant: .secondary,
            isDisabled: isProcessing
        ) {
            Task {
                await performComplete(item: item)
            }
        }
    }

    private func cancelReminderButton(_ item: ReminderListItem, isProcessing: Bool) -> some View {
        PocketButton(
            "Cancel",
            systemImage: PocketIcons.Action.close,
            variant: .outline,
            isDisabled: isProcessing
        ) {
            pendingCancelItem = item
        }
    }

    private func contextSubtitle(_ item: ReminderListItem) -> String? {
        var parts: [String] = []
        if let friend = item.friendName { parts.append(friend) }
        if let group = item.groupName { parts.append(group) }
        if let expense = item.relatedExpenseTitle { parts.append(expense) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func statusPill(_ status: ReminderDisplayStatus) -> some View {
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
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(background)
            .clipShape(Capsule())
    }

    private var emptyStateCard: some View {
        PocketCard {
            VStack(spacing: PocketSpacing.sm) {
                PocketSymbol(PocketIcons.Status.reminder, size: .hero, color: PocketColors.primary)
                    .accessibilityHidden(true)

                Text("No Reminders Yet")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)

                Text("Create local payment reminders for friends or shared bills. Alerts stay private and offline.")
                    .pocketText(.secondary, color: PocketColors.textSecondary)
                    .multilineTextAlignment(.center)

                PocketButton("New Reminder", systemImage: PocketIcons.Action.addSimple) {
                    isPresentingAddReminder = true
                }
            }
            .padding(.vertical, PocketSpacing.sm)
        }
    }

    private func noticeCard(_ message: String, isError: Bool) -> some View {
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

    private func performComplete(item: ReminderListItem) async {
        guard !processingReminderIDs.contains(item.id) else { return }
        processingReminderIDs.insert(item.id)
        defer { processingReminderIDs.remove(item.id) }

        do {
            actionErrorMessage = nil
            try await viewModel.completeReminder(id: item.id, in: modelContext)
            await syncAndReload()
            onDataChanged?()
        } catch {
            actionErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func performCancel(item: ReminderListItem) async {
        guard !processingReminderIDs.contains(item.id) else { return }
        processingReminderIDs.insert(item.id)
        defer { processingReminderIDs.remove(item.id) }

        pendingCancelItem = nil
        do {
            actionErrorMessage = nil
            try await viewModel.cancelReminder(id: item.id, in: modelContext)
            await syncAndReload()
            onDataChanged?()
        } catch {
            actionErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func syncAndReload() async {
        do {
            try await viewModel.syncSettledObligations(in: modelContext)
        } catch {
            actionErrorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
