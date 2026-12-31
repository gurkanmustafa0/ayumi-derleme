import Foundation
import SharedKernel





public struct StudyGoalProgress: Equatable, Sendable {


    public let pagesLeft: Int?

    public let pagesPerDay: Double?

    public let paceDays: Int



    public let minutesPerPage: Double?

    public init(pagesLeft: Int?, pagesPerDay: Double?, paceDays: Int, minutesPerPage: Double? = nil) {
        self.pagesLeft = pagesLeft; self.pagesPerDay = pagesPerDay; self.paceDays = paceDays; self.minutesPerPage = minutesPerPage
    }


    public var minutesLeft: Double? {
        guard let pagesLeft, pagesLeft > 0, let minutesPerPage else { return nil }
        return Double(pagesLeft) * minutesPerPage
    }

    static func rate(records: [StudyWorkRecord], today: LocalDay, window: Int = 14) -> Double? {
        let start = (try? today.adding(days: -(window - 1))) ?? today
        var seconds = 0.0, pages = 0, days = Set<LocalDay>()
        for r in records where r.day <= today && r.day >= start {
            guard let span = r.pages, let time = r.totalSeconds, time > 0, span.last >= span.first else { continue }
            seconds += time; pages += span.last - span.first + 1; days.insert(r.day)
        }
        guard days.count >= 2, pages > 0, seconds.isFinite else { return nil }
        return seconds / 60 / Double(pages)
    }

    public static func make(facts: StudyBookFacts, shelf: StudyBookShelf, book: UUID) -> StudyGoalProgress {
        let id = RecordID(book)
        guard let on = shelf.books.first(where: { $0.id == id }) else { return .init(pagesLeft: nil, pagesPerDay: nil, paceDays: 0) }

        if on.isFinished { return .init(pagesLeft: 0, pagesPerDay: nil, paceDays: 0) }
        let records = facts.records.filter { $0.sourceID == id }.filter(StudyBookShelf.countsForFirstPass)
        let days = StudyFinishEstimate.paceDays(records: records, source: id, today: facts.today)
        guard let count = on.pageCount,
              let estimate = StudyFinishEstimate.make(records: records, source: id, pageCount: count, today: facts.today) else {
            return .init(pagesLeft: nil, pagesPerDay: nil, paceDays: days)
        }
        return .init(pagesLeft: estimate.pagesLeft, pagesPerDay: estimate.pagesPerDay, paceDays: days,
                     minutesPerPage: rate(records: records, today: facts.today))
    }



    static func isReview(_ record: StudyWorkRecord) -> Bool {
        guard record.pages != nil else { return false }
        let timed = record.secondsByPhase.filter { $0.value > 0 }
        return (timed.isEmpty ? Set(record.secondsByPhase.keys) : Set(timed.keys)).contains(.review)
    }








    public static func review(facts: StudyBookFacts, book: UUID?) -> StudyGoalProgress {
        let sources = facts.catalog.sources.filter { book == nil || $0.id == book }
        let window = 14, start = (try? facts.today.adding(days: -(window - 1))) ?? facts.today
        var total = 0, done = 0, before = 0, counted = false
        var recent: [StudyWorkRecord] = []


        if book == nil, sources.contains(where: { ($0.pageCount ?? 0) <= 0 }) {
            return .init(pagesLeft: nil, pagesPerDay: nil, paceDays: 0)
        }
        for s in sources {
            guard let count = s.pageCount, count > 0 else { continue }
            counted = true
            let mine = facts.records.filter { $0.sourceID == RecordID(s.id) && $0.day <= facts.today && isReview($0) }
            total += count
            done += StudyFinishEstimate.covered(mine.compactMap(\.pages), within: count)
            before += StudyFinishEstimate.covered(mine.filter { $0.day < start }.compactMap(\.pages), within: count)
            recent += mine.filter { $0.day >= start }
        }
        guard counted else { return .init(pagesLeft: nil, pagesPerDay: nil, paceDays: 0) }
        let new = done - before
        return .init(pagesLeft: max(0, total - done), pagesPerDay: new > 0 ? Double(new) / Double(window) : nil,
                     paceDays: Set(recent.map(\.day)).count, minutesPerPage: rate(records: recent, today: facts.today))
    }





    public static func fill(facts: StudyBookFacts, book: UUID) -> StudyGoalProgress {
        let chapters = facts.catalog.children(sourceID: book)
        guard !chapters.isEmpty else { return .init(pagesLeft: nil, pagesPerDay: nil, paceDays: 0) }
        let filled = chapters.compactMap { facts.fill?.topic($0.id)?.filled }
        let recent = filled.filter { !$0.beforeApp }.compactMap { try? $0.day.value() }
            .filter { (0..<14).contains(facts.today.days(since: $0)) }
        return .init(pagesLeft: chapters.count - filled.count, pagesPerDay: recent.isEmpty ? nil : Double(recent.count) / 14,
                     paceDays: Set(recent).count)
    }
}
