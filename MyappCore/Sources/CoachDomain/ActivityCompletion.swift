import Foundation
import SharedKernel




















extension CoachPilotState {

    public enum ActivityKind: String, CaseIterable, Sendable {
        case study, sport, drums, english
    }



    public struct ActivityRecorded: Equatable, Sendable {
        public let kind: ActivityKind
        public let minutes: Int


        public let pieces: [Piece]

        public struct Piece: Equatable, Sendable {

            public let minutes: Int

            public let at: Int?

            public let session: UUID?

            public init(minutes: Int, at: Int?, session: UUID? = nil) {
                self.minutes = max(0, minutes)
                self.at = at
                self.session = session
            }
        }


        public init(kind: ActivityKind, minutes: Int) {
            self.init(kind: kind, pieces: [Piece(minutes: minutes, at: nil)])
        }

        public init(kind: ActivityKind, pieces: [Piece]) {
            self.kind = kind
            self.pieces = pieces.filter { $0.minutes > 0 }
            self.minutes = self.pieces.reduce(0) { Self.add($0, $1.minutes) }
        }


        public static func done(_ kind: ActivityKind, at: Int? = nil) -> ActivityRecorded {
            .init(kind: kind, pieces: [Piece(minutes: .max, at: at)])
        }



        public static func pieces(_ records: [(seconds: Double, end: Int?, session: UUID)], total: Int) -> [Piece] {
            let own = records.filter { $0.seconds > 0 }.sorted { ($0.end ?? Int.max) < ($1.end ?? Int.max) }
            return zip(own, wholeMinutes(own.map(\.seconds), total: total)).map { Piece(minutes: $1, at: $0.end, session: $0.session) }
        }




        public static func wholeMinutes(_ seconds: [Double], total: Int) -> [Int] {
            var parts = seconds.map { Int(($0 / 60).rounded(.down)) }
            var left = total - parts.reduce(0, +)
            let order = seconds.indices.sorted { a, b in
                let x = seconds[a].truncatingRemainder(dividingBy: 60), y = seconds[b].truncatingRemainder(dividingBy: 60)
                return x != y ? x > y : a < b
            }
            for i in order where left > 0 { parts[i] += 1; left -= 1 }
            if left > 0, let last = parts.indices.last { parts[last] += left }
            return parts
        }

        static func add(_ a: Int, _ b: Int) -> Int { a > Int.max - b ? Int.max : a + b }
    }



    static let drumPrefixes = ["bateri", "davul"]
    static let englishPrefixes = ["ingilizce", "english"]





    public static func activityKind(of task: TaskRecord) -> ActivityKind? {
        let module = task.module
        guard module == Codes.module(.study) || module == Codes.module(.life) else { return nil }
        let words = TaskShaping.words(task.title)
        func starts(_ prefixes: [String]) -> Bool { words.contains { w in prefixes.contains { w.hasPrefix($0) } } }
        if starts(drumPrefixes) { return .drums }
        if starts(englishPrefixes) { return .english }
        if module == Codes.module(.study) { return .study }
        if TaskShaping.namesSport(words) { return .sport }
        return nil
    }




    public struct ActivityChange: Equatable, Sendable {
        public let complete: [TimedRecord]
        public let reopen: [UUID]




        public var moved: [UUID] = []


        public var by: [UUID: [UUID: Int]] = [:]
        public var isEmpty: Bool { complete.isEmpty && reopen.isEmpty }
        public func isEmpty(takeBack: Bool) -> Bool { complete.isEmpty && moved.isEmpty && by.isEmpty && (!takeBack || reopen.isEmpty) }
    }



    func activityTasks(_ kind: ActivityKind, on day: LocalDay, plan: DailyPlan?) -> [TaskRecord] {
        let tasks = record(for: day).tasks.filter { Self.activityKind(of: $0) == kind }
        let start = plannedStarts(plan)
        return tasks.enumerated().sorted { a, b in
            let sa = start[a.element.id] ?? Int.max, sb = start[b.element.id] ?? Int.max
            return sa != sb ? sa < sb : a.offset < b.offset
        }.map(\.element)
    }

    private func plannedStarts(_ plan: DailyPlan?) -> [UUID: Int] {
        var start: [UUID: Int] = [:]
        for item in plan?.items ?? [] where start[item.taskID.rawValue] == nil { start[item.taskID.rawValue] = item.range.start }
        return start
    }








    public func activityChange(_ recorded: ActivityRecorded, on day: LocalDay, nowMinute: Int, facts: CoachDayFacts? = nil) -> ActivityChange {
        let r = record(for: day)
        let plan = try? acceptedPlan(for: day)
        let ticks = Dictionary(r.completed.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })


        let planned = Set(r.accepted.last?.input.completed.map(\.taskID) ?? [])
        let undone = Set(r.ownerUnticked ?? [])
        let night = recorded.kind == .study ? Set(carriedStudy(on: day).map(\.id)) : []
        let tasks = activityTasks(recorded.kind, on: day, plan: plan).filter { !night.contains($0.id) }
        let starts = plannedStarts(plan)
        func line(_ t: TaskRecord) -> Int { min(max(t.createdAt ?? 0, 0), starts[t.id] ?? Int.max) }


