import Foundation
import SharedKernel




public enum StudyBacklog {
    public struct Item: Equatable, Sendable {
        public let id: UUID
        public let title: String
        public let minutes: Int
        public let lateDays: Int
        public let signal: ReviewSignal
    }




    public static func items(_ workspace: PilotStudyWorkspace, on day: LocalDay) throws -> [Item] {
        let facts = try StudyBookFacts.read(workspace, on: day)
        let main = StudyBookShelf.make(facts).main?.id
        let catalog = facts.catalog
        let notes = Dictionary((try? workspace.notebook().wrongNotes)?.map { ($0.id, $0) } ?? [], uniquingKeysWith: { a, _ in a })
        func book(_ id: RecordID?) -> String? { id.flatMap { b in catalog.sources.first { $0.id == b.rawValue }?.title } }
        func read(_ e: StudyReviewEntry) -> (title: String, minutes: Int) {
            switch e.subject {
            case .source(let id): return ((book(id) ?? "Kitap") + ", tamamı", 30)
            case .topic(let id):
                let t = catalog.topics.first { $0.id == id.rawValue }
                let pages = t.flatMap { t in t.firstPage.flatMap { f in t.lastPage.map { max($0 - f + 1, 0) } } }
                return ((facts.source(of: e.subject).flatMap(book).map { $0 + " · " } ?? "") + (t?.title ?? "Konu"), pages.map { StudyDayPlan.reviewMinutes(pages: $0) } ?? 20)
            case let .pages(id, span):
                return ((book(id) ?? "Kitap") + " s. \(span.first)–\(span.last)", StudyDayPlan.reviewMinutes(pages: span.last - span.first + 1))
            case .wrongQuestion(let id):
                let b = notes[id.rawValue].flatMap { book(RecordID($0.sourceID)) }
                return ("Yanlış soru" + (b.map { " · " + $0 } ?? ""), 5)
            }
        }
        return StudyDueReviews.make(facts).overdue.map { e -> (Item, Bool) in
            let r = read(e)
            return (Item(id: e.id.rawValue, title: r.title, minutes: r.minutes, lateDays: day.days(since: e.dueDay),
                         signal: ReviewScheduler.signal(for: e.subject, evidence: e.evidence)),
                    main != nil && facts.source(of: e.subject) == main)
        }.sorted { a, b in
            let x = (a.0.signal.rawValue, a.1 ? 0 : 1, -a.0.lateDays), y = (b.0.signal.rawValue, b.1 ? 0 : 1, -b.0.lateDays)
            return x != y ? x < y : a.0.id.uuidString < b.0.id.uuidString
        }.map(\.0)
    }



    public static func lastRealDay(_ workspace: PilotStudyWorkspace, upTo day: LocalDay) throws -> LocalDay? {
        var seconds: [LocalDay: Double] = [:], open = Set<LocalDay>()
        for r in try workspace.journal.projection().records where r.day <= day {
            if let s = r.totalSeconds, s > 0 { seconds[r.day, default: 0] += s } else { open.insert(r.day) }
        }
        return seconds.filter { $0.value >= 3600 }.keys.max().map { a in open.max().map { max(a, $0) } ?? a } ?? open.max()
    }




    public static func dayBeforeGap(_ workspace: PilotStudyWorkspace, on day: LocalDay, gap: Int) throws -> LocalDay? {
        guard let last = try lastRealDay(workspace, upTo: day), day.days(since: last) <= 2 else { return nil }
        var at = last
        while day.days(since: at) <= 2, let before = try lastRealDay(workspace, upTo: at.adding(days: -1)) {
            if at.days(since: before) > gap { return before }
            at = before
        }
        return nil
    }


    public static func due(_ workspace: PilotStudyWorkspace, after day: LocalDay) throws -> [LocalDay: Int] {
        let facts = try StudyBookFacts.read(workspace, on: day)
        return (StudyDueReviews.make(facts).today + facts.queue.upcoming).reduce(into: [:]) { out, e in
            let m: Int
            switch e.subject {
            case .wrongQuestion: m = 5
            case let .pages(_, span): m = StudyDayPlan.reviewMinutes(pages: span.last - span.first + 1)
            default: m = 20
            }
            out[e.dueDay, default: 0] += m
        }
    }



    public static func usualMinutes(_ seconds: [LocalDay: Double], upTo last: LocalDay) -> Int? {
        let own = seconds.filter { $0.key <= last && last.days(since: $0.key) < 28 && $0.value >= 300 }.map { Int($0.value / 60) }.sorted()
        return own.count < 5 ? nil : own[own.count / 2]
    }
}
