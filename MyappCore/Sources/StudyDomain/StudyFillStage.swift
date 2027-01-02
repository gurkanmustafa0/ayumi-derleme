import Foundation
import SharedKernel








public struct PilotFillStage: Codable, Equatable, Sendable {
    public enum BookKind: String, Codable, CaseIterable, Sendable {

        case subject

        case questions
    }


    public enum Part: String, Codable, CaseIterable, Sendable {

        case mustKnow

        case mustSolve

        public var title: String { self == .mustKnow ? "Bilmeden Olmaz" : "Çözmeden Olmaz" }
    }


    public struct Video: Codable, Equatable, Sendable, Identifiable {
        public let id: UUID
        public let title: String?
        public let minutes: Int

        public var watched: Watched?
        public init(id: UUID = UUID(), title: String? = nil, minutes: Int, watched: Watched? = nil) {
            let t = title?.trimmingCharacters(in: .whitespacesAndNewlines)
            self.id = id; self.title = (t?.isEmpty ?? true) ? nil : t; self.minutes = minutes; self.watched = watched
        }


        public struct Watched: Codable, Equatable, Sendable {
            public let day: PilotStudyDay

            public let seen: Int
        }
    }




    public struct Remaining: Codable, Equatable, Sendable {
        public let minutes: Int
        public let baseline: Int
        public let day: PilotStudyDay






        public let dayBaseline: Int?
        public init(minutes: Int, baseline: Int, day: PilotStudyDay, dayBaseline: Int? = nil) {
            self.minutes = minutes; self.baseline = baseline; self.day = day; self.dayBaseline = dayBaseline
        }
    }





    public struct Filled: Codable, Equatable, Sendable {
        public let day: PilotStudyDay
        public let beforeApp: Bool
        public let byBook: Bool?
        public init(day: PilotStudyDay, beforeApp: Bool, byBook: Bool = false) {
            self.day = day; self.beforeApp = beforeApp; self.byBook = byBook ? true : nil
        }
        public var isByBook: Bool { byBook == true }




        public static func explicit(_ current: Filled?, day: PilotStudyDay, beforeApp: Bool) -> Filled {
            guard let current else { return Filled(day: day, beforeApp: beforeApp) }
            return current.isByBook ? Filled(day: current.day, beforeApp: current.beforeApp) : current
        }
    }



    public struct Topic: Codable, Equatable, Sendable {
        public let topic: UUID

        public var videos: [Video]

        public var watchedBefore: Int?
        public var remaining: Remaining?
        public var filled: Filled?

        public internal(set) var marks: Marks?

        public var part: Part?

        public var questions: Int?

        public init(topic: UUID, videos: [Video] = [], watchedBefore: Int? = nil, remaining: Remaining? = nil,
                    filled: Filled? = nil, part: Part? = nil, questions: Int? = nil) {
            self.topic = topic; self.videos = videos; self.watchedBefore = watchedBefore; self.remaining = remaining
            self.filled = filled; self.part = part; self.questions = questions
        }

        public var videoMinutes: Int? { videos.isEmpty ? nil : videos.reduce(0) { $0 + $1.minutes } }
        var isEmpty: Bool {
            videos.isEmpty && watchedBefore == nil && remaining == nil && filled == nil && part == nil && questions == nil && marks == nil
        }

