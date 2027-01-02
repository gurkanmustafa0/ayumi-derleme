import SwiftUI
import UIKit
import WidgetKit






@main
struct MyappWidgets: WidgetBundle {
    var body: some Widget {
        MyappTodayWidget()
        TUSLiveActivityWidget()
        PlanCountdownWidget()
    }
}

struct MyappTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MyappToday", provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("Ayumi · Bugün")
        .description("TUS süresi, sıradaki iş ve günün sayıları.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

struct TodayEntry: TimelineEntry {
    let date: Date

    let snapshot: WidgetSnapshot?

    let minute: Int

    static func make(_ date: Date, _ stored: WidgetSnapshot.Stored?) -> TodayEntry {
        let (day, minute) = WidgetSnapshot.planningDay(of: date)
        let value = stored?.validSnapshot(at: date, timeZoneID: TimeZone.current.identifier)
        return TodayEntry(date: date, snapshot: value?.day == day ? value : nil, minute: minute)
    }

    static var sample: TodayEntry {
        TodayEntry(date: Date(), snapshot: WidgetSnapshot(
            day: "", tusMinutes: 95, tusGoal: 240,
            upcoming: [.init(kind: .study, start: 14 * 60, end: 15 * 60 + 30)],
            tasksDone: 3, tasksTotal: 7), minute: 13 * 60)
    }
}


struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(context.isPreview ? .sample : .make(Date(), WidgetSnapshot.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date()
        let stored = WidgetSnapshot.read()
        let first = TodayEntry.make(now, stored)
        if first.snapshot != nil, let expires = stored?.expiresAt, expires > now {


            let neutral = TodayEntry.make(expires, nil)
            completion(Timeline(entries: [first, neutral], policy: .after(expires)))
        } else {
            completion(Timeline(entries: [first], policy: .after(now.addingTimeInterval(5 * 60))))
        }
    }
}

private enum WidgetColors {
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) })
    }
    static func rgb(_ v: UInt32) -> UIColor {
        UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    static let background = dynamic(light: 0xF9FCFF, dark: 0x171E27)
    static let accent = dynamic(light: 0x2356B7, dark: 0xB7E875)
    static let muted = dynamic(light: 0x50657A, dark: 0xABB9C8)
}

struct TodayWidgetView: View {
    let entry: TodayEntry
    @Environment(\.widgetFamily) private var family

    private var snapshot: WidgetSnapshot? { entry.snapshot }
    private var next: WidgetSnapshot.Item? { snapshot?.nextItem(atMinute: entry.minute) }
    private var tusText: String { snapshot?.tusMinutes.map(WidgetSnapshot.duration) ?? "Süre bilinmiyor" }
    private var tusProgress: Double? {
        guard let minutes = snapshot?.tusMinutes, let goal = snapshot?.tusGoal, goal > 0 else { return nil }
        return min(1, Double(minutes) / Double(goal))
    }

    var body: some View {
        content
            .widgetURL(WidgetSnapshot.route)
            .containerBackground(for: .widget) {
                if family == .systemSmall || family == .systemMedium { WidgetColors.background } else { Color.clear }
            }
    }

    @ViewBuilder private var content: some View {
        switch family {


        case .accessoryCircular:
            Image(systemName: "calendar").font(.title2)
                .accessibilityLabel("Ayumi Bugün ekranını aç")
        case .accessoryRectangular:
            Label("Ayumi · Bugün", systemImage: "calendar")
                .accessibilityLabel("Ayumi Bugün ekranını aç")
        case .systemMedium:
            HStack(spacing: 16) {
                tusRing.frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 5) {
                    nextLine
                    if let s = snapshot, let done = s.tasksDone, let total = s.tasksTotal {
                        Label("İşler \(done)/\(total)", systemImage: "checklist").font(.caption)
                    }
                    if let goal = snapshot?.tusGoal {
                        Text("TUS hedefi: " + WidgetSnapshot.duration(goal)).font(.caption)
                    }
                    Text("Son kaydedilen durum").font(.caption2).foregroundStyle(WidgetColors.muted)
                }
                Spacer(minLength: 0)
            }
            .privacySensitive()
        default:
            VStack(alignment: .leading, spacing: 8) {
                tusRing.frame(width: 76, height: 76)
                nextLine
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .privacySensitive()
        }
    }

    private var tusRing: some View {
        ZStack {
            Circle().stroke(WidgetColors.accent.opacity(0.18), lineWidth: 9)
            if let progress = tusProgress {
                Circle().trim(from: 0, to: progress)
                    .stroke(WidgetColors.accent, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 0) {
                Text(snapshot?.tusMinutes.map { String($0) } ?? "—")
                    .font(.title3.weight(.semibold)).monospacedDigit()
                Text("dk TUS").font(.caption2).foregroundStyle(WidgetColors.muted)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("TUS bugün: " + tusText)
    }

    @ViewBuilder private var nextLine: some View {
        if let next {
            VStack(alignment: .leading, spacing: 1) {
                Text(next.start <= entry.minute ? "Şimdi" : "Sıradaki · " + WidgetSnapshot.clock(next.start))
                    .font(.caption2.weight(.semibold)).foregroundStyle(WidgetColors.accent)
                Text(next.title).font(.subheadline.weight(.semibold)).lineLimit(2)
            }
        } else {
            Text(snapshot == nil ? "Uygulamayı aç" : snapshot?.upcoming == nil ? "Onaylı plan yok" : "Sıradaki iş yok")
                .font(.subheadline).foregroundStyle(WidgetColors.muted)
        }
    }
}
