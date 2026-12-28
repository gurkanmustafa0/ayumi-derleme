import Foundation
import SharedKernel




public enum DayType: Hashable, Sendable, CaseIterable {
    case normal
    case shift
    case lowEnergy
}


public enum PlanLevel: Int, Hashable, Comparable, Sendable, CaseIterable {
    case c = 0
    case b = 1
    case a = 2

    public static func < (lhs: PlanLevel, rhs: PlanLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}


public enum TaskTier: Hashable, Sendable {
    case minimum
    case normal
    case ideal

    public func isIncluded(in level: PlanLevel) -> Bool {
        switch self {
        case .minimum: return true
        case .normal: return level >= .b
        case .ideal: return level == .a
        }
    }
}

public enum PlannerError: Error, Equatable, Sendable {
    case invalidRange
    case invalidDuration
    case invalidCapacity
    case levelsOutOfOrder(DayType)
}




public struct MinuteRange: Hashable, Sendable {
    public let start: Int
    public let end: Int



    public static let rolloverMinute = LocalDay.planningRolloverMinutes

    public static let maxEnd = 1440 + rolloverMinute

    public init(start: Int, end: Int) throws {
        guard start >= 0, end <= Self.maxEnd, start < end else { throw PlannerError.invalidRange }
        self.start = start
        self.end = end
    }


    init(checkedStart start: Int, end: Int) {
        precondition(start >= 0 && end <= Self.maxEnd && start < end)
        self.start = start
        self.end = end
    }

    public var duration: Int { end - start }

    public func overlaps(_ other: MinuteRange) -> Bool {
        start < other.end && other.start < end
    }

    public func contains(_ other: MinuteRange) -> Bool {
        start <= other.start && other.end <= end
    }
}



public struct CapacityTable: Hashable, Sendable {
    private let minutes: [DayType: [PlanLevel: Int]]

    public init(_ minutes: [DayType: [PlanLevel: Int]]) throws {
        for type in DayType.allCases {
            guard let row = minutes[type] else { throw PlannerError.invalidCapacity }
            var previous = 0
            for level in PlanLevel.allCases {
                guard let value = row[level], (0...1440).contains(value) else {
                    throw PlannerError.invalidCapacity
                }
                guard value >= previous else { throw PlannerError.levelsOutOfOrder(type) }
                previous = value
            }
        }
        self.minutes = minutes
    }

    public func minutes(for type: DayType, level: PlanLevel) -> Int {
        minutes[type]?[level] ?? 0
    }



    public static func suggestedLevel(for type: DayType) -> PlanLevel {
        switch type {
        case .normal: return .b
        case .shift, .lowEnergy: return .c
        }
    }
}



public enum BlockKind: Hashable, Sendable {

    case sleepRest

    case fixedObligation

    case completed
}

public struct ProtectedBlock: Hashable, Sendable {
    public let id: RecordID
    public let kind: BlockKind
    public let range: MinuteRange

    public init(id: RecordID, kind: BlockKind, range: MinuteRange) {
        self.id = id
        self.kind = kind
        self.range = range
    }
}

public struct PlanTask: Hashable, Sendable {
    public let id: RecordID
    public let module: OwnerModule
    public let durationMinutes: Int

    public let priority: Int
    public let tier: TaskTier

    public let isRoutine: Bool


    public let timedKind: TimedKind?


    public let addedAtNight: Bool

    public init(id: RecordID, module: OwnerModule, durationMinutes: Int, priority: Int, tier: TaskTier,
                isRoutine: Bool = false, timedKind: TimedKind? = nil, addedAtNight: Bool = false) throws {
        self.addedAtNight = addedAtNight
        guard (1...1440).contains(durationMinutes) else { throw PlannerError.invalidDuration }
        self.isRoutine = isRoutine
        self.timedKind = timedKind
        self.id = id
        self.module = module
        self.durationMinutes = durationMinutes
        self.priority = priority
        self.tier = tier
    }
}



public struct LockedPlacement: Hashable, Sendable {
    public let taskID: RecordID
    public let range: MinuteRange

    public init(taskID: RecordID, range: MinuteRange) {
        self.taskID = taskID
        self.range = range
    }
}

public struct PlanningInput: Sendable {
    public let day: LocalDay
    public let dayType: DayType
    public let level: PlanLevel

    public let window: MinuteRange
    public let capacity: CapacityTable
    public let blocks: [ProtectedBlock]
    public let locked: [LockedPlacement]
    public let tasks: [PlanTask]


