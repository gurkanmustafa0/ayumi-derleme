import Foundation
import SharedKernel




extension CoachPilotState {

    public static let lookBack = 60
    public static let lookAhead = 366

    public func lookLines(on day: LocalDay, today: LocalDay) -> [String]? {
        guard let first = try? today.adding(days: -Self.lookBack), let last = try? today.adding(days: Self.lookAhead),
              day >= first, day <= last else { return nil }
        guard let r = days[day.description] else { return [] }
        var out: [String] = []
        let done = Set(r.completed.map(\.taskID))
        func title(_ id: UUID) -> String { r.tasks.first { $0.id == id }?.title ?? "iş" }
        let plan = try? acceptedPlan(for: day)
        var placed: Set<UUID> = []
        for item in (plan?.items ?? []).sorted(by: { $0.range.start < $1.range.start }) {
            let id = item.taskID.rawValue
            placed.insert(id)
            var line = "\(TodayText.clock(item.range.start))–\(TodayText.clock(item.range.end)) \(title(id)) (\(TodayText.duration(item.range.duration)))"
            if done.contains(id) { line += " · yapıldı" }
            out.append(line)
        }
        if plan == nil, !r.tasks.isEmpty { out.append("Bu gün için kabul edilmiş plan yok.") }
        for t in r.tasks where !placed.contains(t.id) {
            var line = "Listede: \(t.title) (\(TodayText.duration(t.minutes)))"
            if done.contains(t.id) { line += " · yapıldı" }
            out.append(line)
        }
        for c in r.completed.filter({ $0.auto == nil }).sorted(by: { $0.start < $1.start }) {
            out.append("Yapıldı: \(title(c.taskID)) \(TodayText.clock(c.start))–\(TodayText.clock(c.end))")
        }
        for b in fixedBlocks(on: day).sorted(by: { $0.start < $1.start }) {
            var line = "Sabit \(TodayText.clock(b.start))–\(TodayText.clock(b.end)) \(b.title)"
            switch fixedMark(b.id, on: day) {
            case .done?: line += " · yapıldı"
            case .skipped?: line += " · gitmedi"
            case nil: break
            }
            out.append(line)
        }
        if let o = r.outing { out.append("\(o.kind.title): \(TodayText.clock(o.start))–\(TodayText.clock(o.latest)) dışarıda") }
        if let woke = r.woke { out.append("Kalkış: \(TodayText.clock(woke))") }
        return out
    }
}
