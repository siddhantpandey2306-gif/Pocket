import SwiftUI

/// Displays up to the latest five expenses, highlighting the user's own share
/// on shared bills rather than confusing fronted totals with personal spending.
public struct RecentActivitySection: View {
    private let items: [RecentExpenseItem]
    private let onSeeAll: (() -> Void)?
    private let onSelectExpense: ((RecentExpenseItem) -> Void)?

    private static let rowDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    public init(
        items: [RecentExpenseItem],
        onSeeAll: (() -> Void)? = nil,
        onSelectExpense: ((RecentExpenseItem) -> Void)? = nil
    ) {
        self.items = items
        self.onSeeAll = onSeeAll
        self.onSelectExpense = onSelectExpense
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.sm) {
            HStack(spacing: PocketSpacing.xs) {
                Text("Recent activity")
                    .pocketText(.sectionHeader, color: PocketColors.textPrimary)
                    .pocketAccessibilityHeading()

                Spacer(minLength: PocketSpacing.xs)

                if let onSeeAll, !items.isEmpty {
                    Button(action: onSeeAll) {
                        HStack(spacing: PocketSpacing.xxs) {
                            Text("See all")
                                .pocketText(.caption, color: PocketColors.receivableText)
                            Image(systemName: PocketIcons.Action.chevronForward)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(PocketColors.receivableText)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: PocketSpacing.minTouchTarget)
                    }
                    .accessibilityLabel("See all activity")
                }
            }

            if items.isEmpty {
                emptyStateCard
            } else {
                PocketCard(style: .standard, padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            rowContainer(for: item)

                            if index < items.count - 1 {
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

    @ViewBuilder
    private func rowContainer(for item: RecentExpenseItem) -> some View {
        if let onSelectExpense {
            Button {
                onSelectExpense(item)
            } label: {
                rowContent(item)
            }
            .buttonStyle(.plain)
            .frame(minHeight: PocketSpacing.minTouchTarget)
        } else {
            rowContent(item)
        }
    }

    private func rowContent(_ item: RecentExpenseItem) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: PocketSpacing.sm) {
                categoryBadge(item.category)
                titleAndMeta(item)
                Spacer(minLength: PocketSpacing.xs)
                amountColumn(item, alignment: .trailing)
            }

            VStack(alignment: .leading, spacing: PocketSpacing.xs) {
                HStack(spacing: PocketSpacing.sm) {
                    categoryBadge(item.category)
                    titleAndMeta(item)
                }
                amountColumn(item, alignment: .leading)
                    .padding(.leading, 48)
            }
        }
        .padding(.horizontal, PocketSpacing.md)
        .padding(.vertical, PocketSpacing.sm)
        .contentShape(Rectangle())
        .pocketAccessibleElement(
            label: "\(item.title), \(item.category.displayName), \(Self.rowDateFormatter.string(from: item.date))",
            value: spokenRowAmount(item)
        )
    }

    private func categoryBadge(_ category: ExpenseCategory) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(PocketColors.softMint)
                .frame(width: 36, height: 36)

            Image(systemName: category.symbolName)
                .font(.body.weight(.semibold))
                .foregroundStyle(PocketColors.primary)
                .accessibilityHidden(true)
        }
    }

    private func titleAndMeta(_ item: RecentExpenseItem) -> some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
            Text(item.title)
                .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                .lineLimit(2)

            Text("\(item.category.displayName) • \(Self.rowDateFormatter.string(from: item.date))")
                .pocketText(.caption, color: PocketColors.textSecondary)
                .lineLimit(2)
        }
    }

    private func amountColumn(_ item: RecentExpenseItem, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: PocketSpacing.xxs) {
            Text(CurrencyFormatter.format(item.userSpendingPaise))
                .pocketText(.rowAmount, color: PocketColors.textPrimary)

            if item.isShared {
                Text(sharedSubtitle(item))
                    .pocketText(.microBadge, color: PocketColors.textSecondary)
                    .lineLimit(2)
            }
        }
    }

    private var emptyStateCard: some View {
        PocketCard(style: .standard) {
            HStack(spacing: PocketSpacing.sm) {
                Image(systemName: PocketIcons.Navigation.activity)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(PocketColors.primary)
                    .frame(width: 36, height: 36)
                    .background(PocketColors.softMint)
                    .clipShape(Circle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: PocketSpacing.xxs) {
                    Text("No expenses yet")
                        .pocketText(.bodyEmphasized, color: PocketColors.textPrimary)
                    Text("Your five most recent personal and shared expenses will show up here.")
                        .pocketText(.secondary, color: PocketColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func sharedSubtitle(_ item: RecentExpenseItem) -> String {
        if item.paidByUser {
            return "Your share • Bill \(CurrencyFormatter.format(item.totalBillPaise))"
        }
        if let name = item.paidByName, !name.isEmpty {
            return "Your share • Paid by \(name)"
        }
        return "Your share • Paid by friend"
    }

    private func spokenRowAmount(_ item: RecentExpenseItem) -> String {
        let share = CurrencyFormatter.formatSpoken(item.userSpendingPaise)
        guard item.isShared else { return share }
        if item.paidByUser {
            return "Your share \(share), out of \(CurrencyFormatter.formatSpoken(item.totalBillPaise)) paid by you"
        }
        return "Your share \(share), paid by friend"
    }
}
