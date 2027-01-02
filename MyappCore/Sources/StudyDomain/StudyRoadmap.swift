import Foundation
import SharedKernel



public struct StudyRoadmap: Equatable, Sendable {
    public struct Coverage: Equatable, Sendable {
        public let done: Int
        public let total: Int
        public let known: Int
        public let unknown: Int
        public let overflow: Bool

        public var percent: Int? {
            guard !overflow, unknown == 0, total > 0 else { return nil }
            return StudyFinishEstimate(pageCount: total, pagesRead: done, pagesPerDay: nil, finishDay: nil).percent
        }
        public var remaining: Int? { !overflow && unknown == 0 && known > 0 ? total - done : nil }
    }



    public enum MemoryStatus: String, CaseIterable, Equatable, Sendable {
        case strong, medium, weak, unmeasured, unstudied
    }
    public struct Memory: Equatable, Sendable, Identifiable {
        public let id: RecordID
        public let title: String
        public let depth: Int
        public let recall: RecallRating?
        public let day: LocalDay?
        public let measuredDays: Int
        public let studied: Bool
        public let wrongNotes: Int

        public let due: Int



        public let held: Int
        public let nextReview: LocalDay?

        public var status: MemoryStatus {
            switch recall {
            case .one?, .two?: return .weak
            case .three?: return .medium
            case .four?, .five?: return .strong
            case nil: return studied ? .unmeasured : .unstudied
            }
        }
    }
    public struct Book: Equatable, Sendable, Identifiable {
        public let id: RecordID
        public let title: String
        public let course: String
        public let questionBook: Bool
        public let trackedForFill: Bool
        public let filled: Bool
        public let firstPassFinished: Bool
        public let first: Coverage?
        public let second: Coverage?
        public let questions: Coverage?

        public let bookMemory: Memory
        public let memory: [Memory]

        public var memoryCounts: [MemoryStatus: Int] { StudyRoadmap.counts(memory) }
    }

    public struct WeakTopic: Equatable, Sendable {
        public let bookTitle: String
        public let memory: Memory
    }
    public struct Forecast: Equatable, Sendable {

        public let minutes: Int?
        public let missing: [String]
    }
    public let books: [Book]

    public let memoryCounts: [MemoryStatus: Int]

    public let weakTopics: [WeakTopic]
    public let fill: Coverage
    public let first: Coverage
    public let second: Coverage
    public let questions: Coverage
    public let fillingActive: Bool




    public let secondStartsAfter: LocalDay?
    public let fillWork: Forecast
    public let firstWork: Forecast
    public let secondWork: Forecast
    public let questionWork: Forecast


    public let recentMinutesPerDay: Double?
    public let finish: LocalDay?
    public let minutesPerDayForExam: Int?
    public let extraMinutesPerDay: Int?
    public var currentTour: StudyTourProgress? = nil
    public var tourTarget: Int? = nil

    static func counts(_ rows: [Memory]) -> [MemoryStatus: Int] {
        var counts: [MemoryStatus: Int] = [:]
        for status in MemoryStatus.allCases { counts[status] = 0 }
        for row in rows { counts[row.status, default: 0] += 1 }
        return counts
    }

    private static func weakFirst(_ books: [Book]) -> [WeakTopic] {
        var weak: [WeakTopic] = []
        for book in books {
            for m in book.memory where m.status == .weak { weak.append(WeakTopic(bookTitle: book.title, memory: m)) }
        }
        return weak.sorted { (x: WeakTopic, y: WeakTopic) -> Bool in
            if (x.memory.due > 0) != (y.memory.due > 0) { return x.memory.due > 0 }
            if let a = x.memory.day, let b = y.memory.day, a != b { return a < b }
            return x.memory.id.rawValue.uuidString < y.memory.id.rawValue.uuidString
        }
    }

    private static func coverage(_ units: [(Int, Int?)]) -> Coverage {
        var d = 0, t = 0, known = 0, unknown = 0, overflow = false
        for (done, total) in units {
            guard let total, total >= 0 else { unknown += 1; continue }
            known += 1
            let (nd, od) = d.addingReportingOverflow(max(0, min(done, total)))
            let (nt, ot) = t.addingReportingOverflow(total)
            if od || ot { overflow = true; continue }
            d = nd; t = nt
        }
        return Coverage(done: d, total: t, known: known, unknown: unknown, overflow: overflow)
    }

