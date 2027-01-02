import Foundation
import SharedKernel






public enum CoachPilotError: Error, Equatable, Sendable {
    case invalidRecord(String)
    case unknownTask
    case noAcceptedPlan
    case nothingToUndo
    case invalidTask(String)

    case saveFailed(String)

    case stalePreview

    case dayChanged



    case undoConflicts


    case undoUnknownMove
}

public struct CoachPilotState: Codable, Equatable, Sendable {
































































    public static let schemaVersion = 15

    static let operationMemory = 2000

    public var settings: Settings
    public var days: [String: DayRecord]
    public var appliedOperations: [UUID]


    public var routine: DailyRoutine?

    public var routineSkipped: [String: [String]]?



    public var leftoversDismissed: [String: [String]]?


    public var goals: GoalBook?


    public var ownerDefaults: [String]?

    public var away: [AwayDays]?

    public var theme: ThemeBook?

    public var memory: CoachMemory?


    public var schoolStudy: SchoolStudyLedger?

    public init(settings: Settings = .pilotDefault) {
        self.settings = settings
        days = [:]
        appliedOperations = []
    }

    public struct Settings: Codable, Equatable, Sendable {

        public var windowStart: Int
        public var windowEnd: Int
        public var capacity: CapacityRecord


        public var everyDay: [BlockRecord]


        public var timeRules: TimeRules?

        public init(windowStart: Int, windowEnd: Int, capacity: CapacityRecord, everyDay: [BlockRecord] = [],
                    timeRules: TimeRules? = nil) {
            self.timeRules = timeRules
            self.windowStart = windowStart
            self.windowEnd = windowEnd
            self.capacity = capacity
            self.everyDay = everyDay
        }


        public static let pilotDefault = Settings(
            windowStart: 7 * 60, windowEnd: 25 * 60,
            capacity: CapacityRecord(normal: [120, 300, 480], shift: [30, 60, 120], lowEnergy: [60, 150, 240]))



        public func fixed(on day: LocalDay) -> [BlockRecord] {
            everyDay.filter { $0.isOn(day) }.map { $0.resolved(on: day) }
        }

        func validate() throws {
            do { _ = try MinuteRange(start: windowStart, end: windowEnd) } catch {
                throw CoachPilotError.invalidRecord("window")
            }
            _ = try capacity.table()
            for b in everyDay { try b.validate() }
            do { try timeRules?.validate() } catch { throw CoachPilotError.invalidRecord("timeRules") }
        }
    }


    public struct CapacityRecord: Codable, Equatable, Sendable {
        public var normal: [Int]
        public var shift: [Int]
        public var lowEnergy: [Int]

        public init(normal: [Int], shift: [Int], lowEnergy: [Int]) {
            self.normal = normal
            self.shift = shift
            self.lowEnergy = lowEnergy
        }

        func table() throws -> CapacityTable {
            func row(_ v: [Int]) throws -> [PlanLevel: Int] {
                guard v.count == 3 else { throw CoachPilotError.invalidRecord("capacity") }
                return [.c: v[0], .b: v[1], .a: v[2]]
            }
            do {
                return try CapacityTable([.normal: try row(normal), .shift: try row(shift), .lowEnergy: try row(lowEnergy)])
            } catch let e as CoachPilotError {
                throw e
            } catch {
                throw CoachPilotError.invalidRecord("capacity")
            }
        }
    }

    public struct TaskRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var title: String
        public var minutes: Int
        public var priority: Int

        public var tier: String

        public var module: String

        public var routine: Bool?



        public var createdAt: Int?

        public var untimed: Bool?

        public init(id: UUID, title: String, minutes: Int, priority: Int, tier: TaskTier, module: OwnerModule,
                    routine: Bool? = nil, createdAt: Int? = nil, untimed: Bool? = nil) {
            self.untimed = untimed
            self.routine = routine
            self.createdAt = createdAt
            self.id = id
            self.title = title
            self.minutes = minutes
            self.priority = priority
            self.tier = Codes.tier(tier)
            self.module = Codes.module(module)
        }
    }

    public struct BlockRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var title: String

        public var kind: String
        public var start: Int
        public var end: Int




        public var weekdays: [Int]?


        public var prayer: String?

        public static let dhuhr = "dhuhr"

        public init(id: UUID, title: String, kind: BlockKind, start: Int, end: Int, weekdays: [Int]? = nil,
                    prayer: String? = nil) {
            self.prayer = prayer
            self.id = id
            self.title = title
            self.kind = kind == .sleepRest ? "sleepRest" : "fixedObligation"
            self.start = start
            self.end = end
            self.weekdays = weekdays.map { Array(Set($0.filter { (1...7).contains($0) })).sorted() }
                .flatMap { $0.isEmpty || $0.count == 7 ? nil : $0 }
        }


        public func isOn(_ day: LocalDay) -> Bool { weekdays?.contains(day.isoWeekday) ?? true }



        public func resolved(on day: LocalDay) -> BlockRecord {
            guard prayer == Self.dhuhr else { return self }
            var b = self
            let length = max(end - start, 1)
            b.start = PrayerTimes.istanbulDhuhr(on: day)
            b.end = b.start + length
            return b
        }

        func validate() throws {
            _ = try Codes.blockKind(kind)
            do { _ = try MinuteRange(start: start, end: end) } catch { throw CoachPilotError.invalidRecord("block") }
            if let weekdays, weekdays.isEmpty || !weekdays.allSatisfy({ (1...7).contains($0) }) {
                throw CoachPilotError.invalidRecord("block")
            }
            if let prayer, prayer != Self.dhuhr { throw CoachPilotError.invalidRecord("block") }
        }
    }


    public struct TimedRecord: Codable, Equatable, Sendable {
        public var taskID: UUID
        public var start: Int
        public var end: Int



        public var auto: String? = nil

        public var observation: TimingObservation? = nil





        public var minutes: Int? = nil





        public var dayShare: Int? = nil


        public static let saidMinutes = 1...720


        public static func said(_ taskID: UUID, minutes: Int) -> TimedRecord {
            TimedRecord(taskID: taskID, start: 0, end: 0, minutes: minutes)
        }


        public var isUntimed: Bool { minutes != nil }

        init(taskID: UUID, start: Int, end: Int, auto: String? = nil, observation: TimingObservation? = nil,
             minutes: Int? = nil, dayShare: Int? = nil) {
            self.taskID = taskID
            self.start = start
            self.end = end
            self.auto = auto
            self.observation = observation
            self.minutes = minutes
            self.dayShare = dayShare
        }

        private enum CodingKeys: String, CodingKey { case taskID, start, end, auto, observation, minutes, dayShare }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            taskID = try c.decode(UUID.self, forKey: .taskID)
            minutes = try c.decodeIfPresent(Int.self, forKey: .minutes)
            if minutes != nil {

                start = 0
                end = 0
            } else {
                start = try c.decode(Int.self, forKey: .start)
                end = try c.decode(Int.self, forKey: .end)
            }
            auto = try c.decodeIfPresent(String.self, forKey: .auto)


            observation = try? c.decode(TimingObservation.self, forKey: .observation)


            let share = try? c.decodeIfPresent(Int.self, forKey: .dayShare)
            dayShare = auto == ActivityKind.study.rawValue ? share.flatMap { (0...MinuteRange.maxEnd).contains($0) ? $0 : nil } : nil
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(taskID, forKey: .taskID)
            if let minutes {
                try c.encode(minutes, forKey: .minutes)
            } else {
                try c.encode(start, forKey: .start)
                try c.encode(end, forKey: .end)
            }
            try c.encodeIfPresent(auto, forKey: .auto)
            try c.encodeIfPresent(dayShare, forKey: .dayShare)
            try c.encodeIfPresent(observation, forKey: .observation)
        }
    }

    public struct InputRecord: Codable, Equatable, Sendable {
        public var dayType: String
        public var level: String
        public var windowStart: Int
        public var windowEnd: Int
        public var capacity: CapacityRecord
        public var tasks: [TaskRecord]
        public var fixed: [BlockRecord]
        public var completed: [TimedRecord]
        public var locks: [TimedRecord]
        public var notBefore: Int


        public var limitByCapacity: Bool?
        public var gapMinutes: Int?

        public var studyLatestEnd: Int?


        public var rules: Int?

        public var timeRules: TimeRules?

        public var form: String?

        public var studyOnly: [Int]?
    }


    public static let studyLatestEnd = 24 * 60 + 30



    public static let planBreakMinutes = 10

    public struct AcceptedRecord: Codable, Equatable, Sendable {
        public var revisionID: UUID
        public var input: InputRecord


        public var restores: UUID?







        public var replaced: [UUID]?
        public var added: [UUID]?


        public var late: [LateRecord]?


        public var untimed: [TaskRecord]?



        public var recalled: [LateRecord]?
        public var untimedOff: [TaskRecord]?

        public var carried: Bool?


        public var started: UUID?
        public var nightBefore: Int?

        public var startedUntimed: Bool?

        public var studyWas: DayStudyParts?




        public var factsWere: DayFactsChange?


        public var changed: [ChangedTask]?


        public var resized: [LateRecord]?



        public var left: [LeftTask]?





        public var firstWas: FirstPlanState?


        public var studyBecame: DayStudyParts?





        public var noted: Int?
        static let notes = 1

        public init(revisionID: UUID, input: InputRecord, restores: UUID? = nil,
                    replaced: [UUID]? = nil, added: [UUID]? = nil, late: [LateRecord]? = nil, untimed: [TaskRecord]? = nil,
                    recalled: [LateRecord]? = nil, untimedOff: [TaskRecord]? = nil, carried: Bool? = nil) {
            self.carried = carried
            self.recalled = recalled
            self.untimedOff = untimedOff
            self.late = late
            self.untimed = untimed
            self.revisionID = revisionID
            self.input = input
            self.restores = restores
            self.replaced = replaced
            self.added = added
            left = []
        }
    }


    public struct FixedMove: Codable, Equatable, Sendable {
        public var from: UUID
        public var to: UUID
        public init(from: UUID, to: UUID) { self.from = from; self.to = to }
    }

    public struct FirstPlanState: Codable, Equatable, Sendable {
        public var locks: [TimedRecord]
        public var tasks: [TaskRecord]
    }

    public struct ChangedTask: Codable, Equatable, Sendable {

        public var was: TaskRecord
        public var became: TaskRecord
    }



    public struct LeftTask: Codable, Equatable, Sendable {
        public var was: TaskRecord
        public var lock: TimedRecord?
        public var there: TaskRecord?

        public var nextPlan: UUID?

        public var skipped: Bool?
    }


    public struct LateRecord: Codable, Equatable, Sendable {
        public var task: TaskRecord
        public var lock: TimedRecord
    }


    public struct DayFactsChange: Codable, Equatable, Sendable {
        public struct Facts: Codable, Equatable, Sendable {
            var fixed: [BlockRecord]
            var fixedMarks: [String: String]?
            var dayType: String
            var level: String?
            var studyDay: String?
            var woke: Int?
            var outing: DayOuting?
            var refused: [String]?
            var form: String?
            var until: Int?
            init(_ r: DayRecord) {
                fixed = r.fixed; fixedMarks = r.fixedMarks; dayType = r.dayType; level = r.level; studyDay = r.studyDay
                woke = r.woke; outing = r.outing; refused = r.refused; form = r.form; until = r.until
            }
        }
        public var was: Facts
        public var became: Facts

        public var moved: [FixedMove]?
        init?(before: DayRecord, after: DayRecord, moved: [FixedMove] = []) {
            was = Facts(before); became = Facts(after)
            if was == became { return nil }
            self.moved = moved
        }





        func putBack(in r: inout DayRecord) {
            var marks = r.fixedMarks ?? [:]
            let ids = Set(was.fixed.map(\.id)).union(became.fixed.map(\.id))
            func stands(_ id: UUID) -> Bool {
                r.fixed.first { $0.id == id } == became.fixed.first { $0.id == id } && marks[id.uuidString] == became.fixedMarks?[id.uuidString]
            }


            func heir(_ old: BlockRecord) -> BlockRecord? {
                let fresh = became.fixed.filter { b in !was.fixed.contains { $0.id == b.id } && TaskShaping.matchKey(b.title) == TaskShaping.matchKey(old.title) }
                return fresh.count == 1 ? fresh[0] : nil
            }
            let standing = Dictionary(uniqueKeysWithValues: ids.map { ($0, stands($0)) })




            func markStands(_ id: UUID) -> Bool { marks[id.uuidString] == became.fixedMarks?[id.uuidString] }
            func oldStands(_ id: UUID) -> Bool { ids.contains(id) ? standing[id] == true : markStands(id) }
            var held = Set<UUID>()
            for m in moved ?? [] {
                let group = (moved ?? []).filter { $0.to == m.to }.map(\.from)
                let newStands = ids.contains(m.to) ? standing[m.to] == true : markStands(m.to)
                if !newStands || !group.allSatisfy(oldStands) { held.formUnion(group + [m.to]) }
            }
            for id in ids {
                let key = id.uuidString
                let old = was.fixed.first { $0.id == id }
                guard standing[id] == true, !held.contains(id) else { continue }

                if moved == nil, let old, !became.fixed.contains(where: { $0.id == id }) {
                    guard let new = heir(old), standing[new.id] == true else { continue }
                }
                r.fixed.removeAll { $0.id == id }
                if let old { r.fixed.append(old) }
                marks[key] = was.fixedMarks?[key]
            }

            for key in Set((was.fixedMarks ?? [:]).keys).union((became.fixedMarks ?? [:]).keys) where !ids.contains(where: { $0.uuidString == key }) {
                if held.contains(where: { $0.uuidString == key }) { continue }
                if marks[key] == became.fixedMarks?[key] { marks[key] = was.fixedMarks?[key] }
            }
            r.fixedMarks = marks.isEmpty ? (was.fixedMarks == nil || r.fixedMarks == nil ? nil : [:]) : marks
            if r.fixedMarks?.isEmpty == true, was.fixedMarks == nil { r.fixedMarks = nil }
            if r.dayType == became.dayType { r.dayType = was.dayType }
            if r.level == became.level { r.level = was.level }
            if r.studyDay == became.studyDay { r.studyDay = was.studyDay }
            if r.woke == became.woke { r.woke = was.woke }
            if r.outing == became.outing { r.outing = was.outing }
            if r.refused == became.refused { r.refused = was.refused }
            if r.form == became.form { r.form = was.form }
            if r.until == became.until { r.until = was.until }
        }
    }

    public struct DayRecord: Codable, Equatable, Sendable {
        public var dayType: String = "normal"

        public var level: String?
        public var tasks: [TaskRecord] = []
        public var fixed: [BlockRecord] = []
        public var completed: [TimedRecord] = []
        public var locks: [TimedRecord] = []


        public var accepted: [AcceptedRecord] = []


        public var notes: DayNotes?


        public var badDay: BadDayRecord?


        public var ownerUnticked: [UUID]?


        public var studyDay: String?


        public var postponeReasons: [String: String]?



        public var fixedMarks: [String: String]?


        public var woke: Int?


        public var outing: DayOuting?


        public var refused: [String]?


        public var habitLogs: [HabitLog]?

        public var form: String?


        public var studyAsked: Int?


        public var studyBefore: Int?



        public var studyNight: Int?


        public var timerLinks: [String: UUID]?



        public var tickedBy: [String: [String: Int]]?




        public var typedBefore: [String: Int]?


        public var until: Int?

        public init() {}
    }

    public enum FixedMark: String, Sendable { case done, skipped }

    public func fixedMark(_ id: UUID, on day: LocalDay) -> FixedMark? {
        record(for: day).fixedMarks?[id.uuidString].flatMap(FixedMark.init(rawValue:))
    }






    public func weeklyFixed(on day: LocalDay) -> [BlockRecord] {
        let own = Set(record(for: day).fixed.map(\.id))
        return settings.fixed(on: day).filter { !own.contains($0.id) }
    }





    mutating func keepMarkedTimes(leaving old: [BlockRecord], for new: [BlockRecord]) {
        let gone = old.filter { !new.contains($0) }
        guard !gone.isEmpty else { return }
        for (key, record) in days {
            guard let marks = record.fixedMarks, !marks.isEmpty, let day = try? Self.day(fromKey: key) else { continue }
            let kept = gone.filter { b in
                marks[b.id.uuidString] != nil && b.isOn(day) && !record.fixed.contains { $0.id == b.id }
            }
            if !kept.isEmpty { days[key]?.fixed.append(contentsOf: kept.map { $0.resolved(on: day) }) }
        }
    }



    public func fixedBlocks(on day: LocalDay) -> [BlockRecord] {
        let r = record(for: day)
        let skipped = Set((r.fixedMarks ?? [:]).filter { $0.value == FixedMark.skipped.rawValue }.keys)
        return (weeklyFixed(on: day) + r.fixed).filter { !skipped.contains($0.id.uuidString) }
    }




    public func lockedOtherWork(on day: LocalDay) -> [Range<Int>] {
        let r = record(for: day), done = Set(r.completed.map(\.taskID))
        return r.locks.compactMap { l in
            guard l.start < l.end, !done.contains(l.taskID),
                  let task = r.tasks.first(where: { $0.id == l.taskID }), task.module != "study" else { return nil }
            return l.start..<l.end
        }
    }


    @discardableResult
    public mutating func markFixed(_ id: UUID, _ mark: FixedMark?, on day: LocalDay, operationID: OperationID) -> Bool {
        guard (weeklyFixed(on: day) + record(for: day).fixed).contains(where: { $0.id == id }),
              fixedMark(id, on: day) != mark else { return false }
        return change(day, operationID) { r in
            var marks = r.fixedMarks ?? [:]
            marks[id.uuidString] = mark?.rawValue
            r.fixedMarks = marks.isEmpty ? nil : marks
        }
    }






    @discardableResult
    public mutating func markFixed(_ id: UUID, _ mark: FixedMark?, shownDay: LocalDay, on day: LocalDay,
                                   operationID: OperationID) throws -> Bool {
        guard day == shownDay else { throw CoachPilotError.dayChanged }
        return markFixed(id, mark, on: day, operationID: operationID)
    }
}



