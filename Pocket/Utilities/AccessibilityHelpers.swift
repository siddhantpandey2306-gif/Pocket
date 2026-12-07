import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Centralized accessibility formatting and SwiftUI modifier helpers for Pocket.
/// Complements Phase 1 component accessibility without duplicating existing modifiers.
public enum PocketAccessibility {

    // MARK: - Financial VoiceOver Announcements

    /// Builds a natural spoken financial announcement for an `Int64` paise value.
    ///
    /// Example: `spokenAmount(45000, context: "TrueSpend")` -> `"TrueSpend: 450 rupees"`
    public static func spokenAmount(_ paise: Int64, context: String? = nil) -> String {
        let spoken = CurrencyFormatter.formatSpoken(paise)
        guard let context, !context.isEmpty else {
            return spoken
        }
        return "\(context): \(spoken)"
    }

    /// Builds a clear spoken balance summary between the user and a friend.
    public static func spokenBalance(friendName: String, netPaise: Int64) -> String {
        if netPaise > 0 {
            return "\(friendName) owes you \(CurrencyFormatter.formatSpokenMagnitude(netPaise))"
        } else if netPaise < 0 {
            return "You owe \(friendName) \(CurrencyFormatter.formatSpokenMagnitude(netPaise))"
        } else {
            return "Settled with \(friendName)"
        }
    }

    /// Builds a spoken summary for a budget row combining spent, limit, and remaining amounts.
    public static func spokenBudgetSummary(
        title: String,
        usedPaise: Int64,
        limitPaise: Int64
    ) -> String {
        let usedText = CurrencyFormatter.formatSpoken(usedPaise)
        let limitText = CurrencyFormatter.formatSpoken(limitPaise)
        let remaining = limitPaise - usedPaise

        if remaining >= 0 {
            return "\(title): \(usedText) spent of \(limitText) budget, \(CurrencyFormatter.formatSpokenMagnitude(remaining)) remaining"
        } else {
            return "\(title): \(usedText) spent of \(limitText) budget, over by \(CurrencyFormatter.formatSpokenMagnitude(remaining))"
        }
    }

    /// Returns `true` when Dynamic Type is in an accessibility category (`AX1`–`AX5`).
    public static func isAccessibilityTextSize(_ size: DynamicTypeSize) -> Bool {
        size.isAccessibilitySize
    }
}

// MARK: - Reusable Accessibility View Modifiers

public extension View {
    /// Combines child elements into a single accessible row with explicit label, optional value, and hint.
    func pocketAccessibleElement(
        label: String,
        value: String? = nil,
        hint: String? = nil
    ) -> some View {
        self
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label)
            .modifier(OptionalAccessibilityValueModifier(value: value))
            .modifier(OptionalAccessibilityHintModifier(hint: hint))
    }

    /// Marks a section title as a VoiceOver heading.
    func pocketAccessibilityHeading() -> some View {
        self.accessibilityAddTraits(.isHeader)
    }

    /// Adds a Done button above the iOS decimal/text keyboard and allows interactive scroll dismissal
    /// without submitting the active form.
    func pocketDecimalKeyboardSupport() -> some View {
        modifier(PocketDecimalKeyboardModifier())
    }

    /// Blocks accidental swipe-to-dismiss when a modal sheet has unsaved user edits and attaches
    /// a standard discard-changes confirmation dialog.
    func pocketUnsavedChangesProtection(
        hasUnsavedChanges: Bool,
        isShowingDiscardConfirmation: Binding<Bool>,
        onDiscard: @escaping () -> Void
    ) -> some View {
        modifier(
            PocketUnsavedChangesModifier(
                hasUnsavedChanges: hasUnsavedChanges,
                isShowingDiscardConfirmation: isShowingDiscardConfirmation,
                onDiscard: onDiscard
            )
        )
    }
}

// MARK: - Stable Accessibility Identifiers

/// Centralized, stable accessibility identifiers for XCUITests and VoiceOver automation.
public enum PocketAccessibilityID {
    public static let tabHome = "pocket.tab.home"
    public static let tabExpenses = "pocket.tab.expenses"
    public static let tabGroups = "pocket.tab.groups"
    public static let tabBudgets = "pocket.tab.budgets"

