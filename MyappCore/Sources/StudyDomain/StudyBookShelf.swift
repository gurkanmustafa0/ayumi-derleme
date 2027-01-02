import Foundation
import SharedKernel




public struct StudyBookFacts: Sendable {
    public let catalog: StudyCatalog
    public let records: [StudyWorkRecord]
    public let queue: ReviewQueueSnapshot
    public let completed: [(subject: ReviewSubject, evidence: ReviewEvidence)]
    public let plan: PilotBookPlan?

    public let fill: PilotFillStage?
    public let wrongSources: [RecordID: RecordID]
    public let wrongTopics: [RecordID: RecordID]
    public let today: LocalDay
    public let strategy: StudyStrategy?

    public init(catalog: StudyCatalog, records: [StudyWorkRecord], queue: ReviewQueueSnapshot,
                completed: [(subject: ReviewSubject, evidence: ReviewEvidence)] = [], plan: PilotBookPlan? = nil,
                wrongSources: [RecordID: RecordID] = [:], wrongTopics: [RecordID: RecordID] = [:], today: LocalDay,
                fill: PilotFillStage? = nil, strategy: StudyStrategy? = nil) {
        self.catalog = catalog
        self.records = records.filter { $0.day <= today }
        self.queue = queue
        self.completed = completed
        self.plan = plan
        self.fill = fill
        if let strategy, strategy.enabled, let activated = try? strategy.activatedOn.value(), activated <= today {
            self.strategy = strategy.effective(on: today)
        } else { self.strategy = nil }
        self.wrongSources = wrongSources
        self.wrongTopics = wrongTopics
        self.today = today
    }


    public static func read(_ workspace: PilotStudyWorkspace, on day: LocalDay) throws -> StudyBookFacts {
        let projection = try workspace.journal.projection()
        let notebook = try workspace.notebook()
        var completed: [(subject: ReviewSubject, evidence: ReviewEvidence)] = []
        for c in notebook.completed {
            completed.append((try c.approval.subject.value(), try c.evidence.value()))
        }
        var sources: [RecordID: RecordID] = [:]
        var topics: [RecordID: RecordID] = [:]
        for w in notebook.wrongNotes {
            sources[RecordID(w.id)] = RecordID(w.sourceID)
            if let t = w.topicID { topics[RecordID(w.id)] = RecordID(t) }
        }
        return StudyBookFacts(catalog: workspace.journal.catalog, records: projection.records,
                              queue: try notebook.queue(on: day), completed: completed, plan: workspace.bookPlan,
                              wrongSources: sources, wrongTopics: topics, today: day, fill: workspace.fillStage, strategy: workspace.studyStrategy)
    }



    public func source(of subject: ReviewSubject) -> RecordID? {
        switch subject {
        case .source(let id): return id
        case .pages(let id, _): return id
        case .topic(let id): return catalog.topics.first { $0.id == id.rawValue }.map { RecordID($0.sourceID) }
        case .wrongQuestion(let id): return wrongSources[id]
        }
    }


    public func topic(source: RecordID, page: Int) -> RecordID? {
        var best: (id: UUID, depth: Int)?
        for row in catalog.outline(sourceID: source.rawValue) {
            guard let f = row.topic.firstPage, let l = row.topic.lastPage, f <= page, page <= l else { continue }
            if best == nil || row.depth > best!.depth { best = (row.topic.id, row.depth) }
        }
        return best.map { RecordID($0.id) }
    }


    public func topic(of subject: ReviewSubject) -> RecordID? {
        switch subject {
        case .topic(let id): return id
        case let .pages(source, span): return topic(source: source, page: span.first)
        case .wrongQuestion(let id): return wrongTopics[id]
        case .source: return nil
        }
    }


    public func timesReviewed(_ subject: ReviewSubject) -> Int {
        completed.filter { $0.subject == subject }.count
    }



    public func lastStudied(_ subject: ReviewSubject) -> LocalDay? {
        guard let source = source(of: subject) else { return nil }
        return records.filter { r in
            guard r.sourceID == source else { return false }
            switch subject {
            case .source: return true
            case let .pages(_, span): return r.pages.map { $0.first <= span.last && span.first <= $0.last } ?? false
            case .topic(let id): return touches(r, topic: id)
            case .wrongQuestion: return false
            }
        }.map(\.day).max()
    }



