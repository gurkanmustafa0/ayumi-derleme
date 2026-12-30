import Foundation
import SharedKernel










extension CoachPilotState {

    static let skipMemoryDays = 7

    static let routineItemLimit = 100


    public func skippedCopies(on day: LocalDay) -> Set<UUID> {
        Set((routineSkipped?[day.description] ?? []).compactMap { UUID(uuidString: $0) })
    }


    public mutating func setRoutine(_ next: DailyRoutine, operationID: OperationID) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        guard next.items.count <= Self.routineItemLimit else { throw CoachPilotError.invalidRecord("routine") }
        for item in next.items { try item.habit?.validate() }
        routine = next
        remember(operationID)
        return true
    }


    public struct RoutineChange: Equatable, Sendable {

        public let removedTomorrow: [TaskRecord]



        public let tomorrowPlanStale: Bool
    }







    public mutating func setRoutine(_ next: DailyRoutine, today: LocalDay,
                                    operationID: OperationID) throws -> RoutineChange? {
        let old = routine ?? DailyRoutine()
        guard try setRoutine(next, operationID: operationID) else { return nil }
        let none = RoutineChange(removedTomorrow: [], tomorrowPlanStale: false)

        let ahead = days.keys.filter { $0 > today.description }.sorted().compactMap { try? Self.day(fromKey: $0) }
        var removed: [TaskRecord] = [], stale = false
        for day in ahead {
            let gone = takeOffCopies(of: old, now: next, on: day)
            guard !gone.isEmpty else { continue }
            removed += gone
            stale = stale || !record(for: day).accepted.isEmpty
        }
        return removed.isEmpty ? none : RoutineChange(removedTomorrow: removed, tomorrowPlanStale: stale)
    }

    private mutating func takeOffCopies(of old: DailyRoutine, now next: DailyRoutine, on tomorrow: LocalDay) -> [TaskRecord] {
        var r = record(for: tomorrow)
        let held = Set(r.completed.map(\.taskID) + r.locks.map(\.taskID) + (r.ownerUnticked ?? []))
        var gone = Set<UUID>()
        for item in old.items {
            let now = next.items.first { $0.id == item.id }
            guard now != item else { continue }
            let was = DailyRoutine(items: [item]).due(on: tomorrow, skip: [])
            let will = now.map { DailyRoutine(items: [$0]).due(on: tomorrow, skip: []) } ?? []
            for copy in was where !will.contains(copy) && !held.contains(copy.id)
                && r.tasks.contains(where: { $0 == copy }) {
                gone.insert(copy.id)
            }
        }
        guard !gone.isEmpty else { return [] }
        let removed = r.tasks.filter { gone.contains($0.id) }
        r.tasks.removeAll { gone.contains($0.id) }
        days[tomorrow.description] = r
        return removed
    }




    public mutating func adoptDeviceRoutine(_ device: DailyRoutine, skipped: [String: [String]],
                                            on today: LocalDay, operationID: OperationID) -> Bool {
        guard routine == nil, !appliedOperations.contains(operationID.rawValue) else { return false }
        guard device.items.count <= Self.routineItemLimit else { return false }
        routine = device
        for (key, ids) in skipped {
            guard let day = try? Self.day(fromKey: key) else { continue }
            let valid = ids.compactMap { UUID(uuidString: $0) }
            if !valid.isEmpty { markSkipped(valid, on: day, today: today) }
        }
        remember(operationID)
        return true
    }



    mutating func markSkipped(_ ids: [UUID], on day: LocalDay, today: LocalDay) {
        guard !ids.isEmpty else { return }
        var map = routineSkipped ?? [:]
        let oldest = (try? today.adding(days: -Self.skipMemoryDays))?.description ?? today.description
        map = map.filter { $0.key >= oldest }
        guard day.description >= oldest else { routineSkipped = map.isEmpty ? nil : map; return }
        var set = Set(map[day.description] ?? [])
        for id in ids { set.insert(id.uuidString) }
        map[day.description] = set.sorted()
        routineSkipped = map
    }


    mutating func unmarkSkipped(_ id: UUID, on day: LocalDay) {
        guard var map = routineSkipped, let ids = map[day.description] else { return }
        let kept = ids.filter { $0 != id.uuidString }
        map[day.description] = kept.isEmpty ? nil : kept
        routineSkipped = map.isEmpty ? nil : map
    }





    public mutating func removeTask(_ taskID: RecordID, on day: LocalDay, skippingRoutineCopy: Bool,
                                    operationID: OperationID) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        if skippingRoutineCopy { markSkipped([taskID.rawValue], on: day, today: day) }
        return removeTask(taskID, on: day, operationID: operationID)
    }


    public enum RoutineCopyReturn: Equatable, Sendable {

        case comesBack


        case notTomorrow(DailyRoutine.Item?)



        case skippedTomorrow

        case alreadyTomorrow
    }






    public func routineCopyReturnsTomorrow(_ taskID: UUID, on day: LocalDay) -> RoutineCopyReturn? {
        guard let routine, let next = try? day.adding(days: 1) else { return nil }
        guard let item = routine.item(forCopy: taskID, on: day) else { return .notTomorrow(nil) }
        if holdsCopy(taskID, of: item, from: day, on: next) { return .alreadyTomorrow }
        guard item.isDue(on: next) else { return .notTomorrow(item) }


        guard let same = DailyRoutine.partID(of: taskID, item: item, from: day, to: next) else { return .skippedTomorrow }
        let skip = skippedCopies(on: next).union(record(for: next).tasks.map(\.id))
        let back = DailyRoutine(items: [item]).due(on: next, skip: skip).contains { $0.id == same }
        return back ? .comesBack : .skippedTomorrow
    }





    func holdsCopy(_ taskID: UUID, of item: DailyRoutine.Item, from day: LocalDay, on next: LocalDay) -> Bool {
        guard let same = DailyRoutine.partID(of: taskID, item: item, from: day, to: next) else { return false }
        return record(for: next).tasks.contains { $0.id == same }
    }






    func routineCopyReplaced(_ task: TaskRecord, from earlier: LocalDay, days: Int) -> Bool {
        guard isRoutineCopy(task, on: earlier) else { return false }
        guard let item = routine?.item(forCopy: task.id, on: earlier) else { return true }
        for k in 1...max(days, 1) {
            guard let d = try? earlier.adding(days: k) else { return true }
            if item.isDue(on: d) { return true }
        }
        return false
    }





    public mutating func removeTasks(_ taskIDs: [RecordID], on day: LocalDay, routineCopies: Set<UUID>,
                                     operationID: OperationID) -> Bool {
        let ids = Set(taskIDs.map(\.rawValue))
        guard !ids.isEmpty, !appliedOperations.contains(operationID.rawValue) else { return false }
        let copies = ids.intersection(routineCopies)
        if !copies.isEmpty { markSkipped(copies.sorted { $0.uuidString < $1.uuidString }, on: day, today: day) }
        return change(day, operationID) { r in
            r.tasks.removeAll { ids.contains($0.id) }
            r.locks.removeAll { ids.contains($0.taskID) }
        }
    }

    func validateRoutine() throws {
        if let routine {

            guard routine.droppedOnLoad == 0, routine.items.count <= Self.routineItemLimit else {
                throw CoachPilotError.invalidRecord("routine")
            }
        }
        for (key, ids) in routineSkipped ?? [:] {
            _ = try Self.day(fromKey: key)
            for id in ids where UUID(uuidString: id) == nil { throw CoachPilotError.invalidRecord("routineSkipped") }
        }
    }
}
