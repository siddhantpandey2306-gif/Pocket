import SwiftUI

/// Centralized SF Symbols mapping for Pocket.
/// All icons use native Apple SF Symbols with consistent semantic weights and sizes.
public enum PocketIcons {

    // MARK: - Navigation Tabs & Chrome

    public enum Navigation {
        public static let home = "wallet.bifold.fill"
        public static let activity = "list.bullet.rectangle.portrait.fill"
        public static let groups = "person.2.fill"
        public static let budget = "target"
        public static let insights = "chart.bar.xaxis"
        public static let settings = "gearshape.fill"
    }

    // MARK: - Primary Actions

    public enum Action {
        public static let add = "plus.circle.fill"
        public static let addSimple = "plus"
        public static let edit = "pencil"
        public static let delete = "trash"
        public static let filter = "line.3.horizontal.decrease.circle"
        public static let search = "magnifyingglass"
        public static let close = "xmark"
        public static let chevronForward = "chevron.right"
    }

    // MARK: - Financial & Status Indicators

    public enum Status {
        public static let trueSpend = "checkmark.shield.fill"
        public static let settled = "checkmark.circle.fill"
        public static let pendingReceivable = "arrow.down.left.circle.fill"
        public static let pendingPayable = "arrow.up.right.circle.fill"
        public static let budgetHealthy = "checkmark.circle.fill"
        public static let budgetApproaching = "exclamationmark.triangle.fill"
        public static let budgetExceeded = "exclamationmark.circle.fill"
        public static let reminder = "bell.badge.fill"
        public static let pocketConnect = "wave.3.right.circle.fill"
        public static let insight = "lightbulb.fill"
        public static let offline = "wifi.slash"
    }

    // MARK: - Expense Categories

    public enum Category {
        public static let foodAndDining = "fork.knife"
        public static let groceries = "cart.fill"
        public static let rentAndUtilities = "house.fill"
        public static let transport = "tram.fill"
        public static let entertainment = "ticket.fill"
        public static let shopping = "bag.fill"
        public static let health = "cross.case.fill"
        public static let education = "book.fill"
        public static let subscriptions = "repeat.circle.fill"
        public static let other = "ellipsis.circle.fill"
    }

    // MARK: - Symbol Sizing Roles

    public enum Size {
        /// Compact inline badge or metadata symbol.
        case small
        /// Standard button and row icon.
        case medium
        /// Emphasized card header or category badge icon.
        case large
        /// Hero empty-state or banner illustration icon.
        case hero

        public var font: Font {
            switch self {
            case .small:
                return .caption.weight(.semibold)
            case .medium:
                return .body.weight(.semibold)
            case .large:
                return .title3.weight(.semibold)
            case .hero:
                return .largeTitle.weight(.medium)
            }
        }
    }
}

/// Renders an SF Symbol using Pocket's Dynamic-Type-friendly sizing roles and consistent weight.
public struct PocketSymbol: View {
    private let systemName: String
    private let size: PocketIcons.Size
    private let color: Color?

    public init(
        _ systemName: String,
        size: PocketIcons.Size = .medium,
        color: Color? = nil
    ) {
        self.systemName = systemName
        self.size = size
        self.color = color
    }

    public var body: some View {
        Image(systemName: systemName)
            .font(size.font)
            .foregroundStyle(color ?? PocketColors.textPrimary)
            .accessibilityHidden(true)
    }
}
