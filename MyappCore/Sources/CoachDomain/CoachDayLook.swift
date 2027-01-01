import Foundation
import SharedKernel




extension CoachPilotState {

    public static let lookBack = 60
    public static let lookAhead = 366




    public func lookLines(on day: LocalDay, today: LocalDay) throws -> [String]? {
        guard let first = try? today.adding(days: -Self.lookBack), let last = try? today.adding(days: Self.lookAhead),
              day >= first, day <= last else { return nil }
        let r = record(for: day)
        var out: [String] = []
        let done = Set(r.completed.map(\.taskID))
        func title(_ id: UUID) -> String { r.tasks.first { $0.id == id }?.title ?? "iş" }


        let plan = try shownPlan(for: day)
        var placed: Set<UUID> = []
        for item in (plan?.items ?? []).sorted(by: { $0.range.start < $1.range.start }) {
            let id = item.taskID.rawValue
            guard r.tasks.contains(where: { $0.id == id }) else { continue }
            placed.insert(id)
            var line = "Planda \(TodayText.clock(item.range.start))–\(TodayText.clock(item.range.end)) \(title(id)) (\(TodayText.duration(item.range.duration)))"
            if done.contains(id) { line += " · yapıldı" }
            out.append(line)
        }
        if plan == nil, !r.tasks.isEmpty { out.append("Bu gün için kabul edilmiş plan yok.") }
        for t in r.tasks where !placed.contains(t.id) {
            var line = "Listede, planda saati yok: \(t.title) (\(TodayText.duration(t.minutes)))"
            if done.contains(t.id) { line += " · yapıldı" }
            out.append(line)
        }



        for c in r.completed.sorted(by: { ($0.isUntimed ? Int.max : $0.start, $0.taskID.uuidString) < ($1.isUntimed ? Int.max : $1.start, $1.taskID.uuidString) }) {
            if let said = c.minutes {
                out.append("Gerçekleşen: \(title(c.taskID)), \(TodayText.duration(said)) sürdü (saati bilinmiyor)")
            } else if c.auto != nil {
                out.append("Gerçekleşen: \(title(c.taskID)), uygulama kayıttan kendisi işaretledi (saati bilinmiyor)")
            } else {
                out.append("Gerçekleşen: \(title(c.taskID)) \(TodayText.clock(c.start))–\(TodayText.clock(c.end))")
            }
        }
        for b in fixedBlocks(on: day).sorted(by: { $0.start < $1.start }) {
            var line = "Sabit \(TodayText.clock(b.start))–\(TodayText.clock(b.end)) \(b.title)"
            if fixedMark(b.id, on: day) == .done { line += " · yapıldı" }
            out.append(line)
        }


        for b in (settings.fixed(on: day) + r.fixed).sorted(by: { $0.start < $1.start }) where fixedMark(b.id, on: day) == .skipped {
            out.append("Sabit \(TodayText.clock(b.start))–\(TodayText.clock(b.end)) \(b.title) · gitmedi")
        }
        if let o = r.outing { out.append("\(o.kind.title): \(TodayText.clock(o.start))–\(TodayText.clock(o.latest)) dışarıda") }
        if let woke = r.woke { out.append("Kalkış: \(TodayText.clock(woke))") }
        return out
    }
}
