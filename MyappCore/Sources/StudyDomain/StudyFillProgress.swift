import Foundation
import SharedKernel





public struct StudyFillProgress: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case notStarted
        case inProgress(watched: Int)
        case done
    }

    public struct Chapter: Equatable, Sendable, Identifiable {
        public let id: RecordID
        public let title: String

        public let videoMinutes: Int?
        public let watchedBefore: Int

        public let appMinutes: Int

        public let left: Int?
        public let filled: PilotFillStage.Filled?




        var seenToMark: Int = 0
        public var status: Status {
            if filled != nil { return .done }
            let watched = watchedBefore + appMinutes
            return watched > 0 || left != nil && left != videoMinutes ? .inProgress(watched: watched) : .notStarted
        }

        public var looksFinished: Bool { filled == nil && left == 0 }
    }


    public struct Part: Equatable, Sendable, Identifiable {
        public let id: RecordID
        public let chapter: RecordID
        public let part: PilotFillStage.Part
        public let questions: Int?

        public let solved: Int
        public var left: Int? {
            questions.map { q in
                let (rest, overflow) = q.subtractingReportingOverflow(solved)
                return overflow ? 0 : max(0, rest)
            }
        }
    }

    public struct Book: Equatable, Sendable, Identifiable {
        public let id: RecordID
        public let kind: PilotFillStage.BookKind
        public let chapters: [Chapter]
        public let parts: [Part]

        public let videoMinutes: Int?

        public let watched: Int
        public let appMinutes: Int


        public let left: Int?
        public let leftIsApproximate: Bool
        public let isDone: Bool

        public let byChapter: Bool


        public let finish: LocalDay?

        var unchapteredMinutes: Int = 0

        var bookWatchedBefore: Int = 0

        public var videoCount: Int? = nil
        public var watchedVideoCount: Int? = nil

        public var watchedVideoToday: Int? = nil

        public var completedOn: LocalDay? = nil
        public var videoCountRemaining: Int? {
            guard let videoCount, let watchedVideoCount else { return nil }
            return max(0, videoCount - watchedVideoCount)
        }


        public var countFinishedWithoutTime: Bool {
            left == nil && videoCountRemaining == 0 && chapters.allSatisfy { ($0.left ?? 0) == 0 }
        }

        public var filledChapters: Int { chapters.filter { $0.filled != nil }.count }


        public var looksFinished: Bool { !isDone && (left == 0 || countFinishedWithoutTime) }

        public var questionTotal: Int? {
            let known = parts.compactMap(\.questions)
            return known.isEmpty ? nil : known.reduce(0, StudyFillProgress.adding)
        }
        public var solved: Int { parts.reduce(0) { StudyFillProgress.adding($0, $1.solved) } }



        public var questionTotalIsPartial: Bool {
            parts.contains { $0.questions == nil } || chapters.contains { c in !parts.contains { $0.chapter == c.id } }
        }


        public var questionsComplete: Bool {
            !parts.isEmpty && !questionTotalIsPartial && parts.allSatisfy { $0.left == 0 }
        }
    }


    public let books: [Book]


    public let order: [RecordID]

    public let pace: Double?


    public let totalLeft: Int?

    public let finish: LocalDay?
    public let target: LocalDay?




    public let perDayForTarget: Int?


    public var targetPassed: Bool { target.map { $0 < today } ?? false }

    public let todayMinutes: Int
    public let today: LocalDay

    public let isTracked: Bool
    public var dailyVideoCountGoal: Int? = nil
    public var targetUsesVideoCount: Bool = false
    public var maintenanceDuringFill = false
    public var expectedSubjectBooks = 0




    public struct BookTarget: Equatable, Sendable {


        public let day: LocalDay?
        public let perDay: Int?

        public var byHours = false
    }


    public var bookTargets: [RecordID: BookTarget] = [:]



    public var currentTodayMinutes: Int = 0


    public var current: RecordID? { order.first { book($0).map { !$0.isDone } ?? false } }

    public func book(_ id: RecordID) -> Book? { books.first { $0.id == id } }







    public var fillingActive: Bool {
        order.contains { book($0).map { !$0.isDone } ?? false } || filledBooks.done < expectedSubjectBooks
    }




    public func holdsReviews(of source: RecordID) -> Bool {
        fillingActive && (book(source)?.kind ?? .subject) == .subject
            && !(maintenanceDuringFill && book(source)?.isDone == true)
    }

    public var filledBooks: (done: Int, total: Int) {
        let tracked = order.compactMap(book)
        return (tracked.filter(\.isDone).count, max(tracked.count, expectedSubjectBooks))
    }





    public func orderRow(for id: RecordID) -> String? {
        let books = filledBooks
        guard books.total > 0 else { return nil }
        let count = String(books.done) + " / " + String(books.total) + " kitap doldu"
        guard let at = order.firstIndex(of: id) else { return "Bu kitap sırada değil · " + count }
        return String(at + 1) + ". sırada · " + count
    }


    public enum TargetGap: Equatable, Sendable {


        case noVideoTime([RecordID])

        case allFilled

        case nothingLeft
    }



    public var targetGap: TargetGap? {
        guard target != nil, !targetPassed, perDayForTarget == nil else { return nil }

        guard let now = current.flatMap(book) else { return .allFilled }
        return now.left == nil ? .noVideoTime([now.id]) : .nothingLeft
    }


    public static let paceWindow = 14
    public static let minimumPaceDays = 3
    public static let minimumActiveDays = 2
    public static let minimumPaceMinutes = 30



    public struct Next: Equatable, Sendable {
        public let source: RecordID
        public let chapter: RecordID?
        public let left: Int?



        public var bookLeft: Int? = nil
    }



    public static func make(_ facts: StudyBookFacts) -> StudyFillProgress {
        var result = make(catalog: facts.catalog, records: facts.records, stage: facts.fill, plan: facts.plan, today: facts.today)
        result.maintenanceDuringFill = (facts.strategy?.fillReviewPercent ?? 0) > 0
        result.expectedSubjectBooks = facts.strategy?.expectedBooks ?? 0
        return result
    }

    public static func make(catalog: StudyCatalog, records: [StudyWorkRecord], stage: PilotFillStage?,
                            plan: PilotBookPlan?, today: LocalDay) -> StudyFillProgress {

        let stage = (stage ?? PilotFillStage()).asOf(today)
        let records = records.filter { $0.day <= today }
        let parentOf = Dictionary(uniqueKeysWithValues: catalog.topics.map { ($0.id, $0.parentID) })
        func top(_ id: UUID) -> UUID {
            var current = id
            var guardCount = 0
            while let p = parentOf[current] ?? nil, guardCount < 1000 { current = p; guardCount += 1 }
            return current
        }
        func within(_ id: UUID, _ ancestor: UUID) -> Bool {
            var walk: UUID? = id
            var guardCount = 0
            while let w = walk, guardCount < 1000 {
                if w == ancestor { return true }
                walk = parentOf[w] ?? nil; guardCount += 1
            }
            return false
        }
        func videoMinutes(_ r: StudyWorkRecord) -> Double { Self.videoMinutes(r) }


        var bookApp: [UUID: Double] = [:]
        var chapterApp: [UUID: Double] = [:]
        var chapterVideo: [UUID: [(day: LocalDay, minutes: Double)]] = [:]


        var bookNoChapter: [UUID: Double] = [:]
        let topicSource = Dictionary(uniqueKeysWithValues: catalog.topics.map { ($0.id, $0.sourceID) })

        var answered: [UUID: Int] = [:]
        for r in records {
            let m = videoMinutes(r)
            if m > 0 {
                bookApp[r.sourceID.rawValue, default: 0] += m
                if let t = r.topicID?.rawValue {
                    chapterApp[top(t), default: 0] += m
                    chapterVideo[top(t), default: []].append((r.day, m))
                }
                if r.topicID.map({ topicSource[top($0.rawValue)] != r.sourceID.rawValue }) ?? true {
                    bookNoChapter[r.sourceID.rawValue, default: 0] += m
                }
            }


            if let q = r.questions, let t = r.topicID?.rawValue {
                answered[t] = adding(answered[t] ?? 0, q.total)
            }
        }
        func whole(_ m: Double) -> Int { Self.whole(m) }






        func chapterLeft(_ r: PilotFillStage.Remaining, app: Int, _ belongs: (StudyWorkRecord) -> Bool) -> Int {
            guard let day = try? r.day.value() else { return max(0, r.minutes - max(0, app - r.baseline)) }
            let since = whole(records.filter { $0.day >= day && belongs($0) }.reduce(0.0) { $0 + videoMinutes($1) })
            if let onDay = r.dayBaseline { return max(0, r.minutes - max(0, since - onDay)) }
            let before = whole(records.filter { $0.day < day && belongs($0) }.reduce(0.0) { $0 + videoMinutes($1) })
            return max(0, r.minutes - max(0, app - max(r.baseline, before)))
        }






















        func bookNoteLeft(_ r: PilotFillStage.Remaining, source: UUID, roots: Set<UUID>,
                          chapters: [Chapter], app: Int) -> Int {
            guard let day = try? r.day.value() else { return max(0, r.minutes - max(0, app - r.baseline)) }
            let mine = records.filter { $0.sourceID.rawValue == source }
            let baseline: Double
            if let onDay = r.dayBaseline {
                baseline = Double(max(0, onDay))
            } else {

                let before = mine.filter { $0.day < day }.reduce(0.0) { $0 + videoMinutes($1) }
                baseline = max(0, Double(r.baseline) - before)
            }
            struct Part { var capacity = 0.0; var ended = false; var onDay = 0.0; var counted = 0.0; var earlier = 0.0 }
            var parts: [UUID: Part] = [:]
            var pool = Part()
            var mark: [UUID: LocalDay] = [:]
            var poolChapters = 0, poolEnded = 0
            for c in chapters {
                let m = c.filled.flatMap { try? $0.day.value() }
                if let m { mark[c.id.rawValue] = m }
                if c.videoMinutes == nil, !(m.map { $0 < day } ?? false) {
                    poolChapters += 1
                    if let m, m > day { poolEnded += 1 }
                } else {
                    parts[c.id.rawValue] = Part()
                }
            }
            for rec in mine {
                let m = videoMinutes(rec)
                guard m > 0 else { continue }
                let c = rec.topicID.map { top($0.rawValue) }.flatMap { roots.contains($0) ? $0 : nil }
                let counts = rec.day >= day && (c.flatMap { mark[$0] }.map { rec.day <= $0 } ?? true)
                func add(_ p: inout Part) {
                    if rec.day < day { p.earlier += m }
                    if rec.day == day { p.onDay += m }
                    if counts { p.counted += m }
                }
                if let c, parts[c] != nil { add(&parts[c]!) } else { add(&pool) }
            }

            var known = 0.0
            for c in chapters {
                guard let length = c.videoMinutes, var p = parts[c.id.rawValue] else { continue }
                let m = mark[c.id.rawValue]
                if m.map({ $0 < day }) ?? false {
                    p.capacity = 0
                } else {
                    p.capacity = max(0, Double(max(0, length)) - Double(max(0, c.watchedBefore)) - p.earlier)
                    p.ended = m.map { $0 > day } ?? false
                }
                known += p.capacity
                parts[c.id.rawValue] = p
            }





            let surelyHeld: Double = parts.values.reduce(0.0) { (sum: Double, p: Part) -> Double in
                sum + max(0, p.capacity - p.onDay)
            }
            let poolOwnBefore: Double = min(pool.onDay, baseline)
            let poolMost: Double = max(0, Double(r.minutes) - surelyHeld) + poolOwnBefore
            pool.capacity = min(max(0, Double(r.minutes) - known) + baseline, poolMost)
            pool.ended = poolChapters > 0 && poolEnded == poolChapters
            var reach = 0.0, idle = 0.0
            for p in Array(parts.values) + [pool] {
                let m = p.ended ? p.capacity : min(p.capacity, p.counted)
                reach += m
                idle += max(0, p.onDay - m)
            }
            let cost = max(0, baseline - idle)


            return max(0, r.minutes - whole(max(0, reach - cost - 1e-6)))
        }

        var books: [Book] = []


        var doneToday: Set<UUID> = []
        for source in catalog.sources {
            let entry = stage.book(source.id)
            let kind = entry?.kind ?? .subject
            let roots = catalog.children(sourceID: source.id)
            var chapters: [Chapter] = []
            for t in roots {
                let e = stage.topic(t.id)
                let app = whole(chapterApp[t.id] ?? 0)
                let before = e?.watchedBefore ?? 0
                let total = e?.videoMinutes
                var left: Int?
                if e?.filled != nil || entry?.filled != nil { left = 0 }
                else if let r = e?.remaining {
                    left = chapterLeft(r, app: app) { $0.topicID.map { top($0.rawValue) == t.id } ?? false }
                }
                else if let total { left = max(0, total - before - app) }


                if let now = left, e?.filled == nil, entry?.filled == nil, let e,
                   let marked = Self.markedLeft(e, records: records.filter { r in r.sourceID.rawValue == source.id && r.topicID.map { top($0.rawValue) == t.id } ?? false }) {
                    left = e.remaining == nil ? marked : min(now, marked)
                }
                let filled = e?.filled ?? entry?.filled
                var seen = adding(max(0, before), app)
                if let mark = filled.flatMap({ try? $0.day.value() }) {
                    let upTo = (chapterVideo[t.id] ?? []).filter { $0.day <= mark }.reduce(0.0) { $0 + $1.minutes }
                    seen = adding(max(0, before), whole(upTo))
                }
                chapters.append(Chapter(id: RecordID(t.id), title: t.title, videoMinutes: total, watchedBefore: before,
                                        appMinutes: app, left: left, filled: filled, seenToMark: seen))
            }
            var parts: [Part] = []
            for t in roots {
                for child in catalog.children(sourceID: source.id, parentID: t.id) {
                    guard let p = stage.topic(child.id)?.part else { continue }
                    let solved = answered.filter { within($0.key, child.id) }.values.reduce(0, adding)
                    parts.append(Part(id: RecordID(child.id), chapter: RecordID(t.id), part: p,
                                      questions: stage.topic(child.id)?.questions, solved: solved))
                }
            }

            let app = whole(bookApp[source.id] ?? 0)
            let chapterBefore = chapters.reduce(0) { $0 + $1.watchedBefore }
            let watched = (entry?.watchedBefore ?? 0) + chapterBefore + app
            let byChapter = roots.contains { stage.topic($0.id) != nil && stage.topic($0.id)?.part == nil }
            let allTimed = !chapters.isEmpty && chapters.allSatisfy { $0.videoMinutes != nil }


            let knownLength = chapters.compactMap(\.videoMinutes).reduce(0, adding)
            let videoTotal: Int? = allTimed ? knownLength : entry?.videoMinutes.map { max($0, knownLength) }
            let done = entry?.filled != nil || (!chapters.isEmpty && chapters.allSatisfy { $0.filled != nil })
            let markedOn = entry?.filled.flatMap { try? $0.day.value() }
                ?? chapters.compactMap({ c in c.filled.flatMap { try? $0.day.value() } }).max()
            if done, markedOn == today { doneToday.insert(source.id) }


            let unchaptered = whole(bookNoChapter[source.id] ?? 0)

            let bookBefore = max(0, entry?.watchedBefore ?? 0)
            var left: Int?
            var approximate = false
            if done { left = 0 }
            else if let r = entry?.remaining {
                left = bookNoteLeft(r, source: source.id, roots: Set(roots.map(\.id)), chapters: chapters, app: app)

                if allTimed, roots.contains(where: { stage.topic($0.id)?.usesMarks == true }) {
                    left = min(left ?? 0, chapters.reduce(0) { adding($0, $1.left ?? 0) })
                }
            }
            else if !chapters.isEmpty && byChapter && chapters.allSatisfy({ $0.left != nil }) {
                left = max(0, chapters.reduce(0) { adding($0, $1.left ?? 0) } - unchaptered)
            } else if let total = videoTotal {
                if chapters.isEmpty || !byChapter {
                    left = max(0, total - watched)
                } else {









                    let untimed = chapters.filter { $0.videoMinutes == nil }
                    let rest = max(0, total - knownLength)
                    if !untimed.isEmpty {
                        let each = Double(rest) / Double(untimed.count)
                        var covered = Double(bookBefore)
                        var noted = 0
                        for c in untimed {
                            if c.filled != nil { covered += max(each, Double(c.seenToMark)); continue }
                            covered += Double(c.seenToMark)
                            if let l = c.left { noted = adding(noted, l) }
                        }
                        let pool = max(noted, whole(max(0, Double(rest) - covered)))
                        let knownLeft = chapters.filter { $0.videoMinutes != nil }.reduce(0) { adding($0, $1.left ?? 0) }
                        left = max(0, adding(knownLeft, pool) - unchaptered)
                        approximate = true
                    }
                }
            }
            let counts = entry?.videoCounts?.last
            let todayCount = counts.flatMap { (try? $0.day.value()) == today ? $0.watchedToday : nil }
            books.append(Book(id: RecordID(source.id), kind: kind, chapters: chapters, parts: parts,
                              videoMinutes: videoTotal, watched: watched, appMinutes: app, left: left,
                              leftIsApproximate: approximate, isDone: done, byChapter: byChapter, finish: nil,
                              unchapteredMinutes: unchaptered, bookWatchedBefore: bookBefore,
                              videoCount: counts?.total, watchedVideoCount: counts?.watched,
                              watchedVideoToday: todayCount, completedOn: done ? markedOn : nil))
        }







        let subject = Set(books.filter { $0.kind == .subject }.map(\.id.rawValue))
        func hasInfo(_ id: UUID) -> Bool {
            stage.book(id)?.hasCurrentFillInfo == true || catalog.topics.contains { $0.sourceID == id && stage.topic($0.id) != nil }
        }
        let earlier = stage.order ?? []
        var order: [UUID] = []
        for id in plan?.order ?? [] where subject.contains(id) && (hasInfo(id) || earlier.contains(id)) && !order.contains(id) {
            order.append(id)
        }
        for id in earlier where subject.contains(id) && !order.contains(id) { order.append(id) }
        for id in catalog.sources.map(\.id) where subject.contains(id) && hasInfo(id) && !order.contains(id) { order.append(id) }



        let start = (try? today.adding(days: -(paceWindow - 1))) ?? today
        let videoDays = records.filter { videoMinutes($0) > 0 }
        var pace: Double?
        if let first = videoDays.map(\.day).min() {
            let from = max(first, start)
            let days = today.days(since: from) + 1
            let inWindow = videoDays.filter { $0.day >= from }
            let minutes = inWindow.reduce(0.0) { $0 + videoMinutes($1) }
            if days >= minimumPaceDays, Set(inWindow.map(\.day)).count >= minimumActiveDays,
               minutes >= Double(minimumPaceMinutes), minutes.isFinite {
                pace = minutes / Double(days)
            }
        }


        var running: Int? = 0
        var finishes: [UUID: LocalDay] = [:]
        for id in order {
            guard let b = books.first(where: { $0.id.rawValue == id }), !b.isDone else { continue }
            if let r = running, let l = b.left { running = r + l } else { running = nil }
            if let r = running, r > 0, let pace { finishes[id] = day(after: r, pace: pace, today: today) }
        }
        books = books.map { b in
            Book(id: b.id, kind: b.kind, chapters: b.chapters, parts: b.parts, videoMinutes: b.videoMinutes,
                 watched: b.watched, appMinutes: b.appMinutes, left: b.left, leftIsApproximate: b.leftIsApproximate,
                 isDone: b.isDone, byChapter: b.byChapter, finish: finishes[b.id.rawValue],
                 unchapteredMinutes: b.unchapteredMinutes, bookWatchedBefore: b.bookWatchedBefore,
                 videoCount: b.videoCount, watchedVideoCount: b.watchedVideoCount,
                 watchedVideoToday: b.watchedVideoToday, completedOn: b.completedOn)
        }
        let ordered = order.compactMap { id in books.first { $0.id.rawValue == id } }
            + books.filter { !order.contains($0.id.rawValue) }
        let total = running

        func todayOn(_ id: UUID) -> Int {
            whole(records.filter { $0.day == today && $0.sourceID.rawValue == id }.reduce(0.0) { $0 + videoMinutes($1) })
        }
        var bookTargets: [RecordID: BookTarget] = [:]
        for b in books where b.kind == .subject {
            if let daily = stage.book(b.id.rawValue)?.dailyMinutes {
                var end: LocalDay?
                if !b.isDone, let left = b.left, left > 0 {

                    let after = max(0, left - max(0, daily - todayOn(b.id.rawValue)))
                    end = try? today.adding(days: (after + daily - 1) / daily)
                }
                bookTargets[b.id] = BookTarget(day: end, perDay: b.isDone || b.left == 0 ? nil : daily, byHours: true)
                continue
            }
            guard let day = try? stage.book(b.id.rawValue)?.target?.value() else { continue }
            var per: Int?
            if !b.isDone, day >= today, let left = b.left, left > 0 {
                let days = max(1, day.days(since: today) + 1)
                per = (left + todayOn(b.id.rawValue) + days - 1) / days
            }
            bookTargets[b.id] = BookTarget(day: day, perDay: per)
        }
        let currentID = order.first { id in books.first { $0.id.rawValue == id }.map { !$0.isDone } ?? false }
        let target = currentID.flatMap { bookTargets[RecordID($0)]?.day }

        let todayRecords = records.filter { $0.day == today }
        let todayAll = whole(todayRecords.reduce(0.0) { $0 + videoMinutes($1) })
        let open = Set(order.filter { id in books.first { $0.id.rawValue == id }.map { !$0.isDone || doneToday.contains(id) } ?? false })
        let todayOpen = whole(todayRecords.filter { open.contains($0.sourceID.rawValue) }.reduce(0.0) { $0 + videoMinutes($1) })
        _ = todayOpen
        let perDay: Int? = currentID.flatMap { bookTargets[RecordID($0)]?.perDay }
        var made = StudyFillProgress(books: ordered, order: order.map(RecordID.init), pace: pace, totalLeft: total,
                                 finish: (total ?? 0) > 0 ? pace.flatMap { day(after: total ?? 0, pace: $0, today: today) } : nil,
                                 target: target, perDayForTarget: perDay, todayMinutes: todayAll, today: today,
                                 isTracked: !stage.isEmpty, dailyVideoCountGoal: stage.dailyVideoCountGoal,
                                  targetUsesVideoCount: false)
        made.bookTargets = bookTargets
        made.currentTodayMinutes = currentID.map(todayOn) ?? 0
        return made
    }



    static func chapter(of id: UUID, in catalog: StudyCatalog) -> UUID {
        let parentOf = Dictionary(uniqueKeysWithValues: catalog.topics.map { ($0.id, $0.parentID) })
        var at = id, steps = 0
        while let up = parentOf[at] ?? nil, steps < 1000 { at = up; steps += 1 }
        return at
    }

    static func videoMinutes(_ r: StudyWorkRecord) -> Double {
        let s = r.secondsByPhase[.video] ?? 0
        return s.isFinite && s > 0 ? s / 60 : 0
    }


    static func whole(_ m: Double) -> Int {
        m.isFinite ? Int(min(m, Double(PilotFillStage.minutesLimit * 10)).rounded()) : 0
    }





    static func videoMinutes(on day: LocalDay, source: UUID, chapter: UUID?, catalog: StudyCatalog,
                             records: [StudyWorkRecord]) -> Int {
        let parentOf = Dictionary(uniqueKeysWithValues: catalog.topics.map { ($0.id, $0.parentID) })
        func within(_ id: UUID, _ ancestor: UUID) -> Bool {
            var walk: UUID? = id
            var guardCount = 0
            while let w = walk, guardCount < 1000 {
                if w == ancestor { return true }
                walk = parentOf[w] ?? nil; guardCount += 1
            }
            return false
        }
        let mine = records.filter { r in
            guard r.day == day else { return false }
            guard let chapter else { return r.sourceID.rawValue == source }
            return r.topicID.map { within($0.rawValue, chapter) } ?? false
        }
        return whole(mine.reduce(0.0) { $0 + videoMinutes($1) })
    }



    static func adding(_ a: Int, _ b: Int) -> Int {
        let (sum, overflow) = a.addingReportingOverflow(b)
        return overflow ? (b > 0 ? Int.max : Int.min) : sum
    }

    static func day(after minutes: Int, pace: Double, today: LocalDay) -> LocalDay? {
        guard pace > 0 else { return nil }
        let days = (Double(minutes) / pace).rounded(.up)
        guard days.isFinite, days < 36_500 else { return nil }
        return try? today.adding(days: Int(days))
    }







    public func next(limit: Int = 5) -> [Next] {
        guard isTracked else { return [] }
        var result: [Next] = []
        for id in order {
            guard let b = book(id), !b.isDone, b.left != 0, !b.countFinishedWithoutTime else { continue }
            if b.byChapter {

                let bookLeft = b.leftIsApproximate ? nil : b.left
                for c in b.chapters where c.filled == nil && c.left != 0 {
                    result.append(Next(source: b.id, chapter: c.id, left: c.left, bookLeft: bookLeft))
                    if result.count >= limit { return result }
                }
            } else {
                result.append(Next(source: b.id, chapter: nil, left: b.left))
                if result.count >= limit { return result }
            }
        }
        return result
    }



    public func filledChapters(_ source: RecordID) -> (tracked: Bool, filled: Set<RecordID>, open: Set<RecordID>) {
        guard isTracked, let b = book(source), b.kind == .subject else { return (false, [], []) }
        if b.isDone { return (true, Set(b.chapters.map(\.id)), []) }
        let tracked = b.byChapter || b.watched > 0 || b.left != nil
        return (tracked, Set(b.chapters.filter { $0.filled != nil }.map(\.id)),
                Set(b.chapters.filter { $0.filled == nil }.map(\.id)))
    }
}