    public func touches(_ record: StudyWorkRecord, topic: RecordID) -> Bool {
        guard let t = catalog.topics.first(where: { $0.id == topic.rawValue }), record.sourceID.rawValue == t.sourceID else {
            return false
        }
        var walk = record.topicID?.rawValue
        while let id = walk {
            if id == t.id { return true }
            walk = catalog.topics.first { $0.id == id }?.parentID
        }
        if let f = t.firstPage, let l = t.lastPage, let p = record.pages { return p.first <= l && f <= p.last }
        return false
    }
}



public struct StudyBookShelf: Equatable, Sendable {
    public enum Role: Equatable, Sendable {

        case main

        case queued(after: RecordID)

        case finished(markedOn: LocalDay?)

        case unplanned
    }


    public enum Place: Equatable, Sendable {
        case start(page: Int)
        case continueAt(page: Int)


        case noPageLeft
        case firstPassDone
        case waiting(after: RecordID)
        case notStarted
    }

    public enum Next: Equatable, Sendable {
        case overdueReview(StudyReviewEntry, days: Int)
        case reviewToday(StudyReviewEntry)
        case start(page: Int)
        case continueAt(page: Int)
        case noPageLeft
        case nextReview(LocalDay)
        case firstPassDone
        case waiting(after: RecordID)
        case notStarted
    }

    public struct Book: Equatable, Sendable, Identifiable {
        public let id: RecordID
        public let role: Role
        public let pageCount: Int?
        public let pagesRead: Int

        public let percent: Int?
        public let nextPage: Int?
        public let firstDay: LocalDay?
        public let lastDay: LocalDay?
        public let minutes: Int


        public let overdue: [StudyReviewEntry]
        public let dueToday: [StudyReviewEntry]
        public let upcoming: [StudyReviewEntry]

        public let wrongQuestionsDue: Int
        public let place: Place


        public let finishedOn: LocalDay?

        public let estimatedFinish: LocalDay?

        public var isFinished: Bool { if case .finished = role { return true }; return false }



        public var next: Next {
            if let first = overdue.first, let days = lateDays { return .overdueReview(first, days: days) }
            if let first = dueToday.first { return .reviewToday(first) }
            switch place {
            case .start(let page): return .start(page: page)
            case .continueAt(let page): return .continueAt(page: page)
            case .noPageLeft: return .noPageLeft
            case .firstPassDone: return upcoming.first.map { .nextReview($0.dueDay) } ?? .firstPassDone
            case .waiting(let after): return .waiting(after: after)
            case .notStarted: return .notStarted
            }
        }


        let lateDays: Int?
    }

    public let books: [Book]
    public var main: Book? { books.first { $0.role == .main } }



    public let planIsSet: Bool
    public var mainIsGuess: Bool { !planIsSet && main != nil }