    private static func pure(_ r: StudyWorkRecord, phases: Set<StudyPhase>) -> Bool {
        let positive = r.secondsByPhase.filter { $0.value > 0 }
        return !positive.isEmpty && positive.keys.allSatisfy(phases.contains)
    }


    static func pace(_ records: [StudyWorkRecord], phases: Set<StudyPhase>, question: Bool = false) -> Double? {
        let eligible = records.filter { r in
            pure(r, phases: phases) && (question ? r.questions != nil : r.pages != nil && r.questions == nil)
        }
        guard Set(eligible.map(\.day)).count >= 2 else { return nil }
        let units = eligible.reduce(0.0) { s, r in
            s + Double(question ? (r.questions?.total ?? 0) : (r.pages?.count ?? 0))
        }
        let seconds = eligible.reduce(0.0) { $0 + ($1.totalSeconds ?? 0) }
        guard units.isFinite, units > 0, seconds.isFinite, seconds > 0 else { return nil }
        return seconds / 60 / units
    }





    static func firstPassPace(_ records: [StudyWorkRecord], count: Int?, today: LocalDay) -> Double? {
        guard let count, count > 0 else { return nil }
        let all = records.filter(StudyBookShelf.countsForFirstPass)
        let recent = all.filter { $0.day <= today && today.days(since: $0.day) < 14 }
        var covered = all.filter { today.days(since: $0.day) >= 14 }.compactMap(\.pages)
        var seconds = 0.0, newPages = 0, activeDays = 0
        for day in Set(recent.map(\.day)).sorted() {
            let dayRecords = recent.filter { $0.day == day }
            let eligible = dayRecords.filter { r in
                pure(r, phases: [.bookFilling, .firstLearning]) && r.pages != nil && r.questions == nil
            }
            let measuredIDs = Set(eligible.map(\.id))
            covered += dayRecords.filter { !measuredIDs.contains($0.id) }.compactMap(\.pages)
            let before = StudyFinishEstimate.covered(covered, within: count)
            covered += eligible.compactMap(\.pages)
            let after = StudyFinishEstimate.covered(covered, within: count)
            if !eligible.isEmpty {
                activeDays += 1
                newPages += after - before
                seconds += eligible.reduce(0.0) { $0 + ($1.totalSeconds ?? 0) }
            }
        }
        guard activeDays >= 2, newPages > 0, seconds.isFinite, seconds > 0 else { return nil }
        return seconds / 60 / Double(newPages)
    }

    private static func estimate(_ items: [(name: String, remaining: Int?, minutesPerUnit: Double?)],
                                 empty: String = "Kapsam yok") -> Forecast {
        guard !items.isEmpty else { return Forecast(minutes: nil, missing: [empty]) }
        var sum = 0.0, missing: [String] = []
        for item in items {
            guard let left = item.remaining else { missing.append(item.name + ": kapsam eksik"); continue }
            if left == 0 { continue }
            guard let pace = item.minutesPerUnit, pace.isFinite, pace > 0 else {
                missing.append(item.name + ": ölçülen hız yetersiz"); continue
            }
            sum += Double(left) * pace
        }
        guard missing.isEmpty, sum.isFinite, sum >= 0, sum < Double(Int.max) else {
            return Forecast(minutes: nil, missing: missing.isEmpty ? ["Hesap aralığı aşıldı"] : missing)
        }
        return Forecast(minutes: Int(sum.rounded(.up)), missing: [])
    }






    private struct MemoryInputs {
        let fill: PilotFillStage?
        let reviews: [RecordID: [(subject: ReviewSubject, evidence: ReviewEvidence)]]
        let due: [RecordID: [StudyReviewEntry]]
        let upcoming: [RecordID: [StudyReviewEntry]]

        let held: Set<RecordID>
        let wrongByTopic: [RecordID: Int]
        let wrongBySource: [RecordID: Int]

