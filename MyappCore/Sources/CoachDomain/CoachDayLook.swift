import Foundation
import SharedKernel




extension CoachPilotState {



    public static let lookBack = 3_660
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


        for b in (weeklyFixed(on: day) + r.fixed).sorted(by: { $0.start < $1.start }) where fixedMark(b.id, on: day) == .skipped {
            out.append("Sabit \(TodayText.clock(b.start))–\(TodayText.clock(b.end)) \(b.title) · gitmedi")
        }
        if let o = r.outing { out.append("\(o.kind.title): \(TodayText.clock(o.start))–\(TodayText.clock(o.latest)) dışarıda") }
        if let woke = r.woke { out.append("Kalkış: \(TodayText.clock(woke))") }
        return out
    }
}




extension CoachPilotState {
    public func lookPastPeriods() -> [(title: String, lines: [String])] {
        (goals?.past ?? []).reversed().map { closed in
            let p = closed.period
            let end = (try? p.endDay().description) ?? "?"
            var lines: [String] = []
            for g in p.goals {
                let r = closed.results.result(for: g.id)
                var line = "Hedef: \(g.title)"
                if let progress = GoalText.progress(g, r) { line += " — \(progress)" }
                line += " — " + GoalText.verdict(g, r, final: true)
                lines.append(line)
            }
            lines += GoalText.lines(closed.results)
            if let note = closed.note, !note.isEmpty { lines.append("Notu: \(note)") }
            lines.append("Kapatıldığı gün: \(closed.closedOn)")
            return ("Dönem \(p.start) – \(end)", lines)
        }
    }
}


extension CoachPilotState {
    public func lookHabits(today: LocalDay, weeks: Int = 8) -> [(title: String, lines: [String])] {
        let names = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]
        return (routine?.items ?? []).map { item in
            var out: [String] = []
            let length = TodayText.duration(item.task.minutes)
            if let times = item.weekly { out.append("Haftada \(times) kez \(length), sabit günü yok") }
            else if let day = item.monthDay { out.append("Her ayın \(day). günü, \(length)") }
            else { out.append((item.weekdays.count == 7 ? "Her gün" : item.weekdays.map { names[$0 - 1] }.joined(separator: ", ")) + ", \(length)") }
            if let h = item.habit?.minimum { out.append("Alt sınırı: \(h)") }
            out.append("İşaretli günün süresi planlanan süredir, ölçüm değil; eski haftalar da bugünkü düzenle karşılaştırıldı.")
            for back in 0..<max(1, weeks) {
                guard let monday = try? today.startOfISOWeek.adding(days: -7 * back), let end = back == 0 ? today : try? monday.adding(days: 6) else { break }
                let w = habitWeek(item, weekOf: end)
                out.append((back == 0 ? "Bu hafta" : "\(monday.description) haftası") + ": \(w.doneDays)/\(w.dueDays) gün, \(w.minutes) dk"
                           + (w.logged > 0 ? " (\(w.logged) dk kendi girdiği)" : ""))
            }
            return (item.task.title, out)
        }
    }
}