        let pieces = recorded.pieces.map { p -> ActivityRecorded.Piece in
            guard recorded.kind == .study, p.at == nil, let id = p.session, let before = r.typedBefore?[id.uuidString] else { return p }
            return .init(minutes: p.minutes, at: before, session: id)
        }


        var pool = pieces.enumerated().sorted { a, b in
            switch (a.element.at, b.element.at) {
            case let (x?, y?): return x != y ? x < y : a.offset < b.offset
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.offset < b.offset
            }
        }.map(\.element)

        var recordedNow: [UUID: Int] = [:]
        for p in pool { if let id = p.session { recordedNow[id, default: 0] += p.minutes } }
        if recorded.kind == .study, let facts, let runs = facts.runs {
            var used: [UUID: Int] = [:]
            for (run, minutes) in zip(runs, nightShare(facts, on: day).used) { if let id = run.session { used[id, default: 0] += minutes } }
            for i in pool.indices {
                guard let id = pool[i].session, let night = used[id], night > 0 else { continue }
                let part = min(night, pool[i].minutes)
                pool[i] = .init(minutes: pool[i].minutes - part, at: pool[i].at, session: id)
                used[id] = night - part
            }
        }

        let links = recorded.kind == .study ? studyLinks(on: day) : [:]
        let runs = pool.map { p in
            facts?.runs?.first { $0.session != nil && $0.session == p.session } ?? StudyRun(session: p.session, minutes: p.minutes, ranges: [])
        }
        func linked(_ i: Int) -> Bool { pool[i].session.map { links[$0.uuidString] != nil } ?? false }
        let study = recorded.kind == .study
        func may(_ t: TaskRecord, _ i: Int) -> Bool { !study || serves(t, runs[i], on: day, at: pool[i].at, line: line) }

        var given: [UUID: Int] = [:], by: [UUID: [UUID: Int]] = [:]
        func rest(_ t: TaskRecord) -> Int { t.minutes - (given[t.id] ?? 0) }
        func give(_ t: TaskRecord, _ i: Int, atMost: Int = .max) {
            let part = min(rest(t), pool[i].minutes, atMost)
            guard part > 0 else { return }
            pool[i] = .init(minutes: pool[i].minutes == .max ? .max : pool[i].minutes - part, at: pool[i].at, session: pool[i].session)
            given[t.id, default: 0] += part
            if let id = pool[i].session { by[t.id, default: [:]][id, default: 0] += part }
        }



        func missing(_ t: TaskRecord) -> Int {
            let from = line(t)
            for i in pool.indices where (pool[i].at.map { $0 >= from } ?? true) && may(t, i) { give(t, i) }
            return max(rest(t), 0)
        }




        let auto = tasks.filter { ticks[$0.id].map { $0.auto != nil } ?? false }
        func stood(_ t: TaskRecord) -> [String: Int] { study ? r.tickedBy?[t.id.uuidString] ?? [:] : [:] }
        func keep(_ t: TaskRecord, _ ok: (Int) -> Bool) {
            var left = stood(t)
            for i in pool.indices {
                guard let id = pool[i].session?.uuidString, let had = left[id], had > 0, ok(i) else { continue }
                let before = given[t.id] ?? 0
                give(t, i, atMost: had)
                left[id] = had - ((given[t.id] ?? 0) - before)
            }
        }
        for t in auto where planned.contains(t.id) { keep(t) { _ in true } }



        for t in auto where study && stood(t).isEmpty {
            for own in [true, false] {
                for i in pool.indices where !linked(i) && may(t, i) == own && (pool[i].at.map { $0 >= line(t) } ?? true) { give(t, i) }
            }
        }



        if !links.isEmpty { giveLinked(tasks, runs, on: day) { give($0, $1) } }
        for t in auto { keep(t) { may(t, $0) } }
        for t in tasks where ticks[t.id].map({ $0.auto == nil }) ?? false { _ = missing(t) }

        var newTasks: [TaskRecord] = [], reopen: [UUID] = [], moved: [UUID] = [], evidence: [UUID: [UUID: Int]] = [:]
        for t in auto {
            let short = missing(t), had = stood(t), has = by[t.id] ?? [:]
            guard short > 0 else {

                let sure = !had.isEmpty || has.keys.allSatisfy { id in pool.indices.contains { pool[$0].session == id && may(t, $0) } }
                if study, sure, !has.isEmpty, had != Dictionary(uniqueKeysWithValues: has.map { ($0.key.uuidString, $0.value) }) { evidence[t.id] = has }
                continue
            }
            guard ticks[t.id]?.auto == recorded.kind.rawValue, !planned.contains(t.id) else { continue }
            reopen.append(t.id)


            var absent = 0, away = 0
            for (id, minutes) in had {
                let now = min(minutes, UUID(uuidString: id).flatMap { recordedNow[$0] } ?? 0)
                absent += minutes - now
                away += max(now - (UUID(uuidString: id).flatMap { has[$0] } ?? 0), 0)
            }
            if facts?.runs != nil, away > 0, short > absent { moved.append(t.id) }
        }
        if !moved.isEmpty {


            var without = self
            without.days[day.description]?.completed.removeAll { moved.contains($0.taskID) }
            let next = without.activityChange(recorded, on: day, nowMinute: nowMinute, facts: facts)
            return ActivityChange(complete: next.complete, reopen: moved + next.reopen, moved: moved + next.moved, by: next.by)
        }
        let open = tasks.filter { ticks[$0.id] == nil && !undone.contains($0.id) }