extension CoachPilotState {
    public func record(for day: LocalDay) -> DayRecord {
        days[day.description] ?? DayRecord()
    }

    public func dayType(for day: LocalDay) throws -> DayType { try Codes.dayType(record(for: day).dayType) }




    public func level(for day: LocalDay) throws -> PlanLevel {
        let r = record(for: day)
        if let l = r.level { _ = try Codes.level(l) }
        _ = try Codes.dayType(r.dayType)
        return .a
    }




    public func title(of taskID: RecordID, on day: LocalDay) -> String? {
        let r = record(for: day)
        if let listed = r.tasks.first(where: { $0.id == taskID.rawValue }) { return listed.title }
        return r.accepted.flatMap(\.input.tasks).last { $0.id == taskID.rawValue }?.title
    }



    public func ringsAtStart(_ item: TodayItem, on day: LocalDay, nowMinute: Int) -> Bool {
        planForm(on: day).showsTimes && item.state == .upcoming && item.range.start > nowMinute
            && !mealIDs(on: day).contains(item.taskID.rawValue) && planItemIsCurrent(item.taskID, range: item.range, on: day)
    }





    public mutating func markDoneAsPlanned(_ id: RecordID, range: MinuteRange, on day: LocalDay, nowMinute: Int,
                                           operationID: OperationID) throws -> Bool {
        if nowMinute < range.end || mealIDs(on: day).contains(id.rawValue) {
            return try tickDone(id, minutes: range.duration, on: day, operationID: operationID)
        }
        return try markDone(id, start: range.start, end: range.end, on: day, operationID: operationID)
    }





    public func planItemIsCurrent(_ taskID: RecordID, range: MinuteRange, on day: LocalDay) -> Bool {
        record(for: day).tasks.contains { $0.id == taskID.rawValue && $0.minutes == range.duration }
    }

    public struct CarryCandidate: Equatable, Sendable {
        public let from: LocalDay
        public let task: TaskRecord
    }


    static let leftoverDays = 7











    public func unfinished(before day: LocalDay) -> [CarryCandidate] {
        let completedAnywhere = Set(days.values.flatMap { $0.completed.map(\.taskID) })
        let dismissed = Set((leftoversDismissed ?? [:]).values.flatMap { $0 })
        let todayTasks = record(for: day).tasks
        var seen = Set(todayTasks.map(\.id))

        var titleDay: [String: LocalDay] = [:]
        for t in todayTasks { titleDay[Self.titleKey(t.title)] = day }
        var result: [CarryCandidate] = []
        for back in 1...Self.leftoverDays {
            guard let earlier = try? day.adding(days: -back), let r = days[earlier.description] else { continue }
            for task in r.tasks where !completedAnywhere.contains(task.id) && seen.insert(task.id).inserted {
                guard !routineCopyReplaced(task, from: earlier, days: back) else { continue }
                let key = Self.titleKey(task.title)


                if dismissed.contains(task.id.uuidString) {
                    titleDay[key] = titleDay[key] ?? earlier
                    continue
                }
                if let from = titleDay[key], from != earlier { continue }
                titleDay[key] = earlier
                result.append(CarryCandidate(from: earlier, task: task))
            }
        }
        return result
    }



    func isRoutineCopy(_ task: TaskRecord, on day: LocalDay) -> Bool {
        task.routine == true || (routine?.isRoutineTask(task.id, on: day) ?? false)
    }



    static func titleKey(_ title: String) -> String { TaskShaping.matchKey(title) }




    public mutating func dismissLeftovers(_ taskIDs: Set<UUID>, on day: LocalDay, operationID: OperationID) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        let chosen = unfinished(before: day).filter { taskIDs.contains($0.task.id) }
        guard !chosen.isEmpty else { return false }
        let oldest = (try? day.adding(days: -(Self.leftoverDays + 1)))?.description ?? day.description
        var map = (leftoversDismissed ?? [:]).filter { $0.key >= oldest }