        init(_ facts: StudyBookFacts, reviews completed: [(subject: ReviewSubject, evidence: ReviewEvidence)],
             progress: StudyFillProgress) {
            var topicSource: [UUID: RecordID] = [:]
            for t in facts.catalog.topics { topicSource[t.id] = RecordID(t.sourceID) }
            func source(_ subject: ReviewSubject) -> RecordID? {
                switch subject {
                case .source(let id): return id
                case .pages(let id, _): return id
                case .topic(let id): return topicSource[id.rawValue]
                case .wrongQuestion(let id): return facts.wrongSources[id]
                }
            }
            var reviews: [RecordID: [(subject: ReviewSubject, evidence: ReviewEvidence)]] = [:]
            for r in completed where r.evidence.day <= facts.today {
                if let s = source(r.subject) { reviews[s, default: []].append(r) }
            }
            var due: [RecordID: [StudyReviewEntry]] = [:], upcoming: [RecordID: [StudyReviewEntry]] = [:]
            var held: Set<RecordID> = []
            for e in facts.queue.overdue + facts.queue.today where e.dueDay <= facts.today {
                guard let s = source(e.subject) else { continue }
                due[s, default: []].append(e)
                if StudyDayPlan.isHeldWhileFilling(e, facts: facts, progress: progress) { held.insert(e.id) }
            }
            for e in facts.queue.upcoming {
                if let s = source(e.subject) { upcoming[s, default: []].append(e) }
            }
            var byTopic: [RecordID: Int] = [:], bySource: [RecordID: Int] = [:]
            for t in facts.wrongTopics.values { byTopic[t, default: 0] += 1 }
            for s in facts.wrongSources.values { bySource[s, default: 0] += 1 }
            self.fill = facts.fill?.asOf(facts.today)
            self.reviews = reviews; self.due = due; self.upcoming = upcoming; self.held = held
            self.wrongByTopic = byTopic; self.wrongBySource = bySource
        }
    }

