import ActivityKit
import CoastwatchCore
import SwiftUI
import WidgetKit

/// Lock Screen and Dynamic Island countdown to a low tide. `Text(timerInterval:)` ticks on its
/// own, so the activity never needs updating; once the low passes it is stale and says so.
struct LowTideLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LowTideActivityAttributes.self) { context in
            LowTideLockScreenView(context: context)
                .padding()
                .activityBackgroundTint(Color.teal.opacity(0.2))
                .widgetURL(DeepLink.beach(context.attributes.beachID).url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.beachName, systemImage: "arrow.down.to.line")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LowTideCountdownText(state: context.state, isStale: context.isStale)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("Low tide \(Format.height(context.state.heightMeters)) at \(Format.time(context.state.lowTideTime))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: "arrow.down.to.line")
                    .foregroundStyle(.teal)
                    .accessibilityLabel(Text("Low tide"))
            } compactTrailing: {
                LowTideCountdownText(state: context.state, isStale: context.isStale)
                    .monospacedDigit()
                    .frame(maxWidth: 56)
            } minimal: {
                Image(systemName: "arrow.down.to.line")
                    .foregroundStyle(.teal)
                    .accessibilityLabel(Text("Low tide"))
            }
            .widgetURL(DeepLink.beach(context.attributes.beachID).url)
        }
    }
}

struct LowTideLockScreenView: View {
    let context: ActivityViewContext<LowTideActivityAttributes>

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "arrow.down.to.line")
                .font(.title2)
                .foregroundStyle(.teal)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(context.attributes.beachName)
                    .font(.headline)
                Text("Low tide \(Format.height(context.state.heightMeters)) at \(Format.time(context.state.lowTideTime))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            LowTideCountdownText(state: context.state, isStale: context.isStale)
                .font(.title2.weight(.semibold).monospacedDigit())
                .multilineTextAlignment(.trailing)
        }
    }
}

struct LowTideCountdownText: View {
    let state: LowTideActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        // A timer range must not be reversed, so a past low shows text instead.
        if isStale || state.lowTideTime <= .now {
            Text("Now")
        } else {
            Text(timerInterval: Date.now...state.lowTideTime, countsDown: true)
        }
    }
}