        let keys = Set(chosen.map { Self.titleKey($0.task.title) })
        let completedAnywhere = Set(days.values.flatMap { $0.completed.map(\.taskID) })
        for back in 1...Self.leftoverDays {
            guard let earlier = try? day.adding(days: -back), let r = days[earlier.description] else { continue }
            let same = r.tasks.filter { keys.contains(Self.titleKey($0.title)) && !completedAnywhere.contains($0.id) }
            guard !same.isEmpty else { continue }
            var ids = Set(map[earlier.description] ?? [])
            for t in same { ids.insert(t.id.uuidString) }
            map[earlier.description] = ids.sorted()
        }
        leftoversDismissed = map
        remember(operationID)
        return true
    }


    public func acceptedPlan(for day: LocalDay) throws -> DailyPlan? {
        guard let last = record(for: day).accepted.last else { return nil }
        return DailyPlanner.plan(try Self.input(last.input, day: day))
    }





    public func shownPlan(for day: LocalDay) throws -> DailyPlan? {
        guard let plan = try acceptedPlan(for: day) else { return nil }
        let r = record(for: day)

        let tasks = Set(r.tasks.map(\.id)).union(r.completed.map(\.taskID)).subtracting(r.tasks.filter { $0.untimed == true }.map(\.id))
        let fixed = Set((weeklyFixed(on: day) + r.fixed).map(\.id))
        let items = plan.items.filter { tasks.contains($0.taskID.rawValue) }
        let blocks = plan.blocks.filter {
            $0.kind == .completed || CalendarBusy.isCalendarBlock($0.id.rawValue) || fixed.contains($0.id.rawValue)
        }
        guard items.count != plan.items.count || blocks.count != plan.blocks.count else { return plan }
        let blockIDs = Set(blocks.map(\.id))
        func task(_ id: RecordID) -> Bool { tasks.contains(id.rawValue) }
        let conflicts = plan.conflicts.filter {
            switch $0 {
            case .lockedOverlapsBlock(let t, let b): return task(t) && blockIDs.contains(b)
            case .lockedOverlapsLocked(let a, let b): return task(a) && task(b)
            case .lockedOutsideWindow(let t), .conflictingLock(let t), .lockedStudyTooLate(let t): return task(t)
            case .conflictingBlock(let b): return blockIDs.contains(b)
            default: return true
            }
        }
        return DailyPlan(day: plan.day, dayType: plan.dayType, level: plan.level, items: items,
                         pendingLocks: plan.pendingLocks.filter { task($0.taskID) },
                         overflow: plan.overflow.filter { task($0.taskID) },
                         conflicts: conflicts, rationale: plan.rationale, blocks: blocks)
    }




    func shownInput(_ input: InputRecord, on day: LocalDay) -> InputRecord {
        let r = record(for: day)

        let tasks = Set(r.tasks.map(\.id)).union(r.completed.map(\.taskID)).subtracting(r.tasks.filter { $0.untimed == true }.map(\.id))
        let fixed = Set((weeklyFixed(on: day) + r.fixed).map(\.id))
        var out = input
        out.tasks.removeAll { !tasks.contains($0.id) }
        out.locks.removeAll { !tasks.contains($0.taskID) }
        out.fixed.removeAll { !CalendarBusy.isCalendarBlock($0.id) && !fixed.contains($0.id) }
        return out
    }



    public func preview(for day: LocalDay, nowMinute: Int,
                        calendar: CalendarBusy = .none) throws -> (plan: DailyPlan, diff: PlanDiff?) {
        try preview(of: try previewInput(for: day, nowMinute: nowMinute, calendar: calendar), on: day)
    }


    public func preview(of shown: InputRecord, on day: LocalDay) throws -> (plan: DailyPlan, diff: PlanDiff?) {
        let candidate = DailyPlanner.plan(try Self.input(shown, day: day))
        return (candidate, try acceptedPlan(for: day).map { PlanDiff.between($0, candidate) })
    }


    public func previewInput(for day: LocalDay, nowMinute: Int, calendar: CalendarBusy = .none) throws -> InputRecord {
        try currentInput(for: day, nowMinute: nowMinute, calendar: calendar)
    }






    public struct ListChanges: Equatable, Sendable {
        public let added: [TaskRecord]
        public let removed: Int
        public let changed: Int


        public var calendarClashes: Int = 0
        public var isEmpty: Bool { added.isEmpty && removed == 0 && changed == 0 && calendarClashes == 0 }
    }









    public struct DayStudy: Equatable, Sendable {
        public let accepted: Int?
        public let listed: Int
        public let overflow: Int
        public let unplanned: Int



        public let placed: Int?



        public let waiting: Int



        public let decidedPlaced: Int?
        public init(accepted: Int?, listed: Int, overflow: Int, unplanned: Int, placed: Int? = nil,
                    waiting: Int = 0, decidedPlaced: Int? = nil) {
            self.accepted = accepted
            self.listed = listed
            self.overflow = overflow
            self.unplanned = unplanned
            self.placed = placed
            self.waiting = waiting
            self.decidedPlaced = decidedPlaced
        }


        public var unplaced: Int { overflow + unplanned + waiting }





        public var pastGoal: Int { decidedPlaced ?? accepted ?? listed }



        public var todayGoal: Int { placed ?? listed }
    }


    public func study(on day: LocalDay, runs: [StudyRun] = []) -> DayStudy? {
        let r = record(for: day)
        let tasks = r.tasks.filter { $0.module == "study" }
        let listed = tasks.reduce(0) { $0 + $1.minutes }
        let last = r.accepted.last
        let acceptedTasks = last?.input.tasks.filter { $0.module == "study" } ?? []
        let accepted = last.map { _ in acceptedTasks.reduce(0) { $0 + $1.minutes } }
        guard listed > 0 || (accepted ?? 0) > 0 else { return nil }
        var overflow = 0, unplanned = 0, waiting = 0
        var placed: Int?, decidedPlaced: Int?
        if let plan = try? acceptedPlan(for: day) {

            let done = Set(r.completed.map(\.taskID))
            let open = tasks.filter { !done.contains($0.id) }
            let doneMinutes = tasks.filter { done.contains($0.id) }.reduce(0) { $0 + doneStudyMinutes($1, on: day, runs: runs) }
            let over = Set(plan.overflow.map(\.taskID))
            overflow = open.filter { over.contains(RecordID($0.id)) }.reduce(0) { $0 + $1.minutes }
            let known = Set(acceptedTasks.map(\.id))
            unplanned = open.filter { !known.contains($0.id) }.reduce(0) { $0 + $1.minutes }


            var slot: [UUID: Int] = [:]
            for item in plan.items { slot[item.taskID.rawValue] = item.range.duration }
            let pending = Set(plan.pendingLocks.map(\.taskID.rawValue))
            var openPlaced = 0


            let night = Set(carriedStudy(on: day).map(\.id))
            for t in open where known.contains(t.id) && !night.contains(t.id) {
                if let length = slot[t.id] {
                    openPlaced += min(t.minutes, length)
                    waiting += max(0, t.minutes - length)
                } else if pending.contains(t.id) {
                    waiting += t.minutes
                }
            }
            placed = doneMinutes + openPlaced
            var seen = Set(tasks.filter { done.contains($0.id) }.map(\.id))
            var decided = doneMinutes
            for t in acceptedTasks where !night.contains(t.id) && seen.insert(t.id).inserted {
                if let length = slot[t.id] { decided += min(t.minutes, length) }
            }
            decidedPlaced = decided
        }
        return DayStudy(accepted: accepted, listed: listed, overflow: overflow, unplanned: unplanned, placed: placed,
                        waiting: waiting, decidedPlaced: decidedPlaced)
    }



    public func listChanges(for day: LocalDay, calendar: CalendarBusy = .none) -> ListChanges? {
        let r = record(for: day)
        guard let last = r.accepted.last else { return nil }
        var old: [UUID: TaskRecord] = [:]
        for t in last.input.tasks where old[t.id] == nil { old[t.id] = t }
        let now = Set(r.tasks.map(\.id))

        let added = r.tasks.filter { old[$0.id] == nil && $0.untimed != true }
        let removed = old.keys.filter { !now.contains($0) }.count
        var changed = r.tasks.filter { t in old[t.id].map { $0 != t } ?? false }.count

        let doneNow = Set(r.completed.map(\.taskID))
        changed += Set(last.input.completed.map(\.taskID)).filter { !doneNow.contains($0) && now.contains($0) }.count



        let fixedNow = fixedBlocks(on: day).filter { !CalendarBusy.isCalendarBlock($0.id) }
        let fixedThen = last.input.fixed.filter { !CalendarBusy.isCalendarBlock($0.id) }


        func same(_ a: BlockRecord, _ b: BlockRecord) -> Bool {
            a.id == b.id && a.title == b.title && a.start == b.start && a.end == b.end && a.kind == b.kind
        }
        if fixedNow.count != fixedThen.count || !fixedNow.allSatisfy({ n in fixedThen.contains { same(n, $0) } }) {
            changed += 1
        }
        var result = ListChanges(added: added, removed: removed, changed: changed)
        result.calendarClashes = calendarClashes(on: day, calendar: calendar)
        return result
    }




    func calendarClashes(on day: LocalDay, calendar: CalendarBusy) -> Int {
        guard !calendar.entries.isEmpty, let window = try? MinuteRange(start: min(settings.windowStart, MinuteRange.rolloverMinute), end: windowEnd(on: day)),
              let plan = try? acceptedPlan(for: day) else { return 0 }
        let busy = calendar.ranges(in: window)
        let done = Set(record(for: day).completed.map(\.taskID))
        return plan.items.filter { item in
            !done.contains(item.taskID.rawValue) && busy.contains { $0.overlaps(item.range) }
        }.count
    }





    public func mealIDs(on day: LocalDay) -> Set<UUID> {
        let r = record(for: day), held = Set(r.locks.map(\.taskID))
        return Set(r.tasks.filter { Self.isMeal($0.title, module: $0.module) && !held.contains($0.id) }.map(\.id))
    }


    public static func isMeal(_ title: String, module: String) -> Bool {
        module != Codes.module(.study) && TaskShaping.timedKind(forTitle: title, module: .life) == .dinner
    }


    public static func mealIDs(in input: InputRecord) -> Set<UUID> {
        let held = Set(input.locks.map(\.taskID))
        return Set(input.tasks.filter { isMeal($0.title, module: $0.module) && !held.contains($0.id) }.map(\.id))
    }




    public func carriedStudy(on day: LocalDay) -> [TaskRecord] {
        guard let before = try? day.adding(days: -1) else { return [] }
        let ids = Set(record(for: before).accepted.flatMap { ($0.late ?? []).map(\.task.id) })
        return record(for: day).tasks.filter { ids.contains($0.id) && $0.module == Codes.module(.study) }
    }

    public func board(for day: LocalDay, nowMinute: Int, activeTaskID: RecordID? = nil) throws -> TodayBoard? {
        guard let plan = try shownPlan(for: day) else { return nil }
        let completed = record(for: day).completed
        var ranges: [RecordID: MinuteRange] = [:]

        for c in completed where c.auto == nil && !c.isUntimed {
            ranges[RecordID(c.taskID)] = try? MinuteRange(start: c.start, end: c.end)
        }
        let done = Set(completed.map { RecordID($0.taskID) })



        let said = Set(completed.filter(\.isUntimed).map { RecordID($0.taskID) })
        let withdrawn = Set(plan.blocks.filter { $0.kind == .completed && (!done.contains($0.id) || said.contains($0.id)) }
            .map(\.id))
        return TodayBoard.build(plan: plan, nowMinute: nowMinute, completedTaskIDs: done,
                                activeTaskID: activeTaskID, completedRanges: ranges, withdrawn: withdrawn,
                                loose: Set(mealIDs(on: day).map { RecordID($0) }))
    }

    func currentInput(for day: LocalDay, nowMinute: Int, calendar: CalendarBusy = .none) throws -> InputRecord {
        let r = record(for: day)



        let opens = min(settings.windowStart, r.locks.map(\.start).min() ?? settings.windowStart)
        let finished = Set(r.completed.map(\.taskID))


        let kept = r.accepted.last?.input.locks ?? []
        let standing = r.locks.filter { !finished.contains($0.taskID) && kept.contains($0) }
            .compactMap { try? MinuteRange(start: $0.start, end: $0.end) }
        let busy = (try? MinuteRange(start: opens, end: windowEnd(on: day))).map { calendar.blocks(in: $0, standing: standing) } ?? []

        let outing = r.outing?.blocks ?? []


        let wake = settings.timeRules?.enabled == true ? settings.timeRules?.wakeBufferMinutes ?? 0 : 0
        let early = r.locks.contains { $0.start < settings.windowStart } ? settings.windowStart + wake : 0
        let ready = max(r.woke.map { $0 + (settings.timeRules?.wakeBufferMinutes ?? 30) } ?? 0, early)


        let done = Set(r.completed.map(\.taskID))
        let placed = r.tasks.filter { $0.untimed != true || done.contains($0.id) }
        return InputRecord(dayType: r.dayType, level: Codes.level(try level(for: day)),
                           windowStart: opens,
                           windowEnd: windowEnd(on: day),
                           capacity: settings.capacity, tasks: placed, fixed: fixedBlocks(on: day) + outing + busy,
                           completed: r.completed, locks: r.locks,
                           notBefore: min(max(nowMinute, ready, 0), MinuteRange.maxEnd),
                           limitByCapacity: false, gapMinutes: Self.planBreakMinutes,
                           studyLatestEnd: studyEnd(on: day), rules: PlanningInput.currentRules,
                           timeRules: settings.timeRules?.enabled == true ? settings.timeRules : nil,
                           form: r.form, studyOnly: r.outing?.studySpan)
    }

    static func input(_ r: InputRecord, day: LocalDay) throws -> PlanningInput {
        func range(_ s: Int, _ e: Int, _ what: String) throws -> MinuteRange {
            do { return try MinuteRange(start: s, end: e) } catch { throw CoachPilotError.invalidRecord(what) }
        }
        if let g = r.gapMinutes, !(0...120).contains(g) { throw CoachPilotError.invalidRecord("gap") }
        if let e = r.studyLatestEnd, !(1...MinuteRange.maxEnd).contains(e) { throw CoachPilotError.invalidRecord("studyEnd") }
        if let v = r.rules, !(0...PlanningInput.currentRules).contains(v) { throw CoachPilotError.invalidRecord("rules") }
        do { try r.timeRules?.validate() } catch { throw CoachPilotError.invalidRecord("timeRules") }
        if let f = r.form, PlanForm(rawValue: f) == nil { throw CoachPilotError.invalidRecord("form") }
        let studyOnly = try r.studyOnly.map { span -> MinuteRange in
            guard span.count == 2 else { throw CoachPilotError.invalidRecord("studyOnly") }
            return try range(span[0], span[1], "studyOnly")
        }


        let rules = r.rules ?? (r.studyLatestEnd != nil ? 2 : (r.limitByCapacity == false ? 1 : 0))




        let untimed = Set(r.completed.filter { $0.isUntimed || (rules >= 4 && $0.auto != nil) }.map(\.taskID))
        let tasks = try r.tasks.filter { !untimed.contains($0.id) }.map { t -> PlanTask in
            do {
                let module = try Codes.module(t.module)
                return try PlanTask(id: RecordID(t.id), module: module, durationMinutes: t.minutes,
                                    priority: t.priority, tier: try Codes.tier(t.tier), isRoutine: t.routine ?? false,
                                    timedKind: r.timeRules == nil ? nil
                                        : TaskShaping.timedKind(forTitle: t.title, module: module, rules: rules),
                                    addedAtNight: rules >= 7 && (t.createdAt ?? 0) >= 24 * 60)
            } catch let e as CoachPilotError {
                throw e
            } catch {
                throw CoachPilotError.invalidRecord("task")
            }
        }
        let fixed = try r.fixed.map {
            ProtectedBlock(id: RecordID($0.id), kind: try Codes.blockKind($0.kind), range: try range($0.start, $0.end, "block"))
        }
        let done = try r.completed.filter { !untimed.contains($0.taskID) }.map {
            ProtectedBlock(id: RecordID($0.taskID), kind: .completed, range: try range($0.start, $0.end, "completion"))
        }
        for c in r.completed where untimed.contains(c.taskID) {
            if let m = c.minutes {
                guard TimedRecord.saidMinutes.contains(m) else { throw CoachPilotError.invalidRecord("completion") }
            } else {
                _ = try range(c.start, c.end, "completion")
            }
        }

        if r.locks.contains(where: \.isUntimed) { throw CoachPilotError.invalidRecord("lock") }
        let locks = try r.locks.filter { !untimed.contains($0.taskID) }.map {
            LockedPlacement(taskID: RecordID($0.taskID), range: try range($0.start, $0.end, "lock"))
        }
        return PlanningInput(day: day, dayType: try Codes.dayType(r.dayType), level: try Codes.level(r.level),
                             window: try range(r.windowStart, r.windowEnd, "window"),
                             capacity: try r.capacity.table(), blocks: fixed + done, locked: locks,
                             tasks: tasks, notBefore: r.notBefore,
                             limitByCapacity: r.limitByCapacity ?? true, gapMinutes: r.gapMinutes ?? 0,
                             studyLatestEnd: r.studyLatestEnd, rules: rules, timeRules: r.timeRules, studyOnly: studyOnly)
    }
}