    private static func memoryMap(_ facts: StudyBookFacts, source: StudySourceDraft,
                                  records: [StudyWorkRecord], inputs: MemoryInputs)
        -> (book: Memory, topics: [Memory]) {
        let rows = facts.catalog.outline(sourceID: source.id)
        let topics = Dictionary(rows.map { ($0.topic.id, $0.topic) }, uniquingKeysWith: { first, _ in first })
        let bookID = source.recordID
        let fill = inputs.fill
        let reviews = inputs.reviews[bookID] ?? []
        let dueEntries = inputs.due[bookID] ?? []
        let reviewEntries = dueEntries + (inputs.upcoming[bookID] ?? [])
        var ratings: [RecordID: [(LocalDay, RecallRating)]] = [:]

        func ancestor(_ a: UUID, of b: UUID) -> Bool {
            var candidate: UUID? = b
            while let id = candidate {
                if id == a { return true }
                candidate = topics[id]?.parentID
            }
            return false
        }
        func pageTopic(_ span: PageSpan) -> RecordID? {
            let overlaps = rows.filter { row in
                guard let f = row.topic.firstPage, let l = row.topic.lastPage else { return false }
                return f <= span.last && span.first <= l
            }
            let containing = overlaps.filter { row in
                guard let f = row.topic.firstPage, let l = row.topic.lastPage else { return false }
                return f <= span.first && span.last <= l
            }
            guard let depth = containing.map(\.depth).max() else { return nil }
            let deepest = containing.filter { $0.depth == depth }
            guard deepest.count == 1, let chosen = deepest.first else { return nil }
            let id = chosen.topic.id
            guard overlaps.allSatisfy({ ancestor($0.topic.id, of: id) || ancestor(id, of: $0.topic.id) }) else {
                return nil
            }
            return chosen.topic.recordID
        }
        func subjectTarget(_ subject: ReviewSubject, includeWrong: Bool) -> RecordID? {
            switch subject {
            case .source(let id): return id == bookID ? bookID : nil
            case .topic(let id): return topics[id.rawValue] != nil ? id : nil
            case let .pages(id, span): return id == bookID ? pageTopic(span) : nil
            case .wrongQuestion(let id):

                guard includeWrong, let t = facts.wrongTopics[id], topics[t.rawValue] != nil else { return nil }
                return t
            }
        }


        func touches(_ r: StudyWorkRecord, _ topic: StudyTopicDraft) -> Bool {
            if let t = r.topicID?.rawValue, ancestor(topic.id, of: t) { return true }
            guard let f = topic.firstPage, let l = topic.lastPage, let p = r.pages else { return false }
            return p.first <= l && f <= p.last
        }
        func subjectTouches(_ subject: ReviewSubject, topic: StudyTopicDraft) -> Bool {
            switch subject {
            case .source: return false
            case .topic(let id): return ancestor(topic.id, of: id.rawValue)
            case let .pages(_, span):
                guard let f = topic.firstPage, let l = topic.lastPage else { return false }
                return f <= span.last && span.first <= l
            case .wrongQuestion(let id):
                return facts.wrongTopics[id].map { ancestor(topic.id, of: $0.rawValue) } ?? false
            }
        }
        for record in records {
            guard let rating = record.recall else { continue }
            let target: RecordID?
            if let topic = record.topicID {



                if let named = topics[topic.rawValue] {
                    if let span = record.pages, let f = named.firstPage, let l = named.lastPage,
                       (span.first < f || span.last > l) {
                        target = nil
                    } else {
                        target = topic
                    }
                } else { target = nil }
            } else if let span = record.pages {
                target = pageTopic(span)
            } else {
                target = bookID
            }
            if let target { ratings[target, default: []].append((record.day, rating)) }
        }
        for review in reviews {


            if let rating = review.evidence.recall, let target = subjectTarget(review.subject, includeWrong: false) {
                ratings[target, default: []].append((review.evidence.day, rating))
            }
        }



        func reviewTarget(_ entry: StudyReviewEntry) -> RecordID {
            subjectTarget(entry.subject, includeWrong: true) ?? bookID
        }
        let dueByTarget = Dictionary(grouping: dueEntries, by: reviewTarget)
        let nextByTarget = Dictionary(grouping: reviewEntries, by: reviewTarget)

        func makeMemory(id: RecordID, title: String, depth: Int, studied: Bool, wrongNotes: Int) -> Memory {
            let scores = ratings[id] ?? []
            let latest = scores.max {
                if $0.0 == $1.0 { return $0.1.rawValue > $1.1.rawValue }
                return $0.0 < $1.0
            }



            let entries = dueByTarget[id] ?? []
            let held = entries.filter { inputs.held.contains($0.id) }.count
            let next = nextByTarget[id]?.map(\.dueDay).min()
            return Memory(id: id, title: title, depth: depth, recall: latest?.1, day: latest?.0,
                          measuredDays: Set(scores.map { $0.0 }).count,
                          studied: studied || latest != nil, wrongNotes: wrongNotes,
                          due: entries.count - held, held: held, nextReview: next)
        }

        let bookMark = fill?.book(source.id)
        let wholeFilled = bookMark?.filled != nil
        let bookPrior = (bookMark?.watchedBefore ?? 0) > 0
        let markedDay: LocalDay? = (try? facts.plan?.finishedDay(source.id)?.value()) ?? nil
        let bookReadMarked = markedDay.map { $0 <= facts.today } ?? false
        let chapterEvidence = rows.contains { row in
            let mark = fill?.topic(row.topic.id)
            return mark?.filled != nil || (mark?.watchedBefore ?? 0) > 0
        }
        let bookWrongs = inputs.wrongBySource[bookID] ?? 0
        let book = makeMemory(id: bookID, title: "Kitap düzeyi", depth: 0,
                              studied: !records.isEmpty || !reviews.isEmpty || wholeFilled || bookPrior ||
                                  bookReadMarked || chapterEvidence || bookWrongs > 0,
                              wrongNotes: bookWrongs)
        let memory = rows.map { row -> Memory in
            let topic = row.topic
            let id = topic.recordID
            let wrongs = inputs.wrongByTopic[id] ?? 0



            let filled = wholeFilled || rows.contains { other in
                ancestor(other.topic.id, of: topic.id) && fill?.topic(other.topic.id)?.filled != nil
            }
            let prior = (fill?.topic(topic.id)?.watchedBefore ?? 0) > 0
            let studied = filled || bookReadMarked || prior || wrongs > 0 ||
                records.contains { touches($0, topic) } ||
                reviews.contains { subjectTouches($0.subject, topic: topic) }
            return makeMemory(id: id, title: topic.title, depth: row.depth, studied: studied, wrongNotes: wrongs)
        }
        return (book, memory)
    }

