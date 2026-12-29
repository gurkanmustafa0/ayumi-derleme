import Foundation
import SharedKernel






public enum StudySimulation {

    public struct Book: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let title: String

        public let left: Double

        public let tour: Double

        public let assumed: [String]

        public let missing: [String]
        public init(id: UUID, title: String, left: Double, tour: Double, assumed: [String] = [], missing: [String] = []) {
            self.id = id; self.title = title; self.left = left; self.tour = tour; self.assumed = assumed; self.missing = missing
        }
    }

    public struct Facts: Equatable, Sendable {
        public var today: LocalDay
        public var exam: LocalDay
        public var books: [Book]

        public var backlog: Double


        public var reviewShare: Int?

        public var away: Set<LocalDay>
        public init(today: LocalDay, exam: LocalDay, books: [Book], backlog: Double, reviewShare: Int?, away: Set<LocalDay> = []) {
            self.today = today; self.exam = exam; self.books = books; self.backlog = backlog; self.reviewShare = reviewShare; self.away = away
        }
    }

    public struct Scenario: Codable, Equatable, Sendable {
        public var wardMinutes: Int
        public var freeMinutes: Int

        public var wardDays: Int

        public var offPerYear: Int

        public var reviewShare: Int

        public var laterTour: Int
        public init(wardMinutes: Int, freeMinutes: Int, wardDays: Int = 5, offPerYear: Int = 30, reviewShare: Int = 20, laterTour: Int = 50) {
            self.wardMinutes = wardMinutes; self.freeMinutes = freeMinutes; self.wardDays = wardDays; self.offPerYear = offPerYear
            self.reviewShare = reviewShare; self.laterTour = laterTour
        }
        var safe: Scenario {
            .init(wardMinutes: min(max(wardMinutes, 0), 960), freeMinutes: min(max(freeMinutes, 0), 960), wardDays: min(max(wardDays, 0), 7),
                  offPerYear: min(max(offPerYear, 0), 340), reviewShare: min(max(reviewShare, 0), 80), laterTour: min(max(laterTour, 10), 100))
        }
    }

    public struct Finish: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let title: String

        public let early: LocalDay?
        public let late: LocalDay?
    }

    public struct Result: Equatable, Sendable {
        public let books: [Finish]

        public let firstEarly: LocalDay?
        public let firstLate: LocalDay?

        public let toursLow: Double
        public let toursHigh: Double

        public let backlogDone: LocalDay?

        public let studyDays: Int
        public let minutes: Int

        public let neededPerDay: Int?

        public let onTrack: Bool?
    }



    public static func rhythm(_ studied: Set<LocalDay>, today: LocalDay, away: Set<LocalDay> = []) -> (days: Int, of: Int)? {
        guard let first = studied.min() else { return nil }
        let all = (1...56).compactMap { try? today.adding(days: -$0) }.filter { $0 >= first && !away.contains($0) }
        return all.count < 14 ? nil : (all.filter(studied.contains).count, all.count)
    }


    public static func restDays(_ r: (days: Int, of: Int)) -> Int { min((r.of - r.days) * 365 / max(r.of, 1), 340) }



    static let pageGuess = 3.0, questionGuess = 1.5


    public static func facts(_ f: StudyBookFacts, exam: LocalDay, away: Set<LocalDay> = []) -> Facts? {
        guard exam > f.today else { return nil }
        let map = StudyRoadmap.make(f), fill = StudyFillProgress.make(f)
        func recent(_ id: RecordID) -> [StudyWorkRecord] { f.records.filter { $0.sourceID == id && f.today.days(since: $0.day) < 90 } }
        var own: [RecordID: Double] = [:]
        for b in map.books where !b.questionBook {
            let count = f.catalog.sources.first { $0.id == b.id.rawValue }?.pageCount
            if let p = StudyRoadmap.firstPassPace(f.records.filter { $0.sourceID == b.id }, count: count, today: f.today)
                ?? StudyRoadmap.pace(recent(b.id), phases: [.bookFilling, .firstLearning]) { own[b.id] = p }
        }
        let usual = own.isEmpty ? nil : own.values.reduce(0, +) / Double(own.count)
        let books: [Book] = map.books.compactMap { b in
            var left = 0.0, tour = 0.0, assumed: [String] = [], missing: [String] = []
            if b.questionBook {
                guard let q = b.questions, let remaining = q.remaining else { return Book(id: b.id.rawValue, title: b.title, left: 0, tour: 0, missing: ["soru sayısı girilmemiş"]) }
                let p = StudyRoadmap.pace(recent(b.id), phases: [.questions], question: true)
                if p == nil { assumed.append("soru başına 1,5 dk") }
                left = Double(remaining) * (p ?? questionGuess)
                tour = Double(q.total) * (p ?? questionGuess)
            } else {
                if b.trackedForFill, !b.filled {
                    if let v = fill.book(b.id), let m = v.left, m > 0 { left += Double(m); if v.leftIsApproximate { assumed.append("kalan video yaklaşık") } }
                    else { missing.append("kalan video süresi") }
                }
                if b.firstPassFinished, b.first?.total == 0 { missing.append("sayfa sayısı") }
                else if let c = b.first, c.unknown == 0, c.total > 0 {
                    let p = own[b.id] ?? usual ?? pageGuess
                    if own[b.id] == nil { assumed.append(usual == nil ? "sayfa başına 3 dk" : "sayfa hızı öteki kitaplarından") }
                    left += b.firstPassFinished ? 0 : Double(c.remaining ?? 0) * p
                    tour = Double(c.total) * p
                } else { missing.append("sayfa sayısı") }
            }
            return Book(id: b.id.rawValue, title: b.title, left: left, tour: tour, assumed: assumed, missing: missing)
        }
        guard books.contains(where: { $0.left > 0 || $0.tour > 0 }) else { return nil }
        let month = f.records.filter { f.today.days(since: $0.day) < 28 }
        let all = month.reduce(0.0) { $0 + ($1.totalSeconds ?? 0) }
        let review = month.reduce(0.0) { $0 + ($1.secondsByPhase[.review] ?? 0) + ($1.secondsByPhase[.activeRecall] ?? 0) }
        let due = StudyDueReviews.make(f)
        let backlog = (due.overdue + due.today).reduce(0.0) { sum, e in
            if case .wrongQuestion = e.subject { return sum + 5 }
            if case let .pages(_, span) = e.subject { return sum + Double(StudyDayPlan.reviewMinutes(pages: span.last - span.first + 1)) }
            return sum + 20
        }
        return Facts(today: f.today, exam: exam, books: books, backlog: backlog,
                     reviewShare: all >= 10 * 3600 && Set(month.map(\.day)).count >= 7 ? min(Int((review / all * 100).rounded()), 80) : nil, away: away)
    }

    private struct Run { var finish: [UUID: LocalDay] = [:]; var first: LocalDay?; var tours = 0.0; var backlog: LocalDay?; var days = 0; var minutes = 0.0; var forBooks = 0.0 }


    private static func run(_ f: Facts, _ s: Scenario, slow: Double) -> Run {
        var out = Run(), backlog = f.backlog, off = 0.0
        var queue = f.books.filter { $0.left > 0 }.map { ($0.id, $0.left * slow) }
        for b in f.books where b.left <= 0 && b.missing.isEmpty { out.finish[b.id] = f.today }
        let tour = f.books.reduce(0.0) { $0 + $1.tour } * slow * Double(s.laterTour) / 100
        let firstTotal = max(f.books.reduce(0.0) { $0 + max($1.tour, $1.left) } * slow, 1), firstLeft = queue.reduce(0.0) { $0 + $1.1 }
        var later = 0.0, leftNow = firstLeft
        if queue.isEmpty { out.first = f.today }
        let span = min(max(f.exam.days(since: f.today), 0), 4000)
        if backlog <= 0 { out.backlog = f.today }
        for n in 1...max(span, 1) where n < span || span == 1 {
            guard let d = try? f.today.adding(days: n) else { break }
            off += Double(s.offPerYear) / 365
            if f.away.contains(d) { off = max(off - 1, 0); continue }
            if off >= 1 { off -= 1; continue }
            var room = Double(d.isoWeekday <= s.wardDays ? s.wardMinutes : s.freeMinutes)
            guard room > 0 else { continue }
            out.days += 1
            out.minutes += room

            let own = room * Double(s.reviewShare) / 100
            room -= own
            if backlog > 0 {
                let part = min(backlog, room / 2)
                backlog -= part; room -= part
                if backlog <= 0 { out.backlog = d }
            }
            out.forBooks += room
            while room > 0, !queue.isEmpty {
                let part = min(queue[0].1, room)
                queue[0].1 -= part; room -= part; leftNow -= part
                if queue[0].1 <= 0.01 { out.finish[queue[0].0] = d; queue.removeFirst() }
            }
            if queue.isEmpty {
                if out.first == nil { out.first = d }
                later += room
            }
        }
        out.tours = out.first == nil ? min(max(1 - leftNow / firstTotal, 0), 0.99) : 1 + (tour > 0 ? later / tour : 0)
        return out
    }

    public static func simulate(_ f: Facts, _ scenario: Scenario) -> Result {
        let s = scenario.safe
        let guesses = f.books.contains { !$0.assumed.isEmpty } || f.reviewShare == nil
        let slow = run(f, s, slow: guesses ? 1.4 : 1.2), quick = run(f, s, slow: guesses ? 0.75 : 0.85), mid = run(f, s, slow: 1)
        let left = f.books.reduce(0.0) { $0 + $1.left } + f.backlog
        let share = 1 - Double(s.reviewShare) / 100
        return Result(books: f.books.filter { $0.left > 0 }.map { b in .init(id: b.id, title: b.title, early: quick.finish[b.id], late: slow.finish[b.id]) },
                      firstEarly: quick.first, firstLate: slow.first, toursLow: slow.tours, toursHigh: quick.tours, backlogDone: mid.backlog,
                      studyDays: mid.days, minutes: Int(mid.minutes), neededPerDay: mid.days > 0 && share > 0 ? Int((left / share / Double(mid.days)).rounded(.up)) : nil,
                      onTrack: slow.first != nil ? (f.books.contains { !$0.missing.isEmpty } ? nil : true) : quick.first == nil ? false : nil)
    }
}