    public let notBefore: Int



    public let limitByCapacity: Bool


    public let gapMinutes: Int


    public let studyLatestEnd: Int?












    public let rules: Int
    public static let currentRules = 7

    public let studyOnly: MinuteRange?


    public let timeRules: TimeRules?

    public init(day: LocalDay, dayType: DayType, level: PlanLevel, window: MinuteRange,
                capacity: CapacityTable, blocks: [ProtectedBlock] = [],
                locked: [LockedPlacement] = [], tasks: [PlanTask] = [], notBefore: Int = 0,
                limitByCapacity: Bool = true, gapMinutes: Int = 0, studyLatestEnd: Int? = nil, rules: Int = 0,
                timeRules: TimeRules? = nil, studyOnly: MinuteRange? = nil) {
        self.timeRules = timeRules
        self.studyOnly = studyOnly
        self.studyLatestEnd = studyLatestEnd
        self.rules = rules
        self.notBefore = notBefore
        self.limitByCapacity = limitByCapacity
        self.gapMinutes = min(max(gapMinutes, 0), 120)
        self.day = day
        self.dayType = dayType
        self.level = level
        self.window = window
        self.capacity = capacity
        self.blocks = blocks
        self.locked = locked
        self.tasks = tasks
    }
}



public enum PlacementOrigin: Hashable, Sendable {
    case locked
    case scheduled
}

public struct PlannedItem: Hashable, Sendable {
    public let taskID: RecordID
    public let range: MinuteRange
    public let origin: PlacementOrigin
}



public enum OverflowReason: Hashable, Sendable {
    case notInLevel
    case capacityExceeded
    case noFreeSlot

    case conflictingTask

    case tiredDay


    case tooLate
}

public struct OverflowItem: Hashable, Sendable {
    public let taskID: RecordID
    public let reason: OverflowReason
}


public enum PlanConflict: Hashable, Sendable {
    case lockedOverlapsBlock(task: RecordID, block: RecordID)
    case lockedOverlapsLocked(RecordID, RecordID)
    case lockedOutsideWindow(RecordID)

    case conflictingLock(RecordID)

    case conflictingBlock(RecordID)

    case lockedStudyTooLate(RecordID)

    case overCapacity(usedMinutes: Int, capacityMinutes: Int)

    var sortKey: String {
        func u(_ id: RecordID) -> String { id.rawValue.uuidString }
        switch self {
        case .lockedOverlapsBlock(let t, let b): return "1:\(u(t)):\(u(b))"
        case .lockedOverlapsLocked(let a, let b): return "2:\(u(a)):\(u(b))"
        case .lockedOutsideWindow(let t): return "3:\(u(t))"
        case .conflictingLock(let t): return "4:\(u(t))"
        case .conflictingBlock(let b): return "5:\(u(b))"
        case .overCapacity: return "6"
        case .lockedStudyTooLate(let t): return "7:\(u(t))"
        }
    }
}


public struct PlanRationale: Hashable, Sendable {
    public let dayType: DayType
    public let level: PlanLevel
    public let suggestedLevel: PlanLevel
    public let capacityMinutes: Int

    public let completedMinutes: Int


    public let lockedMinutes: Int
    public let scheduledMinutes: Int
    public let protectedBlockIDs: [RecordID]

    public let completedLockedTaskIDs: [RecordID]

    public let consideredOrder: [RecordID]
}

public struct DailyPlan: Hashable, Sendable {
    public let day: LocalDay
    public let dayType: DayType
    public let level: PlanLevel

    public let items: [PlannedItem]


    public let pendingLocks: [LockedPlacement]

    public let overflow: [OverflowItem]
    public let conflicts: [PlanConflict]
    public let rationale: PlanRationale

    public let blocks: [ProtectedBlock]