    public static func make(_ facts: StudyBookFacts) -> StudyBookShelf {
        let catalog = facts.catalog
        let sources = catalog.sources.map { RecordID($0.id) }
        let known = Set(sources)
        let plan = facts.plan
        let order = (plan?.order ?? []).map { RecordID($0) }.filter { known.contains($0) }






        let firstPass = facts.records.filter(countsForFirstPass)


        var read: [RecordID: Int] = [:]
        var done = Set<RecordID>()
        for s in catalog.sources {
            let id = RecordID(s.id)
            let spans = firstPass.filter { $0.sourceID == id }.compactMap(\.pages)
            let n = StudyFinishEstimate.covered(spans, within: s.pageCount ?? Int.max)
            read[id] = n
            if plan?.finishedDay(s.id) != nil { done.insert(id) }
            if let count = s.pageCount, count > 0, n >= count { done.insert(id) }
        }
        func markedDay(_ id: RecordID) -> LocalDay? { (try? plan?.finishedDay(id.rawValue)?.value()) ?? nil }


        var roles: [RecordID: Role] = [:]
        var previous: RecordID?
        for id in order {
            if done.contains(id) {
                roles[id] = .finished(markedOn: markedDay(id))
            } else if let p = previous {
                roles[id] = .queued(after: p); previous = id
            } else {
                roles[id] = .main; previous = id
            }
        }
        if order.isEmpty {


            let fresh = firstPass.filter { r in
                guard let p = r.pages else { return false }
                let before = firstPass.filter { $0.sourceID == r.sourceID && $0.day < r.day }.compactMap(\.pages)
                return StudyFinishEstimate.covered(before + [p], within: Int.max) > StudyFinishEstimate.covered(before, within: Int.max)
            }
            if case .book(let guess) = StudyAgenda.book(records: fresh, on: facts.today, selected: nil, known: known),
               !done.contains(guess) {
                roles[guess] = .main
            }
        }
        for id in sources where roles[id] == nil {
            roles[id] = done.contains(id) ? .finished(markedOn: markedDay(id)) : .unplanned
        }


        func isWrong(_ e: StudyReviewEntry) -> Bool { if case .wrongQuestion = e.subject { return true }; return false }
        func mine(_ entries: [StudyReviewEntry], _ id: RecordID) -> [StudyReviewEntry] {
            entries.filter { facts.source(of: $0.subject) == id && !isWrong($0) }
        }

        var books: [Book] = []
        let sequence = order + (order.isEmpty ? sources.filter { roles[$0] == .main } : [])
        let rest = sources.filter { !sequence.contains($0) }
        for id in sequence + rest {
            guard let s = catalog.sources.first(where: { $0.id == id.rawValue }), let role = roles[id] else { continue }
            let recs = facts.records.filter { $0.sourceID == id }
            let pagesRead = read[id] ?? 0
            var percent: Int?
            if let count = s.pageCount, count > 0 {
                percent = StudyFinishEstimate(pageCount: count, pagesRead: min(pagesRead, count), pagesPerDay: nil, finishDay: nil).percent
            }
            let nextPage = StudyAgenda.nextBlock(after: firstPass, source: id, pageCount: s.pageCount, size: 1)?.first
            let overdue = mine(facts.queue.overdue, id).sorted { $0.dueDay < $1.dueDay }
            let today = mine(facts.queue.today, id)
            let upcoming = mine(facts.queue.upcoming, id).sorted { $0.dueDay < $1.dueDay }
            let wrongs = (facts.queue.overdue + facts.queue.today).filter { isWrong($0) && facts.source(of: $0.subject) == id }
            let seconds = recs.compactMap(\.totalSeconds).reduce(0, +)

            let place: Place
            var finishedOn: LocalDay?
            var estimate: LocalDay?
            switch role {
            case .finished(let marked):
                place = .firstPassDone
                finishedOn = marked ?? s.pageCount.flatMap { coveredDay(recs.filter(countsForFirstPass), count: $0) }
            case .main:
                if let p = nextPage { place = pagesRead == 0 && recs.isEmpty ? .start(page: p) : .continueAt(page: p) }
                else { place = .noPageLeft }
            case .queued(let after):
                place = .waiting(after: after)
            case .unplanned:
                if recs.isEmpty { place = .notStarted }
                else { place = nextPage.map { .continueAt(page: $0) } ?? .noPageLeft }
            }
            if !done.contains(id), let count = s.pageCount {
                estimate = StudyFinishEstimate.make(records: firstPass, source: id, pageCount: count, today: facts.today)?.finishDay
            }
            books.append(Book(id: id, role: role, pageCount: s.pageCount, pagesRead: pagesRead, percent: percent,
                              nextPage: nextPage, firstDay: recs.map(\.day).min(), lastDay: recs.map(\.day).max(),
                              minutes: seconds.isFinite ? Int(seconds / 60) : 0,
                              overdue: overdue, dueToday: today, upcoming: upcoming, wrongQuestionsDue: wrongs.count,
                              place: place, finishedOn: finishedOn, estimatedFinish: estimate,
                              lateDays: overdue.first.map { max(1, facts.today.days(since: $0.dueDay)) }))
        }
        return StudyBookShelf(books: books, planIsSet: !order.isEmpty)
    }


    static func coveredDay(_ records: [StudyWorkRecord], count: Int) -> LocalDay? {
        guard count > 0 else { return nil }
        var spans: [PageSpan] = []
        for day in Set(records.map(\.day)).sorted() {
            spans += records.filter { $0.day == day }.compactMap(\.pages)
            if StudyFinishEstimate.covered(spans, within: count) >= count { return day }
        }
        return nil
    }
}