    public static let actionAddExpense = "pocket.action.addExpense"
    public static let actionAddBudget = "pocket.action.addBudget"
    public static let actionAddFriend = "pocket.action.addFriend"
    public static let actionAddGroup = "pocket.action.addGroup"
    public static let actionAddSharedExpense = "pocket.action.addSharedExpense"
    public static let actionRecordSettlement = "pocket.action.recordSettlement"
    public static let actionAddReminder = "pocket.action.addReminder"
    public static let actionOpenReminders = "pocket.action.openReminders"
    public static let actionOpenInsights = "pocket.action.openInsights"
    public static let actionOpenTrueSpend = "pocket.action.openTrueSpend"
    public static let actionOpenGroups = "pocket.action.openGroups"
    public static let actionOpenBudgets = "pocket.action.openBudgets"
    public static let actionOpenFriends = "pocket.action.openFriends"
    public static let actionOpenSettings = "pocket.action.openSettings"
    public static let actionOpenAppearanceSettings = "pocket.action.openAppearanceSettings"
    public static let actionOpenNotificationSettings = "pocket.action.openNotificationSettings"
    public static let actionOpenDataManagement = "pocket.action.openDataManagement"
    public static let actionOpenAboutPocket = "pocket.action.openAboutPocket"
    public static let pickerSettingsAppearance = "pocket.picker.settingsAppearance"
    public static let pickerSettingsWeekStart = "pocket.picker.settingsWeekStart"
    public static let toggleBudgetNotifications = "pocket.toggle.budgetNotifications"
    public static let toggleReminderNotifications = "pocket.toggle.reminderNotifications"
    public static let actionDeleteAllData = "pocket.action.deleteAllData"
    public static let actionReplayOnboarding = "pocket.action.replayOnboarding"

    public static let onboardingSkip = "pocket.onboarding.skip"
    public static let onboardingContinue = "pocket.onboarding.continue"
    public static let onboardingGetStarted = "pocket.onboarding.getStarted"

    public static let fieldExpensesSearch = "pocket.field.expensesSearch"
    public static let pickerHomePeriod = "pocket.picker.homePeriod"
    public static let pickerExpensesPeriod = "pocket.picker.expensesPeriod"
    public static let pickerBudgetsPeriod = "pocket.picker.budgetsPeriod"
    public static let pickerTrueSpendPeriod = "pocket.picker.trueSpendPeriod"
    public static let pickerInsightsPeriod = "pocket.picker.insightsPeriod"

    public static let cardSpendingOverview = "pocket.card.spendingOverview"
    public static let cardTrueSpendBreakdown = "pocket.card.trueSpendBreakdown"
    public static let cardBudgetSnapshot = "pocket.card.budgetSnapshot"
    public static let cardFriendsBalance = "pocket.card.friendsBalance"
    public static let cardSafeToSpend = "pocket.card.safeToSpend"
    public static let cardSpendingChart = "pocket.card.spendingChart"
    public static let cardRemindersSummary = "pocket.card.remindersSummary"

    public static let formTitleField = "pocket.form.title"
    public static let formAmountField = "pocket.form.amount"
    public static let formSaveButton = "pocket.form.save"
    public static let formCancelButton = "pocket.form.cancel"
    public static let formKeyboardDone = "pocket.form.keyboardDone"
    public static let dialogDiscardChanges = "pocket.dialog.discardChanges"
}

// MARK: - Form Dirty State Tracker

/// Pure, Equatable tracker determining whether a modal form has unsaved user edits.
/// Initializing or resetting baseline after loading an existing record keeps `isDirty == false`,
/// and calling `markSaved()` clears dirty state cleanly upon successful persistence.
public struct PocketFormDirtyState<Snapshot: Equatable>: Equatable {
    public private(set) var baseline: Snapshot
    public private(set) var current: Snapshot

    public init(baseline: Snapshot) {
        self.baseline = baseline
        self.current = baseline
    }

    public var isDirty: Bool {
        current != baseline
    }

    public mutating func update(_ next: Snapshot) {
        current = next
    }

    public mutating func resetBaseline(to value: Snapshot) {
        baseline = value
        current = value
    }

    public mutating func markSaved() {
        baseline = current
    }
}

// MARK: - Form Keyboard & Unsaved Changes Modifiers

private struct PocketDecimalKeyboardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                #if os(iOS)
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        dismissActiveKeyboard()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(PocketColors.primary)
                    .accessibilityIdentifier(PocketAccessibilityID.formKeyboardDone)
                    .accessibilityLabel("Done editing")
                }
                #endif
            }
    }

    private func dismissActiveKeyboard() {
        #if canImport(UIKit)
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
        #endif
    }
}

private struct PocketUnsavedChangesModifier: ViewModifier {
    let hasUnsavedChanges: Bool
    @Binding var isShowingDiscardConfirmation: Bool
    let onDiscard: () -> Void

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(hasUnsavedChanges)
            #if canImport(UIKit)
            .background(
                PocketSwipeDismissInterceptor(hasUnsavedChanges: hasUnsavedChanges) {
                    if hasUnsavedChanges && !isShowingDiscardConfirmation {
                        isShowingDiscardConfirmation = true
                    }
                }
            )
            #endif
            .confirmationDialog(
                "Discard unsaved changes?",
                isPresented: $isShowingDiscardConfirmation,
                titleVisibility: .visible
            ) {
                Button("Discard Changes", role: .destructive) {
                    onDiscard()
                }
                Button("Keep Editing", role: .cancel) {}
            } message: {
                Text("You have unsaved changes in this form. If you leave now, your entries will be lost.")
            }
    }
}

