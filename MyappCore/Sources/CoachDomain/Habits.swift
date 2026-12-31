import Foundation
import SharedKernel













extension DailyRoutine {

    public struct Habit: Codable, Equatable, Sendable {

        public var identity: String?

        public var minimum: String?

        public var minimumMinutes: Int?

        public var afterItem: UUID?

        public var afterText: String?

        public var prep: String?

        public init(identity: String? = nil, minimum: String? = nil, minimumMinutes: Int? = nil,
                    afterItem: UUID? = nil, afterText: String? = nil, prep: String? = nil) {
            self.identity = identity
            self.minimum = minimum
            self.minimumMinutes = minimumMinutes
            self.afterItem = afterItem
            self.afterText = afterText
            self.prep = prep
        }

        public static let textLimit = 80
        public static let anchorLimit = 40
        public static let minimumMinutesRange = 1...120

        public var isEmpty: Bool {
            identity == nil && minimum == nil && minimumMinutes == nil && afterItem == nil && afterText == nil && prep == nil
        }



        public func cleaned() throws -> Habit? {
            var h = self
            h.identity = try Self.clean(identity, limit: Self.textLimit)
            h.minimum = try Self.clean(minimum, limit: Self.textLimit)
            h.afterText = try Self.clean(afterText, limit: Self.anchorLimit)
            h.prep = try Self.clean(prep, limit: Self.textLimit)
            if h.minimum == nil { h.minimumMinutes = nil }
            if h.afterItem != nil { h.afterText = nil }
            try h.validate()
            return h.isEmpty ? nil : h
        }


        func validate() throws {
            for (text, limit) in [(identity, Self.textLimit), (minimum, Self.textLimit),
                                  (afterText, Self.anchorLimit), (prep, Self.textLimit)] {
                guard let text else { continue }
                guard (try? Self.clean(text, limit: limit)) == text else { throw CoachPilotError.invalidRecord("habit") }
            }
            guard (minimum == nil) == (minimumMinutes == nil) else { throw CoachPilotError.invalidRecord("habit") }
            if let m = minimumMinutes, !Self.minimumMinutesRange.contains(m) { throw CoachPilotError.invalidRecord("habit") }
            guard afterItem == nil || afterText == nil else { throw CoachPilotError.invalidRecord("habit") }
        }

        static func clean(_ text: String?, limit: Int) throws -> String? {
            guard let text else { return nil }
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { return nil }
            guard t.count <= limit,
                  !t.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                throw CoachPilotError.invalidRecord("habit")
            }
            return t
        }
    }





    public static func stacked(_ items: [Item]) -> [Item] {
        let present = Set(items.map(\.id))
        var children: [UUID: [Item]] = [:]
        for item in items {
            if let parent = item.habit?.afterItem, parent != item.id, present.contains(parent) {
                children[parent, default: []].append(item)
            }
        }
        var seen = Set<UUID>()
        var result: [Item] = []
        func visit(_ item: Item) {
            guard seen.insert(item.id).inserted else { return }
            result.append(item)
            for child in children[item.id] ?? [] { visit(child) }
        }
        for item in items {
            if let parent = item.habit?.afterItem, parent != item.id, present.contains(parent) { continue }
            visit(item)
        }

        for item in items { visit(item) }
        return result
    }



    public func anchorLabel(of item: Item) -> String? {
        if let text = item.habit?.afterText { return text }
        guard let parent = item.habit?.afterItem, parent != item.id,
              let other = items.first(where: { $0.id == parent }) else { return nil }
        return "\(other.task.title) sonrası"
    }
}

extension CoachPilotState {


    public struct BadDayRecord: Codable, Equatable, Sendable {
        public struct Swap: Codable, Equatable, Sendable {

            public var minimumID: UUID

            public var originals: [TaskRecord]



            public var unticked: Bool?

            public init(minimumID: UUID, originals: [TaskRecord], unticked: Bool? = nil) {
                self.minimumID = minimumID
                self.originals = originals
                self.unticked = unticked
            }
        }

        public var swaps: [Swap]