        private enum CodingKeys: String, CodingKey { case topic, videos, watchedBefore, remaining, filled, part, questions, marks }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            topic = try c.decode(UUID.self, forKey: .topic)
            videos = try c.decodeIfPresent([Video].self, forKey: .videos) ?? []
            watchedBefore = try c.decodeIfPresent(Int.self, forKey: .watchedBefore)
            remaining = try c.decodeIfPresent(Remaining.self, forKey: .remaining)
            filled = try c.decodeIfPresent(Filled.self, forKey: .filled)
            part = try c.decodeIfPresent(Part.self, forKey: .part)
            questions = try c.decodeIfPresent(Int.self, forKey: .questions)
            marks = try c.decodeIfPresent(Marks.self, forKey: .marks)
        }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(topic, forKey: .topic)
            if !videos.isEmpty { try c.encode(videos, forKey: .videos) }
            try c.encodeIfPresent(watchedBefore, forKey: .watchedBefore)
            try c.encodeIfPresent(remaining, forKey: .remaining)
            try c.encodeIfPresent(filled, forKey: .filled)
            try c.encodeIfPresent(part, forKey: .part)
            try c.encodeIfPresent(questions, forKey: .questions)
            try c.encodeIfPresent(marks, forKey: .marks)
        }
    }




    public struct VideoCountDay: Codable, Equatable, Sendable {
        public let day: PilotStudyDay
        public let total: Int?
        public let watched: Int?
        public let watchedToday: Int?
        public init(day: PilotStudyDay, total: Int?, watched: Int?, watchedToday: Int? = nil) {
            self.day = day; self.total = total; self.watched = watched; self.watchedToday = watchedToday
        }
    }


    public struct Book: Codable, Equatable, Sendable {
        public let source: UUID

        public var kind: BookKind?

        public var videoMinutes: Int?
        public var watchedBefore: Int?
        public var remaining: Remaining?

        public var videoCounts: [VideoCountDay]?

        public var filled: Filled?



        public var target: PilotStudyDay?



        public internal(set) var dailyMinutes: Int?
        static let dailyRange = 30...960

        public init(source: UUID, kind: BookKind? = nil, videoMinutes: Int? = nil, watchedBefore: Int? = nil,
                    remaining: Remaining? = nil, filled: Filled? = nil, videoCounts: [VideoCountDay]? = nil) {
            self.source = source; self.kind = kind; self.videoMinutes = videoMinutes
            self.watchedBefore = watchedBefore; self.remaining = remaining; self.filled = filled
            self.videoCounts = videoCounts
        }
        public var isQuestionBook: Bool { kind == .questions }
        var isEmpty: Bool { kind == nil && videoMinutes == nil && watchedBefore == nil && remaining == nil && filled == nil && videoCounts == nil && target == nil && dailyMinutes == nil }


        var hasCurrentFillInfo: Bool {
            guard let counts = videoCounts else { return true }
            return kind != nil || videoMinutes != nil || watchedBefore != nil || remaining != nil || filled != nil || target != nil || dailyMinutes != nil
                || counts.last.map { $0.total != nil || $0.watched != nil } == true
        }
    }

    public private(set) var books: [Book]
    public private(set) var topics: [Topic]

    public private(set) var order: [UUID]?

    public private(set) var target: PilotStudyDay?

    public private(set) var targetUsesVideoCount: Bool?

    public private(set) var dailyVideoCountGoal: Int?

    public init(books: [Book] = [], topics: [Topic] = [], order: [UUID]? = nil, target: PilotStudyDay? = nil,
                targetUsesVideoCount: Bool? = nil, dailyVideoCountGoal: Int? = nil) {
        self.books = books; self.topics = topics; self.order = order; self.target = target
        self.targetUsesVideoCount = targetUsesVideoCount; self.dailyVideoCountGoal = dailyVideoCountGoal
    }

    public var isEmpty: Bool { books.isEmpty && topics.isEmpty && order == nil && target == nil && dailyVideoCountGoal == nil && targetUsesVideoCount == nil }
    public var usesVideoCounts: Bool { books.contains { $0.videoCounts != nil } || dailyVideoCountGoal != nil || targetUsesVideoCount != nil }




    public static let videoLimit = 1440
    public static let minutesLimit = 100_000
    public static let videosPerTopic = 60
    public static let questionLimit = 100_000
    public static let titleLimit = 80
    public static let videoCountLimit = 100_000
    public static let videoCountHistoryLimit = 5_000

    public enum Problem: Error, Equatable, Sendable {
        case unknownBook(UUID), unknownTopic(UUID), repeated(UUID), invalidValue, invalidDay


        case notAChapter(UUID)
    }


    public func validate(against catalog: StudyCatalog) throws {
        let sources = Set(catalog.sources.map(\.id))
        let known = Set(catalog.topics.map(\.id))
        func minutes(_ m: Int?, max: Int = PilotFillStage.minutesLimit) throws {
            if let m, m < 0 || m > max { throw Problem.invalidValue }
        }
        func remaining(_ r: Remaining?) throws {
            guard let r else { return }
            try minutes(r.minutes); try minutes(r.baseline); try minutes(r.dayBaseline)
            guard (try? r.day.value()) != nil else { throw Problem.invalidDay }
        }
        func filled(_ f: Filled?) throws {
            if let f, (try? f.day.value()) == nil { throw Problem.invalidDay }
        }
        var seen = Set<UUID>()
        for b in books {
            guard sources.contains(b.source) else { throw Problem.unknownBook(b.source) }
            guard seen.insert(b.source).inserted else { throw Problem.repeated(b.source) }
            try minutes(b.videoMinutes); try minutes(b.watchedBefore); try remaining(b.remaining); try filled(b.filled)
            if let t = b.target, (try? t.value()) == nil { throw Problem.invalidDay }
            if let m = b.dailyMinutes, !Book.dailyRange.contains(m) || b.target != nil { throw Problem.invalidValue }
            if let counts = b.videoCounts {
                guard !counts.isEmpty, counts.count <= Self.videoCountHistoryLimit else { throw Problem.invalidValue }
                var previous: LocalDay?
                for c in counts {
                    guard let day = try? c.day.value(), previous.map({ $0 < day }) ?? true else { throw Problem.invalidDay }
                    if let total = c.total, !(1...Self.videoCountLimit).contains(total) { throw Problem.invalidValue }
                    if let watched = c.watched, !(0...(c.total ?? Self.videoCountLimit)).contains(watched) { throw Problem.invalidValue }
                    if let today = c.watchedToday {
                        guard let watched = c.watched, (0...watched).contains(today) else { throw Problem.invalidValue }
                    }
                    previous = day
                }
            }
        }
        seen = []
        var videoIDs = Set<UUID>()
        for t in topics {
            guard known.contains(t.topic) else { throw Problem.unknownTopic(t.topic) }
            guard seen.insert(t.topic).inserted else { throw Problem.repeated(t.topic) }
            guard t.videos.count <= Self.videosPerTopic else { throw Problem.invalidValue }
            for v in t.videos {
                guard videoIDs.insert(v.id).inserted else { throw Problem.repeated(v.id) }
                guard v.minutes > 0, v.minutes <= Self.videoLimit, (v.title?.count ?? 0) <= Self.titleLimit else {
                    throw Problem.invalidValue
                }
                if let w = v.watched {
                    guard (try? w.day.value()) != nil, let m = t.marks, (0...m.records.count).contains(w.seen) else { throw Problem.invalidValue }
                }
            }
            if let m = t.marks {
                guard Set(m.records).count == m.records.count else { throw Problem.invalidValue }
                for g in m.gone {
                    try minutes(g.minutes)
                    guard (try? g.mark.day.value()) != nil, (0...m.records.count).contains(g.mark.seen) else { throw Problem.invalidValue }
                }
            }
            try minutes(t.watchedBefore); try remaining(t.remaining); try filled(t.filled)
            if let q = t.questions, q < 0 || q > Self.questionLimit { throw Problem.invalidValue }
        }
        if let order {
            var o = Set<UUID>()
            for id in order {
                guard sources.contains(id) else { throw Problem.unknownBook(id) }
                guard o.insert(id).inserted else { throw Problem.repeated(id) }
            }
        }
        if let target, (try? target.value()) == nil { throw Problem.invalidDay }
        if let goal = dailyVideoCountGoal, !(1...Self.videoCountLimit).contains(goal) { throw Problem.invalidValue }
        if let countMode = targetUsesVideoCount, !countMode || target == nil { throw Problem.invalidValue }
    }






    public func validateNewEntries(against catalog: StudyCatalog, previous: PilotFillStage?) throws {
        let parentOf = Dictionary(uniqueKeysWithValues: catalog.topics.map { ($0.id, $0.parentID) })
        for t in topics {
            guard (parentOf[t.topic] ?? nil) != nil else { continue }
            let old = previous?.topic(t.topic)
            func kept<T: Equatable>(_ new: T?, _ was: T?) -> Bool { new == nil || new == was }
            guard t.videos.isEmpty || t.videos == old?.videos,
                  kept(t.watchedBefore, old?.watchedBefore), kept(t.remaining, old?.remaining),
                  kept(t.filled, old?.filled) else { throw Problem.notAChapter(t.topic) }
        }
    }




    func asOf(_ day: LocalDay) -> PilotFillStage {
        func keep(_ d: PilotStudyDay) -> Bool { (try? d.value()).map { $0 <= day } ?? true }
        var next = self
        next.books = books.compactMap { old in
            var b = old
            if let counts = b.videoCounts {
                let visible = counts.filter { keep($0.day) }
                b.videoCounts = visible.isEmpty ? nil : visible
            }
            if let f = b.filled, !keep(f.day) { b.filled = nil }
            if let r = b.remaining, !keep(r.day) { b.remaining = nil }

            if old.videoCounts != nil, b.isEmpty { return nil }
            return b
        }
        next.topics = topics.map { t in
            var t = t
            if let f = t.filled, !keep(f.day) { t.filled = nil }
            if let r = t.remaining, !keep(r.day) { t.remaining = nil }



            for i in t.videos.indices {
                if let w = t.videos[i].watched, !keep(w.day) { t.videos[i].watched = nil }
            }
            return t
        }
        return next
    }



    public func book(_ source: UUID) -> Book? { books.first { $0.source == source } }
    public func topic(_ id: UUID) -> Topic? { topics.first { $0.topic == id } }
    public func kind(_ source: UUID) -> BookKind { book(source)?.kind ?? .subject }




    public func updatingBook(_ source: UUID, _ edit: (inout Book) -> Void) -> PilotFillStage {
        var next = self
        var b = book(source) ?? Book(source: source)
        edit(&b)
        next.books.removeAll { $0.source == source }
        if !b.isEmpty { next.books.append(b) }
        return next
    }


    public func updatingTopic(_ id: UUID, _ edit: (inout Topic) -> Void) -> PilotFillStage {
        var next = self
        var t = topic(id) ?? Topic(topic: id)
        edit(&t)
        if let i = next.topics.firstIndex(where: { $0.topic == id }) {
            if t.isEmpty { next.topics.remove(at: i) } else { next.topics[i] = t }
        } else if !t.isEmpty {
            next.topics.append(t)
        }
        return next
    }

    public func settingOrder(_ order: [UUID]?) -> PilotFillStage {
        var next = self; next.order = order; return next
    }

    public func settingTarget(_ day: LocalDay?) -> PilotFillStage {
        var next = self; next.target = day.map(PilotStudyDay.init); next.targetUsesVideoCount = nil; return next
    }

    public func settingVideoCountTarget(_ day: LocalDay) -> PilotFillStage {
        var next = self; next.target = PilotStudyDay(day); next.targetUsesVideoCount = true; return next
    }

    public func settingDailyVideoCountGoal(_ count: Int?) -> PilotFillStage {
        var next = self; next.dailyVideoCountGoal = count; return next
    }
}