    public var lockedPlacements: [LockedPlacement] {
        (items.filter { $0.origin == .locked }.map { LockedPlacement(taskID: $0.taskID, range: $0.range) } + pendingLocks)
            .sorted { DailyPlanner.lockOrder($0, $1) }
    }
}










public enum DailyPlanner {
    public static func plan(_ input: PlanningInput) -> DailyPlan {
        let capacity = input.capacity.minutes(for: input.dayType, level: input.level)
        var conflicts = Set<PlanConflict>()


        let blocks = Array(Set(input.blocks)).sorted(by: blockOrder)
        for (id, versions) in Dictionary(grouping: blocks, by: \.id) where versions.count > 1 {
            conflicts.insert(.conflictingBlock(id))
        }
        let completed = blocks.filter { $0.kind == .completed }
        let doneIDs = Set(completed.map(\.id))
        let completedMinutes = unionMinutes(completed.map(\.range))


        let lockSet = Set(input.locked)
        let completedLocks = Set(lockSet.filter { doneIDs.contains($0.taskID) }.map(\.taskID))
        let liveLocks = lockSet.filter { !doneIDs.contains($0.taskID) }
        let lockGroups = Dictionary(grouping: liveLocks, by: \.taskID)
        var pending = Set<LockedPlacement>()
        for (id, versions) in lockGroups where versions.count > 1 {
            conflicts.insert(.conflictingLock(id))
            pending.formUnion(versions)
        }
        let atNight = Set(input.tasks.filter(\.addedAtNight).map(\.id))
        let single = liveLocks.filter { lockGroups[$0.taskID]!.count == 1 }.sorted(by: lockOrder)
        for lock in single {
            var problem = false

            let late = atNight.contains(lock.taskID) && lock.range.start >= input.window.start
            if !input.window.contains(lock.range), !late {
                conflicts.insert(.lockedOutsideWindow(lock.taskID)); problem = true
            }
            for block in blocks where block.range.overlaps(lock.range) {
                conflicts.insert(.lockedOverlapsBlock(task: lock.taskID, block: block.id)); problem = true
            }


            for other in liveLocks where other.taskID != lock.taskID && other.range.overlaps(lock.range) {
                let pair = lockOrder(lock, other) ? (lock.taskID, other.taskID) : (other.taskID, lock.taskID)
                conflicts.insert(.lockedOverlapsLocked(pair.0, pair.1))
                problem = true
            }
            if problem { pending.insert(lock) }
        }


        if input.rules >= 2, let latest = input.studyLatestEnd {
            let studyIDs = Set(input.tasks.filter { $0.module == .study }.map(\.id))
            for lock in liveLocks where studyIDs.contains(lock.taskID) && lock.range.end > latest {
                conflicts.insert(.lockedStudyTooLate(lock.taskID))
            }
        }
        let usableLocks = single.filter { !pending.contains($0) }
        let pendingLocks = pending.sorted(by: lockOrder)


        let lockedMinutes = unionMinutes(completed.map(\.range) + liveLocks.map(\.range)) - completedMinutes

        var remaining = input.limitByCapacity ? capacity - completedMinutes - lockedMinutes : Int.max
        if remaining < 0 {
            conflicts.insert(.overCapacity(usedMinutes: completedMinutes + lockedMinutes, capacityMinutes: capacity))
            remaining = 0
        }



        let lockIDs = Set(liveLocks.map(\.taskID))
        let candidates = Array(Set(input.tasks.filter { !lockIDs.contains($0.id) && !doneIDs.contains($0.id) }))
        let taskGroups = Dictionary(grouping: candidates, by: \.id)
        let conflicting = taskGroups.filter { $0.value.count > 1 }.keys.sorted(by: idOrder)
        let ranked = candidates.filter { taskGroups[$0.id]!.count == 1 }
            .sorted { input.rules >= 2 ? priorityFirst($0, $1, routinesLast: input.rules >= 3) : ranksBefore($0, $1) }

        func finish(_ scheduled: [PlannedItem], _ waiting: [OverflowItem], _ considered: [RecordID]) -> DailyPlan {
            let overflow = waiting + conflicting.map { OverflowItem(taskID: $0, reason: .conflictingTask) }

            let items = (usableLocks.map { PlannedItem(taskID: $0.taskID, range: $0.range, origin: .locked) } + scheduled)
                .sorted { ($0.range.start, $0.taskID.rawValue.uuidString) < ($1.range.start, $1.taskID.rawValue.uuidString) }
            let rationale = PlanRationale(
                dayType: input.dayType, level: input.level,
                suggestedLevel: CapacityTable.suggestedLevel(for: input.dayType),
                capacityMinutes: capacity, completedMinutes: completedMinutes, lockedMinutes: lockedMinutes,
                scheduledMinutes: scheduled.reduce(0) { $0 + $1.range.duration },
                protectedBlockIDs: Array(Set(blocks.map(\.id))).sorted(by: idOrder),
                completedLockedTaskIDs: completedLocks.sorted(by: idOrder),
                consideredOrder: considered)
            return DailyPlan(day: input.day, dayType: input.dayType, level: input.level, items: items,
                             pendingLocks: pendingLocks, overflow: overflow,
                             conflicts: conflicts.sorted { $0.sortKey < $1.sortKey },
                             rationale: rationale, blocks: blocks)
        }

        if input.rules >= 6 {
            let ordered = OrderedPlacement.place(ranked, input: input, blocks: blocks, locks: Array(liveLocks), remaining: remaining)
            return finish(ordered.scheduled, ordered.overflow, ordered.considered)
        }


        let timeRules = input.timeRules.flatMap { $0.enabled ? $0 : nil }

        let earliest = max(input.window.start + (timeRules?.wakeBufferMinutes ?? 0), input.notBefore)
        let gap = input.gapMinutes

        let occupied = (blocks.map(\.range) + liveLocks.map(\.range)).map { padded($0, by: gap) }
        var free: [MinuteRange] = earliest < input.window.end
            ? freeIntervals(in: MinuteRange(checkedStart: earliest, end: input.window.end), minus: occupied)
            : []

        let dinnerHold = timeRules.flatMap(\.dinnerRange)
        func preferred(_ task: PlanTask) -> (start: Int, end: Int)? {
            guard let timeRules, let kind = task.timedKind else { return nil }
            return timeRules.window(for: kind, windowStart: input.window.start)
        }
        func latestEnd(_ task: PlanTask) -> Int {
            task.module == .study ? (input.studyLatestEnd ?? Int.max) : Int.max
        }
        func avoid(_ task: PlanTask) -> MinuteRange? { task.timedKind == .dinner ? nil : dinnerHold }


        func take(_ index: Int, start: Int, _ task: PlanTask) -> MinuteRange {
            let interval = free[index]
            let placed = MinuteRange(checkedStart: start, end: start + task.durationMinutes)
            var rest: [MinuteRange] = []
            if placed.start - gap > interval.start {
                rest.append(MinuteRange(checkedStart: interval.start, end: placed.start - gap))
            }
            if placed.end + gap < interval.end {
                rest.append(MinuteRange(checkedStart: placed.end + gap, end: interval.end))
            }
            free.replaceSubrange(index...index, with: rest)
            return placed
        }
        func slot(_ task: PlanTask, _ mode: SlotMode, avoiding: MinuteRange?) -> (index: Int, start: Int)? {
            findSlot(in: free, minutes: task.durationMinutes, latestEnd: latestEnd(task), mode: mode,
                     avoid: avoiding, gap: gap)
        }



        var early: [RecordID: MinuteRange] = [:]
        if timeRules != nil {
            for task in ranked {
                guard let window = preferred(task), task.tier.isIncluded(in: input.level) else { continue }
                if input.rules >= 2, input.dayType == .lowEnergy, task.module != .study, task.tier != .minimum { continue }
                guard task.durationMinutes <= remaining,
                      let found = slot(task, .inside(window.start, window.end), avoiding: avoid(task)) else { continue }
                early[task.id] = take(found.index, start: found.start, task)
                if input.limitByCapacity { remaining -= task.durationMinutes }
            }
        }

        var scheduled: [PlannedItem] = []
        var overflow: [OverflowItem] = []
        var considered: [RecordID] = []
        for task in ranked {
            guard task.tier.isIncluded(in: input.level) else {
                overflow.append(OverflowItem(taskID: task.id, reason: .notInLevel))
                continue
            }
            considered.append(task.id)


            if input.rules >= 2, input.dayType == .lowEnergy, task.module != .study, task.tier != .minimum {
                overflow.append(OverflowItem(taskID: task.id, reason: .tiredDay))
                continue
            }
            if let placed = early[task.id] {
                scheduled.append(PlannedItem(taskID: task.id, range: placed, origin: .scheduled))
                continue
            }
            guard task.durationMinutes <= remaining else {
                overflow.append(OverflowItem(taskID: task.id, reason: .capacityExceeded))
                continue
            }


            let mode: SlotMode = preferred(task).map { .closest($0.start, $0.end) } ?? .earliest
            let hold = avoid(task)
            guard let found = slot(task, mode, avoiding: hold) ?? (hold != nil ? slot(task, mode, avoiding: nil) : nil) else {
                overflow.append(OverflowItem(taskID: task.id, reason: .noFreeSlot))
                continue
            }
            let placed = take(found.index, start: found.start, task)
            scheduled.append(PlannedItem(taskID: task.id, range: placed, origin: .scheduled))
            if input.limitByCapacity { remaining -= task.durationMinutes }
        }
        return finish(scheduled, overflow, considered)
    }

