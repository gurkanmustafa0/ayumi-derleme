import Foundation
import SharedKernel






public struct SameNameRemoval: Equatable, Sendable {

    public let remove: [CoachPilotState.TaskRecord]

    public let keptDone: Int

    public let keptLocked: Int



    public init(named title: String, tasks: [CoachPilotState.TaskRecord], done: Set<UUID>, locked: Set<UUID>) {
        let key = TaskShaping.matchKey(title)
        let named = tasks.filter { TaskShaping.matchKey($0.title) == key }
        let open = named.filter { !done.contains($0.id) }
        remove = open.filter { !locked.contains($0.id) }
        keptDone = named.count - open.count
        keptLocked = open.count - remove.count
    }


    public var noneOpen: Bool { remove.isEmpty && keptLocked == 0 }




    public func refusal(_ title: String) -> String? {
        guard remove.isEmpty, keptLocked > 0 else { return nil }
        return "\"\(title)\" için saati kilitlemişsin; listeden elle çıkar."
    }



    public var keptNote: String? {
        guard !remove.isEmpty, keptDone + keptLocked > 0 else { return nil }
        var kept: [String] = []
        if keptDone > 0 { kept.append("\(keptDone) bitmiş") }
        if keptLocked > 0 { kept.append("\(keptLocked) kilitli") }
        let gone = remove.count == 1 ? "1 parça çıkarıldı" : "\(remove.count) parça çıkarıldı"
        return gone + "; " + kept.joined(separator: " ve ") + " parça listede kaldı."
    }
}