extension CoachPilotState {
    public func validate() throws {
        try settings.validate()
        try schoolStudy?.validate()
        try validateRoutine()
        for (key, ids) in leftoversDismissed ?? [:] {
            _ = try Self.day(fromKey: key)
            for id in ids where UUID(uuidString: id) == nil { throw CoachPilotError.invalidRecord("leftoversDismissed") }
        }
        for (key, r) in days {
            let day = try Self.day(fromKey: key)
            _ = try Codes.dayType(r.dayType)
            if let l = r.level { _ = try Codes.level(l) }
            for t in r.tasks { try t.validate() }
            for b in r.fixed { try b.validate() }
            for c in r.completed + r.locks {
                if let m = c.minutes {

                    guard TimedRecord.saidMinutes.contains(m), !r.locks.contains(c) else {
                        throw CoachPilotError.invalidRecord("time")
                    }
                    continue
                }
                do { _ = try MinuteRange(start: c.start, end: c.end) } catch { throw CoachPilotError.invalidRecord("time") }
            }


            for a in r.accepted { _ = try Self.input(a.input, day: day) }
            try r.notes?.validate()
            if let bad = r.badDay { try validateBadDay(bad) }
            try Self.validateHabitLogs(r.habitLogs)
            if let k = r.studyDay, StudyDayKind(rawValue: k) == nil { throw CoachPilotError.invalidRecord("studyDay") }
            for (id, mark) in r.fixedMarks ?? [:] where UUID(uuidString: id) == nil || FixedMark(rawValue: mark) == nil {
                throw CoachPilotError.invalidRecord("fixedMarks")
            }
            try r.validateDayFacts()
            for (id, reason) in r.postponeReasons ?? [:] {
                guard UUID(uuidString: id) != nil, PostponeReason(rawValue: reason) != nil else {
                    throw CoachPilotError.invalidRecord("postponeReasons")
                }
            }
        }
        if let goals { try goals.validate() }
        if let memory, !memory.validate() { throw CoachPilotError.invalidRecord("memory") }
        if let theme, !theme.validate() { throw CoachPilotError.invalidRecord("theme") }
        try validateAway()
    }

    static func day(fromKey key: String) throws -> LocalDay {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let day = try? LocalDay(year: parts[0], month: parts[1], day: parts[2]),
              day.description == key else { throw CoachPilotError.invalidRecord("day") }
        return day
    }
}

extension CoachPilotState.TaskRecord {
    func validate() throws {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw CoachPilotError.invalidTask("title") }
        guard (1...(24 * 60)).contains(minutes) else { throw CoachPilotError.invalidTask("minutes") }
        guard (-10_000...10_000).contains(priority) else { throw CoachPilotError.invalidTask("priority") }
        _ = try Codes.tier(tier)
        _ = try Codes.module(module)
        if let m = createdAt, !(0...MinuteRange.maxEnd).contains(m) { throw CoachPilotError.invalidTask("createdAt") }
    }
}






extension CoachPilotState {
    public mutating func setDayType(_ type: DayType, level: PlanLevel?, on day: LocalDay, operationID: OperationID) -> Bool {
        change(day, operationID) { r in
            r.dayType = Codes.dayType(type)
            r.level = level.map(Codes.level)
        }
    }

    public mutating func addTask(_ task: TaskRecord, on day: LocalDay, operationID: OperationID) throws -> Bool {
        try task.validate()
        return change(day, operationID) { r in
            r.tasks.removeAll { $0.id == task.id }
            r.tasks.append(task)
        }
    }




    public mutating func addSuggestedTasks(_ tasks: [TaskRecord], on day: LocalDay, origin: UUID) throws -> Bool {
        guard !tasks.isEmpty, tasks.map(\.id) == WorkCode.partIDs(tasks.count, origin: origin)
        else { throw CoachPilotError.invalidRecord("suggestion") }
        for task in tasks { try task.validate() }
        let ids = Set(tasks.map(\.id))
        let existing = record(for: day).tasks.filter { ids.contains($0.id) }
        if !existing.isEmpty || appliedOperations.contains(origin) {
            guard existing.count == tasks.count, tasks.allSatisfy({ task in
                existing.contains { $0.id == task.id && $0.title == task.title && $0.minutes == task.minutes
                    && $0.module == task.module && $0.untimed == task.untimed }
            }) else { throw CoachPilotError.invalidRecord("suggestion") }
            return false
        }
        return change(day, OperationID(origin)) { $0.tasks.append(contentsOf: tasks) }
    }






    public mutating func carryOver(_ taskIDs: Set<UUID>, to day: LocalDay, nowMinute: Int? = nil,
                                   operationID: OperationID) -> Bool {
        let moving = unfinished(before: day).filter { taskIDs.contains($0.task.id) }.map { c -> TaskRecord in
            var t = c.task
            t.createdAt = nowMinute

            t.routine = nil
            return t
        }
        guard !moving.isEmpty else { return false }
        return change(day, operationID) { r in r.tasks.append(contentsOf: moving) }
    }



    public mutating func removeTask(_ taskID: RecordID, on day: LocalDay, operationID: OperationID) -> Bool {
        change(day, operationID) { r in
            r.tasks.removeAll { $0.id == taskID.rawValue }
            r.locks.removeAll { $0.taskID == taskID.rawValue }
        }
    }






