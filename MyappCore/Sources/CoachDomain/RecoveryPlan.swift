import Foundation
import SharedKernel





public struct RecoveryPlan: Equatable, Sendable {
    public struct Job: Equatable, Sendable, Identifiable {
        public let id: UUID
        public let title: String
        public let minutes: Int
        public init(id: UUID, title: String, minutes: Int) { self.id = id; self.title = title; self.minutes = max(0, minutes) }
    }


    public struct Day: Equatable, Sendable {
        public let day: LocalDay

        public let room: Int

        public let due: Int

        public let planned: Int
        public let away: Bool
        public init(day: LocalDay, room: Int, due: Int = 0, planned: Int = 0, away: Bool = false) {
            self.day = day; self.room = max(0, room); self.due = max(0, due); self.planned = max(0, planned); self.away = away
        }
    }

    public struct Input: Equatable, Sendable {

        public var missed: Int

        public var reviews: [Job]

        public var cards: Int
        public var book: String?

        public var normal: Int
        public var isGuess: Bool

        public var jobs: [Job]
        public var days: [Day]

        public var gentle = false
        public init(missed: Int, reviews: [Job], cards: Int = 0, book: String?, normal: Int, isGuess: Bool, jobs: [Job] = [], days: [Day]) {
            self.missed = missed; self.reviews = reviews; self.cards = max(0, cards); self.book = book
            self.normal = max(0, normal); self.isGuess = isGuess; self.jobs = jobs; self.days = days
        }
    }

    public struct Line: Equatable, Sendable, Identifiable {
        public let day: LocalDay

        public let reviews: [Job]
        public let reviewMinutes: Int
        public let bookMinutes: Int
        public let jobs: [Job]
        public let away: Bool
        public var id: String { day.description }
        public var studyMinutes: Int { reviewMinutes + bookMinutes }
    }


    public let made: LocalDay
    public let missed: Int
    public let book: String?
    public let isGuess: Bool
    public let lines: [Line]

    public let normalFrom: LocalDay?

    public let left: Int
    public let reviewCount: Int


    public static let threshold = 3

    static let ramp = [50, 75], gentleRamp = [30, 50, 70]
    static let jobsPerDay = 2



    public static func roomToday(nowMinute: Int) -> Int { max(0, 1470 - nowMinute) / 2 / 5 * 5 }




    public static func make(_ input: Input) -> RecoveryPlan? {
        guard input.normal > 0, input.missed > 0 || !input.reviews.isEmpty, input.book != nil || !input.reviews.isEmpty || input.cards > 0 || !input.jobs.isEmpty, let first = input.days.first else { return nil }
        var waiting = input.reviews, cards = input.cards, jobs = input.jobs, lines: [Line] = [], step = 0
        let ramp = input.gentle ? gentleRamp : ramp
        var normalFrom: LocalDay?
        for d in input.days {
            if waiting.isEmpty, cards == 0, jobs.isEmpty, step >= ramp.count { normalFrom = d.day; break }

            guard d.away || d.room >= 20 else { continue }
            guard !d.away else {
                lines.append(Line(day: d.day, reviews: [], reviewMinutes: 0, bookMinutes: 0, jobs: [], away: true))
                continue
            }
            let share = step < ramp.count ? ramp[step] : 100
            step += 1

            let total = min(max(input.normal * share / 100 / 5 * 5, 20), d.room)
            let own = max(total - d.planned, 0)
            let half = input.book == nil ? own : own / 2
            var used = min(d.due, half)
            let some = min(cards, max(half - used, 0))
            cards -= some
            used += some
            var taken: [Job] = []
            while let next = waiting.first, used + next.minutes <= half || (taken.isEmpty && used + next.minutes <= own) {
                taken.append(next)
                used += next.minutes
                waiting.removeFirst()
            }
            var today = Array(jobs.prefix(jobsPerDay))

            if d.day == first.day {
                var room = d.room - total
                today = Array(today.prefix { room -= max($0.minutes, 5); return room >= 0 })
            }
            jobs.removeFirst(today.count)
            lines.append(Line(day: d.day, reviews: taken, reviewMinutes: used, bookMinutes: input.book == nil ? 0 : own - used, jobs: today, away: false))
        }
        guard lines.contains(where: { !$0.away && ($0.studyMinutes >= 5 || !$0.jobs.isEmpty) }) else { return nil }
        return RecoveryPlan(made: first.day, missed: input.missed, book: input.book, isGuess: input.isGuess, lines: lines, normalFrom: normalFrom,
                            left: waiting.count, reviewCount: input.reviews.count)
    }


