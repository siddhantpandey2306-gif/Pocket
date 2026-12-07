import SwiftUI
import SwiftData

/// Filterable, searchable, date-grouped Expenses screen backed by SwiftData and `TrueSpendCalculator`.
public struct ExpensesView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var viewModel = ExpensesViewModel()
    @State private var preferences = PocketPreferencesStore.shared
    @State private var isPresentingAddSheet = false

    private let refreshToken: Int
    private let onDataChanged: (() -> Void)?

    public init(refreshToken: Int = 0, onDataChanged: (() -> Void)? = nil) {
        self.refreshToken = refreshToken
        self.onDataChanged = onDataChanged
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PocketSpacing.md) {
                periodPicker

                if viewModel.periodFilter == .custom {
                    customDateRangeCard
                }

                periodSummaryCard

                categoryFilterStrip

                if let errorMessage = viewModel.errorMessage {
                    errorCard(errorMessage)
                }

                if viewModel.sections.isEmpty {
                    emptyStateCard
                } else {
                    groupedExpensesList
                }
            }
            .padding(.horizontal, PocketSpacing.screenHorizontal)
            .padding(.vertical, PocketSpacing.md)
        }
        .pocketCanvasBackground()
        .navigationTitle("Expenses")
        .searchable(text: $viewModel.searchQuery, prompt: "Search expenses")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: PocketSpacing.xs) {
                    NavigationLink {
                        InsightsView(refreshToken: refreshToken)
                    } label: {
                        Image(systemName: PocketIcons.Navigation.insights)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(PocketColors.primary)
                            .frame(minWidth: PocketSpacing.minTouchTarget, minHeight: PocketSpacing.minTouchTarget)
                    }
                    .accessibilityLabel("Spending insights")
                    .accessibilityIdentifier(PocketAccessibilityID.actionOpenInsights)

                    Button {
                        isPresentingAddSheet = true
                    } label: {
                        Image(systemName: PocketIcons.Action.add)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(PocketColors.primary)
                            .frame(minWidth: PocketSpacing.minTouchTarget, minHeight: PocketSpacing.minTouchTarget)
                    }
                    .accessibilityLabel("Add expense")
                    .accessibilityIdentifier(PocketAccessibilityID.actionAddExpense)
                }
            }
        }
        .sheet(isPresented: $isPresentingAddSheet) {
            AddEditExpenseView(mode: .create) {
                viewModel.refresh(using: modelContext)
                onDataChanged?()
            }
        }
        .task {
            viewModel.updateCalendar(preferences.calendar())
            viewModel.refresh(using: modelContext)
        }
        .onAppear {
            viewModel.updateCalendar(preferences.calendar())
            viewModel.refresh(using: modelContext)
        }
        .refreshable {
            viewModel.updateCalendar(preferences.calendar())
            viewModel.refresh(using: modelContext)
        }
        .onChange(of: refreshToken) { _, _ in
            viewModel.updateCalendar(preferences.calendar())
            viewModel.refresh(using: modelContext)
        }
        .onChange(of: preferences.weekStart) { _, _ in
            viewModel.updateCalendar(preferences.calendar())
            viewModel.refresh(using: modelContext)
        }
        .onChange(of: viewModel.periodFilter) { _, _ in
            withAnimation(PocketTheme.standardAnimation(reduceMotion: reduceMotion)) {
                viewModel.recomputeFilters()
            }
        }
        .onChange(of: viewModel.customStartDate) { _, _ in
            viewModel.recomputeFilters()
        }
        .onChange(of: viewModel.customEndDate) { _, _ in
            viewModel.recomputeFilters()
        }
        .onChange(of: viewModel.searchQuery) { _, _ in
            viewModel.recomputeFilters()
        }
        .onChange(of: viewModel.selectedCategory) { _, _ in
            withAnimation(PocketTheme.standardAnimation(reduceMotion: reduceMotion)) {
                viewModel.recomputeFilters()
            }
        }
    }

    // MARK: - Subviews

    private var periodPicker: some View {
        Picker("Expense period", selection: $viewModel.periodFilter) {
            ForEach(ExpensePeriodFilter.allCases) { filter in
                Text(filter.rawValue)
                    .tag(filter)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("Expense period")
        .accessibilityIdentifier(PocketAccessibilityID.pickerExpensesPeriod)
    }

    private var customDateRangeCard: some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                Text("Custom range")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)

                DatePicker(
                    "From",
                    selection: $viewModel.customStartDate,
                    displayedComponents: .date
                )
                .tint(PocketColors.primary)

                Divider()
                    .overlay(PocketColors.border)

                DatePicker(
                    "To",
                    selection: $viewModel.customEndDate,
                    displayedComponents: .date
                )
                .tint(PocketColors.primary)
            }
        }
    }

    private var periodSummaryCard: some View {
        PocketCard(style: .highlighted) {
            VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                HStack(spacing: PocketSpacing.xs) {
                    Text("Total spending")
                        .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    Spacer(minLength: PocketSpacing.xs)
                    Text(viewModel.activePeriod.displayTitle())
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }

                Text(CurrencyFormatter.format(viewModel.periodTrueSpendPaise))
                    .pocketText(.heroAmount, color: PocketColors.textPrimary)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)

                if viewModel.hasActiveSearchOrCategoryFilter {
                    Text("Filtered total: \(CurrencyFormatter.format(viewModel.filteredTrueSpendPaise)) • \(viewModel.totalItemCount) matching")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                } else {
                    Text("Your TrueSpend (personal + your share of shared bills) • \(viewModel.totalItemCount) expense\(viewModel.totalItemCount == 1 ? "" : "s")")
                        .pocketText(.caption, color: PocketColors.textSecondary)
                }
            }
        }
        .pocketAccessibleElement(
            label: "Total spending for \(viewModel.activePeriod.displayTitle())",
            value: CurrencyFormatter.formatSpoken(viewModel.periodTrueSpendPaise)
        )
    }

    private var categoryFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: PocketSpacing.xs) {
                categoryChip(
                    title: "All",
                    symbol: nil,
                    isSelected: viewModel.selectedCategory == nil
                ) {
                    viewModel.selectedCategory = nil
                }

                ForEach(ExpenseCategory.allCases, id: \.self) { category in
                    categoryChip(
                        title: category.displayName,
                        symbol: category.symbolName,
                        isSelected: viewModel.selectedCategory == category
                    ) {
                        viewModel.selectedCategory = (viewModel.selectedCategory == category) ? nil : category
                    }
                }
            }
            .padding(.vertical, PocketSpacing.xxs)
        }
    }

    private func categoryChip(
        title: String,
        symbol: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: PocketSpacing.xxs) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSelected ? PocketColors.receivableText : PocketColors.textSecondary)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .pocketText(.caption, color: PocketColors.textPrimary)
            }
            .padding(.horizontal, PocketSpacing.sm)
            .frame(minHeight: PocketSpacing.minTouchTarget)
            .background(isSelected ? PocketColors.softMint : PocketColors.surface)
            .clipShape(Capsule())
            .overlay(
                Capsule().strokeBorder(
                    isSelected ? PocketColors.primary.opacity(0.4) : PocketColors.border,
                    lineWidth: PocketSpacing.borderWidth
                )
            )
        }
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var groupedExpensesList: some View {
        LazyVStack(alignment: .leading, spacing: PocketSpacing.md) {
            ForEach(viewModel.sections) { section in
                VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                    Text(section.title)
                        .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                        .pocketAccessibilityHeading()

                    PocketCard(style: .standard, padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                                NavigationLink {
                                    ExpenseDetailView(expenseID: item.id) {
                                        viewModel.refresh(using: modelContext)
                                        onDataChanged?()
                                    }
                                } label: {
                                    ExpenseRowView(item: item)
                                }
                                .buttonStyle(.plain)

                                if index < section.items.count - 1 {
                                    Divider()
                                        .overlay(PocketColors.border)
                                        .padding(.leading, 56)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var emptyStateCard: some View {
        PocketCard(style: .standard) {
            VStack(alignment: .leading, spacing: PocketSpacing.sm) {
                HStack(spacing: PocketSpacing.sm) {
                    Image(systemName: PocketIcons.Navigation.activity)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(PocketColors.primary)
                        .frame(width: 36, height: 36)
                        .background(PocketColors.softMint)
                        .clipShape(Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                        Text(viewModel.hasActiveSearchOrCategoryFilter ? "No matching expenses" : "No expenses for this period")
                            .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)

                        Text(
                            viewModel.hasActiveSearchOrCategoryFilter
                                ? "Try clearing your search or category filter."
                                : "Record a personal expense to start tracking your spending offline."
                        )
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if viewModel.hasActiveSearchOrCategoryFilter {
                    PocketButton("Clear filters", variant: .outline) {
                        viewModel.clearFilters()
                    }
                } else {
                    PocketButton("Add expense", systemImage: PocketIcons.Action.add, variant: .primary) {
                        isPresentingAddSheet = true
                    }
                }
            }
        }
    }

    private func errorCard(_ message: String) -> some View {
        PocketCard(style: .standard) {
            HStack(spacing: PocketSpacing.sm) {
                Image(systemName: PocketIcons.Status.budgetApproaching)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(PocketColors.warningText)
                    .accessibilityHidden(true)
                Text(message)
                    .pocketText(.secondary, color: PocketColors.textPrimary)
            }
        }
    }
}

/// Reusable expense row for the Expenses list showing category icon, title, category name,
/// date, payment method, and the user's spending share.
private struct ExpenseRowView: View {
    let item: ExpenseListItem

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: PocketSpacing.sm) {
                categoryBadge
                titleAndDetails
                Spacer(minLength: PocketSpacing.xs)
                amountColumn(alignment: .trailing)
                Image(systemName: PocketIcons.Action.chevronForward)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(PocketColors.textSecondary)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                HStack(spacing: PocketSpacing.sm) {
                    categoryBadge
                    titleAndDetails
                }
                amountColumn(alignment: .leading)
                    .padding(.leading, 48)
            }
        }
        .padding(.horizontal, PocketSpacing.md)
        .padding(.vertical, PocketSpacing.sm)
        .frame(minHeight: PocketSpacing.minTouchTarget)
        .contentShape(Rectangle())
        .pocketAccessibleElement(
            label: "\(item.title), \(item.category.displayName), \(item.paymentMethod.displayName), \(Self.dateFormatter.string(from: item.date))",
            value: accessibleAmount
        )
    }

    private var categoryBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(PocketColors.softMint)
                .frame(width: 36, height: 36)

            Image(systemName: item.category.symbolName)
                .font(.body.weight(.semibold))
                .foregroundStyle(PocketColors.primary)
                .accessibilityHidden(true)
        }
    }

    private var titleAndDetails: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text(item.title)
                .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                .lineLimit(2)

            Text("\(item.category.displayName) • \(Self.dateFormatter.string(from: item.date)) • \(item.paymentMethod.displayName)")
                .pocketText(.caption, color: PocketColors.textSecondary)
                .lineLimit(2)
        }
    }

    private func amountColumn(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: PocketSpacing.xxs) {
            Text(CurrencyFormatter.format(item.userSpendingPaise))
                .pocketText(.rowAmount, color: PocketColors.textPrimary)

            if item.isShared {
                Text(sharedTagText)
                    .pocketText(.microBadge, color: PocketColors.textSecondary)
                    .lineLimit(1)
            }
        }
    }

    private var sharedTagText: String {
        if item.paidByUser {
            return "Your share • Bill \(CurrencyFormatter.format(item.fullBillPaise))"
        }
        if let payer = item.paidByName, !payer.isEmpty {
            return "Your share • Paid by \(payer)"
        }
        return "Your share • Paid by friend"
    }

    private var accessibleAmount: String {
        let userShare = CurrencyFormatter.formatSpoken(item.userSpendingPaise)
        guard item.isShared else { return userShare }
        return "Your share \(userShare), total bill \(CurrencyFormatter.formatSpoken(item.fullBillPaise))"
    }
}