        for t in open where given[t.id] != nil {
            for i in pool.indices where !linked(i) && isOf(t, runs[i], on: day) && (pool[i].at.map { $0 >= line(t) } ?? true) { give(t, i) }
        }
        for t in open where missing(t) == 0 {
            newTasks.append(t)
            if study { evidence[t.id] = by[t.id] }
        }
        return ActivityChange(complete: Self.ranges(for: newTasks, on: day, plan: plan,
                                                    taken: r.completed.filter { !reopen.contains($0.taskID) },
                                                    nowMinute: nowMinute, kind: recorded.kind),
                              reopen: reopen, moved: moved, by: evidence)
    }





    static func ranges(for tasks: [TaskRecord], on day: LocalDay, plan: DailyPlan?, taken: [TimedRecord],
                       nowMinute: Int, kind: ActivityKind) -> [TimedRecord] {
        let now = min(max(nowMinute, 1), MinuteRange.maxEnd)
        var busy = taken.compactMap { try? MinuteRange(start: $0.start, end: $0.end) }
        var result: [UUID: TimedRecord] = [:]
        var rest: [TaskRecord] = []
        for task in tasks {
            if let item = plan?.items.first(where: { $0.taskID.rawValue == task.id }), item.range.end <= now,
               !busy.contains(where: { $0.overlaps(item.range) }) {
                busy.append(item.range)
                result[task.id] = TimedRecord(taskID: task.id, start: item.range.start, end: item.range.end, auto: kind.rawValue)
            } else {
                rest.append(task)
            }
        }
        var end = now
        for task in rest.reversed() {
            let start = max(0, end - task.minutes)
            let range = start < end ? (start, end) : (max(0, now - 1), now)
            result[task.id] = TimedRecord(taskID: task.id, start: range.0, end: range.1, auto: kind.rawValue)
            end = start
        }
        return tasks.compactMap { result[$0.id] }
    }





    public mutating func noteTypedRecords(_ typed: [UUID], before: Set<UUID>, on day: LocalDay) {
        guard !typed.isEmpty, var r = days[day.description],
              let came = r.tasks.filter({ !before.contains($0.id) && Self.activityKind(of: $0) == .study }).compactMap(\.createdAt).min(), came > 0
        else { return }
        for id in typed where r.typedBefore?[id.uuidString] == nil { r.typedBefore = (r.typedBefore ?? [:]).merging([id.uuidString: came - 1]) { old, _ in old } }
        days[day.description] = r
    }





    public mutating func applyActivity(_ recorded: ActivityRecorded, on day: LocalDay, nowMinute: Int,
                                       takeBack: Bool = false, facts: CoachDayFacts? = nil, operationID: OperationID) -> Bool {
        let change = activityChange(recorded, on: day, nowMinute: nowMinute, facts: facts)
        guard !change.isEmpty(takeBack: takeBack) else { return false }
        return self.change(day, operationID) { r in
            let gone = Set(takeBack ? change.reopen : change.moved)
            r.completed.removeAll { gone.contains($0.taskID) && $0.auto != nil }
            let there = Set(r.completed.map(\.taskID))
            r.completed.append(contentsOf: change.complete.filter { !there.contains($0.taskID) })
            guard recorded.kind == .study else { return }
            for (task, records) in change.by {
                r.tickedBy = (r.tickedBy ?? [:]).merging([task.uuidString: Dictionary(uniqueKeysWithValues: records.map { ($0.key.uuidString, $0.value) })]) { _, new in new }
            }
        }
    }




    public func autoTicked(on day: LocalDay) -> Set<UUID> {
        Set(record(for: day).completed.filter { $0.auto != nil }.map(\.taskID))
    }





    public mutating func unmarkDone(_ taskID: RecordID, on day: LocalDay, operationID: OperationID) -> Bool {
        guard record(for: day).completed.contains(where: { $0.taskID == taskID.rawValue }) else { return false }
        return change(day, operationID) { r in
            r.completed.removeAll { $0.taskID == taskID.rawValue }
            var undone = r.ownerUnticked ?? []
            if !undone.contains(taskID.rawValue) { undone.append(taskID.rawValue) }
            r.ownerUnticked = undone
        }
    }
}