    public var coachLine: String {
        var out = "Aksama: \(missed) gündür düzenli TUS çalışması yok; \(reviewCount) gecikmiş tekrar. Uygulama toparlanma planı hazırladı (Koç ekranının üstünde; \"Günlere yaz\" ile uygulanır):"
        for l in lines.prefix(5) {
            out += " " + TodayText.dayName(l.day) + " "
            out += l.away ? "tatil;" : "kitap \(l.bookMinutes) dk, tekrar \(l.reviewMinutes) dk;"
        }
        if let normalFrom { out += " normal düzen " + TodayText.dayName(normalFrom) + "." }
        return out + " Suçlama; bu plana göre konuş. Gecikmiş tekrarı silme, yapılmış sayma."
    }


    static func work(_ line: Line, book: String?) -> [AheadPlan.Item] {
        var out: [AheadPlan.Item] = []
        if line.reviewMinutes >= 5 {
            out.append(.init(kind: .tus, title: line.reviews.isEmpty ? "Tekrarlar" : "Tekrarlar (\(line.reviews.count) gecikmiş)", minutes: line.reviewMinutes))
        }
        if let book, line.bookMinutes >= 5 { out.append(.init(kind: .tus, title: String(book.prefix(60)), minutes: line.bookMinutes)) }
        return out + jobs(line)
    }



    static func jobs(_ line: Line) -> [AheadPlan.Item] {
        var out: [AheadPlan.Item] = []
        for j in line.jobs {
            let title = String(j.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(DayIntent.titleLimit)), minutes = max(j.minutes, 5)
            if let i = out.firstIndex(where: { CoachPilotState.titleKey($0.title) == CoachPilotState.titleKey(title) }) { out[i].minutes = min(out[i].minutes + minutes, AheadPlan.minuteRange.upperBound) }
            else { out.append(.init(kind: .other, title: title, minutes: min(minutes, AheadPlan.minuteRange.upperBound))) }
        }
        return out
    }
}



public struct CoachMemory: Codable, Equatable, Sendable {
    public struct Recovery: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var day: String
        public var missed: Int
        public var normalFrom: String?

        public var added: [String: [UUID]]


        public var written: [String: String]?


        public var from: [String: [String]]?

        public var dismissed: [String: [String]]?
        public var undone: Bool?

        public var fell: Bool?