    public mutating func reorderTasks(_ orderedIDs: [UUID], on day: LocalDay, operationID: OperationID) -> Bool {
        let current = record(for: day).tasks
        var seen = Set<UUID>()
        let ids = orderedIDs.filter { id in current.contains { $0.id == id } && seen.insert(id).inserted }
        let count = ids.count
        let wanted = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, count - $0) })
        guard current.contains(where: { t in wanted[t.id].map { $0 != t.priority } ?? false }) else { return false }
        return change(day, operationID) { r in
            for i in r.tasks.indices {
                if let p = wanted[r.tasks[i].id] { r.tasks[i].priority = p }
            }
        }
    }



    public mutating func updateSettings(_ new: Settings, operationID: OperationID) throws -> Bool {
        try new.validate()
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        keepMarkedTimes(leaving: settings.everyDay, for: new.everyDay)
        settings = new
        remember(operationID)
        return true
    }




    public mutating func removeFixedBlock(_ id: UUID, on day: LocalDay, operationID: OperationID) -> Bool {
        let weekly = settings.fixed(on: day).contains { $0.id == id }
        return change(day, operationID) { r in
            r.fixed.removeAll { $0.id == id }
            if !weekly, r.fixedMarks?[id.uuidString] != nil {
                r.fixedMarks?[id.uuidString] = nil
                if r.fixedMarks?.isEmpty == true { r.fixedMarks = nil }
            }
        }
    }

    public mutating func addFixedBlock(_ block: BlockRecord, on day: LocalDay, operationID: OperationID) throws -> Bool {
        try block.validate()
        return change(day, operationID) { r in
            r.fixed.removeAll { $0.id == block.id }
            r.fixed.append(block)
        }
    }


    public enum EventUpdate: Equatable, Sendable {
        case unchanged, changed(overflow: Int), decision(String)
    }



    public mutating func replanForEvent(on day: LocalDay, nowMinute: Int, calendar: CalendarBusy,
                                        timerRunning: Bool = false, operationID: OperationID,
                                        revisionID: RevisionID) throws -> EventUpdate {
        let record = record(for: day)
        guard !appliedOperations.contains(operationID.rawValue) else { return .unchanged }
        let input = try previewInput(for: day, nowMinute: nowMinute, calendar: calendar)
        let active = fixedBlocks(on: day).filter { fixedMark($0.id, on: day) == nil }
        if let conflict = calendar.reservationConflict(in: input, fixed: active) { return .decision(conflict) }
        let done = Set(record.completed.map(\.taskID))
        guard hasOwnPlan(on: day),
              input.tasks.contains(where: { !done.contains($0.id) }) else { return .unchanged }
        let next = try preview(of: input, on: day).plan
        guard next.conflicts.isEmpty else { return .decision("Sabit saatler çakışıyor. Hangi saati değiştirelim?") }
        if timerRunning, let previous = try acceptedPlan(for: day),
           previous.items.contains(where: { item in
               !done.contains(item.taskID.rawValue) && item.range.start <= nowMinute && nowMinute < item.range.end
                   && record.tasks.contains { $0.id == item.taskID.rawValue && $0.module == Codes.module(.study) }
                   && !next.items.contains { $0.taskID == item.taskID && $0.range == item.range }
           }) {
            return .decision("Süren dersin saati değişeceği için planı korudum. Ders bitince planı güncelle.")
        }
        if record.accepted.last?.input == input { return .unchanged }
        guard try accept(input, on: day, operationID: operationID, revisionID: revisionID, calendar: calendar) else {
            return .unchanged
        }
        return .changed(overflow: next.overflow.count)
    }

    @discardableResult
    public mutating func acceptPreview(on day: LocalDay, nowMinute: Int, operationID: OperationID,
                                       revisionID: RevisionID, calendar: CalendarBusy = .none) throws -> Bool {
        try accept(try previewInput(for: day, nowMinute: nowMinute, calendar: calendar), on: day,
                   operationID: operationID, revisionID: revisionID, calendar: calendar)
    }






    public mutating func accept(_ shown: InputRecord, on day: LocalDay, operationID: OperationID,
                                revisionID: RevisionID, calendar: CalendarBusy = .none) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        guard try previewInput(for: day, nowMinute: shown.notBefore, calendar: calendar) == shown else {
            throw CoachPilotError.stalePreview
        }
        if !calendar.reservations.isEmpty {
            let active = fixedBlocks(on: day).filter { fixedMark($0.id, on: day) == nil }
            guard calendar.reservationConflict(in: shown, fixed: active) == nil else { throw CoachPilotError.stalePreview }
        }
        _ = try Self.input(shown, day: day)
        return change(day, operationID) { r in
            var version = AcceptedRecord(revisionID: revisionID.rawValue, input: shown)
            if r.accepted.isEmpty { version.firstWas = FirstPlanState(locks: r.locks, tasks: []) }
            version.noted = AcceptedRecord.notes
            r.accepted.append(version)
        }
    }



    public mutating func updateSettings(_ new: Settings, todayFixed: [BlockRecord], on day: LocalDay,
                                        operationID: OperationID) throws -> Bool {
        try new.validate()
        for b in todayFixed { try b.validate() }
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        keepMarkedTimes(leaving: settings.everyDay, for: new.everyDay)
        settings = new
        let weekly = Set(new.fixed(on: day).map(\.id)), kept = Set(todayFixed.map(\.id))
        return change(day, operationID) { r in

            for gone in r.fixed.map(\.id) where !kept.contains(gone) && !weekly.contains(gone) {
                r.fixedMarks?[gone.uuidString] = nil
            }
            if r.fixedMarks?.isEmpty == true { r.fixedMarks = nil }
            r.fixed = todayFixed
        }
    }




    public mutating func accept(_ shown: InputRecord, shownOn: LocalDay, today: LocalDay,
                                operationID: OperationID, revisionID: RevisionID,
                                calendar: CalendarBusy = .none) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        guard shownOn == today else { throw CoachPilotError.dayChanged }
        return try accept(shown, on: today, operationID: operationID, revisionID: revisionID, calendar: calendar)
    }









    public mutating func undoAccept(on day: LocalDay, operationID: OperationID,
                                    revisionID: RevisionID = RevisionID(UUID()),
                                    calendar: CalendarBusy = .none, nextCalendar: CalendarBusy = .none,
                                    nowMinute: Int? = nil) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        let r = record(for: day)
        guard let position = Self.effectivePosition(in: r.accepted) else { throw CoachPilotError.nothingToUndo }




        let first = position == 0 ? r.accepted[0].firstWas : nil
        guard position > 0 || (first != nil && r.accepted[0].carried != true) else { throw CoachPilotError.nothingToUndo }

        guard r.accepted[position].undoIsKnown else { throw CoachPilotError.undoUnknownMove }
        var target: AcceptedRecord
        if let first {
            var none = r.accepted[0].input
            none.tasks = first.tasks

            let plans = r.accepted[0].input.locks
            none.locks = first.locks.filter { was in

                let now = r.locks.filter { $0.taskID == was.taskID }, its = plans.filter { $0.taskID == was.taskID }

                let alike = now.count == its.count && now.allSatisfy { x in now.filter { $0 == x }.count == its.filter { $0 == x }.count }

                return r.tasks.contains { $0.id == was.taskID } && alike && !r.completed.contains { $0.taskID == was.taskID }
            }
            target = AcceptedRecord(revisionID: UUID(), input: none)
        } else {
            target = r.accepted[position - 1]
        }
        let listChange = undoListChange(of: r.accepted[position], back: target, on: day, nowMinute: nowMinute)

        guard r.accepted[position].left != nil || r.accepted[position].started != nil else { throw CoachPilotError.undoUnknownMove }
        let left = r.accepted[position].left ?? [], dropped = listChange.dropped

        let restored = listChange.restored.filter { t in !left.contains { $0.was.id == t.id } }


        let edited = r.accepted[position].changed ?? [], finished = Set(r.completed.map(\.taskID))
        func putBack(_ tasks: inout [TaskRecord]) {
            for i in tasks.indices where !finished.contains(tasks[i].id) {
                if let c = edited.first(where: { $0.became == tasks[i] }) { tasks[i] = c.was }
            }
        }
        var trial = self
        putBack(&trial.days[day.description, default: DayRecord()].tasks)
        for was in r.accepted[position].resized ?? [] where !finished.contains(was.task.id) && trial.record(for: day).tasks.contains(was.task) {
            guard let i = target.input.tasks.firstIndex(where: { $0.id == was.task.id }) else { continue }
            target.input.tasks[i] = was.task
            target.input.locks.removeAll { $0.taskID == was.task.id }
            target.input.locks.append(was.lock)
        }
        try trial.bringBack(left, on: day, nextCalendar: nextCalendar)
        for l in left where trial.record(for: day).tasks.contains(l.was) {
            guard let i = target.input.tasks.firstIndex(where: { $0.id == l.was.id }) else { continue }

            if l.was.untimed == true { target.input.tasks.remove(at: i) } else { target.input.tasks[i] = l.was }
            if l.was.untimed == true || l.lock != nil { target.input.locks.removeAll { $0.taskID == l.was.id } }
            if l.was.untimed != true, let lock = l.lock { target.input.locks.append(lock) }
        }
        let back = target
        trial.days[day.description, default: DayRecord()].tasks.removeAll { dropped.contains($0.id) }
        trial.days[day.description, default: DayRecord()].tasks.append(contentsOf: restored)

        try trial.undoLate(of: r.accepted[position], back: back, on: day, nextCalendar: .none)
        let undone = r.accepted[position]
        undone.factsWere?.putBack(in: &trial.days[day.description, default: DayRecord()])
        if first == nil { try trial.checkStillFits(back.input, on: day, calendar: calendar) }



        let stood = fixedBlocks(on: day)
        let after = trial.fixedBlocks(on: day).filter { trial.fixedMark($0.id, on: day) != .skipped }
        let wholeDay = try MinuteRange(start: 0, end: MinuteRange.maxEnd)
        let events = calendar.ranges(in: wholeDay)

        let carried = (try? day.adding(days: -1)).map { untouchedLate(on: $0).map(\.lock) } ?? []
        var copy = self
        try copy.bringBack(left, on: day, nextCalendar: nextCalendar)
        var ownTimes = left.compactMap(\.lock).filter { l in
            copy.record(for: day).locks.contains(l) && !back.input.locks.contains { $0.taskID == l.taskID }
        }
        if first != nil {

            let plans = r.accepted[position].input.locks
            ownTimes += r.locks.filter { l in
                !plans.contains(l) && !dropped.contains(l.taskID) && !back.input.locks.contains { $0.taskID == l.taskID }
                    && !ownTimes.contains { $0.taskID == l.taskID }
            }
        }
        let locksAfter = back.input.locks + carried.filter { c in !back.input.locks.contains { $0.taskID == c.taskID } } + ownTimes







        let open = locksAfter.filter { !finished.contains($0.taskID) }
        let did = r.completed.filter { $0.auto == nil && !$0.isUntimed && $0.start < $0.end }
        func hits(_ start: Int, _ end: Int, fixed: UUID? = nil, task: UUID? = nil) -> Bool {
            after.contains { $0.id != fixed && $0.start < end && start < $0.end }
                || open.contains { $0.taskID != task && $0.start < end && start < $0.end }
                || events.contains { $0.start < end && start < $0.end }
                || did.contains { $0.taskID != task && $0.start < end && start < $0.end }
        }
        for b in after where !stood.contains(b) || fixedMark(b.id, on: day) == .skipped {
            if hits(b.start, b.end, fixed: b.id) { throw CoachPilotError.undoConflicts }
        }
        if first != nil {
            for l in open where !r.locks.contains(l) {
                if hits(l.start, l.end, task: l.taskID) { throw CoachPilotError.undoConflicts }
            }







            if let next = try? day.adding(days: 1) {
                let n = record(for: next), still = Set(untouchedLate(on: day).map(\.task.id))
                let there = Set(n.tasks.map(\.id) + n.completed.map(\.taskID))
                let mine = Set((r.accepted[position].late ?? []).map(\.task.id))
                let all = Set(r.accepted.flatMap { $0.late ?? [] }.map(\.task.id))
                if all.contains(where: { there.contains($0) && !(still.contains($0) && mine.contains($0)) }) { throw CoachPilotError.undoConflicts }
            }
        }


        let history = r.accepted
        let changed = copy.change(day, operationID) { r in
            r.tasks.removeAll { dropped.contains($0.id) }
            r.tasks.append(contentsOf: restored)
            putBack(&r.tasks)

            r.locks = locksAfter

            if let before = undone.nightBefore, let id = undone.started, r.until == undone.input.locks.first(where: { $0.taskID == id })?.end { r.until = before == 0 ? nil : before }

            if undone.studyBecame == nil || undone.studyBecame == DayStudyParts(r) { undone.studyWas?.put(in: &r) }
            undone.factsWere?.putBack(in: &r)
            if undone.startedUntimed == true, let id = undone.started, !r.completed.contains(where: { $0.taskID == id }) {
                for i in r.tasks.indices where r.tasks[i].id == id { r.tasks[i].untimed = true }
            }
            if first != nil {

                r.accepted = []
            } else {
                r.accepted.append(AcceptedRecord(revisionID: revisionID.rawValue, input: back.input,
                                                 restores: back.revisionID, carried: back.carried))
            }
        }
        if changed { try copy.undoLate(of: undone, back: back, on: day, nextCalendar: nextCalendar, history: first != nil ? history : nil) }
        self = copy
        return changed
    }




    private mutating func bringBack(_ left: [LeftTask], on day: LocalDay, nextCalendar: CalendarBusy) throws {
        guard !left.isEmpty, let next = try? day.adding(days: 1) else { return }
        var r = record(for: day), n = record(for: next), planned = false
        for l in left {
            let id = l.was.id
            if r.tasks.contains(where: { $0.id == id }) || r.completed.contains(where: { $0.taskID == id }) { continue }
            if let there = l.there {
                let inPlan = Self.effectivePosition(in: n.accepted).map { n.accepted[$0].input.tasks.contains { $0.id == id } } ?? false
                guard n.tasks.contains(there), !n.locks.contains(where: { $0.taskID == id }), !n.completed.contains(where: { $0.taskID == id }),
                      !(n.ownerUnticked ?? []).contains(id), !inPlan || n.accepted.last?.revisionID == l.nextPlan
                else { throw CoachPilotError.undoConflicts }
                n.tasks.removeAll { $0.id == id }
                planned = planned || inPlan
            } else if idsOnOtherDays(than: day).contains(id) { throw CoachPilotError.undoConflicts }
            r.tasks.append(l.was)
            if let lock = l.lock {
                r.locks.removeAll { $0.taskID == id }
                r.locks.append(lock)
            }
            if l.skipped == true { unmarkSkipped(id, on: day) }
        }
        days[day.description] = r
        if n != record(for: next) { days[next.description] = n }
        if planned { try replanNext(next, calendar: nextCalendar) }
    }





    private mutating func undoLate(of undone: AcceptedRecord, back target: AcceptedRecord, on day: LocalDay, nextCalendar: CalendarBusy,
                                   history: [AcceptedRecord]? = nil) throws {
        guard undone.late != nil || undone.recalled != nil, let next = try? day.adding(days: 1) else { return }
        let still = untouchedLate(on: day, history: history ?? record(for: day).accepted), mine = Set((undone.late ?? []).map(\.task.id)), added = Set(undone.added ?? [])
        var r = record(for: day), n = record(for: next)
        let before = n
        for l in still where mine.contains(l.task.id) {
            n.tasks.removeAll { $0.id == l.task.id }
            n.locks.removeAll { $0.taskID == l.task.id }
            if !added.contains(l.task.id), !r.tasks.contains(where: { $0.id == l.task.id }) {
                r.tasks.append(target.input.tasks.first { $0.id == l.task.id } ?? l.task)
            }
        }
        let known = Set((r.tasks + n.tasks).map(\.id) + (r.completed + n.completed).map(\.taskID))
        for l in undone.recalled ?? [] where !known.contains(l.task.id) {
            n.tasks.append(l.task)
            n.locks.append(l.lock)
        }
        days[day.description] = r
        guard n != before else { return }
        days[next.description] = n
        try replanNext(next, calendar: nextCalendar)
    }





    mutating func replanNext(_ next: LocalDay, calendar: CalendarBusy) throws {
        let kept = record(for: next).accepted
        guard !kept.isEmpty, !kept.allSatisfy({ $0.carried == true }) else {
            let late = (try? next.adding(days: -1)).map { untouchedLate(on: $0) } ?? []
            var r = record(for: next)

            let ids = Set(late.map(\.task.id) + (kept.last?.input.tasks ?? []).map(\.id)).intersection(r.tasks.map(\.id))
            r.accepted = []
            days[next.description] = r
            guard !ids.isEmpty else { return }
            var input = try previewInput(for: next, nowMinute: Self.aheadNowMinute, calendar: calendar)
            input.tasks.removeAll { !ids.contains($0.id) }
            input.locks.removeAll { !ids.contains($0.taskID) }
            _ = try Self.input(input, day: next)
            r.accepted = [AcceptedRecord(revisionID: UUID(), input: input, carried: true)]
            days[next.description] = r
            return
        }
        _ = try acceptPreview(on: next, nowMinute: Self.aheadNowMinute, operationID: OperationID(UUID()),
                               revisionID: RevisionID(UUID()), calendar: calendar)
    }



    public func carriedEnd(on day: LocalDay) -> Int? {
        let a = record(for: day).accepted
        guard let last = a.last, last.carried == true else { return nil }
        return last.input.locks.map(\.end).max() ?? MinuteRange.rolloverMinute
    }


    public func hasOwnPlan(on day: LocalDay) -> Bool {
        record(for: day).accepted.last.map { $0.carried != true } ?? false
    }



    public func untouchedLate(on day: LocalDay) -> [LateRecord] {
        untouchedLate(on: day, history: record(for: day).accepted)
    }

    private func untouchedLate(on day: LocalDay, history: [AcceptedRecord]) -> [LateRecord] {
        guard let next = try? day.adding(days: 1) else { return [] }
        let n = record(for: next)
        let held = Set(n.completed.map(\.taskID) + (n.ownerUnticked ?? []) + record(for: day).tasks.map(\.id))
        var seen = Set<UUID>()
        return history.reversed().flatMap { $0.late ?? [] }.filter { l in
            !held.contains(l.task.id) && n.tasks.contains(l.task) && n.locks.filter { $0.taskID == l.task.id } == [l.lock]
                && seen.insert(l.task.id).inserted
        }
    }









    private func undoListChange(of undone: AcceptedRecord, back target: AcceptedRecord, on day: LocalDay,
                                nowMinute: Int?) -> (restored: [TaskRecord], dropped: Set<UUID>) {
        let r = record(for: day)
        let onList = Set(r.tasks.map(\.id)), done = Set(r.completed.map(\.taskID))
        let replaced = Set(undone.replaced ?? [])
        let elsewhere = idsOnOtherDays(than: day)
        let restored = (target.input.tasks + (undone.untimedOff ?? [])).filter {
            replaced.contains($0.id) && !onList.contains($0.id) && !done.contains($0.id) && !elsewhere.contains($0.id)
        }
        let added = Set(undone.added ?? [])
        guard !added.isEmpty else { return (restored, []) }
        let saved = Dictionary((undone.input.tasks + (undone.untimed ?? [])).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ownLocks = Set(undone.input.locks.map { "\($0.taskID) \($0.start) \($0.end)" })
        let ownerLocked = Set(r.locks.filter { !ownLocks.contains("\($0.taskID) \($0.start) \($0.end)") }.map(\.taskID))
        let unticked = Set(r.ownerUnticked ?? [])
        var running = Set<UUID>()
        if let nowMinute, let plan = try? acceptedPlan(for: day) {
            for item in plan.items where item.range.start <= nowMinute && nowMinute < item.range.end {
                running.insert(item.taskID.rawValue)
            }
        }
        let touched = done.union(ownerLocked).union(unticked).union(running)
        var dropped = Set<UUID>()
        for t in r.tasks where added.contains(t.id) && !touched.contains(t.id) {
            let asSaved: Bool = saved[t.id] == t
            if asSaved { dropped.insert(t.id) }
        }
        return (restored, dropped)
    }



    private func idsOnOtherDays(than day: LocalDay) -> Set<UUID> {
        let span = Self.planTaskLookBack
        let from = (try? day.adding(days: -span))?.description ?? day.description
        let to = (try? day.adding(days: span))?.description ?? day.description
        var out = Set<UUID>()
        for (key, other) in days where key >= from && key <= to && key != day.description {
            out.formUnion(other.tasks.map(\.id))
            out.formUnion(other.completed.map(\.taskID))
        }
        return out
    }





    public func isPlanInForce(_ revision: UUID, on day: LocalDay) -> Bool {
        let accepted = record(for: day).accepted
        guard let last = accepted.last, accepted.count >= 2 || (last.firstWas != nil && last.carried != true) else { return false }
        return last.restores == nil && last.revisionID == revision && last.undoIsKnown
    }







    public struct AheadNotification: Equatable, Sendable {
        public let key: String
        public let title: String
        public let minute: Int
        public let end: Int
    }




    public func aheadNotifications(on day: LocalDay, fixedOff: Set<UUID> = []) -> [AheadNotification] {
        guard let plan = try? shownPlan(for: day) else { return [] }
        var out: [AheadNotification] = []

        let meals = mealIDs(on: day)
        for item in plan.items where planForm(on: day).showsTimes && !meals.contains(item.taskID.rawValue) && planItemIsCurrent(item.taskID, range: item.range, on: day) {
            out.append(.init(key: "\(day.description)-\(item.taskID.rawValue.uuidString)",
                             title: title(of: item.taskID, on: day) ?? "İş", minute: item.range.start, end: item.range.end))
        }

        for block in FixedStartNudges.due(fixedBlocks(on: day), nowMinute: Int.min, off: fixedOff,
                                          mark: { fixedMark($0, on: day) }) {
            out.append(.init(key: "\(day.description)-fixed-\(block.id.uuidString)", title: block.title, minute: block.start, end: block.end))
        }
        return out
    }











    public mutating func undoAccept(revision: UUID, expectedDay: LocalDay, today: LocalDay,
                                    operationID: OperationID, revisionID: RevisionID = RevisionID(UUID()),
                                    calendar: CalendarBusy = .none, nextCalendar: CalendarBusy = .none,
                                    nowMinute: Int? = nil) throws -> Bool {
        guard expectedDay == today || Self.canPlanAhead(expectedDay, today: today) else { throw CoachPilotError.dayChanged }
        guard isPlanInForce(revision, on: expectedDay) else { throw CoachPilotError.stalePreview }
        let now: Int? = expectedDay == today ? nowMinute : nil
        return try undoAccept(on: expectedDay, operationID: operationID, revisionID: revisionID, calendar: calendar,
                              nextCalendar: nextCalendar, nowMinute: now)
    }





    static func effectivePosition(in accepted: [AcceptedRecord]) -> Int? {
        guard var index = accepted.indices.last else { return nil }
        while let restored = accepted[index].restores,
              let earlier = accepted[..<index].lastIndex(where: { $0.revisionID == restored }) {
            index = earlier
        }
        return index
    }

    private func checkStillFits(_ old: InputRecord, on day: LocalDay, calendar: CalendarBusy) throws {
        let plan = DailyPlanner.plan(try Self.input(old, day: day))
        let r = record(for: day)
        let done = Set(r.completed.map(\.taskID))
        let first = min(settings.windowStart, r.locks.map(\.start).min() ?? settings.windowStart)
        let window = try MinuteRange(start: first, end: windowEnd(on: day))
        let night = try MinuteRange(start: first, end: MinuteRange.maxEnd)
        var taken = try fixedBlocks(on: day).map { try MinuteRange(start: $0.start, end: $0.end) }
        taken += r.completed.filter { $0.auto == nil }.compactMap { try? MinuteRange(start: $0.start, end: $0.end) }
        taken += calendar.ranges(in: window)
        let tasks = Dictionary(r.tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let level = try level(for: day)
        var planned = r.completed.filter { $0.auto == nil }.reduce(0) { $0 + max($1.end - $1.start, 0) }
        for item in plan.items where !done.contains(item.taskID.rawValue) {
            guard let task = tasks[item.taskID.rawValue], task.minutes == item.range.duration,
                  try Codes.tier(task.tier).isIncluded(in: level),
                  ((task.createdAt ?? 0) >= 24 * 60 ? night : window).contains(item.range),
                  !taken.contains(where: { $0.overlaps(item.range) }) else { throw CoachPilotError.undoConflicts }
            planned += item.range.duration
        }
        if old.limitByCapacity ?? true {
            let capacity = try settings.capacity.table().minutes(for: try dayType(for: day), level: level)
            guard planned <= capacity else { throw CoachPilotError.undoConflicts }
        }
    }



    public mutating func markDone(_ taskID: RecordID, start: Int, end: Int, on day: LocalDay,
                                  operationID: OperationID) throws -> Bool {
        do { _ = try MinuteRange(start: start, end: end) } catch { throw CoachPilotError.invalidRecord("completion") }
        guard title(of: taskID, on: day) != nil else { throw CoachPilotError.unknownTask }
        guard !record(for: day).completed.contains(where: { $0.taskID == taskID.rawValue }) else { return false }
        return change(day, operationID) { r in
            r.completed.append(TimedRecord(taskID: taskID.rawValue, start: start, end: end))
        }
    }





    public mutating func tickDone(_ taskID: RecordID, minutes: Int, on day: LocalDay, operationID: OperationID) throws -> Bool {
        guard !record(for: day).completed.contains(where: { $0.taskID == taskID.rawValue }) else { return false }
        return try markDoneSaid(taskID, minutes: minutes, on: day, operationID: operationID)
    }







    public mutating func markDoneSaid(_ taskID: RecordID, minutes: Int, on day: LocalDay,
                                      operationID: OperationID) throws -> Bool {
        guard TimedRecord.saidMinutes.contains(minutes) else { throw CoachPilotError.invalidRecord("completion") }
        guard title(of: taskID, on: day) != nil else { throw CoachPilotError.unknownTask }
        let said = TimedRecord.said(taskID.rawValue, minutes: minutes)
        if let i = record(for: day).completed.firstIndex(where: { $0.taskID == taskID.rawValue }) {
            guard record(for: day).completed[i] != said else { return false }
            return change(day, operationID) { r in r.completed[i] = said }
        }
        return change(day, operationID) { r in r.completed.append(said) }
    }



    public func saidMinutes(on day: LocalDay) -> [UUID: Int] {
        var out: [UUID: Int] = [:]
        for c in record(for: day).completed { if let m = c.minutes { out[c.taskID] = m } }
        return out
    }




    public mutating func correctDone(_ taskID: RecordID, start: Int, end: Int, on day: LocalDay,
                                     operationID: OperationID) throws -> Bool {
        do { _ = try MinuteRange(start: start, end: end) } catch { throw CoachPilotError.invalidRecord("completion") }
        guard let i = record(for: day).completed.firstIndex(where: { $0.taskID == taskID.rawValue }) else { return false }
        return change(day, operationID) { r in
            r.completed[i] = TimedRecord(taskID: taskID.rawValue, start: start, end: end)
        }
    }




    public mutating func setLocked(_ taskID: RecordID, locked: Bool, on day: LocalDay,
                                   operationID: OperationID, revisionID: RevisionID) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        guard let last = record(for: day).accepted.last, let plan = try acceptedPlan(for: day) else {
            throw CoachPilotError.noAcceptedPlan
        }


        var input = last.input
        input.locks.removeAll { $0.taskID == taskID.rawValue }
        if locked {
            guard let item = plan.items.first(where: { $0.taskID == taskID }) else { throw CoachPilotError.unknownTask }
            input.locks.append(TimedRecord(taskID: taskID.rawValue, start: item.range.start, end: item.range.end))
        }
        let newLocks = input.locks
        return change(day, operationID) { r in
            r.locks = r.locks.filter { $0.taskID != taskID.rawValue } + newLocks.filter { $0.taskID == taskID.rawValue }
            r.accepted.append(AcceptedRecord(revisionID: revisionID.rawValue, input: input, carried: r.accepted.last?.carried))
        }
    }




    public mutating func moveTask(_ taskID: RecordID, start: Int, on day: LocalDay, nowMinute: Int? = nil,
                                  operationID: OperationID, revisionID: RevisionID) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        guard let last = record(for: day).accepted.last, let plan = try acceptedPlan(for: day) else {
            throw CoachPilotError.noAcceptedPlan
        }
        guard let item = plan.items.first(where: { $0.taskID == taskID }) else { throw CoachPilotError.unknownTask }
        let length = item.range.end - item.range.start
        guard start != item.range.start else { return false }
        let range: MinuteRange
        do { range = try MinuteRange(start: start, end: start + length) } catch { throw CoachPilotError.invalidRecord("lock") }

        let atNight = (record(for: day).tasks.first { $0.id == taskID.rawValue }?.createdAt ?? 0) >= 24 * 60
        guard range.end <= (atNight ? MinuteRange.maxEnd : max(25 * 60, windowEnd(on: day))) else { throw CoachPilotError.invalidRecord("lock") }
        var input = shownInput(last.input, on: day)
        input.locks.removeAll { $0.taskID == taskID.rawValue }
        let lock = TimedRecord(taskID: taskID.rawValue, start: range.start, end: range.end)
        input.locks.append(lock)


        if let nowMinute { input.notBefore = max(input.notBefore, min(max(nowMinute, 0), range.start)) }


        input.completed = record(for: day).completed
        var trial = self
        let changed = trial.change(day, operationID) { r in
            r.locks = r.locks.filter { $0.taskID != taskID.rawValue } + [lock]
            r.accepted.append(AcceptedRecord(revisionID: revisionID.rawValue, input: input, carried: r.accepted.last?.carried))
        }

        guard changed, let moved = try trial.acceptedPlan(for: day)?.items.first(where: { $0.taskID == taskID }),
              moved.origin == .locked, moved.range.start == range.start else {
            throw CoachPilotError.invalidRecord("move")
        }
        self = trial
        return true
    }








    @discardableResult
    public mutating func startNow(_ id: UUID, on day: LocalDay, nowMinute: Int, operationID: OperationID,
                                  revisionID: RevisionID = RevisionID(UUID()), calendar: CalendarBusy = .none) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        let r = record(for: day)
        guard let task = r.tasks.first(where: { $0.id == id }), !r.completed.contains(where: { $0.taskID == id }) else { throw CoachPilotError.unknownTask }
        let range: MinuteRange
        do { range = try MinuteRange(start: nowMinute, end: nowMinute + task.minutes) } catch { throw CoachPilotError.invalidRecord("move") }
        var copy = self

        let started = r.accepted.compactMap { a in a.started.flatMap { id in a.input.locks.first { $0.taskID == id } } }
        var nightBefore: Int?
        let wasUntimed = task.untimed == true
        _ = copy.change(day, OperationID(UUID())) { r in
            for i in r.tasks.indices where r.tasks[i].id == id { r.tasks[i].untimed = nil }
            r.locks.removeAll { $0.taskID == id || (started.contains($0) && $0.start <= nowMinute && nowMinute < $0.end) }
            r.locks.append(TimedRecord(taskID: id, start: range.start, end: range.end))
            if range.end > max(settings.windowEnd, r.until ?? 0) { nightBefore = r.until ?? 0; r.until = range.end }
        }
        let input = try copy.previewInput(for: day, nowMinute: nowMinute, calendar: calendar)
        guard try copy.accept(input, on: day, operationID: operationID, revisionID: revisionID, calendar: calendar),
              let item = try copy.acceptedPlan(for: day)?.items.first(where: { $0.taskID.rawValue == id }),
              item.origin == .locked, item.range == range else { throw CoachPilotError.invalidRecord("move") }
        if let last = copy.days[day.description]?.accepted.indices.last {
            copy.days[day.description]?.accepted[last].started = id
            copy.days[day.description]?.accepted[last].nightBefore = nightBefore
            copy.days[day.description]?.accepted[last].startedUntimed = wasUntimed ? true : nil

            if last == 0 { copy.days[day.description]?.accepted[last].firstWas = FirstPlanState(locks: r.locks, tasks: []) }
        }
        self = copy
        return true
    }



    mutating func applyDraftChange(_ draft: DayDraft, on day: LocalDay, next: LocalDay, operationID: OperationID) {
        var r = record(for: day)
        let moving = Set(draft.moving), gone = moving.union(draft.replacing).union(draft.skipping).union(draft.dropping)




        let skipped = Set(draft.skipping)
        let moved = r.tasks.filter { moving.contains($0.id) }.map { t -> TaskRecord in
            var t = t
            if skipped.contains(t.id) { t.routine = nil }

            if (t.createdAt ?? 0) >= 24 * 60 { t.createdAt = nil }
            return t
        }
        r.tasks.removeAll { gone.contains($0.id) }
        r.locks.removeAll { gone.contains($0.taskID) }

        let pinned = Set(draft.pins.map(\.taskID))
        r.locks.removeAll { pinned.contains($0.taskID) }
        r.locks.append(contentsOf: draft.pins)
        for i in r.tasks.indices where pinned.contains(r.tasks[i].id) { r.tasks[i].untimed = nil }
        for i in r.tasks.indices { if let m = draft.resizing[r.tasks[i].id] { r.tasks[i].minutes = m } }
        for i in r.tasks.indices where draft.untiming.contains(r.tasks[i].id) { r.tasks[i].untimed = true }

        r.locks.removeAll { draft.untiming.contains($0.taskID) && !pinned.contains($0.taskID) }
        let newIDs = Set(draft.tasks.map(\.id))
        r.tasks.removeAll { newIDs.contains($0.id) }
        r.tasks.append(contentsOf: draft.tasks)
        let blockIDs = Set(draft.blocks.map(\.id)).union(draft.removingBlocks)
        r.fixed.removeAll { blockIDs.contains($0.id) }
        r.fixed.append(contentsOf: draft.blocks)
        if !draft.skippingFixed.isEmpty {
            var marks = r.fixedMarks ?? [:]
            for id in draft.skippingFixed { marks[id.uuidString] = FixedMark.skipped.rawValue }
            r.fixedMarks = marks
        }
        if !draft.unskippingFixed.isEmpty {
            var marks = r.fixedMarks ?? [:]
            for id in draft.unskippingFixed { marks[id.uuidString] = nil }
            r.fixedMarks = marks.isEmpty ? nil : marks
        }
        if let t = draft.dayType { r.dayType = Codes.dayType(t) }
        if let until = draft.until { r.until = until }
        draft.studyParts?.put(in: &r)

        let late = Dictionary(draft.nextPins.map { ($0.taskID, $0) }, uniquingKeysWith: { a, _ in a })
        let lateTasks = r.tasks.filter { late[$0.id] != nil }
        r.tasks.removeAll { late[$0.id] != nil }
        r.locks.removeAll { late[$0.taskID] != nil }
        if let patch = draft.patch {
            r.woke = patch.woke
            r.outing = patch.outing
            r.refused = patch.refused.isEmpty ? nil : patch.refused
            r.form = patch.form == .timed ? nil : patch.form.rawValue
            r.studyAsked = patch.studyAsked
            r.studyBefore = patch.studyBefore
            r.studyNight = patch.studyNight
        }
        days[day.description] = r
        if !draft.recalling.isEmpty {
            var n = record(for: next)
            n.tasks.removeAll { draft.recalling.contains($0.id) }
            n.locks.removeAll { draft.recalling.contains($0.taskID) }
            days[next.description] = n
        }
        if !lateTasks.isEmpty {
            var n = record(for: next)
            let there = Set(n.tasks.map(\.id))
            n.tasks.append(contentsOf: lateTasks.filter { !there.contains($0.id) }.map { t in
                var t = t
                t.createdAt = nil
                return t
            })
            n.locks.removeAll { late[$0.taskID] != nil }
            n.locks.append(contentsOf: draft.nextPins)
            days[next.description] = n
        }
        if !moved.isEmpty {
            var n = record(for: next)
            let there = Set(n.tasks.map(\.id))



            let doubled = Set(moved.filter { t in
                guard skipped.contains(t.id), let item = routine?.item(forCopy: t.id, on: day) else { return false }
                return holdsCopy(t.id, of: item, from: day, on: next)
            }.map(\.id))
            n.tasks.append(contentsOf: moved.filter { !there.contains($0.id) && !doubled.contains($0.id) })
            days[next.description] = n
        }
        remember(operationID)
    }

    mutating func change(_ day: LocalDay, _ operationID: OperationID, _ body: (inout DayRecord) -> Void) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        var r = record(for: day)
        body(&r)


        if let by = r.tickedBy {
            let auto = Set(r.completed.filter { $0.auto == ActivityKind.study.rawValue }.map(\.taskID.uuidString))
            let kept = by.filter { auto.contains($0.key) }
            r.tickedBy = kept.isEmpty ? nil : kept
        }
        days[day.description] = r
        remember(operationID)
        return true
    }

    mutating func remember(_ operationID: OperationID) {
        appliedOperations.append(operationID.rawValue)
        if appliedOperations.count > Self.operationMemory {
            appliedOperations.removeFirst(appliedOperations.count - Self.operationMemory)
        }
    }
}