    enum SlotMode {

        case earliest

        case inside(Int, Int)

        case closest(Int, Int)
    }




    static func findSlot(in free: [MinuteRange], minutes d: Int, latestEnd: Int, mode: SlotMode,
                         avoid: MinuteRange?, gap: Int) -> (index: Int, start: Int)? {
        var best: (index: Int, start: Int, cost: Int)?
        for (index, interval) in free.enumerated() {
            let lo = interval.start
            let hi = min(interval.end, latestEnd) - d
            guard hi >= lo else { continue }
            var spans = [(lo, hi)]
            if let avoid {

                spans = [(lo, min(hi, avoid.start - gap - d)), (max(lo, avoid.end + gap), hi)].filter { $0.0 <= $0.1 }
            }
            for (a, b) in spans {
                let start: Int
                let cost: Int
                switch mode {
                case .earliest:
                    start = a; cost = 0
                case let .inside(ws, we):
                    start = max(a, ws)
                    guard start <= b, start + d <= we else { continue }
                    cost = 0
                case let .closest(ws, we):
                    start = min(max(ws, a), b)
                    cost = start < ws ? ws - start : max(0, start + d - we)
                }
                if best.map({ (cost, start) < ($0.cost, $0.start) }) ?? true {
                    best = (index, start, cost)
                }
            }
        }
        return best.map { ($0.index, $0.start) }
    }