    public static func make(_ facts: StudyBookFacts, exam: LocalDay? = nil) -> StudyRoadmap {
        let progress = StudyFillProgress.make(facts)
        let currentTour = StudyTourProgress.make(facts, shelf: StudyBookShelf.make(facts), fill: progress)
        let catalog = facts.catalog
        let byID = Dictionary(uniqueKeysWithValues: catalog.sources.map { (RecordID($0.id), $0) })
        let orderedIDs = (facts.plan?.order ?? []).map(RecordID.init)
        var ids = orderedIDs + catalog.sources.map(\.recordID).filter { !orderedIDs.contains($0) }
        ids = ids.filter { byID[$0] != nil }
        let subjects = ids.filter { progress.book($0)?.kind != .questions }
        let questionIDs = ids.filter { progress.book($0)?.kind == .questions }



        let tracked = Set(progress.order)
        let today = facts.today
        func inWindow(_ day: LocalDay) -> Bool { day <= today && today.days(since: day) < 14 }
        let firstRecords = facts.records.filter(StudyBookShelf.countsForFirstPass)
        let firstPct = StudyBookShelf.firstPassPercent(facts)
        let fillOver = !progress.fillingActive
        let allRead = !subjects.isEmpty && subjects.allSatisfy { firstPct[$0.rawValue] == 100 }
        var firstEnd: LocalDay?
        if fillOver && allRead {


            var days: [LocalDay] = []
            let fillAsOf = facts.fill?.asOf(facts.today)
            for id in subjects {
                let source = byID[id]!
                let manual = (try? facts.plan?.finishedDay(id.rawValue)?.value()) ?? nil
                if let manual, manual <= facts.today { days.append(manual) }
                else if let count = source.pageCount,
                        let covered = StudyBookShelf.coveredDay(firstRecords.filter { $0.sourceID == id }, count: count) {
                    days.append(covered)
                }
                guard tracked.contains(id) else { continue }
                if let mark = fillAsOf?.book(id.rawValue)?.filled, let day = try? mark.day.value() {
                    days.append(day)
                } else if let book = progress.book(id) {
                    days += book.chapters.compactMap { c in c.filled.flatMap { try? $0.day.value() } }
                }
            }
            firstEnd = days.max()
        }
        if facts.strategy != nil { firstEnd = currentTour.flatMap { try? $0.startsOn.adding(days: -1) } }
        let secondRecords = facts.records.filter { r in
            guard let firstEnd, r.day > firstEnd else { return false }
            let phases: Set<StudyPhase> = facts.strategy == nil ? [.review, .activeRecall] : [.firstLearning]
            return pure(r, phases: phases) && r.questions == nil
        }
        let reviews = facts.completed.filter { $0.evidence.day <= facts.today }
        let memoryInputs = MemoryInputs(facts, reviews: reviews, progress: progress)
        var books: [Book] = []
        var fillUnits: [(Int, Int?)] = [], readUnits: [(Int, Int?)] = [], secondUnits: [(Int, Int?)] = [], questionUnits: [(Int, Int?)] = []
        var fillItems: [(String, Int?, Double?)] = [], readItems: [(String, Int?, Double?)] = []
        var secondItems: [(String, Int?, Double?)] = [], questionItems: [(String, Int?, Double?)] = []
        for id in ids {
            guard let s = byID[id], let b = progress.book(id) else { continue }
            let mine = facts.records.filter { $0.sourceID == id }
            let recent = mine.filter { inWindow($0.day) }
            let question = b.kind == .questions
            var f: Coverage?, second: Coverage?, q: Coverage?
            if question {
                var units = b.parts.map { (min($0.solved, $0.questions ?? 0), $0.questions) }
                for chapter in b.chapters {
                    for kind in PilotFillStage.Part.allCases where !b.parts.contains(where: { $0.chapter == chapter.id && $0.part == kind }) {
                        units.append((0, nil))
                    }
                }
                if units.isEmpty { units.append((0, nil)) }
                q = coverage(units); questionUnits += units
                questionItems.append((s.title, q?.remaining, pace(recent, phases: [.questions], question: true)))
            } else {
                if tracked.contains(id) {
                    fillUnits.append((b.isDone ? 1 : 0, 1))
                    let left: Int? = b.isDone ? 0 : (!b.leftIsApproximate && (b.left ?? 0) > 0 ? b.left : nil)
                    fillItems.append((s.title, left, 1))
                }
                let done = firstPct[s.id] == 100
                let count = s.pageCount
                let read = done ? (count ?? 0) : StudyFinishEstimate.covered(firstRecords.filter { $0.sourceID == id }.compactMap(\.pages), within: count ?? Int.max)
                f = coverage([(read, count)]); readUnits.append((read, count))
                readItems.append((s.title, done ? 0 : f?.remaining, firstPassPace(mine, count: count, today: facts.today)))
                var reviewedSpans = secondRecords.filter { $0.sourceID == id }.compactMap(\.pages)


                if facts.strategy == nil, let firstEnd {
                    for review in reviews where review.evidence.day > firstEnd {
                        if case let .pages(source, span) = review.subject, source == id { reviewedSpans.append(span) }
                    }
                }
                let tourBook = currentTour?.books.first { $0.id == id }
                let reviewed = facts.strategy == nil ? StudyFinishEstimate.covered(reviewedSpans, within: count ?? Int.max) : (tourBook?.covered ?? 0)
                if facts.strategy == nil || currentTour == nil || tourBook != nil {
                    second = coverage([(reviewed, count)]); secondUnits.append((reviewed, count))
                    secondItems.append((s.title, second?.remaining,
                                        pace(secondRecords.filter { $0.sourceID == id && inWindow($0.day) },
                                             phases: facts.strategy == nil ? [.review, .activeRecall] : [.firstLearning])))
                }
            }
            let map = memoryMap(facts, source: s, records: mine, inputs: memoryInputs)
            books.append(Book(id: id, title: s.title, course: s.course, questionBook: question,
                              trackedForFill: tracked.contains(id), filled: b.isDone,
                              firstPassFinished: !question && firstPct[s.id] == 100,
                              first: f, second: second, questions: q, bookMemory: map.book, memory: map.topics))
        }
        if let strategy = facts.strategy {
            let missing = max(0, strategy.expectedBooks - tracked.count)
            if missing > 0 {
                fillUnits += Array(repeating: (0, Optional(1)), count: missing)
                fillItems.append(("\(missing) henüz eklenmemiş konu kitabı", nil, nil))
            }
        }
        let fills = estimate(fillItems, empty: "Doldurmada izlenen kitap yok")
        let reads = estimate(readItems)
        let seconds = estimate(secondItems)
        let qs = estimate(questionItems, empty: "Soru kitabı yok")
        let recent = facts.records.filter { inWindow($0.day) }
            .filter { pure($0, phases: [.video]) || pure($0, phases: [.bookFilling, .firstLearning]) ||
                pure($0, phases: [.review, .activeRecall]) || pure($0, phases: [.questions]) }
        let total = recent.reduce(0.0) { $0 + ($1.totalSeconds ?? 0) }
        let rate = Set(recent.map(\.day)).count >= 2 && total.isFinite && total > 0 ? total / 60 / 14 : nil


        var workloads = [reads, seconds]
        if !fillItems.isEmpty { workloads.append(fills) }
        if !questionIDs.isEmpty { workloads.append(qs) }
        let sum = workloads.compactMap(\.minutes).reduce(0.0) { $0 + Double($1) }
        let complete = !subjects.isEmpty && workloads.allSatisfy { $0.minutes != nil }
        var finish: LocalDay?, required: Int?, extra: Int?


        if facts.strategy == nil, complete, sum.isFinite, sum < Double(Int.max) {
            if sum == 0 { finish = facts.today }
            else if let rate, rate > 0 {
                let days = ceil(sum / rate)
                if days.isFinite, days > 0, days < 36_500 { finish = try? facts.today.adding(days: Int(days) - 1) }
            }
            if let exam, exam >= facts.today {
                let needed = ceil(sum / Double(max(1, exam.days(since: facts.today) + 1)))
                if needed < Double(Int.max) {
                    required = Int(needed)
                    if let rate, rate < Double(Int.max) {
                        extra = max(0, Int(ceil(needed - rate)))
                    }
                }
            }
        }
        return StudyRoadmap(books: books, memoryCounts: counts(books.flatMap(\.memory)), weakTopics: weakFirst(books),
                            fill: coverage(fillUnits), first: coverage(readUnits),
                            second: coverage(secondUnits), questions: coverage(questionUnits),
                            fillingActive: progress.fillingActive, secondStartsAfter: firstEnd,
                            fillWork: fills, firstWork: reads, secondWork: seconds, questionWork: qs,
                            recentMinutesPerDay: rate, finish: finish, minutesPerDayForExam: required, extraMinutesPerDay: extra,
                            currentTour: currentTour, tourTarget: facts.strategy?.targetTours)
    }
}