public struct StudyBookHistory: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public let day: LocalDay
        public let minutes: Int
        public let pages: [PageSpan]
        public let topics: [RecordID]
        public let questions: QuestionResult?
        public let reviewsDone: Int
    }

    public struct Topic: Equatable, Sendable {
        public let id: RecordID
        public let title: String
        public let depth: Int

        public let days: Int
        public let lastDay: LocalDay?

        public let lastRecall: RecallRating?
        public let nextReview: LocalDay?
    }

    public let days: [Day]
    public let topics: [Topic]

    public static func make(_ facts: StudyBookFacts, source: RecordID) -> StudyBookHistory {
        let recs = facts.records.filter { $0.sourceID == source }
        let reviews = facts.completed.filter { facts.source(of: $0.subject) == source }

        var days: [Day] = []
        let byDay = Dictionary(grouping: recs, by: \.day)
        let reviewDays = Dictionary(grouping: reviews, by: { $0.evidence.day })
        for day in Set(byDay.keys).union(reviewDays.keys).sorted(by: >) {
            let list = byDay[day] ?? []
            let seconds = list.compactMap(\.totalSeconds).reduce(0, +)
            var c = 0, i = 0, b = 0
            for q in list.compactMap(\.questions) { c &+= q.correct; i &+= q.incorrect; b &+= q.blank }
            var topics: [RecordID] = []
            for t in list.compactMap(\.topicID) where !topics.contains(t) { topics.append(t) }
            days.append(Day(day: day, minutes: seconds.isFinite ? Int(seconds / 60) : 0,
                            pages: list.compactMap(\.pages).sorted { ($0.first, $0.last) < ($1.first, $1.last) },
                            topics: topics, questions: try? QuestionResult(correct: c, incorrect: i, blank: b),
                            reviewsDone: reviewDays[day]?.count ?? 0))
        }

        let open = facts.queue.overdue + facts.queue.today + facts.queue.upcoming
        var topics: [Topic] = []
        for row in facts.catalog.outline(sourceID: source.rawValue) {
            let id = RecordID(row.topic.id)
            let touching = recs.filter { facts.touches($0, topic: id) }
            func about(_ subject: ReviewSubject) -> Bool {
                switch subject {
                case .topic(let t): return t == id
                case let .pages(s, span):
                    guard s == source, let f = row.topic.firstPage, let l = row.topic.lastPage else { return false }
                    return span.first <= l && f <= span.last
                case .wrongQuestion(let w): return facts.wrongTopics[w] == id
                case .source: return false
                }
            }
            var ratings: [(LocalDay, RecallRating)] = touching.compactMap { r in r.recall.map { (r.day, $0) } }
            ratings += reviews.filter { about($0.subject) }.compactMap { c in c.evidence.recall.map { (c.evidence.day, $0) } }
            let last = ratings.max { $0.0 < $1.0 }?.1
            topics.append(Topic(id: id, title: row.topic.title, depth: row.depth, days: Set(touching.map(\.day)).count,
                                lastDay: touching.map(\.day).max(), lastRecall: last,
                                nextReview: open.filter { about($0.subject) }.map(\.dueDay).min()))
        }
        return StudyBookHistory(days: days, topics: topics)
    }
}

extension StudyBookShelf {








    public static func firstPassPercent(_ facts: StudyBookFacts) -> [UUID: Int] {
        var map: [UUID: Int] = [:]
        for s in facts.catalog.sources {
            let markedDay = (try? facts.plan?.finishedDay(s.id)?.value()) ?? nil
            if let markedDay, markedDay <= facts.today {
                map[s.id] = 100
                continue
            }
            guard let count = s.pageCount, count > 0 else { continue }
            let spans = facts.records.filter { $0.sourceID == RecordID(s.id) && countsForFirstPass($0) }.compactMap(\.pages)
            let read = StudyFinishEstimate.covered(spans, within: count)
            let p = StudyFinishEstimate(pageCount: count, pagesRead: min(read, count), pagesPerDay: nil, finishDay: nil).percent
            map[s.id] = min(max(p, 0), 100)
        }
        return map
    }













    public static func countsForFirstPass(_ record: StudyWorkRecord) -> Bool {
        let timed = record.secondsByPhase.filter { $0.value > 0 }
        let phases = timed.isEmpty ? Set(record.secondsByPhase.keys) : Set(timed.keys)
        if phases.isEmpty { return true }
        return phases.contains { [.bookFilling, .firstLearning].contains($0) }
    }
}