extension CoachPilotState.DayRecord {
    private enum CodingKeys: String, CodingKey {
        case dayType, level, tasks, fixed, completed, locks, accepted, notes, badDay, ownerUnticked, studyDay, postponeReasons, fixedMarks,
             woke, outing, refused, habitLogs, form, studyAsked, studyBefore, studyNight, timerLinks, tickedBy, typedBefore, until
    }


    struct StoredAccepted: Codable, Equatable {
        var revisionID: UUID
        var input: CoachPilotState.InputRecord
        var restores: UUID?

        var replaced: [UUID]?
        var added: [UUID]?
        var late: [CoachPilotState.LateRecord]?
        var untimed: [CoachPilotState.TaskRecord]?
        var recalled: [CoachPilotState.LateRecord]?
        var untimedOff: [CoachPilotState.TaskRecord]?
        var carried: Bool?
        var started: UUID?
        var nightBefore: Int?
        var startedUntimed: Bool?
        var studyWas: DayStudyParts?
        var factsWere: CoachPilotState.DayFactsChange?
        var changed: [CoachPilotState.ChangedTask]?
        var resized: [CoachPilotState.LateRecord]?
        var left: [CoachPilotState.LeftTask]?
        var firstWas: CoachPilotState.FirstPlanState?
        var studyBecame: DayStudyParts?
        var noted: Int?