extension PilotStudyWorkspace {

    public func fillProgress(on day: LocalDay) throws -> StudyFillProgress {
        var progress = StudyFillProgress.make(catalog: journal.catalog, records: try journal.projection().records, stage: fillStage,
                                               plan: bookPlan, today: day)
        if let strategy = studyStrategy, strategy.enabled, let start = try? strategy.activatedOn.value(), start <= day {
            progress.maintenanceDuringFill = strategy.effective(on: day).fillReviewPercent > 0
            progress.expectedSubjectBooks = strategy.expectedBooks
        }
        return progress
    }







    public func fillingPhase(for source: RecordID, on day: LocalDay) -> PilotStudyPhase? {
        guard let progress = try? fillProgress(on: day), progress.order.contains(source),
              let book = progress.book(source), book.kind != .questions, !book.isDone else { return nil }
        return .video
    }


    public mutating func editFill(_ edit: (PilotFillStage) -> PilotFillStage) throws {
        try setFillStage(edit(fillStage ?? PilotFillStage()))
    }




    public mutating func setVideoCounts(source: UUID, total: Int?, watched: Int?, watchedToday: Int?, on day: LocalDay) throws {
        let stage = fillStage ?? PilotFillStage()
        guard journal.catalog.sources.contains(where: { $0.id == source }),
              stage.kind(source) == .subject else { throw PilotFillStage.Problem.invalidValue }
        var counts = stage.book(source)?.videoCounts ?? []
        if let last = counts.last {
            let lastDay = try last.day.value()
            guard day >= lastDay else { throw PilotFillStage.Problem.invalidDay }
            if day == lastDay { counts.removeLast() }
        }
        if total != nil || watched != nil || watchedToday != nil || !counts.isEmpty {
            counts.append(.init(day: PilotStudyDay(day), total: total, watched: watched, watchedToday: watchedToday))
        }
        try editFill { $0.updatingBook(source) { $0.videoCounts = counts.isEmpty ? nil : counts } }
    }



