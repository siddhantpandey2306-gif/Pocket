import SwiftUI

/// Semantic threshold status for Pocket progress indicators.
public enum PocketProgressStatus: Equatable {
    /// Strictly below 75% utilization.
    case healthy
    /// Between 75% and 99% utilization.
    case approaching
    /// 100% utilization or higher.
    case exceeded

    /// Derives status from a raw percentage ratio (`0.0...`).
    public static func from(ratio: Double) -> PocketProgressStatus {
        if ratio >= 1.0 {
            return .exceeded
        } else if ratio >= 0.75 {
            return .approaching
        } else {
            return .healthy
        }
    }

    public var color: Color {
        switch self {
        case .healthy:
            return PocketColors.primary
        case .approaching:
            return PocketColors.amber
        case .exceeded:
            return PocketColors.coral
        }
    }

    /// WCAG AA contrast-safe foreground token for small text and icons on light/tinted surfaces.
    public var textColor: Color {
        switch self {
        case .healthy:
            return PocketColors.receivableText
        case .approaching:
            return PocketColors.warningText
        case .exceeded:
            return PocketColors.dangerText
        }
    }

    public var tintBackground: Color {
        switch self {
        case .healthy:
            return PocketColors.softMint
        case .approaching:
            return PocketColors.amberTint
        case .exceeded:
            return PocketColors.coralTint
        }
    }

    public var symbolName: String {
        switch self {
        case .healthy:
            return PocketIcons.Status.budgetHealthy
        case .approaching:
            return PocketIcons.Status.budgetApproaching
        case .exceeded:
            return PocketIcons.Status.budgetExceeded
        }
    }

    public var label: String {
        switch self {
        case .healthy:
            return "On track"
        case .approaching:
            return "Approaching limit"
        case .exceeded:
            return "Over limit"
        }
    }
}

/// Reusable horizontal progress bar with semantic threshold coloring,
/// optional period-pace tick marker, optional status pill, and VoiceOver summary.
public struct PocketProgressBar: View {
    private let rawRatio: Double
    private let status: PocketProgressStatus
    private let paceMarker: Double?
    private let showsStatusPill: Bool
    private let height: CGFloat
    private let accessibilityTitle: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Initializes the progress bar from a normalized ratio (`0.0` to `1.0+`).
    public init(
        progress: Double,
        paceMarker: Double? = nil,
        status: PocketProgressStatus? = nil,
        showsStatusPill: Bool = false,
        height: CGFloat = PocketSpacing.progressBarHeight,
        accessibilityTitle: String = "Progress"
    ) {
        let sanitized = max(0.0, progress)
        self.rawRatio = sanitized
        self.status = status ?? PocketProgressStatus.from(ratio: sanitized)
        self.paceMarker = paceMarker.map { min(max($0, 0.0), 1.0) }
        self.showsStatusPill = showsStatusPill
        self.height = height
        self.accessibilityTitle = accessibilityTitle
    }

    /// Convenience initializer accepting integer paise amounts directly so views
    /// do not need to perform ratio conversion inline.
    public init(
        usedPaise: Int64,
        limitPaise: Int64,
        paceMarker: Double? = nil,
        status: PocketProgressStatus? = nil,
        showsStatusPill: Bool = false,
        height: CGFloat = PocketSpacing.progressBarHeight,
        accessibilityTitle: String = "Budget progress"
    ) {
        // Ratio is computed purely for visual bar width rendering; financial state remains Int64 paise.
        let computedRatio: Double
        if limitPaise > 0 {
            computedRatio = Double(max(0, usedPaise)) / Double(limitPaise)
        } else {
            computedRatio = usedPaise > 0 ? 1.0 : 0.0
        }
        self.init(
            progress: computedRatio,
            paceMarker: paceMarker,
            status: status,
            showsStatusPill: showsStatusPill,
            height: height,
            accessibilityTitle: accessibilityTitle
        )
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PocketSpacing.xs) {
            GeometryReader { geometry in
                let clampedFill = min(max(rawRatio, 0.0), 1.0)
                let fillWidth = geometry.size.width * clampedFill

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(PocketColors.surfaceSecondary)

                    Capsule()
                        .fill(status.color)
                        .frame(width: clampedFill > 0 ? max(height, fillWidth) : 0)
                        .animation(
                            PocketTheme.standardAnimation(reduceMotion: reduceMotion),
                            value: clampedFill
                        )

                    if let paceMarker {
                        let markerOffset = max(0, min(geometry.size.width - 2, geometry.size.width * paceMarker))
                        Capsule()
                            .fill(PocketColors.forest.opacity(0.45))
                            .frame(width: 2, height: height + 4)
                            .offset(x: markerOffset)
                    }
                }
            }
            .frame(height: height)

            if showsStatusPill {
                HStack(spacing: PocketSpacing.xxs) {
                    Image(systemName: status.symbolName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(status.textColor)
                        .accessibilityHidden(true)

                    Text("\(percentageText) • \(status.label)")
                        .pocketText(.caption, color: PocketColors.textPrimary)
                }
                .padding(.horizontal, PocketSpacing.xs)
                .padding(.vertical, PocketSpacing.xxs)
                .background(status.tintBackground)
                .clipShape(Capsule())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue("\(percentageText), \(status.label)")
    }

    private var percentageText: String {
        let percent = Int((rawRatio * 100.0).rounded())
        return "\(percent)%"
    }
}
