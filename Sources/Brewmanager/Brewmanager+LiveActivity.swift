import Combine
import DroppyKit
import SwiftUI

extension BrewmanagerDroplet: LiveActivityProviding {
    public var liveActivityState: AnyPublisher<LiveActivityState?, Never> {
        state.liveActivitySubject.eraseToAnyPublisher()
    }

    public func makeCompactLeading(context: CompactLiveActivityContext) -> AnyView {
        AnyView(BrewLiveActivityLeadingView(seat: context.seat, slotSize: context.slotSize))
    }

    public func makeCompactTrailing(context: CompactLiveActivityContext) -> AnyView {
        AnyView(BrewLiveActivityTrailingView(state: state, slotSize: context.slotSize))
    }

    public func makeExpanded(context: LiveActivityContext) -> AnyView {
        AnyView(EmptyView())
    }
}

private struct BrewLiveActivityLeadingView: View {
    let seat: DropletLiveActivitySeat
    let slotSize: CGSize

    var body: some View {
        let iconSize = min(
            DroppyLiveActivityMetrics.iconSize,
            max(11, min(slotSize.width, slotSize.height) * 0.72)
        )
        if seat == .secondary {
            Image(systemName: "shippingbox.fill")
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(AdaptiveColors.selectionBlueAuto)
                .frame(width: slotSize.width, height: slotSize.height)
        } else {
            HStack(spacing: 4) {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: iconSize, weight: .semibold))
                    .foregroundStyle(AdaptiveColors.selectionBlueAuto)
                if slotSize.width >= 52 {
                    DropletText("Brew")
                        .font(.system(size: DroppyLiveActivityMetrics.labelFontSize, weight: .medium))
                        .foregroundStyle(AdaptiveColors.primaryTextAuto)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: slotSize.width, maxHeight: slotSize.height, alignment: .leading)
        }
    }
}

private struct BrewLiveActivityTrailingView: View {
    @ObservedObject var state: BrewState
    let slotSize: CGSize

    var body: some View {
        DroppyCompactClock(every: 1) { now in
            let label = state.activeOperationLabel.isEmpty ? String(dropletLocalized: "Updating") : state.activeOperationLabel
            let elapsed: String = {
                guard let started = state.activeOperationStartedAt else { return "" }
                let seconds = max(0, Int(now.timeIntervalSince(started)))
                return String(format: "%d:%02d", seconds / 60, seconds % 60)
            }()
            let displayText: String = {
                if slotSize.width >= 96 && !elapsed.isEmpty {
                    return "\(label) · \(elapsed)"
                } else if !elapsed.isEmpty {
                    return elapsed
                } else if slotSize.width < 76 {
                    return String(dropletLocalized: "Sync")
                } else {
                    return label
                }
            }()
            Text(verbatim: displayText)
                .font(.system(size: DroppyLiveActivityMetrics.labelFontSize, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(AdaptiveColors.primaryTextAuto)
                .lineLimit(1)
                .frame(maxWidth: slotSize.width, maxHeight: slotSize.height, alignment: .trailing)
        }
    }
}
