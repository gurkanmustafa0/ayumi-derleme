import Foundation
import SharedKernel






















public struct StudyDayPlan: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {


        case review(number: Int, lateDays: Int)
        case newPages
        case tour(number: Int)
        case maintenance


        case wrongQuestions(count: Int, lateDays: Int)


        case video(left: Int?)

        case questions(part: PilotFillStage.Part, count: Int)


        public var phase: PilotStudyPhase {
            switch self {
            case .review: return .review


            case .newPages: return .bookFilling
            case .tour: return .firstLearning
            case .maintenance: return .activeRecall
            case .wrongQuestions: return .errorAnalysis
            case .video: return .video
            case .questions: return .questions
            }
        }

        public var isReview: Bool { if case .review = self { return true }; return false }

        public var startsTimer: Bool { if case .wrongQuestions = self { return false }; return true }
    }

    public struct Item: Equatable, Sendable, Identifiable {
        public let id: String
        public let kind: Kind
        public let minutes: Int
        public let source: RecordID?
        public let topic: RecordID?
        public let pages: PageSpan?

        public let entry: StudyReviewEntry?

        public let entries: [StudyReviewEntry]

        public let lastStudied: LocalDay?
    }

    public struct Settings: Equatable, Sendable {

        public let reviewMinutes: Int
        public let blockPages: Int
        public let blockMinutes: Int

        public let wrongMinutes: Int
        public let useMeasuredPace: Bool

        public let questionSeconds: Int
        public init(reviewMinutes: Int = 20, blockPages: Int = 20, blockMinutes: Int = 60, wrongMinutes: Int = 3,
                    useMeasuredPace: Bool = false, questionSeconds: Int = 90) {
            self.reviewMinutes = min(max(1, reviewMinutes), 1440)
            self.blockPages = min(max(1, blockPages), 10_000)
            self.blockMinutes = min(max(1, blockMinutes), 1440)
            self.wrongMinutes = min(max(1, wrongMinutes), 120)
            self.useMeasuredPace = useMeasuredPace
            self.questionSeconds = min(max(10, questionSeconds), 3600)
        }
    }


    public let items: [Item]

    public let later: [Item]

    public let capacity: Int
    public let mainBook: RecordID?

    public let mainIsGuess: Bool

    public let mainBookEnds: Bool




    public var needsQuestionCounts: Bool = false


    public var fillingActive: Bool = false


    public var heldReviews: Int = 0

    public var videoCountPlan: StudyFillVideoCountPlan? = nil
    public var tour: StudyTourProgress? = nil
    public var waitingForBooks = 0
    public var tourScopeIncomplete = false
    public var plannedMinutes: Int { items.reduce(0) { $0 &+ $1.minutes } }

    public var laterReviews: Int { later.filter { $0.kind.isReview }.count }

    public var videoMinutes: Int { items.filter { if case .video = $0.kind { return true }; return false }.reduce(0) { $0 &+ $1.minutes } }


    public static let minimumNewMinutes = 10
    public static let maximumDayMinutes = 1440

    public static let visibleLimit = 5


    public func visible(limit: Int = StudyDayPlan.visibleLimit) -> (shown: [Item], more: Int) {
        let n = max(0, limit)
        return (Array(items.prefix(n)), max(0, items.count - n))
    }


    public static func reviewMinutes(pages: Int) -> Int {
        let p = min(max(0, pages), 1_000)
        return min(30, max(10, (p * 5 + 1) / 2))
    }



    static func isHeldWhileFilling(_ e: StudyReviewEntry, facts: StudyBookFacts,
                                   progress: StudyFillProgress) -> Bool {
        guard progress.fillingActive else { return false }
        if case .wrongQuestion = e.subject { return false }
        guard let book = facts.source(of: e.subject) else { return false }
        return progress.holdsReviews(of: book)
    }







    public static func todayCapacity(dayMinutes: Int?, studied: Int?, cardMinutes: Int = 0) -> Int? {
        guard let dayMinutes else { return nil }
        if dayMinutes <= 0 { return 0 }
        guard let studied else { return nil }
        let (afterStudy, o1) = dayMinutes.subtractingReportingOverflow(max(0, studied))
        let (left, o2) = afterStudy.subtractingReportingOverflow(max(0, cardMinutes))
        return o1 || o2 ? 0 : max(0, left)
    }


    public static func make(_ facts: StudyBookFacts, shelf: StudyBookShelf, capacity: Int,
                            settings: Settings = Settings()) -> StudyDayPlan {
        let catalog = facts.catalog
        let total = min(max(0, capacity), maximumDayMinutes)
        let strategy = facts.strategy
        let todayRecords = facts.records.filter { $0.day == facts.today }
        func phaseMinutes(_ phases: Set<StudyPhase>) -> Int {
            let seconds = todayRecords.reduce(0.0) { sum, r in
                sum + r.secondsByPhase.filter { phases.contains($0.key) }.values.reduce(0, +)
            }
            return Int(min(Double(maximumDayMinutes), max(0, seconds / 60)).rounded(.up))
        }
        let todayMeasured = phaseMinutes(Set(StudyPhase.allCases))
        let wrongChecks = facts.completed.filter {
            if case .wrongQuestion = $0.subject { return $0.evidence.day == facts.today }
            return false
        }.count
        let estimatedWrong = min(maximumDayMinutes, wrongChecks * settings.wrongMinutes)


        let todayReview = phaseMinutes([.review, .activeRecall]) + max(estimatedWrong, phaseMinutes([.errorAnalysis]))
        let todayQuestions = phaseMinutes([.questions])


        func remainingShare(_ percentage: Int, already: Int) -> Int {
            min(total, max(0, min(maximumDayMinutes, total + todayMeasured) * percentage / 100 - already))
        }

        func pageCount(_ subject: ReviewSubject) -> Int? {
            switch subject {
            case let .pages(_, span): return span.count
            case .topic(let id):
                guard let t = catalog.topics.first(where: { $0.id == id.rawValue }),
                      let f = t.firstPage, let l = t.lastPage, f <= l else { return nil }
                return l - f + 1
            case .source, .wrongQuestion: return nil
            }
        }
        func reviewItem(_ e: StudyReviewEntry) -> Item {
            var pages: PageSpan?
            if case let .pages(_, span) = e.subject { pages = span }
            let defaultMinutes = pageCount(e.subject).map(reviewMinutes(pages:)) ?? settings.reviewMinutes
            let measured = strategy.flatMap { _ in facts.source(of: e.subject) }.flatMap { source in
                StudyRoadmap.pace(facts.records.filter { $0.sourceID == source && facts.today.days(since: $0.day) < 14 },
                                  phases: [.review, .activeRecall])
            }
            let minutes: Int
            if let measured, let pages = pageCount(e.subject), measured.isFinite, measured > 0 {
                minutes = Int(min(120, max(5, ceil(Double(pages) * measured))))
            } else { minutes = defaultMinutes }
            return Item(id: "r:" + e.id.rawValue.uuidString,
                        kind: .review(number: facts.timesReviewed(e.subject) + 1, lateDays: max(0, facts.today.days(since: e.dueDay))),
                        minutes: minutes, source: facts.source(of: e.subject), topic: facts.topic(of: e.subject), pages: pages,
                        entry: e, entries: [e], lastStudied: facts.lastStudied(e.subject))
        }
        func isWrong(_ e: StudyReviewEntry) -> Bool { if case .wrongQuestion = e.subject { return true }; return false }

        let fillProgress = StudyFillProgress.make(facts)
        let filling = fillProgress.fillingActive
        func held(_ e: StudyReviewEntry) -> Bool { isHeldWhileFilling(e, facts: facts, progress: fillProgress) }


        let due = facts.queue.overdue.sorted { ($0.dueDay, $0.id.rawValue.uuidString) < ($1.dueDay, $1.id.rawValue.uuidString) }
            + facts.queue.today
        let heldCount = due.filter(held).count
        var reviews = due.filter { !isWrong($0) && !held($0) }.map(reviewItem)
        if strategy != nil {


            var latest: [ReviewSubject: ReviewEvidence] = [:]
            for item in facts.completed where item.evidence.day <= facts.today {
                guard item.evidence.recall != nil else { continue }
                if let old = latest[item.subject], old.day > item.evidence.day { continue }
                latest[item.subject] = item.evidence
            }
            func score(_ item: Item) -> Int {
                guard let entry = item.entry else { return 3 }
                return latest[entry.subject]?.recall?.rawValue ?? 3
            }
            reviews = reviews.enumerated().sorted { (score($0.element), $0.offset) < (score($1.element), $1.offset) }.map(\.element)
        }


        let wrongBudget = total / 12
        var wrongOrder: [RecordID?] = []
        var wrongBy: [RecordID?: [StudyReviewEntry]] = [:]
        for e in due where isWrong(e) {
            let book = facts.source(of: e.subject)
            if wrongBy[book] == nil { wrongOrder.append(book) }
            wrongBy[book, default: []].append(e)
        }
        let legacyWrongs: [Item] = wrongOrder.map { book in
            let list = wrongBy[book] ?? []
            let late = list.map { max(0, facts.today.days(since: $0.dueDay)) }.max() ?? 0
            let minutes = min(list.count * settings.wrongMinutes, max(settings.wrongMinutes, wrongBudget))
            return Item(id: "w:" + (book?.rawValue.uuidString ?? "-"), kind: .wrongQuestions(count: list.count, lateDays: late),
                        minutes: minutes, source: book, topic: nil, pages: nil, entry: nil, entries: list, lastStudied: nil)
        }

        let wrongs: [Item] = strategy == nil ? legacyWrongs : due.filter(isWrong).map { e in
            Item(id: "w:" + e.id.rawValue.uuidString, kind: .wrongQuestions(count: 1, lateDays: max(0, facts.today.days(since: e.dueDay))),
                 minutes: settings.wrongMinutes, source: facts.source(of: e.subject), topic: nil, pages: nil,
                 entry: nil, entries: [e], lastStudied: nil)
        }
        let tour = StudyTourProgress.make(facts, shelf: shelf, fill: fillProgress)
        let order = Set(facts.plan?.order ?? [])
        let subjectBooks = shelf.books.filter {
            (fillProgress.book($0.id)?.kind ?? .subject) == .subject &&
            (order.isEmpty || order.contains($0.id.rawValue)) && !$0.isFinished
        }
        let main = strategy == nil ? shelf.main : subjectBooks.first
        let mainKind = main.flatMap { fillProgress.book($0.id)?.kind } ?? .subject
        func newItem(maxMinutes: Int, book: StudyBookShelf.Book?) -> (Item, ends: Bool)? {

            guard !filling, let main = book, let source = catalog.sources.first(where: { $0.id == main.id.rawValue }),
                  (fillProgress.book(main.id)?.kind ?? .subject) == .subject, main.nextPage != nil,
                  maxMinutes >= minimumNewMinutes else { return nil }
            let pace = settings.useMeasuredPace ? StudyMeasuredPace.make(records: facts.records, source: main.id, on: facts.today, unit: .pages) : nil
            let observed = pace.map { $0.minutesPerTen / 10 }.flatMap { $0.isFinite && (0.1...120).contains($0) ? $0 : nil }
            let size: Int
            if let observed {
                let fits = min(10_000.0, floor(Double(maxMinutes) / observed))
                guard fits >= 1 else { return nil }
                size = Int(fits)
            } else {
                size = max(1, maxMinutes * settings.blockPages / settings.blockMinutes)
            }


            let read = facts.records.filter { $0.sourceID == main.id && StudyBookShelf.countsForFirstPass($0) }.compactMap(\.pages)
            guard var span = StudyAgenda.nextBlock(spans: read, pageCount: source.pageCount, size: size)
            else { return nil }

            if source.pageCount == nil,
               let known = catalog.topics.filter({ $0.sourceID == source.id }).compactMap(\.lastPage).max(),
               span.first <= known, span.last > known, let cut = try? PageSpan(first: span.first, last: known) {
                span = cut
            }

            var minutes: Int
            if let observed {
                let estimate = ceil(Double(span.count) * observed)
                guard estimate <= Double(maxMinutes) else { return nil }
                minutes = Int(estimate)
            } else {
                minutes = (span.count * settings.blockMinutes + settings.blockPages - 1) / settings.blockPages
            }
            minutes = max(1, min(minutes, maxMinutes))
            let item = Item(id: "n:" + main.id.rawValue.uuidString + ":" + String(span.first), kind: .newPages,
                            minutes: minutes, source: main.id, topic: facts.topic(source: main.id, page: span.first),
                            pages: span, entry: nil, entries: [], lastStudied: nil)
            return (item, source.pageCount.map { span.last >= $0 } ?? false)
        }


        func questionItems(maxMinutes: Int) -> [Item] {
            guard maxMinutes >= minimumNewMinutes else { return [] }
            let book: StudyFillProgress.Book?
            if strategy != nil {
                guard !filling else { return [] }
                let primary = main?.id ?? tour?.books.first(where: { !$0.finished })?.id
                let course = primary.flatMap { id in catalog.sources.first { $0.id == id.rawValue }?.course }
                let candidates = fillProgress.books.filter { $0.kind == .questions && $0.parts.contains { ($0.left ?? 0) > 0 } }
                book = candidates.first { b in course != nil && catalog.sources.first { $0.id == b.id.rawValue }?.course == course } ?? candidates.first
            } else { book = mainKind == .questions ? main.flatMap { fillProgress.book($0.id) } : nil }
            guard let book else { return [] }
            var items: [Item] = []
            var budget = maxMinutes
            for p in book.parts {
                guard let left = p.left, left > 0, budget >= minimumNewMinutes, items.count < 2 else { continue }
                let fits = max(1, budget * 60 / settings.questionSeconds)
                let count = min(left, fits)
                let minutes = max(1, min(budget, (count * settings.questionSeconds + 59) / 60))
                items.append(Item(id: "q:" + p.id.rawValue.uuidString, kind: .questions(part: p.part, count: count),
                                  minutes: minutes, source: book.id, topic: p.id, pages: nil, entry: nil, entries: [],
                                  lastStudied: nil))
                budget -= minutes
            }
            return items
        }






        func videoItems(maxMinutes: Int, wholeDay: Bool = false) -> [Item] {
            guard fillProgress.isTracked else { return [] }
            let quota = fillProgress.perDayForTarget.map { max(minimumNewMinutes, $0) } ?? settings.blockMinutes

            let already = fillProgress.perDayForTarget != nil ? fillProgress.currentTodayMinutes : fillProgress.todayMinutes
            var budget = wholeDay ? max(0, maxMinutes) : min(maxMinutes, max(0, quota - already))
            var items: [Item] = []

            var bookLeft: [RecordID: Int] = [:]
            for n in fillProgress.next(limit: 5) {



                if n.left == 0 { continue }
                let book = n.bookLeft.map { bookLeft[n.source] ?? $0 }
                if book == 0 { continue }


                let left = [n.left, book].compactMap { $0 }.min()
                guard budget >= minimumNewMinutes || (left.map { $0 > 0 && $0 <= budget } ?? false) else { break }
                let minutes = min(budget, left ?? budget)
                guard minutes > 0 else { break }
                items.append(Item(id: "v:" + n.source.rawValue.uuidString + ":" + (n.chapter?.rawValue.uuidString ?? "-"),
                                  kind: .video(left: n.left), minutes: minutes, source: n.source, topic: n.chapter,
                                  pages: nil, entry: nil, entries: [], lastStudied: nil))
                budget -= minutes
                if let book { bookLeft[n.source] = book - minutes }
                if items.count >= 3 { break }
            }
            return items
        }




        let reviewNeed = reviews.reduce(0) { $0 + $1.minutes }
        let anyLate = reviews.contains { if case let .review(_, late) = $0.kind { return late > 0 }; return false }
        let reviewBudget = strategy.map {
            remainingShare(filling ? $0.fillReviewPercent : $0.tourReviewPercent, already: todayReview)
        } ?? (anyLate ? max(total / 2, min(reviewNeed, total - minimumNewMinutes)) : total / 3)

        var used = 0
        var takenReviews: [Item] = []
        var takenWrongs: [Item] = []
        var leftReviews: [Item] = []
        var leftWrongs: [Item] = []
        func take(_ list: [Item], budget: Int, into taken: inout [Item], left: inout [Item]) {
            var spent = 0
            for item in list {

                let withinBudget = spent + item.minutes <= budget || (strategy == nil && taken.isEmpty)
                if withinBudget, used + item.minutes <= total {
                    taken.append(item); spent += item.minutes; used += item.minutes
                } else {
                    left.append(item)
                }
            }
        }
        take(reviews, budget: reviewBudget, into: &takenReviews, left: &leftReviews)
        let wrongShare = strategy == nil ? wrongBudget : (filling ? 0 : min(wrongBudget, max(0, reviewBudget - used)))
        take(wrongs, budget: wrongShare, into: &takenWrongs, left: &leftWrongs)
        var maintenance: [Item] = []
        if filling, let strategy {



            let candidates = fillProgress.books.filter { b in
                b.kind == .subject && b.isDone && !takenReviews.contains { $0.source == b.id }
            }.compactMap { b -> (StudyFillProgress.Book, LocalDay)? in
                let last = facts.records.filter { r in
                    r.sourceID == b.id && (r.secondsByPhase.keys.contains(.review) || r.secondsByPhase.keys.contains(.activeRecall))
                }.map(\.day).max()
                guard let day = [last, b.completedOn].compactMap({ $0 }).max(),
                      facts.today.days(since: day) >= strategy.fillRecallEvery else { return nil }
                return (b, day)
            }.sorted { $0.1 < $1.1 }
            for (b, last) in candidates {
                let minutes = strategy.fillRecallMinutes
                guard minutes <= reviewBudget - used, minutes <= total - used else { break }

                let count = catalog.sources.first { $0.id == b.id.rawValue }?.pageCount
                let earlier = facts.records.filter { $0.sourceID == b.id && $0.secondsByPhase.keys.contains(.activeRecall) }.compactMap(\.pages)
                let pages = count.flatMap { n in
                    StudyAgenda.nextBlock(spans: earlier, pageCount: n, size: max(1, minutes / 2))
                        ?? StudyAgenda.nextBlock(spans: [], pageCount: n, size: max(1, minutes / 2))
                }
                let topic = pages.flatMap { facts.topic(source: b.id, page: $0.first) } ?? b.chapters.first?.id
                guard pages != nil || topic != nil else { continue }
                maintenance.append(Item(id: "m:" + b.id.rawValue.uuidString, kind: .maintenance,
                                        minutes: minutes, source: b.id, topic: topic, pages: pages,
                                        entry: nil, entries: [], lastStudied: last))
                used += minutes
            }
        }
        var videos = videoItems(maxMinutes: total - used)
        let videoShare = videos.reduce(0) { $0 + $1.minutes }
        used += videoShare
        let questionShare = strategy.map { remainingShare($0.questionPercent, already: todayQuestions) } ?? total
        let questions = questionItems(maxMinutes: min(total - used, questionShare))
        used += questions.reduce(0) { $0 + $1.minutes }
        var newItems: [(Item, ends: Bool)] = []
        if let strategy, !filling {


            if let tour, tour.ready {
                let selected = Array(tour.books.filter { !$0.finished }.prefix(strategy.booksPerDay))
                for (index, book) in selected.enumerated() {
                    let budget = (total - used) / max(1, selected.count - index)
                    guard budget >= minimumNewMinutes else { continue }
                    let recent = facts.records.filter { $0.sourceID == book.id && facts.today.days(since: $0.day) < 14 }
                    let pace = StudyRoadmap.pace(recent, phases: [.firstLearning])
                    let rate = pace.flatMap { $0.isFinite && (0.1...120).contains($0) ? $0 : nil }
                        ?? Double(settings.blockMinutes) / Double(settings.blockPages)
                    let size = Int(min(10_000, floor(Double(budget) / rate)))
                    guard size > 0, let pages = book.next(size: size) else { continue }
                    let minutes = min(budget, max(1, Int(ceil(Double(pages.count) * rate))))
                    let item = Item(id: "tour:\(tour.round):" + book.id.rawValue.uuidString + ":\(pages.first)",
                                    kind: .tour(number: tour.round), minutes: minutes, source: book.id,
                                    topic: facts.topic(source: book.id, page: pages.first), pages: pages,
                                    entry: nil, entries: [], lastStudied: nil)
                    newItems.append((item, StudyFinishEstimate.covered(book.spans + [pages], within: book.total) >= book.total))
                    used += minutes
                }
            } else if tour == nil {
                let selected = Array(subjectBooks.prefix(strategy.booksPerDay))
                for (index, book) in selected.enumerated() {
                    if let new = newItem(maxMinutes: (total - used) / max(1, selected.count - index), book: book) {
                        newItems.append(new); used += new.0.minutes
                    }
                }
            }
        } else if let new = newItem(maxMinutes: total - used, book: main) {
            newItems.append(new); used += new.0.minutes
        }


        if filling, total - used > 0 {
            videos = videoItems(maxMinutes: videoShare + total - used, wholeDay: true)
            used += videos.reduce(0) { $0 + $1.minutes } - videoShare
        }

        func fill(_ list: [Item], into taken: inout [Item]) -> [Item] {
            var still: [Item] = []
            for item in list {
                if used + item.minutes <= total { taken.append(item); used += item.minutes } else { still.append(item) }
            }
            return still
        }
        if strategy == nil {
            leftReviews = fill(leftReviews, into: &takenReviews)
            leftWrongs = fill(leftWrongs, into: &takenWrongs)
        }



        let needsCounts: Bool = {
            guard let main, mainKind == .questions, let book = fillProgress.book(main.id) else { return false }
            return (book.parts.isEmpty || book.questionTotalIsPartial) && !book.parts.contains { ($0.left ?? 0) > 0 }
        }()

        var items: [Item] = takenReviews
        items += maintenance
        items += videos
        if strategy == nil {
            items += questions
            items += newItems.map { $0.0 }
        } else {
            items += newItems.map { $0.0 }
            items += questions
        }
        items += takenWrongs
        var later: [Item] = leftReviews
        later += leftWrongs
        return StudyDayPlan(items: items,
                            later: later, capacity: total,
                            mainBook: main?.id ?? tour?.books.first(where: { !$0.finished })?.id, mainIsGuess: shelf.mainIsGuess, mainBookEnds: newItems.first?.ends ?? false,
                            needsQuestionCounts: needsCounts, fillingActive: filling, heldReviews: heldCount,
                            videoCountPlan: fillProgress.videoCountPlan, tour: tour,
                            waitingForBooks: max(0, fillProgress.expectedSubjectBooks - fillProgress.order.count),
                            tourScopeIncomplete: strategy != nil && !filling && tour == nil && subjectBooks.isEmpty && !shelf.books.isEmpty)
    }


    public static func chapterOf(_ topic: UUID, in catalog: StudyCatalog) -> UUID? {
        var current = catalog.topics.first { $0.id == topic }
        var steps = 0
        while let c = current, let p = c.parentID, steps < 1000 {
            current = catalog.topics.first { $0.id == p }; steps += 1
        }
        return current?.id
    }
}
