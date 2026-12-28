import Foundation
import SharedKernel



public enum TodayItemState: Hashable, Sendable {
    case done
    case inProgress
    case now
    case upcoming


    case timePassed
}

public struct TodayItem: Hashable, Sendable {
    public let taskID: RecordID
    public let range: MinuteRange
    public let isLocked: Bool
    public let state: TodayItemState
}




public struct TodayDoneItem: Hashable, Sendable {
    public let taskID: RecordID



    public let recordedRange: MinuteRange?
}



public struct TodayActiveSession: Hashable, Sendable {
    public let taskID: RecordID


    public let plannedItem: TodayItem?
}



public struct TodayBoard: Equatable, Sendable {

    public let current: TodayItem?


    public let active: TodayActiveSession?


    public let items: [TodayItem]

    public let next: [TodayItem]
    public let timePassed: [TodayItem]


    public let done: [TodayDoneItem]



    public let unallocatedCapacityMinutes: Int
    public let overflowCount: Int

    public let needsAttention: Bool


    public let offerReplan: Bool












    public static func build(plan: DailyPlan, nowMinute: Int, completedTaskIDs: Set<RecordID>,
                             activeTaskID: RecordID? = nil,
                             completedRanges: [RecordID: MinuteRange] = [:],
                             withdrawn: Set<RecordID> = [], loose: Set<RecordID> = []) -> TodayBoard {
        let classified = plan.items.map { item -> TodayItem in
            let state: TodayItemState
            if completedTaskIDs.contains(item.taskID) {
                state = .done
            } else if item.taskID == activeTaskID {
                state = .inProgress
            } else if loose.contains(item.taskID) {
                state = .upcoming
            } else if item.range.end <= nowMinute {
                state = .timePassed
            } else if item.range.start <= nowMinute {
                state = .now
            } else {
                state = .upcoming
            }
            return TodayItem(taskID: item.taskID, range: item.range, isLocked: item.origin == .locked, state: state)
        }
        let current = classified.first { $0.state == .inProgress } ?? classified.first { $0.state == .now }
        let active = activeTaskID.map { id in
            TodayActiveSession(taskID: id, plannedItem: classified.first { $0.taskID == id && $0.state == .inProgress })
        }
        let completedBlocks = plan.blocks.filter { $0.kind == .completed && !withdrawn.contains($0.id) }
            .sorted(by: TodayBoard.blockOrder)
        var seen = Set<RecordID>()
        var done: [TodayDoneItem] = []


        let rangesByID = Dictionary(grouping: completedBlocks, by: \.id).mapValues { Set($0.map(\.range)) }
        for block in completedBlocks where seen.insert(block.id).inserted {
            let certain = rangesByID[block.id]?.count == 1
                && (completedRanges[block.id] ?? block.range) == block.range
            done.append(TodayDoneItem(taskID: block.id, recordedRange: certain ? block.range : nil))
        }
        for id in completedTaskIDs.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) 
        where seen.insert(id).inserted {
            done.append(TodayDoneItem(taskID: id, recordedRange: completedRanges[id]))
        }
        let next = Array(classified.filter { !loose.contains($0.taskID) }.filter { $0.state == .upcoming || ($0.state == .now && $0 != current) }.prefix(3))
        let passed = classified.filter { $0.state == .timePassed }
        let r = plan.rationale
        let remaining = max(0, r.capacityMinutes - r.completedMinutes - r.lockedMinutes - r.scheduledMinutes)
        let timeline = classified.sorted { ($0.range.start, $0.range.end) < ($1.range.start, $1.range.end) }
        return TodayBoard(current: current, active: active, items: timeline, next: next, timePassed: passed,
                          done: done,
                          unallocatedCapacityMinutes: remaining, overflowCount: plan.overflow.count,
                          needsAttention: !plan.pendingLocks.isEmpty || !plan.conflicts.isEmpty,
                          offerReplan: !passed.isEmpty)
    }

    private static func blockOrder(_ a: ProtectedBlock, _ b: ProtectedBlock) -> Bool {
        if a.range.start != b.range.start { return a.range.start < b.range.start }
        if a.range.end != b.range.end { return a.range.end < b.range.end }
        return a.id.rawValue.uuidString < b.id.rawValue.uuidString
    }
}
