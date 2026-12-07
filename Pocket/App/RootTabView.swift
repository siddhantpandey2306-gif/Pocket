import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#endif

/// Root navigation shell connecting implemented Pocket tabs cleanly without
/// placeholder screens or duplicate navigation hierarchies.
public struct RootTabView: View {
    public enum Tab: Hashable {
        case home
        case expenses
        case groups
        case budgets
    }

    public enum HomeRoute: Hashable {
        case expenseDetail(UUID)
        case trueSpend
        case insights
        case settings
    }

    @State private var selectedTab: Tab = .home
    @State private var homeNavigationPath: [HomeRoute] = []
    @State private var isPresentingAddExpenseFromHome = false
    @State private var isPresentingCreateBudgetFromHome = false
    @State private var dashboardRefreshToken: Int = 0
    @State private var preferences = PocketPreferencesStore.shared

    public init() {}

    public var body: some View {
        Group {
            if preferences.hasCompletedOnboarding {
                mainTabView
            } else {
                PocketOnboardingView {
                    preferences.hasCompletedOnboarding = true
                }
            }
        }
        .tint(PocketColors.primary)
        .preferredColorScheme(preferences.appearance.colorScheme)
    }

    private var mainTabView: some View {
        TabView(selection: $selectedTab) {
            NavigationStack(path: $homeNavigationPath) {
                HomeView(
                    refreshToken: dashboardRefreshToken,
                    onAddExpense: {
                        isPresentingAddExpenseFromHome = true
                    },
                    onOpenTrueSpend: {
                        homeNavigationPath.append(.trueSpend)
                    },
                    onOpenActivity: {
                        selectedTab = .expenses
                    },
                    onOpenBudgets: {
                        selectedTab = .budgets
                    },
                    onCreateBudget: {
                        isPresentingCreateBudgetFromHome = true
                    },
                    onOpenGroups: {
                        selectedTab = .groups
                    },
                    onOpenInsights: {
                        homeNavigationPath.append(.insights)
                    },
                    onOpenSettings: {
                        homeNavigationPath.append(.settings)
                    },
                    onSelectExpense: { item in
                        homeNavigationPath.append(.expenseDetail(item.id))
                    }
                )
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: HomeRoute.self) { route in
                    switch route {
                    case let .expenseDetail(expenseID):
                        ExpenseDetailView(expenseID: expenseID) {
                            dashboardRefreshToken += 1
                        }
                    case .trueSpend:
                        TrueSpendView(refreshToken: dashboardRefreshToken)
                    case .insights:
                        InsightsView(
                            refreshToken: dashboardRefreshToken,
                            onOpenBudgets: {
                                homeNavigationPath.removeAll()
                                selectedTab = .budgets
                            }
                        )
                    case .settings:
                        SettingsView(
                            preferences: preferences,
                            onPreferencesChanged: {
                                dashboardRefreshToken += 1
                            },
                            onDataReset: {
                                dashboardRefreshToken += 1
                            }
                        )
                    }
                }
                #if canImport(UIKit)
                .background(
                    TabBarAccessibilityBridge(
                        identifiers: [
                            PocketAccessibilityID.tabHome,
                            PocketAccessibilityID.tabExpenses,
                            PocketAccessibilityID.tabGroups,
                            PocketAccessibilityID.tabBudgets
                        ]
                    )
                )
                #endif
            }
            .tabItem {
                Label("Home", systemImage: PocketIcons.Navigation.home)
                    .accessibilityIdentifier(PocketAccessibilityID.tabHome)
            }
            .tag(Tab.home)

            NavigationStack {
                ExpensesView(refreshToken: dashboardRefreshToken) {
                    dashboardRefreshToken += 1
                }
            }
            .tabItem {
                Label("Expenses", systemImage: PocketIcons.Navigation.activity)
                    .accessibilityIdentifier(PocketAccessibilityID.tabExpenses)
            }
            .tag(Tab.expenses)

            NavigationStack {
                GroupsView(refreshToken: dashboardRefreshToken) {
                    dashboardRefreshToken += 1
                }
            }
            .tabItem {
                Label("Groups", systemImage: PocketIcons.Navigation.groups)
                    .accessibilityIdentifier(PocketAccessibilityID.tabGroups)
            }
            .tag(Tab.groups)

            NavigationStack {
                BudgetsView(refreshToken: dashboardRefreshToken) {
                    dashboardRefreshToken += 1
                }
            }
            .tabItem {
                Label("Budgets", systemImage: PocketIcons.Navigation.budget)
                    .accessibilityIdentifier(PocketAccessibilityID.tabBudgets)
            }
            .tag(Tab.budgets)
        }
        .sheet(isPresented: $isPresentingAddExpenseFromHome) {
            AddEditExpenseView(mode: .create) {
                dashboardRefreshToken += 1
            }
        }
        .sheet(isPresented: $isPresentingCreateBudgetFromHome) {
            AddEditBudgetView(mode: .create(defaultPeriod: .monthly)) {
                dashboardRefreshToken += 1
            }
        }
    }
}

#if canImport(UIKit)
private struct TabBarAccessibilityBridge: UIViewControllerRepresentable {
    let identifiers: [String]

    func makeUIViewController(context: Context) -> BridgeViewController {
        let controller = BridgeViewController()
        controller.view.isHidden = true
        controller.view.isUserInteractionEnabled = false
        controller.identifiers = identifiers
        return controller
    }

    func updateUIViewController(_ uiViewController: BridgeViewController, context: Context) {
        uiViewController.identifiers = identifiers
        uiViewController.applyIdentifiers()
    }

    final class BridgeViewController: UIViewController {
        var identifiers: [String] = []

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            applyIdentifiers()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            applyIdentifiers()
        }

        func applyIdentifiers() {
            guard let items = resolveTabBarController()?.tabBar.items,
                  items.count == identifiers.count else {
                return
            }
            for (item, identifier) in zip(items, identifiers) {
                if item.accessibilityIdentifier != identifier {
                    item.accessibilityIdentifier = identifier
                }
            }
        }

        private func resolveTabBarController() -> UITabBarController? {
            if let direct = tabBarController {
                return direct
            }
            var current: UIViewController? = self
            while let candidate = current {
                if let tabController = candidate as? UITabBarController {
                    return tabController
                }
                if let childTab = candidate.children.first(where: { $0 is UITabBarController }) as? UITabBarController {
                    return childTab
                }
                current = candidate.parent
            }
            return nil
        }
    }
}
#endif