    public mutating func setBookTarget(_ day: LocalDay?, source: UUID) throws {
        guard journal.catalog.sources.contains(where: { $0.id == source }), !isQuestionBook(source) else {
            throw PilotFillStage.Problem.invalidValue
        }
        try editFill { $0.updatingBook(source) { $0.target = day.map(PilotStudyDay.init); $0.dailyMinutes = nil } }
    }



    public mutating func setBookDaily(_ minutes: Int?, source: UUID) throws {
        guard journal.catalog.sources.contains(where: { $0.id == source }), !isQuestionBook(source) else {
            throw PilotFillStage.Problem.invalidValue
        }
        try editFill { $0.updatingBook(source) { $0.dailyMinutes = minutes; $0.target = nil } }
    }



    public mutating func switchBookTarget(source: UUID, on day: LocalDay) throws {
        let now = try fillProgress(on: day).bookTargets[RecordID(source)]
        if now?.byHours == true {
            try setBookTarget(now?.day ?? day.adding(days: 30), source: source)
        } else {
            let range = PilotFillStage.Book.dailyRange
            let half = ((now?.perDay ?? 120) + 29) / 30 * 30
            try setBookDaily(min(max(half, range.lowerBound), range.upperBound), source: source)
        }
    }



    public mutating func setRemaining(_ minutes: Int?, source: UUID, chapter: UUID?, on day: LocalDay) throws {
        let progress = try fillProgress(on: day)
        let book = progress.book(RecordID(source))
        let app = chapter.map { c in book?.chapters.first { $0.id.rawValue == c }?.appMinutes ?? 0 } ?? (book?.appMinutes ?? 0)
        let onDay = StudyFillProgress.videoMinutes(on: day, source: source, chapter: chapter, catalog: journal.catalog,
                                                   records: try journal.projection().records)
        let value = minutes.map { PilotFillStage.Remaining(minutes: $0, baseline: app, day: PilotStudyDay(day), dayBaseline: onDay) }
        try editFill { stage in
            if let chapter { return stage.updatingTopic(chapter) { $0.remaining = value } }
            return stage.updatingBook(source) { $0.remaining = value }
        }
    }





