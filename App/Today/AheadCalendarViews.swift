#if canImport(EventKit)
import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif










struct AheadCalendarMenu: View {

    let item: CalendarWriteItem?

    let key: String?
    @Environment(CalendarLink.self) private var link: CalendarLink?

    var body: some View {
        if let link, link.isAvailable {
            if let item {
                VStack(alignment: .trailing, spacing: 0) {
                    Menu {
                        CalendarMenuButtons(item: item, addTitle: "Takvime yaz")
                    } label: {
                        Image(systemName: link.isWritten(item.key) ? "calendar.badge.checkmark" : "calendar.badge.plus")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(link.isWritten(item.key) ? "Takvimde: \(item.title)" : "Takvime yaz: \(item.title)")
                    CalendarOutdatedHint(item: item)
                }
            } else if let key, link.isWritten(key) {
                Menu {
                    Button("Takvimden kaldır", systemImage: "calendar.badge.minus", role: .destructive) {
                        Task { await link.remove(key) }
                    }
                    .disabled(link.isWriting)
                } label: {
                    Image(systemName: "calendar.badge.exclamationmark").frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Saati kaldırıldı; takvimdeki eski kayıt duruyor")
            }
        }
    }
}



struct AheadCalendarLines: View {
    let lines: [FutureDayCalendar.Line]

    var body: some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Label("Takvimde", systemImage: "calendar").font(.subheadline.weight(.semibold))
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(Self.text(line)).font(.subheadline).foregroundStyle(Theme.muted)
                }
                Text("Apple Takvim’den okunur; plana eklenmez ve burada değişmez.")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            .accessibilityElement(children: .combine)
        }
    }

    static func text(_ line: FutureDayCalendar.Line) -> String {
        guard let start = line.start, let end = line.end else { return "Tüm gün · " + line.title }
        let range: String = TodayText.clock(start) + "–" + TodayText.clock(end)
        return range + " " + line.title
    }
}
#endif