        var dayTaskRefs: [Int]?

        init(_ a: CoachPilotState.AcceptedRecord, dayTasks: [CoachPilotState.TaskRecord]) {
            revisionID = a.revisionID
            restores = a.restores
            replaced = a.replaced
            added = a.added
            late = a.late
            untimed = a.untimed
            recalled = a.recalled
            untimedOff = a.untimedOff
            started = a.started
            nightBefore = a.nightBefore
            startedUntimed = a.startedUntimed
            studyWas = a.studyWas
            factsWere = a.factsWere
            changed = a.changed
            resized = a.resized
            left = a.left
            firstWas = a.firstWas
            studyBecame = a.studyBecame
            noted = a.noted
            carried = a.carried
            input = a.input
            var place: [UUID: Int] = [:]
            for (i, t) in dayTasks.enumerated() where place[t.id] == nil { place[t.id] = i }
            var refs: [Int] = [], kept: [CoachPilotState.TaskRecord] = []
            for t in a.input.tasks {
                if let i = place[t.id], dayTasks[i] == t {
                    refs.append(i)
                } else {
                    refs.append(-1)
                    kept.append(t)
                }
            }
            if refs.contains(where: { $0 >= 0 }) {
                input.tasks = kept
                dayTaskRefs = refs
            }
        }