    public mutating func setChapterFilled(_ filled: Bool, chapter: UUID, beforeApp: Bool, on day: LocalDay) throws {
        let catalog = journal.catalog
        let source = catalog.topics.first { $0.id == chapter }?.sourceID
        try editFill { stage in
            if !filled, let source, let mark = stage.book(source)?.filled,
               catalog.children(sourceID: source).contains(where: { $0.id == chapter }) {
                var next = stage.updatingBook(source) { $0.filled = nil }
                for c in catalog.children(sourceID: source) {
                    next = next.updatingTopic(c.id) { t in
                        if c.id == chapter { t.filled = nil; return }
                        let f = t.filled ?? mark
                        t.filled = .init(day: f.day, beforeApp: f.beforeApp)
                    }
                }
                return next
            }
            return stage.updatingTopic(chapter) { t in
                t.filled = filled ? .explicit(t.filled, day: PilotStudyDay(day), beforeApp: beforeApp) : nil
            }
        }
    }





    public mutating func setBookFilled(_ filled: Bool, source: UUID, beforeApp: Bool, on day: LocalDay) throws {
        let chapters = journal.catalog.children(sourceID: source).map(\.id)
        try editFill { stage in
            var next = stage.updatingBook(source) { b in
                b.filled = filled ? (b.filled ?? .init(day: PilotStudyDay(day), beforeApp: beforeApp)) : nil
            }
            for c in chapters {
                next = next.updatingTopic(c) { t in
                    if filled { t.filled = t.filled ?? .init(day: PilotStudyDay(day), beforeApp: beforeApp, byBook: true) }
                    else if t.filled?.isByBook == true { t.filled = nil }
                }
            }
            return next
        }
    }
}
