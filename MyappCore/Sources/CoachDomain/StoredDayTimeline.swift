import Foundation
import SharedKernel



public struct StoredDayTimeline: Equatable, Sendable {
    public enum Availability: Equatable, Sendable { case unavailable, noPlan, plan }
    public enum Kind: Equatable, Sendable { case planned, fixed, completion, pendingLock }
    public struct Row: Identifiable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let kind: Kind
        public let range: MinuteRange
        public let completed: Bool

        public var loose = false
    }
    public let availability: Availability
    public let rows: [Row]
    public let unplaced: [String]

    public static func read(_ state: CoachPilotState?, day: LocalDay, today: LocalDay) -> Self {
        guard let state else { return .init(availability: .unavailable, rows: [], unplaced: []) }
        let record = state.record(for: day)
        let input = record.accepted.last?.input
        var rows: [Row] = []


        let done = day <= today ? record.completed : []
        let doneIDs = Set(done.map(\.taskID))
        func title(_ id: UUID) -> String {
            let task = input?.tasks.first(where: { $0.id == id })
                ?? record.tasks.first(where: { $0.id == id })
                ?? record.accepted.reversed().compactMap { $0.input.tasks.first(where: { $0.id == id }) }.first
            guard let task else { return "Kayıtlı iş" }
            return task.module == "study" ? "TUS çalışması" : task.title
        }

        for event in done where !event.isUntimed {
            guard let range = try? MinuteRange(start: event.start, end: event.end) else {
                return .init(availability: .unavailable, rows: [], unplaced: [])
            }
            rows.append(.init(id: "done-" + event.taskID.uuidString, title: title(event.taskID),
                              kind: .completion, range: range, completed: true))
        }

        guard let input else {
            return .init(availability: .noPlan, rows: sorted(rows), unplaced: [])
        }


        guard let plan = try? state.acceptedPlan(for: day) else {
            return .init(availability: .unavailable, rows: [], unplaced: [])
        }

        let meals = (input.rules ?? 0) >= 7 ? CoachPilotState.mealIDs(in: input) : []
        for item in plan.items {
            let id = item.taskID.rawValue
            rows.append(.init(id: "plan-" + id.uuidString, title: title(id), kind: .planned,
                              range: item.range, completed: doneIDs.contains(id), loose: meals.contains(id)))
        }
        for lock in plan.pendingLocks {
            let id = lock.taskID.rawValue
            rows.append(.init(id: "lock-\(id.uuidString)-\(lock.range.start)-\(lock.range.end)",
                              title: title(id), kind: .pendingLock, range: lock.range, completed: false))
        }


        var seen = Set<String>()
        for block in input.fixed {
            guard let range = try? MinuteRange(start: block.start, end: block.end) else {
                return .init(availability: .unavailable, rows: [], unplaced: [])
            }
            let id = "fixed-\(block.id.uuidString)-\(block.start)-\(block.end)-\(block.title)"
            guard seen.insert(id).inserted else { continue }
            rows.append(.init(id: id, title: block.title, kind: .fixed, range: range, completed: false))
        }
        return .init(availability: .plan, rows: sorted(rows),
                     unplaced: plan.overflow.map { title($0.taskID.rawValue) })
    }

    private static func sorted(_ rows: [Row]) -> [Row] {
        rows.sorted { a, b in
            if a.range.start != b.range.start { return a.range.start < b.range.start }
            if a.range.end != b.range.end { return a.range.end < b.range.end }
            return a.id < b.id
        }
    }
}
