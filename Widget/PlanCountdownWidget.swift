import ActivityKit
import SwiftUI
import WidgetKit




struct PlanCountdownWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlanCountdownAttributes.self) { context in
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.state.title).font(.headline).lineLimit(2)
                    PlanHours(state: context.state).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                PlanTimeLeft(context: context)
                    .font(.title2.weight(.semibold))
                    .frame(width: 96, alignment: .trailing)
            }
            .padding(16)
            .widgetURL(WidgetSnapshot.route)
            .activityBackgroundTint(Color(red: 0.12, green: 0.17, blue: 0.23))
            .activitySystemActionForegroundColor(.white)
            .environment(\.colorScheme, .dark)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "calendar").font(.headline).foregroundStyle(.mint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    PlanTimeLeft(context: context)
                        .font(.title3.weight(.semibold))
                        .frame(width: 84, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.title).font(.headline).lineLimit(1)
                        PlanHours(state: context.state).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: "calendar").foregroundStyle(.mint)
                    .accessibilityLabel(context.state.title)
            } compactTrailing: {
                PlanTimeLeft(context: context)
                    .font(.caption2.weight(.semibold))
                    .frame(width: 44, alignment: .trailing)
            } minimal: {
                Image(systemName: "calendar").foregroundStyle(.mint)
                    .accessibilityLabel(context.state.title)
            }
            .widgetURL(WidgetSnapshot.route)
            .keylineTint(.mint)
        }
    }
}

private struct PlanHours: View {
    let state: PlanCountdownAttributes.ContentState

    var body: some View {
        Text(state.start, style: .time) + Text("–") + Text(state.end, style: .time)
    }
}

private struct PlanTimeLeft: View {
    let context: ActivityViewContext<PlanCountdownAttributes>

    var body: some View {
        Group {
            if context.isStale || context.state.fire >= context.state.start {
                Text(context.state.start, style: .time)
            } else {
                Text(timerInterval: context.state.fire...context.state.start, countsDown: true, showsHours: false)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .multilineTextAlignment(.trailing)
    }
}