#if canImport(UIKit)
private struct PocketSwipeDismissInterceptor: UIViewControllerRepresentable {
    let hasUnsavedChanges: Bool
    let onAttemptDismiss: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            hasUnsavedChanges: hasUnsavedChanges,
            onAttemptDismiss: onAttemptDismiss
        )
    }

    func makeUIViewController(context: Context) -> InterceptorViewController {
        let controller = InterceptorViewController()
        controller.view.isHidden = true
        controller.view.isUserInteractionEnabled = false
        let coordinator = context.coordinator
        controller.onHierarchyAttached = { [weak controller, weak coordinator] in
            guard let controller, let coordinator else { return }
            coordinator.attach(to: controller)
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: InterceptorViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.hasUnsavedChanges = hasUnsavedChanges
        coordinator.onAttemptDismiss = onAttemptDismiss
        coordinator.attach(to: uiViewController)
    }

    static func dismantleUIViewController(_ uiViewController: InterceptorViewController, coordinator: Coordinator) {
        uiViewController.onHierarchyAttached = nil
        coordinator.detach()
    }

    final class InterceptorViewController: UIViewController {
        var onHierarchyAttached: (@MainActor () -> Void)?

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent != nil {
                onHierarchyAttached?()
            }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onHierarchyAttached?()
        }
    }

    @MainActor
    final class Coordinator: NSObject, UISheetPresentationControllerDelegate {
        var hasUnsavedChanges: Bool
        var onAttemptDismiss: @MainActor () -> Void

        private weak var observedPresentationController: UIPresentationController?
        private weak var originalDelegate: (any UIAdaptivePresentationControllerDelegate)?

        init(hasUnsavedChanges: Bool, onAttemptDismiss: @escaping @MainActor () -> Void) {
            self.hasUnsavedChanges = hasUnsavedChanges
            self.onAttemptDismiss = onAttemptDismiss
        }

        func attach(to viewController: UIViewController) {
            guard let presentationController = resolveSheetPresentationController(from: viewController) else {
                return
            }
            presentationController.presentedViewController.isModalInPresentation = hasUnsavedChanges

            if observedPresentationController !== presentationController {
                detach()
                observedPresentationController = presentationController
            }

            if presentationController.delegate !== self {
                originalDelegate = presentationController.delegate
                presentationController.delegate = self
            }
        }

        func detach() {
            if let presentationController = observedPresentationController,
               presentationController.delegate === self {
                presentationController.delegate = originalDelegate
            }
            observedPresentationController = nil
            originalDelegate = nil
        }

        func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
            if hasUnsavedChanges {
                return false
            }
            return originalDelegate?.presentationControllerShouldDismiss?(presentationController) ?? true
        }

        func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
            originalDelegate?.presentationControllerDidAttemptToDismiss?(presentationController)
            guard hasUnsavedChanges else { return }
            Task { @MainActor [weak self] in
                guard let self, self.hasUnsavedChanges else { return }
                self.onAttemptDismiss()
            }
        }

        func presentationControllerWillDismiss(_ presentationController: UIPresentationController) {
            originalDelegate?.presentationControllerWillDismiss?(presentationController)
        }

        func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
            originalDelegate?.presentationControllerDidDismiss?(presentationController)
        }

        func adaptivePresentationStyle(for controller: UIPresentationController) -> UIModalPresentationStyle {
            originalDelegate?.adaptivePresentationStyle?(for: controller) ?? .automatic
        }

        func adaptivePresentationStyle(
            for controller: UIPresentationController,
            traitCollection: UITraitCollection
        ) -> UIModalPresentationStyle {
            originalDelegate?.adaptivePresentationStyle?(for: controller, traitCollection: traitCollection) ?? .automatic
        }

        func presentationController(
            _ presentationController: UIPresentationController,
            willPresentWithAdaptiveStyle style: UIModalPresentationStyle,
            transitionCoordinator: (any UIViewControllerTransitionCoordinator)?
        ) {
            originalDelegate?.presentationController?(
                presentationController,
                willPresentWithAdaptiveStyle: style,
                transitionCoordinator: transitionCoordinator
            )
        }

        func sheetPresentationControllerDidChangeSelectedDetentIdentifier(
            _ sheetPresentationController: UISheetPresentationController
        ) {
            (originalDelegate as? any UISheetPresentationControllerDelegate)?
                .sheetPresentationControllerDidChangeSelectedDetentIdentifier?(sheetPresentationController)
        }

        private func resolveSheetPresentationController(from leaf: UIViewController) -> UIPresentationController? {
            var current: UIViewController? = leaf
            while let candidate = current {
                if candidate.presentingViewController != nil, let pc = candidate.presentationController {
                    return pc
                }
                current = candidate.parent
            }
            return leaf.navigationController?.presentationController ?? leaf.presentationController
        }
    }
}
#endif

private struct OptionalAccessibilityValueModifier: ViewModifier {
    let value: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let value {
            content.accessibilityValue(value)
        } else {
            content
        }
    }
}

private struct OptionalAccessibilityHintModifier: ViewModifier {
    let hint: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let hint {
            content.accessibilityHint(hint)
        } else {
            content
        }
    }
}