        public init(swaps: [Swap] = []) { self.swaps = swaps }
    }




    public struct HabitLog: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID

        public var item: UUID
        public var minutes: Int

        public init(id: UUID, item: UUID, minutes: Int) {
            self.id = id
            self.item = item
            self.minutes = minutes
        }
    }

    public static let habitLogMinutes = 1...720
    public static let habitLogsADay = 40

    static func validateHabitLogs(_ logs: [HabitLog]?) throws {
        guard let logs else { return }
        guard logs.count <= habitLogsADay, Set(logs.map(\.id)).count == logs.count,
              logs.allSatisfy({ habitLogMinutes.contains($0.minutes) }),
              logs.reduce(0, { $0 + $1.minutes }) <= 24 * 60 else { throw CoachPilotError.invalidRecord("habitLogs") }
    }


    public struct HabitWeek: Equatable, Sendable {


        public let doneDays: Int


        public let dueDays: Int


        public let minutes: Int

        public let targetMinutes: Int

        public let logged: Int

        public init(doneDays: Int, dueDays: Int, minutes: Int, targetMinutes: Int, logged: Int = 0) {
            self.doneDays = doneDays
            self.dueDays = dueDays
            self.minutes = minutes
            self.targetMinutes = targetMinutes
            self.logged = logged
        }
    }


    public struct HabitDay: Equatable, Sendable, Identifiable {
        public let item: DailyRoutine.Item

        public let anchor: String?
        public let done: Bool


        public let doneByRecord: Bool

        public let votes: Int

        public let week: HabitWeek

        public let missedYesterday: Bool

        public var logs: [HabitLog] = []

        public let onMinimum: Bool

        public var id: UUID { item.id }
    }



    static func habitIDs(_ item: DailyRoutine.Item, on day: LocalDay) -> [UUID] {
        DailyRoutine.partIDs(item: item, day: day)
    }


    public func isHabitDone(_ item: DailyRoutine.Item, on day: LocalDay) -> Bool {
        let ids = Set(Self.habitIDs(item, on: day))
        return record(for: day).completed.contains { ids.contains($0.taskID) }
    }


    public func habitVotes(_ item: DailyRoutine.Item, weekOf day: LocalDay) -> Int {
        let start = day.startOfISOWeek
        return (0..<day.isoWeekday).filter { offset in
            guard let d = try? start.adding(days: offset) else { return false }
            return isHabitDone(item, on: d) || !habitLogs(item.id, on: d).isEmpty
        }.count
    }










    public func habitWeek(_ item: DailyRoutine.Item, weekOf day: LocalDay) -> HabitWeek {
        let start = day.startOfISOWeek
        var doneDays = 0, minutes = 0, dueDays = 0, logged = 0, open = 0
        for offset in 0..<7 {
            guard let d = try? start.adding(days: offset) else { continue }
            if !isAway(d) { open += 1 }
            if item.isDue(on: d), !isAway(d) { dueDays += 1 }
            guard offset < day.isoWeekday else { continue }
            let r = record(for: d)
            let mine = (r.habitLogs ?? []).filter { $0.item == item.id }.reduce(0) { $0 + $1.minutes }
            if mine > 0 {
                doneDays += 1
                minutes += mine
                logged += mine
                continue
            }
            let ids = Set(Self.habitIDs(item, on: d))
            let ticked = Set(r.completed.map(\.taskID)).intersection(ids)
            guard !ticked.isEmpty else { continue }
            doneDays += 1
            minutes += r.tasks.filter { ticked.contains($0.id) }.reduce(0) { $0 + $1.minutes }
        }
        if let times = item.weekly { dueDays = min(times, open) }
        return HabitWeek(doneDays: doneDays, dueDays: dueDays, minutes: minutes, targetMinutes: dueDays * item.task.minutes,
                         logged: logged)
    }


    public func habitLogs(_ itemID: UUID, on day: LocalDay) -> [HabitLog] {
        (record(for: day).habitLogs ?? []).filter { $0.item == itemID }
    }




    public func flexibleHabits(on day: LocalDay) -> [HabitDay] {
        (routine?.items ?? []).filter { $0.weekly != nil }.map { item in
            let logs = habitLogs(item.id, on: day)
            return HabitDay(item: item, anchor: nil, done: !logs.isEmpty, doneByRecord: false,
                            votes: habitVotes(item, weekOf: day), week: habitWeek(item, weekOf: day),
                            missedYesterday: false, logs: logs, onMinimum: false)
        }
    }






    public mutating func logHabit(_ itemID: UUID, minutes: Int, on day: LocalDay, id: UUID,
                                  operationID: OperationID) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        guard routine?.items.contains(where: { $0.id == itemID }) == true else { throw CoachPilotError.invalidRecord("habit") }
        var logs = record(for: day).habitLogs ?? []
        if logs.contains(where: { $0.id == id }) { return false }
        logs.append(HabitLog(id: id, item: itemID, minutes: minutes))
        try Self.validateHabitLogs(logs)
        return change(day, operationID) { $0.habitLogs = logs }
    }


    public mutating func removeHabitLog(_ id: UUID, on day: LocalDay, operationID: OperationID) -> Bool {
        guard record(for: day).habitLogs?.contains(where: { $0.id == id }) == true else { return false }
        return change(day, operationID) { r in
            r.habitLogs?.removeAll { $0.id == id }
            if r.habitLogs?.isEmpty == true { r.habitLogs = nil }
        }
    }




    public func missedYesterday(_ item: DailyRoutine.Item, today: LocalDay) -> Bool {
        guard let yesterday = try? today.adding(days: -1), item.isDue(on: yesterday),
              !isAway(yesterday) else { return false }
        let r = record(for: yesterday)
        let ids = Set(Self.habitIDs(item, on: yesterday))
        guard r.tasks.contains(where: { ids.contains($0.id) }) else { return false }
        return !r.completed.contains { ids.contains($0.taskID) }
    }



    public func habits(on day: LocalDay) -> [HabitDay] {
        guard let routine else { return [] }
        let r = record(for: day)
        let listed = Set(r.tasks.map(\.id))
        let ticks = Dictionary(r.completed.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })
        let minimumIDs = Set(r.badDay?.swaps.map(\.minimumID) ?? [])
        let due = routine.items.filter { item in
            guard item.isDue(on: day) else { return false }
            return Self.habitIDs(item, on: day).contains { listed.contains($0) || ticks[$0] != nil }
        }
        return DailyRoutine.stacked(due).map { item in
            let ids = Self.habitIDs(item, on: day)
            let mine = ids.compactMap { ticks[$0] }
            return HabitDay(item: item, anchor: routine.anchorLabel(of: item), done: !mine.isEmpty,
                            doneByRecord: !mine.isEmpty && mine.allSatisfy { $0.auto != nil },
                            votes: habitVotes(item, weekOf: day), week: habitWeek(item, weekOf: day),
                            missedYesterday: missedYesterday(item, today: day), logs: habitLogs(item.id, on: day),
                            onMinimum: minimumIDs.contains(ids[0]) && listed.contains(ids[0]))
        }
    }




    public mutating func markHabitDone(_ itemID: UUID, on day: LocalDay, nowMinute: Int,
                                       operationID: OperationID) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue),
              let item = routine?.items.first(where: { $0.id == itemID }) else { return false }
        let r = record(for: day)
        let ids = Set(Self.habitIDs(item, on: day))
        let done = Set(r.completed.map(\.taskID))
        let open = r.tasks.filter { ids.contains($0.id) && !done.contains($0.id) }
        guard !open.isEmpty else { return false }
        let ticks = Self.ownerTicks(for: open, plan: try? acceptedPlan(for: day), taken: r.completed,
                                    nowMinute: nowMinute)
        return change(day, operationID) { r in r.completed.append(contentsOf: ticks) }
    }




    static func ownerTicks(for tasks: [TaskRecord], plan: DailyPlan?, taken: [TimedRecord],
                           nowMinute: Int) -> [TimedRecord] {
        let now = min(max(nowMinute, 1), MinuteRange.maxEnd)
        var busy = taken.compactMap { try? MinuteRange(start: $0.start, end: $0.end) }
        var result: [UUID: TimedRecord] = [:]
        var rest: [TaskRecord] = []
        for task in tasks {
            if let item = plan?.items.first(where: { $0.taskID.rawValue == task.id }), item.range.end <= now,
               !busy.contains(where: { $0.overlaps(item.range) }) {
                busy.append(item.range)
                result[task.id] = TimedRecord(taskID: task.id, start: item.range.start, end: item.range.end)
            } else {
                rest.append(task)
            }
        }
        var end = now
        for task in rest.reversed() {
            let start = max(0, end - task.minutes)
            let range = start < end ? (start, end) : (max(0, now - 1), now)
            result[task.id] = TimedRecord(taskID: task.id, start: range.0, end: range.1)
            end = start
        }
        return tasks.compactMap { result[$0.id] }
    }


    func habitTicks(_ item: DailyRoutine.Item, on day: LocalDay) -> Set<UUID> {
        let ids = Set(Self.habitIDs(item, on: day))
        return Set(record(for: day).completed.filter { ids.contains($0.taskID) }.map(\.taskID))
    }

    public func canUndoHabit(_ itemID: UUID, on day: LocalDay) -> Bool {
        guard let item = routine?.items.first(where: { $0.id == itemID }) else { return false }
        return !habitTicks(item, on: day).isEmpty
    }






    public mutating func undoHabitDone(_ itemID: UUID, on day: LocalDay, operationID: OperationID) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue),
              let item = routine?.items.first(where: { $0.id == itemID }) else { return false }
        let gone = habitTicks(item, on: day)
        guard !gone.isEmpty else { return false }
        let order = Self.habitIDs(item, on: day).filter(gone.contains)
        return change(day, operationID) { r in
            r.completed.removeAll { gone.contains($0.taskID) }
            var undone = r.ownerUnticked ?? []
            for id in order where !undone.contains(id) { undone.append(id) }
            r.ownerUnticked = undone
        }
    }







    public mutating func setHabit(_ habit: DailyRoutine.Habit?, for itemID: UUID, on day: LocalDay? = nil,
                                  operationID: OperationID) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue), var next = routine,
              let index = next.items.firstIndex(where: { $0.id == itemID }) else { return false }
        var clean = try habit?.cleaned()
        if clean?.afterItem == itemID { clean?.afterItem = nil; clean = clean?.isEmpty == true ? nil : clean }
        guard next.items[index].habit != clean else { return false }
        next.items[index].habit = clean
        guard try setRoutine(next, operationID: operationID) else { return false }
        if let day { followBadDay(next.items[index], on: day) }
        return true
    }



    mutating func followBadDay(_ item: DailyRoutine.Item, on day: LocalDay) {
        var r = record(for: day)
        guard var bad = r.badDay, let first = Self.habitIDs(item, on: day).first else { return }
        if let i = bad.swaps.firstIndex(where: { $0.minimumID == first }) {
            let swap = bad.swaps[i]
            guard let at = r.tasks.firstIndex(where: { $0.id == first }),
                  !r.completed.contains(where: { $0.taskID == first }) else { return }
            if let minimum = Self.minimumVersion(of: item, id: first, priority: r.tasks[at].priority,
                                                 createdAt: r.tasks[at].createdAt) {
                guard r.tasks[at] != minimum else { return }
                r.tasks[at] = minimum
            } else {
                Self.swapOut(swap, in: &r)
                bad.swaps.remove(at: i)
            }
        } else if let swap = Self.swapIn(item, on: day, in: &r) {
            bad.swaps.append(swap)
        } else {
            return
        }
        r.badDay = bad
        days[day.description] = r
    }



    public func isBadDay(_ day: LocalDay) -> Bool { record(for: day).badDay != nil }





    static func minimumVersion(of item: DailyRoutine.Item, id: UUID, priority: Int,
                               createdAt: Int? = nil) -> TaskRecord? {
        guard let text = item.habit?.minimum, let minutes = item.habit?.minimumMinutes else { return nil }
        var t = item.task
        t.id = id
        t.createdAt = createdAt
        t.title = "\(item.task.title): \(text)"
        t.minutes = minutes
        t.priority = priority

        t.tier = Codes.tier(.minimum)
        t.routine = true
        return t
    }





    public mutating func startBadDay(on day: LocalDay, operationID: OperationID) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue), !isBadDay(day) else { return false }
        let items = routine?.items ?? []
        return change(day, operationID) { r in
            r.badDay = BadDayRecord(swaps: items.compactMap { Self.swapIn($0, on: day, in: &r) })
        }
    }



    static func swapIn(_ item: DailyRoutine.Item, on day: LocalDay, in r: inout DayRecord) -> BadDayRecord.Swap? {
        let ids = habitIDs(item, on: day)
        let idSet = Set(ids)
        let copies = r.tasks.filter { idSet.contains($0.id) }
        guard let first = ids.first, let at = r.tasks.firstIndex(where: { idSet.contains($0.id) }),
              !r.completed.contains(where: { idSet.contains($0.taskID) }),
              let minimum = minimumVersion(of: item, id: first, priority: copies.map(\.priority).max() ?? 0,
                                           createdAt: copies.first?.createdAt)
        else { return nil }
        r.tasks.removeAll { idSet.contains($0.id) }
        r.locks.removeAll { idSet.contains($0.taskID) }
        r.tasks.insert(minimum, at: min(at, r.tasks.count))
        return .init(minimumID: first, originals: copies, unticked: liftUntick(first, in: &r))
    }




    static func liftUntick(_ id: UUID, in r: inout DayRecord) -> Bool? {
        guard var undone = r.ownerUnticked, undone.contains(id) else { return nil }
        undone.removeAll { $0 == id }
        r.ownerUnticked = undone
        return true
    }



    static func swapOut(_ swap: BadDayRecord.Swap, in r: inout DayRecord) {
        guard let at = r.tasks.firstIndex(where: { $0.id == swap.minimumID }) else { return }
        r.tasks.remove(at: at)
        r.locks.removeAll { $0.taskID == swap.minimumID }
        let there = Set(r.tasks.map(\.id))
        r.tasks.insert(contentsOf: swap.originals.filter { !there.contains($0.id) }, at: at)
        guard r.ownerUnticked != nil || swap.unticked == true else { return }
        var undone = r.ownerUnticked ?? []
        undone.removeAll { $0 == swap.minimumID }
        if swap.unticked == true { undone.append(swap.minimumID) }
        r.ownerUnticked = undone
    }






    public mutating func endBadDay(on day: LocalDay, operationID: OperationID) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue), let bad = record(for: day).badDay else { return false }
        return change(day, operationID) { r in
            for swap in bad.swaps where r.tasks.contains(where: { $0.id == swap.minimumID }) {
                if let tick = r.completed.first(where: { $0.taskID == swap.minimumID }) {
                    guard tick.auto != nil else { continue }
                    r.completed.removeAll { $0.taskID == swap.minimumID }
                }
                Self.swapOut(swap, in: &r)
            }
            r.badDay = nil
        }
    }




    public mutating func addRoutineCopies(_ copies: [TaskRecord], on day: LocalDay,
                                          operationID: OperationID) throws -> Bool {
        for c in copies { try c.validate() }
        guard !copies.isEmpty else { return false }
        let items = routine?.items ?? []
        return change(day, operationID) { r in
            var incoming = copies
            if var bad = r.badDay {
                for item in items {
                    let ids = Self.habitIDs(item, on: day)
                    let idSet = Set(ids)
                    guard let at = incoming.firstIndex(where: { $0.id == ids[0] }) else { continue }
                    let mine = incoming.filter { idSet.contains($0.id) }
                    guard let minimum = Self.minimumVersion(of: item, id: ids[0],
                                                            priority: mine.map(\.priority).max() ?? 0,
                                                            createdAt: mine.first?.createdAt) else { continue }
                    incoming.removeAll { idSet.contains($0.id) }
                    incoming.insert(minimum, at: min(at, incoming.count))
                    bad.swaps.removeAll { $0.minimumID == ids[0] }
                    bad.swaps.append(.init(minimumID: ids[0], originals: mine, unticked: Self.liftUntick(ids[0], in: &r)))
                }
                r.badDay = bad
            }
            for c in incoming {
                r.tasks.removeAll { $0.id == c.id }
                r.tasks.append(c)
            }
        }
    }

    func validateBadDay(_ bad: BadDayRecord) throws {
        var seen = Set<UUID>()
        for swap in bad.swaps {
            guard seen.insert(swap.minimumID).inserted, !swap.originals.isEmpty else {
                throw CoachPilotError.invalidRecord("badDay")
            }
            for t in swap.originals { try t.validate() }
        }
    }
}


