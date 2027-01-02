import Foundation
import ActivityKit
import SwiftUI
import WidgetKit




struct TUSLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TUSLiveActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: icon(context))
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.mint)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Ayumi · TUS").font(.headline)
                    Text(status(context)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                TimerLiveValue(context: context)
                    .font(.title2.weight(.semibold))
                    .frame(width: 132, alignment: .trailing)
            }
            .padding(16)
            .widgetURL(TUSLiveActivityAttributes.route)
            .activityBackgroundTint(Color(red: 0.12, green: 0.17, blue: 0.23))
            .activitySystemActionForegroundColor(.white)
            .environment(\.colorScheme, .dark)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("TUS", systemImage: icon(context))
                        .font(.headline).foregroundStyle(.mint)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimerLiveValue(context: context)
                        .font(.title3.weight(.semibold))
                        .frame(width: 106, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(status(context)).font(.caption).foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: icon(context)).foregroundStyle(.mint)
                    .accessibilityLabel(status(context))
            } compactTrailing: {
                TimerLiveValue(context: context)
                    .font(.caption2.weight(.semibold))
                    .frame(width: 54, alignment: .trailing)
            } minimal: {
                Image(systemName: icon(context)).foregroundStyle(.mint)
                    .accessibilityLabel(status(context))
            }
            .widgetURL(TUSLiveActivityAttributes.route)
            .keylineTint(.mint)
        }
    }

    private func status(_ context: ActivityViewContext<TUSLiveActivityAttributes>) -> String {
        if context.isStale || context.state.mode == .needsConfirmation { return "Süreyi kontrol et" }
        return context.state.mode == .running ? "Çalışma sürüyor" : "Duraklatıldı"
    }

    private func icon(_ context: ActivityViewContext<TUSLiveActivityAttributes>) -> String {
        if context.isStale || context.state.mode == .needsConfirmation { return "exclamationmark.circle" }
        return context.state.mode == .running ? "timer" : "pause.circle"
    }
}

private struct TimerLiveValue: View {
    let context: ActivityViewContext<TUSLiveActivityAttributes>

    var body: some View {
        Group {
            let state = context.state
            if context.isStale || state.mode == .needsConfirmation {
                Text("Aç").accessibilityLabel("Süreyi doğrulamak için Ayumi'yi aç")
            } else if state.mode == .running, let start = state.displayStart,
                      let until = state.reliableUntil, start <= until {


                Text(timerInterval: start...until, countsDown: false, showsHours: true)
            } else if state.mode == .paused {
                Text(Self.clock(state.seconds))
            } else {
                Text("—")
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .multilineTextAlignment(.trailing)
    }

    private static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%02d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }
}
