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
        public var isEmpty: Bool { complete.isEmpty && reopen.isEmpty }
        public func isEmpty(takeBack: Bool) -> Bool { complete.isEmpty && (!takeBack || reopen.isEmpty) }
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



        var pool = recorded.pieces.enumerated().sorted { a, b in
            switch (a.element.at, b.element.at) {
            case let (x?, y?): return x != y ? x < y : a.offset < b.offset
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.offset < b.offset
            }
        }.map(\.element)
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


        func take(_ need: Int, from: Int, force: Bool = false) -> Bool {
            let usable = pool.indices.filter { pool[$0].at.map { $0 >= from } ?? true }
            if usable.contains(where: { pool[$0].minutes == .max }) { return true }
            let available = usable.reduce(0) { ActivityRecorded.add($0, pool[$1].minutes) }
            guard available >= need || force else { return false }
            var left = need
            for i in usable where left > 0 {
                let used = min(left, pool[i].minutes)
                pool[i] = .init(minutes: pool[i].minutes - used, at: pool[i].at, session: pool[i].session)
                left -= used
            }
            return true
        }

        var newTasks: [TaskRecord] = []
        var reopen: [UUID] = []



        var own: Set<UUID> = [], given: [UUID: Int] = [:]
        if recorded.kind == .study, let links = r.timerLinks {
            for t in tasks where ticks[t.id] != nil || !undone.contains(t.id) {
                let byHand = ticks[t.id].map { $0.auto == nil } ?? false
                let mine = pool.indices.filter { i in
                    guard let session = pool[i].session, links[session.uuidString] == t.id else { return false }
                    return facts?.runs?.first { $0.session == session }.map { isOf(t, $0, on: day) } ?? true
                }
                guard !mine.isEmpty, byHand || mine.reduce(0, { $0 + pool[$1].minutes }) >= t.minutes else { continue }
                var need = t.minutes
                for i in mine {
                    let part = min(need, pool[i].minutes)
                    pool[i] = .init(minutes: pool[i].minutes - part, at: pool[i].at, session: pool[i].session)
                    need -= part
                }
                given[t.id] = t.minutes - need
                own.insert(t.id)
                if ticks[t.id] == nil { newTasks.append(t) }
            }
        }
        for t in tasks where ticks[t.id].map({ $0.auto == nil }) ?? false {
            let need = t.minutes - (given[t.id] ?? 0)
            if need > 0 { _ = take(need, from: line(t), force: true) }
        }


        let autoTicked = tasks.filter { ticks[$0.id].map { $0.auto != nil } ?? false }
        let open = tasks.filter { ticks[$0.id] == nil && !undone.contains($0.id) }
        for task in autoTicked + open where !own.contains(task.id) {


            let covered = take(task.minutes, from: line(task))
            if !covered { _ = take(task.minutes, from: line(task), force: true) }
            if let tick = ticks[task.id] {
                if !covered, tick.auto == recorded.kind.rawValue, !planned.contains(task.id) { reopen.append(task.id) }
            } else if covered {
                newTasks.append(task)
            }
        }
        return ActivityChange(complete: Self.ranges(for: newTasks, on: day, plan: plan,
                                                    taken: r.completed.filter { !reopen.contains($0.taskID) },
                                                    nowMinute: nowMinute, kind: recorded.kind),
                              reopen: reopen)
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





    public mutating func applyActivity(_ recorded: ActivityRecorded, on day: LocalDay, nowMinute: Int,
                                       takeBack: Bool = false, facts: CoachDayFacts? = nil, operationID: OperationID) -> Bool {
        let change = activityChange(recorded, on: day, nowMinute: nowMinute, facts: facts)
        guard !change.isEmpty(takeBack: takeBack) else { return false }
        return self.change(day, operationID) { r in
            if takeBack {
                let gone = Set(change.reopen)
                r.completed.removeAll { gone.contains($0.taskID) && $0.auto != nil }
            }
            let there = Set(r.completed.map(\.taskID))
            r.completed.append(contentsOf: change.complete.filter { !there.contains($0.taskID) })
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