public enum HabitText {

    public static func votes(_ n: Int) -> String { "Bu hafta \(n) oy" }






    public static func week(_ w: CoachPilotState.HabitWeek, flexible: Bool = false) -> String {
        let head = flexible ? "Bu hafta \(w.doneDays) / \(w.dueDays)" : votes(w.doneDays)
        guard w.targetMinutes > 0 else { return head }
        let planned = w.minutes - w.logged
        if planned <= 0 { return head + (flexible || w.logged > 0 ? " · " : " · planlı ") + "\(w.minutes) / \(w.targetMinutes) dk" }
        if w.logged == 0 { return head + " · planlı \(w.minutes) / \(w.targetMinutes) dk" }
        return head + " · \(w.minutes) / \(w.targetMinutes) dk (\(planned) dk planlı)"
    }




    public static func coachLines(_ state: CoachPilotState, weekOf day: LocalDay) -> String? {


        let all = state.routine?.items ?? []
        let items = all.filter { $0.weekly != nil || $0.habit != nil } + all.filter { $0.weekly == nil && $0.habit == nil }
        guard !items.isEmpty else { return nil }
        return "Alışkanlıklar (işaretli günün süresi planlanan süredir, ölçüm değil; \"kendi girdiği\" dakikalar gerçektir): "
            + items.prefix(20).map { coachLine($0, state.habitWeek($0, weekOf: day)) }.joined(separator: "; ")
            + (items.count > 20 ? "; ve \(items.count - 20) alışkanlık daha" : "")
    }