    static func ranksBefore(_ lhs: PlanTask, _ rhs: PlanTask) -> Bool {
        if lhs.tier != rhs.tier { return tierRank(lhs.tier) < tierRank(rhs.tier) }
        if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
        return idOrder(lhs.id, rhs.id)
    }



    static func priorityFirst(_ lhs: PlanTask, _ rhs: PlanTask, routinesLast: Bool) -> Bool {
        if routinesLast, lhs.isRoutine != rhs.isRoutine { return !lhs.isRoutine }
        if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
        if lhs.tier != rhs.tier { return tierRank(lhs.tier) < tierRank(rhs.tier) }
        return idOrder(lhs.id, rhs.id)
    }

    private static func tierRank(_ tier: TaskTier) -> Int {
        switch tier {
        case .minimum: return 0
        case .normal: return 1
        case .ideal: return 2
        }
    }

    static func idOrder(_ lhs: RecordID, _ rhs: RecordID) -> Bool {
        lhs.rawValue.uuidString < rhs.rawValue.uuidString
    }

    static func lockOrder(_ lhs: LockedPlacement, _ rhs: LockedPlacement) -> Bool {
        (lhs.range.start, lhs.range.end, lhs.taskID.rawValue.uuidString)
            < (rhs.range.start, rhs.range.end, rhs.taskID.rawValue.uuidString)
    }

    static func blockOrder(_ lhs: ProtectedBlock, _ rhs: ProtectedBlock) -> Bool {
        if lhs.range.start != rhs.range.start { return lhs.range.start < rhs.range.start }
        if lhs.range.end != rhs.range.end { return lhs.range.end < rhs.range.end }
        if lhs.id != rhs.id { return idOrder(lhs.id, rhs.id) }
        return kindRank(lhs.kind) < kindRank(rhs.kind)
    }

    private static func kindRank(_ kind: BlockKind) -> Int {
        switch kind {
        case .sleepRest: return 0
        case .fixedObligation: return 1
        case .completed: return 2
        }
    }


    static func padded(_ range: MinuteRange, by gap: Int) -> MinuteRange {
        guard gap > 0 else { return range }
        return MinuteRange(checkedStart: max(range.start - gap, 0), end: min(range.end + gap, MinuteRange.maxEnd))
    }


    static func unionMinutes(_ ranges: [MinuteRange]) -> Int {
        var total = 0
        var cursor = 0
        for range in ranges.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            let start = max(range.start, cursor)
            if range.end > start { total += range.end - start }
            cursor = max(cursor, range.end)
        }
        return total
    }


    static func freeIntervals(in window: MinuteRange, minus occupied: [MinuteRange]) -> [MinuteRange] {
        var result: [MinuteRange] = []
        var cursor = window.start
        for range in occupied.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            if range.end <= cursor || range.start >= window.end { continue }
            if range.start > cursor, let gap = try? MinuteRange(start: cursor, end: min(range.start, window.end)) {
                result.append(gap)
            }
            cursor = max(cursor, range.end)
            if cursor >= window.end { break }
        }
        if cursor < window.end, let tail = try? MinuteRange(start: cursor, end: window.end) {
            result.append(tail)
        }
        return result
    }
}