        public var reviews: [String: [String]]?
    }
    public var recoveries: [Recovery]?
    public var lessons: [Lesson]?
    public var thoughts: [Thought]?



    public var hushed: [String: Int]?


    public struct Learning: Codable, Equatable, Sendable {
        public var off: Bool
        public var turn: Int
    }
    public var learning: Learning?

    public init() {}
    static let recoveryLimit = 24, hushedLimit = 300, idLimit = 120, turnLimit = 1_000_000_000

    var isEmpty: Bool { (recoveries ?? []).isEmpty && (lessons ?? []).isEmpty && (thoughts ?? []).isEmpty && (hushed ?? [:]).isEmpty && learning == nil }









    static func merged(base: CoachMemory?, _ l: CoachMemory?, _ r: CoachMemory?) -> CoachMemory? {
        var out = mergedItems(base: base, l, r)
        var hushed: [String: Int] = [:]
        for side in [base?.hushed, l?.hushed, r?.hushed] { for (id, turn) in side ?? [:] { hushed[id] = max(hushed[id] ?? 0, turn) } }
        if hushed.count > hushedLimit { hushed = Dictionary(uniqueKeysWithValues: hushed.sorted { $0.key < $1.key }.prefix(hushedLimit).map { ($0.key, $0.value) }) }
        let learning = [base?.learning, l?.learning, r?.learning].compactMap { $0 }.max { a, b in (a.turn, a.off ? 1 : 0) < (b.turn, b.off ? 1 : 0) }
        guard !hushed.isEmpty || learning != nil || out != nil else { return out }
        var m = out ?? CoachMemory()
        m.hushed = hushed.isEmpty ? nil : hushed
        m.learning = learning
        m.lessons = m.lessons?.filter { m.lives($0) }
        if m.lessons?.isEmpty == true { m.lessons = nil }
        out = m.isEmpty ? nil : m
        return out
    }


    func lives(_ lesson: Lesson) -> Bool {
        guard let gone = hushed?[lesson.id] else { return true }
        return gone < Self.turnLimit && (lesson.turn ?? 0) >= gone
    }



    static func mergedItems(base: CoachMemory?, _ l: CoachMemory?, _ r: CoachMemory?) -> CoachMemory? {
        if l == r || r == base { return l }
        if l == base { return r }
        var out = CoachMemory()
        out.recoveries = join(base?.recoveries, l?.recoveries, r?.recoveries) { a, b in b.undone == true ? b : a }?.sorted { ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString) }

        out.lessons = join(base?.lessons, l?.lessons, r?.lessons) { a, b in b.day > a.day ? b : a }?.sorted { ($0.day, $0.id) < ($1.day, $1.id) }

        let order = Dictionary(((base?.thoughts ?? []) + (l?.thoughts ?? []) + (r?.thoughts ?? [])).enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: min)
        let old = Dictionary((base?.thoughts ?? []).map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        let notes = join(base?.thoughts, l?.thoughts, r?.thoughts) { a, b in joined(a, b, base: old[a.id]) }
        out.thoughts = notes?.sorted { ($0.day, order[$0.id] ?? 0) < ($1.day, order[$1.id] ?? 0) }
        return out.isEmpty ? nil : out
    }


    private static func joined(_ a: Thought, _ b: Thought, base: Thought?) -> Thought {

        var both = a

        both.turn = a.turn == .done ? b.turn ?? a.turn : a.turn ?? b.turn
        both.gone = a.gone ?? b.gone


        let answers = Thought.answers(a, b, base: base), asked = answers.filter { $0 != Thought.all }
        both.kept = asked.first ?? answers.first ?? a.kept
        both.keptBy = [a, b].first { $0.kept == both.kept && $0.keptBy != base?.keptBy }?.keptBy ?? a.keptBy ?? b.keptBy
        if both.gone == true { both.text = [a, b].first(where: { $0.gone == true && $0.text != Thought.goneText })?.text ?? Thought.goneText }
        if Set(asked).count == 2 {
            both.turn = nil; both.kept = nil; both.keptBy = nil; both.gone = nil
            both.text = [a.text, b.text].first(where: { $0 != Thought.goneText }) ?? Thought.goneText
        }
        if let k = both.kept, let turn = Thought.Turn(rawValue: k) { both.turn = turn }
        if a.gone == true || b.gone == true { return both }
        if a.text == base?.text { both.text = b.text } else if b.text != base?.text, b.text != a.text { both.text = Thought.clean(a.text + " / " + b.text) ?? a.text }
        return both
    }

    static func join<T: Equatable & Identifiable>(_ base: [T]?, _ l: [T]?, _ r: [T]?, both: (T, T) -> T) -> [T]? where T.ID: Hashable {
        func map(_ x: [T]?) -> [T.ID: T] { Dictionary((x ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
        let b = map(base), x = map(l), y = map(r)
        let out = Set(x.keys).union(y.keys).compactMap { id -> T? in
            switch (x[id], y[id]) {
            case let (a?, c?): a == c || c == b[id] ? a : a == b[id] ? c : both(a, c)

            case let (a?, nil): b[id] == a ? nil : a
            case let (nil, c?): b[id] == c ? nil : c
            case (nil, nil): nil
            }
        }
        return out.isEmpty ? nil : out
    }

    func validate() -> Bool {
        (thoughts ?? []).allSatisfy { Thought.clean($0.text) == $0.text && (try? CoachPilotState.day(fromKey: $0.day)) != nil }
            && Set((thoughts ?? []).map(\.id)).count == (thoughts ?? []).count
            && (lessons ?? []).allSatisfy { !$0.id.isEmpty && !$0.text.isEmpty && $0.text.count <= 400 && (try? CoachPilotState.day(fromKey: $0.day)) != nil }
            && Set((lessons ?? []).map(\.id)).count == (lessons ?? []).count && (recoveries ?? []).allSatisfy { r in
            (try? CoachPilotState.day(fromKey: r.day)) != nil && r.added.keys.allSatisfy { (try? CoachPilotState.day(fromKey: $0)) != nil }
        }
            && (hushed ?? [:]).count <= Self.hushedLimit
            && (hushed ?? [:]).allSatisfy { !$0.key.isEmpty && $0.key.count <= Self.idLimit && (1...Self.turnLimit).contains($0.value) }
            && (lessons ?? []).allSatisfy { (0...Self.turnLimit).contains($0.turn ?? 0) }
            && (0...Self.turnLimit).contains(learning?.turn ?? 0)
    }
}

extension CoachPilotState {


    public func recovery(on day: LocalDay) -> CoachMemory.Recovery? {
        (memory?.recoveries ?? []).last { r in
            guard r.undone != true, let from = try? Self.day(fromKey: r.day), from <= day else { return false }
            let last = r.normalFrom ?? r.added.keys.max() ?? r.day
            return day.description < last || r.day == day.description
        }
    }



    public func recoveryFell(_ r: CoachMemory.Recovery, on day: LocalDay, studied: (LocalDay) -> Int?) -> Bool {
        guard let from = try? Self.day(fromKey: r.day), day.days(since: from) >= 2 else { return false }
        return (1...2).allSatisfy { n in
            guard let d = try? day.adding(days: -n), !isAway(d), let m = studied(d) else { return false }
            return m < 20
        }
    }


    @discardableResult
    public mutating func applyRecovery(_ plan: RecoveryPlan, today: LocalDay, nowMinute: Int, operationID: OperationID) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue), recovery(on: today) == nil else { return false }
        var next = self, added: [String: [UUID]] = [:], written: [String: String] = [:], from: [String: [String]] = [:], jobs = Set<UUID>()
        guard plan.made == today else { return false }
        for line in plan.lines where line.day >= today {
            let before = Set(next.record(for: line.day).tasks.map(\.id))
            for item in RecoveryPlan.work(line, book: plan.book) {
                if line.day == today {
                    let title = try DayIntent.cleanTitle(item.title)
                    let lowest = next.record(for: today).tasks.map(\.priority).min() ?? 11
                    _ = try next.addTask(TaskRecord(id: UUID(), title: title, minutes: item.minutes, priority: max(lowest - 1, -10_000), tier: .normal,
                                                    module: item.kind.module, createdAt: nowMinute), on: today, operationID: OperationID(UUID()))
                } else { _ = try next.addAhead(item, on: line.day, today: today, operationID: OperationID(UUID())) }
            }
            let new = next.record(for: line.day).tasks.map(\.id).filter { !before.contains($0) }
            if !new.isEmpty { added[line.day.description] = new }
            let put = next.record(for: line.day)
            for t in put.tasks where new.contains(t.id) { written[t.id.uuidString] = Self.recoveryText(t, in: put) }

            let there = Set(next.record(for: line.day).tasks.map { Self.titleKey($0.title) })
            for j in line.jobs {
                let key = Self.titleKey(String(j.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(DayIntent.titleLimit)))
                guard there.contains(key) else { continue }
                jobs.insert(j.id)
                if let t = put.tasks.first(where: { new.contains($0.id) && Self.titleKey($0.title) == key }) { from[t.id.uuidString, default: []].append(j.id.uuidString) }
            }
        }
        let old = leftoversDismissed ?? [:]


        if !jobs.isEmpty {
            var before = self
            _ = before.dismissLeftovers(jobs, on: today, operationID: OperationID(UUID()))
            next.leftoversDismissed = before.leftoversDismissed
        }
        var gone: [String: [String]] = [:]
        for (key, ids) in next.leftoversDismissed ?? [:] {
            let new = ids.filter { !(old[key] ?? []).contains($0) }
            if !new.isEmpty { gone[key] = new }
        }
        guard !added.isEmpty else { return false }
        var memory = next.memory ?? CoachMemory()
        memory.recoveries = ((memory.recoveries ?? []) + [.init(id: operationID.rawValue, day: today.description, missed: plan.missed,
                                                               normalFrom: plan.normalFrom?.description, added: added, written: written, from: from,
                                                               dismissed: gone.isEmpty ? nil : gone, undone: nil,
                                                               reviews: Dictionary(uniqueKeysWithValues: plan.lines.filter { !$0.reviews.isEmpty }.map { ($0.day.description, $0.reviews.map(\.title)) }))]).suffix(CoachMemory.recoveryLimit)
        next.memory = memory
        next.remember(operationID)
        self = next
        return true
    }



    static func recoveryText(_ t: TaskRecord, in r: DayRecord) -> String {
        let held = r.locks.filter { $0.taskID == t.id }.map { "\($0.start)-\($0.end)" }.joined(separator: ",")
        return "\(t.minutes)|\(t.priority)|\(t.module)|\(t.tier)|\(t.untimed == true ? "s" : "")|\(held)|\(t.title)"
    }


    static func recoveryBegun(_ id: UUID, in r: DayRecord) -> Bool {
        r.accepted.contains { $0.started == id } || (r.timerLinks ?? [:]).values.contains { LessonChain.key($0) == LessonChain.key(id) }
    }



    @discardableResult
    public mutating func undoRecovery(_ id: UUID, fell: Bool = false, today: LocalDay, operationID: OperationID) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue),
              let i = memory?.recoveries?.firstIndex(where: { $0.id == id && $0.undone != true }), let r = memory?.recoveries?[i] else { return false }



        var stays = Set<String>()
        func keep(_ id: UUID) { stays.formUnion(r.from?[id.uuidString] ?? []) }
        for (key, ids) in r.added {
            guard let day = try? Self.day(fromKey: key), day >= today else { ids.forEach(keep); continue }
            let now = record(for: day), tasks = now.tasks
            let done = Set(record(for: day).completed.map(\.taskID)), planned = Set(record(for: day).accepted.last?.input.tasks.map(\.id) ?? [])
            let open = ids.filter { id in
                guard !done.contains(id), !planned.contains(id) || day == today, let t = tasks.first(where: { $0.id == id }) else { return false }

                return !Self.recoveryBegun(id, in: now) && r.written?[id.uuidString] == Self.recoveryText(t, in: now)
            }

            let there = tasks.map(\.id) + now.fixed.map(\.id)
            for id in ids where !open.contains(id) && (done.contains(id) || there.contains { $0 == id || AheadPlan.sameLine($0, id) }) { keep(id) }
            guard !open.isEmpty else { continue }
            _ = change(day, OperationID(UUID())) { rec in for id in open { Self.clear(id, in: &rec) } }
        }
        if let gone = r.dismissed, var map = leftoversDismissed {
            for (key, ids) in gone {
                map[key] = map[key]?.filter { !ids.contains($0) || stays.contains($0) }
                if map[key]?.isEmpty == true { map[key] = nil }
            }
            leftoversDismissed = map.isEmpty ? nil : map
        }
        memory?.recoveries?[i].undone = true
        if fell { memory?.recoveries?[i].fell = true }
        remember(operationID)
        return true
    }
}