        func expanded(dayTasks: [CoachPilotState.TaskRecord]) throws -> CoachPilotState.AcceptedRecord {
            var whole = input
            if let refs = dayTaskRefs {
                var rest = input.tasks[...]
                var tasks: [CoachPilotState.TaskRecord] = []
                for r in refs {
                    if r == -1, let t = rest.popFirst() {
                        tasks.append(t)
                    } else if dayTasks.indices.contains(r) {
                        tasks.append(dayTasks[r])
                    } else {
                        throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "dayTaskRefs"))
                    }
                }
                guard rest.isEmpty else {
                    throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "dayTaskRefs"))
                }
                whole.tasks = tasks
            }
            var a = CoachPilotState.AcceptedRecord(revisionID: revisionID, input: whole, restores: restores,
                                                  replaced: replaced, added: added, late: late, untimed: untimed,
                                                  recalled: recalled, untimedOff: untimedOff, carried: carried)
            a.started = started
            a.nightBefore = nightBefore
            a.startedUntimed = startedUntimed
            a.studyWas = studyWas
            a.factsWere = factsWere
            a.changed = changed
            a.resized = resized
            a.left = left
            a.firstWas = firstWas
            a.studyBecame = studyBecame
            a.noted = noted
            return a
        }
    }

    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dayType = try c.decode(String.self, forKey: .dayType)
        level = try c.decodeIfPresent(String.self, forKey: .level)
        tasks = try c.decode([CoachPilotState.TaskRecord].self, forKey: .tasks)
        fixed = try c.decode([CoachPilotState.BlockRecord].self, forKey: .fixed)
        completed = try c.decode([CoachPilotState.TimedRecord].self, forKey: .completed)
        locks = try c.decode([CoachPilotState.TimedRecord].self, forKey: .locks)
        let stored = try c.decode([StoredAccepted].self, forKey: .accepted)
        let dayTasks = tasks
        accepted = try stored.map { try $0.expanded(dayTasks: dayTasks) }
        notes = try c.decodeIfPresent(CoachPilotState.DayNotes.self, forKey: .notes)
        badDay = try c.decodeIfPresent(CoachPilotState.BadDayRecord.self, forKey: .badDay)
        ownerUnticked = try c.decodeIfPresent([UUID].self, forKey: .ownerUnticked)
        studyDay = try c.decodeIfPresent(String.self, forKey: .studyDay)
        postponeReasons = try c.decodeIfPresent([String: String].self, forKey: .postponeReasons)
        fixedMarks = try c.decodeIfPresent([String: String].self, forKey: .fixedMarks)
        woke = try c.decodeIfPresent(Int.self, forKey: .woke)
        outing = try c.decodeIfPresent(DayOuting.self, forKey: .outing)
        refused = try c.decodeIfPresent([String].self, forKey: .refused)
        habitLogs = try c.decodeIfPresent([CoachPilotState.HabitLog].self, forKey: .habitLogs)
        form = try c.decodeIfPresent(String.self, forKey: .form)
        studyAsked = try c.decodeIfPresent(Int.self, forKey: .studyAsked)
        studyBefore = try c.decodeIfPresent(Int.self, forKey: .studyBefore)
        studyNight = try c.decodeIfPresent(Int.self, forKey: .studyNight)
        timerLinks = try c.decodeIfPresent([String: UUID].self, forKey: .timerLinks)
        tickedBy = try c.decodeIfPresent([String: [String: Int]].self, forKey: .tickedBy)
        typedBefore = try c.decodeIfPresent([String: Int].self, forKey: .typedBefore)
        until = try c.decodeIfPresent(Int.self, forKey: .until)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(dayType, forKey: .dayType)
        try c.encodeIfPresent(level, forKey: .level)
        try c.encode(tasks, forKey: .tasks)
        try c.encode(fixed, forKey: .fixed)
        try c.encode(completed, forKey: .completed)
        try c.encode(locks, forKey: .locks)
        try c.encode(accepted.map { StoredAccepted($0, dayTasks: tasks) }, forKey: .accepted)
        try c.encodeIfPresent(notes, forKey: .notes)
        try c.encodeIfPresent(badDay, forKey: .badDay)
        try c.encodeIfPresent(ownerUnticked, forKey: .ownerUnticked)
        try c.encodeIfPresent(studyDay, forKey: .studyDay)
        try c.encodeIfPresent(postponeReasons, forKey: .postponeReasons)
        try c.encodeIfPresent(fixedMarks, forKey: .fixedMarks)
        try c.encodeIfPresent(woke, forKey: .woke)
        try c.encodeIfPresent(outing, forKey: .outing)
        try c.encodeIfPresent(refused, forKey: .refused)
        try c.encodeIfPresent(habitLogs, forKey: .habitLogs)
        try c.encodeIfPresent(form, forKey: .form)
        try c.encodeIfPresent(studyAsked, forKey: .studyAsked)
        try c.encodeIfPresent(studyBefore, forKey: .studyBefore)
        try c.encodeIfPresent(studyNight, forKey: .studyNight)
        try c.encodeIfPresent(timerLinks, forKey: .timerLinks)
        try c.encodeIfPresent(tickedBy, forKey: .tickedBy)
        try c.encodeIfPresent(typedBefore, forKey: .typedBefore)
        try c.encodeIfPresent(until, forKey: .until)
    }
}





public protocol CoachStateSink: Sendable {
    func save(_ data: Data, schemaVersion: Int) throws
}



public struct CoachPilotSession: Sendable {
    public private(set) var state: CoachPilotState
    private let sink: CoachStateSink

    public init(state: CoachPilotState, sink: CoachStateSink) {
        self.state = state
        self.sink = sink
    }




    public static func decode(_ data: Data) throws -> CoachPilotState {
        let state: CoachPilotState
        do { state = try JSONDecoder().decode(CoachPilotState.self, from: data) } catch {
            throw CoachPilotError.invalidRecord("document")
        }
        try state.validate()
        return state
    }



    @discardableResult
    public mutating func apply(_ change: (inout CoachPilotState) throws -> Bool) throws -> Bool {
        var next = state
        guard try change(&next) else { return false }
        let data: Data
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            data = try encoder.encode(next)
        } catch {
            throw CoachPilotError.saveFailed("encode")
        }
        do {
            try sink.save(data, schemaVersion: CoachPilotState.schemaVersion)
        } catch {
            throw CoachPilotError.saveFailed(String(describing: error))
        }
        state = next
        return true
    }
}



enum Codes {
    static func dayType(_ t: DayType) -> String {
        switch t {
        case .normal: return "normal"
        case .shift: return "shift"
        case .lowEnergy: return "lowEnergy"
        }
    }

    static func dayType(_ s: String) throws -> DayType {
        switch s {
        case "normal": return .normal
        case "shift": return .shift
        case "lowEnergy": return .lowEnergy
        default: throw CoachPilotError.invalidRecord("dayType")
        }
    }

    static func level(_ l: PlanLevel) -> String {
        switch l {
        case .a: return "A"
        case .b: return "B"
        case .c: return "C"
        }
    }

    static func level(_ s: String) throws -> PlanLevel {
        switch s {
        case "A": return .a
        case "B": return .b
        case "C": return .c
        default: throw CoachPilotError.invalidRecord("level")
        }
    }

    static func tier(_ t: TaskTier) -> String {
        switch t {
        case .minimum: return "minimum"
        case .normal: return "normal"
        case .ideal: return "ideal"
        }
    }

    static func tier(_ s: String) throws -> TaskTier {
        switch s {
        case "minimum": return .minimum
        case "normal": return .normal
        case "ideal": return .ideal
        default: throw CoachPilotError.invalidRecord("tier")
        }
    }

    static func blockKind(_ s: String) throws -> BlockKind {
        switch s {
        case "sleepRest": return .sleepRest
        case "fixedObligation": return .fixedObligation
        default: throw CoachPilotError.invalidRecord("blockKind")
        }
    }

    static func module(_ m: OwnerModule) -> String {
        switch m {
        case .study: return "study"
        case .coach: return "coach"
        case .life: return "life"
        case .memoryAI: return "memory-ai"
        }
    }

    static func module(_ s: String) throws -> OwnerModule {
        switch s {
        case "study": return .study
        case "coach": return .coach
        case "life": return .life
        case "memory-ai": return .memoryAI
        default: throw CoachPilotError.invalidRecord("module")
        }
    }
}

extension CoachPilotState.AcceptedRecord {


    var undoIsKnown: Bool {
        if noted == Self.notes { return true }
        let touched = replaced != nil || added != nil || changed != nil || resized != nil || late != nil || recalled != nil
            || untimed != nil || untimedOff != nil || studyWas != nil || !(left ?? []).isEmpty
        return !touched
    }
}