    public static func coachLine(_ item: DailyRoutine.Item, _ w: CoachPilotState.HabitWeek) -> String {
        let own = w.logged > 0 ? " (\(w.logged) dk kendi girdiği)" : ""
        if let times = item.weekly {
            return "\(item.task.title): haftada \(times) kez \(item.task.minutes) dk, sabit günü yok, günün listesine kendiliğinden girmez; "
                + "bu hafta \(w.doneDays)/\(w.dueDays), \(w.minutes)/\(w.targetMinutes) dk" + own
        }
        return coachLine(item.task.title, w) + own
    }


    public static func coachLine(_ title: String, _ w: CoachPilotState.HabitWeek) -> String {
        "\(title): bu hafta \(w.doneDays)/\(w.dueDays) gün, \(w.minutes)/\(w.targetMinutes) dk"
    }


    public static func missedYesterday(_ habit: DailyRoutine.Habit?) -> String {
        if let m = habit?.minimum { return "Dün kaçtı; bugün en az alt sınırı yap: \(m)" }
        return "Dün kaçtı; iki kere kaçırma."
    }


    public struct PrepNote: Equatable, Sendable {
        public let title: String
        public let body: String
    }




    public static func eveningPrep(_ routine: DailyRoutine?, tomorrow: LocalDay) -> PrepNote? {
        guard let routine else { return nil }
        let due = DailyRoutine.stacked(routine.items.filter { $0.isDue(on: tomorrow) })
        var lines: [String] = []
        for item in due {
            guard let p = item.habit?.prep, !lines.contains(p) else { continue }
            lines.append(p)
        }
        guard !lines.isEmpty else { return nil }
        return PrepNote(title: "Yarına hazırlık", body: lines.joined(separator: " · "))
    }
}
