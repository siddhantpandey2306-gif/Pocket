import SwiftUI

/// Calm 3-screen first-launch walkthrough introducing personal tracking, bill splitting,
/// and Pocket's core TrueSpend separation—without requiring login or requesting OS permissions.
public struct PocketOnboardingView: View {
    private enum Page: Int, CaseIterable, Identifiable {
        case personalSpending = 0
        case billSplitting = 1
        case trueSpend = 2

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .personalSpending:
                return "Know where your money goes."
            case .billSplitting:
                return "Split without the confusion."
            case .trueSpend:
                return "Understand your TrueSpend."
            }
        }

        var subtitle: String {
            switch self {
            case .personalSpending:
                return "Log everyday expenses in INR with exact paise accuracy, organize categories, and follow weekly or monthly budgets completely offline."
            case .billSplitting:
                return "Track shared bills with friends and roommates using equal, exact, or percentage splits while keeping pending and completed settlements separate."
            case .trueSpend:
                return "Fronting a group dinner is not personal spending. Pocket separates your TrueSpend from cash paid out of pocket and balances owed to you."
            }
        }

        var footerNote: String {
            switch self {
            case .personalSpending:
                return "100% on-device via SwiftData · No sign-in required"
            case .billSplitting:
                return "Balances stay transparent across every friend & group"
            case .trueSpend:
                return "Budgets and insights follow your real consumption"
            }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentPage: Int = 0

    private let onComplete: () -> Void

    public init(onComplete: @escaping () -> Void) {
        self.onComplete = onComplete
    }

    public var body: some View {
        VStack(spacing: 0) {
            topBar

            TabView(selection: $currentPage) {
                ForEach(Page.allCases) { page in
                    onboardingPage(page)
                        .tag(page.rawValue)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(PocketTheme.standardAnimation(reduceMotion: reduceMotion), value: currentPage)

            bottomControls
        }
        .pocketCanvasBackground()
    }

    private var topBar: some View {
        HStack {
            HStack(spacing: PocketSpacing.xs) {
                Image(systemName: PocketIcons.Navigation.home)
                    .font(.body.weight(.bold))
                    .foregroundStyle(PocketColors.receivableText)
                    .frame(width: 28, height: 28)
                    .background(PocketColors.softMint)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)

                Text("Pocket")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
            }
            .accessibilityElement(children: .combine)

            Spacer()

            if currentPage < Page.allCases.count - 1 {
                Button("Skip") {
                    onComplete()
                }
                .pocketText(.bodyEmphasized, color: PocketColors.receivableText)
                .frame(minWidth: PocketSpacing.minTouchTarget, minHeight: PocketSpacing.minTouchTarget)
                .accessibilityHint("Skips the welcome guide and opens Pocket")
                .accessibilityIdentifier(PocketAccessibilityID.onboardingSkip)
            }
        }
        .padding(.horizontal, PocketSpacing.screenHorizontal)
        .padding(.top, PocketSpacing.sm)
    }

    private func onboardingPage(_ page: Page) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PocketSpacing.lg) {
                illustration(for: page)
                    .padding(.top, PocketSpacing.sm)

                VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                    Text(page.title)
                        .font(.title.weight(.bold))
                        .foregroundStyle(PocketColors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .pocketAccessibilityHeading()

                    Text(page.subtitle)
                        .pocketText(.body, color: PocketColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: PocketSpacing.xs) {
                    Image(systemName: "lock.shield.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PocketColors.receivableText)
                        .accessibilityHidden(true)
                    Text(page.footerNote)
                        .pocketText(.caption, color: PocketColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, PocketSpacing.sm)
                .padding(.vertical, PocketSpacing.xs)
                .background(PocketColors.softMint)
                .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.bottom, PocketSpacing.lg)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func illustration(for page: Page) -> some View {
        switch page {
        case .personalSpending:
            PocketCard(style: .highlighted) {
                VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                    HStack {
                        Label("Food & Dining", systemImage: PocketIcons.Category.foodAndDining)
                            .pocketText(.caption, color: PocketColors.receivableText)
                        Spacer()
                        Text("Monthly Budget")
                            .pocketText(.microBadge, color: PocketColors.textSecondary)
                    }

                    Text("₹2,450.00")
                        .pocketText(.heroAmount, color: PocketColors.textPrimary)

                    PocketProgressBar(
                        progress: 0.61,
                        status: .healthy,
                        showsStatusPill: true,
                        accessibilityTitle: "Sample personal spending progress"
                    )
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Illustration showing personal expense and budget progress in rupees")

        case .billSplitting:
            PocketCard(style: .standard) {
                VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                    HStack {
                        Label("Roommates · Shared Bill", systemImage: PocketIcons.Navigation.groups)
                            .pocketText(.caption, color: PocketColors.receivableText)
                        Spacer()
                        Text("₹1,800.00 bill")
                            .pocketText(.caption, color: PocketColors.textSecondary)
                    }

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: PocketSpacing.sm) {
                            splitPill(name: "You", amount: "₹600.00", tint: PocketColors.softMint, color: PocketColors.receivableText)
                            splitPill(name: "Aarav", amount: "Owes ₹600", tint: PocketColors.amberTint, color: PocketColors.warningText)
                            splitPill(name: "Meera", amount: "Owes ₹600", tint: PocketColors.amberTint, color: PocketColors.warningText)
                        }

                        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                            splitPill(name: "You", amount: "₹600.00", tint: PocketColors.softMint, color: PocketColors.receivableText)
                            splitPill(name: "Aarav", amount: "Owes ₹600", tint: PocketColors.amberTint, color: PocketColors.warningText)
                            splitPill(name: "Meera", amount: "Owes ₹600", tint: PocketColors.amberTint, color: PocketColors.warningText)
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Illustration showing an 1,800 rupee shared bill split into three 600 rupee shares")

        case .trueSpend:
            PocketCard(style: .highlighted) {
                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                    illustrationMetricRow("TrueSpend (Your Share)", value: "₹600.00", accent: PocketColors.receivableText)
                    Divider().overlay(PocketColors.primary.opacity(0.2))
                    illustrationMetricRow("Cash Paid by You", value: "₹1,800.00", accent: PocketColors.textPrimary)
                    Divider().overlay(PocketColors.primary.opacity(0.2))
                    illustrationMetricRow("Receivable from Friends", value: "₹1,200.00", accent: PocketColors.warningText)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Illustration comparing TrueSpend of 600 rupees, cash paid of 1,800 rupees, and 1,200 rupees owed back")
        }
    }

    private func splitPill(name: String, amount: String, tint: Color, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .pocketText(.caption, color: PocketColors.textPrimary)
            Text(amount)
                .pocketText(.microBadge, color: color)
        }
        .padding(.horizontal, PocketSpacing.sm)
        .padding(.vertical, PocketSpacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint)
        .clipShape(RoundedRectangle(cornerRadius: PocketSpacing.controlCornerRadius, style: .continuous))
    }

    private func illustrationMetricRow(_ label: String, value: String, accent: Color) -> some View {
        HStack {
            Text(label)
                .pocketText(.secondary, color: PocketColors.textPrimary)
            Spacer(minLength: PocketSpacing.xs)
            Text(value)
                .pocketText(.rowAmount, color: accent)
        }
    }

    private var bottomControls: some View {
        VStack(spacing: PocketSpacing.md) {
            HStack(spacing: PocketSpacing.xs) {
                ForEach(Page.allCases) { page in
                    Capsule()
                        .fill(page.rawValue == currentPage ? PocketColors.primary : PocketColors.border)
                        .frame(width: page.rawValue == currentPage ? 20 : 8, height: 8)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(currentPage + 1) of \(Page.allCases.count)")

            if currentPage < Page.allCases.count - 1 {
                PocketButton("Continue", systemImage: PocketIcons.Action.chevronForward) {
                    withAnimation(PocketTheme.standardAnimation(reduceMotion: reduceMotion)) {
                        currentPage += 1
                    }
                }
                .accessibilityIdentifier(PocketAccessibilityID.onboardingContinue)
            } else {
                PocketButton("Get Started", systemImage: PocketIcons.Status.trueSpend) {
                    onComplete()
                }
                .accessibilityIdentifier(PocketAccessibilityID.onboardingGetStarted)
            }
        }
        .padding(.horizontal, PocketSpacing.screenHorizontal)
        .padding(.top, PocketSpacing.sm)
        .padding(.bottom, PocketSpacing.lg)
        .background(PocketColors.surface)
        .overlay(alignment: .top) {
            Divider().overlay(PocketColors.border)
        }
    }
}
