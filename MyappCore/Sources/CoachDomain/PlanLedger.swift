import Foundation
import SharedKernel



public struct PlanDiff: Equatable, Sendable {
    public let added: [RecordID]
    public let removed: [RecordID]
    public let moved: [RecordID]
    public let unchanged: [RecordID]

    public let keptLocked: [RecordID]

    public let lockChanged: [RecordID]
    public let newlyOverflowed: [RecordID]
    public let leftOverflow: [RecordID]

    public let overflowReasonChanged: [RecordID]
    public let dayTypeChanged: Bool
    public let levelChanged: Bool
    public let capacityChanged: Bool
    public let conflictsAdded: [PlanConflict]
    public let conflictsResolved: [PlanConflict]

    public let identical: Bool


    public var isEmpty: Bool { identical }

    public static func between(_ old: DailyPlan, _ new: DailyPlan) -> PlanDiff {
        let before = Dictionary(old.items.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })
        let after = Dictionary(new.items.map { ($0.taskID, $0) }, uniquingKeysWith: { first, _ in first })
        func sorted<S: Sequence>(_ ids: S) -> [RecordID] where S.Element == RecordID {
            Array(Set(ids)).sorted(by: DailyPlanner.idOrder)
        }
        let common = Set(before.keys).intersection(after.keys)
        let oldOverflow = Dictionary(old.overflow.map { ($0.taskID, $0.reason) }, uniquingKeysWith: { first, _ in first })
        let newOverflow = Dictionary(new.overflow.map { ($0.taskID, $0.reason) }, uniquingKeysWith: { first, _ in first })
        let oldLocks = Set(old.lockedPlacements), newLocks = Set(new.lockedPlacements)
        let oldPending = Set(old.pendingLocks), newPending = Set(new.pendingLocks)
        let kept = oldLocks.intersection(newLocks).subtracting(oldPending).subtracting(newPending)
        let lockDelta = oldLocks.symmetricDifference(newLocks).union(oldPending.symmetricDifference(newPending))
        let oldConflicts = Set(old.conflicts), newConflicts = Set(new.conflicts)
        return PlanDiff(
            added: sorted(Set(after.keys).subtracting(before.keys)),
            removed: sorted(Set(before.keys).subtracting(after.keys)),
            moved: sorted(common.filter { before[$0]!.range != after[$0]!.range }),
            unchanged: sorted(common.filter { before[$0]! == after[$0]! }),
            keptLocked: sorted(kept.map(\.taskID)),
            lockChanged: sorted(lockDelta.map(\.taskID)),
            newlyOverflowed: sorted(Set(newOverflow.keys).subtracting(oldOverflow.keys)),
            leftOverflow: sorted(Set(oldOverflow.keys).subtracting(newOverflow.keys)),
            overflowReasonChanged: sorted(Set(oldOverflow.keys).intersection(newOverflow.keys)
                .filter { oldOverflow[$0] != newOverflow[$0] }),
            dayTypeChanged: old.dayType != new.dayType,
            levelChanged: old.level != new.level,
            capacityChanged: old.rationale.capacityMinutes != new.rationale.capacityMinutes,
            conflictsAdded: newConflicts.subtracting(oldConflicts).sorted { $0.sortKey < $1.sortKey },
            conflictsResolved: oldConflicts.subtracting(newConflicts).sorted { $0.sortKey < $1.sortKey },
            identical: old == new)
    }
}


public enum ReplanReason: Hashable, Sendable {
    case dayTypeChanged
    case levelChanged
    case tasksChanged
    case constraintsChanged
    case softRestartAccepted
    case userRequested
}


public struct PlanProposal: Equatable, Sendable {
    public let baseRevision: RevisionID
    public let candidate: DailyPlan
    public let reason: ReplanReason
    public let diff: PlanDiff
}

public enum PlanChangeCause: Hashable, Sendable {
    case initial
    case accepted(ReplanReason)
    case lockChanged(RecordID, locked: Bool)

    case undo(restoring: RevisionID)
}

public struct PlanVersion: Equatable, Sendable {
    public let revision: Revision
    public let plan: DailyPlan
    public let cause: PlanChangeCause
}

public enum PlanLedgerError: Error, Equatable, Sendable {

    case staleProposal


    case staleConstraints

    case lockNotKept(RecordID)

    case completedTaskPlanned(RecordID)

    case overlapsProtected(task: RecordID, block: RecordID)
    case operationIDReused
    case revisionIDReused
    case nothingToUndo
    case unknownItem
    case dayMismatch
}







public struct PlanLedger: Equatable, Sendable {
    public private(set) var versions: [PlanVersion]
    private var operations: [OperationID: Operation] = [:]

    private enum Operation: Equatable, Sendable {
        case accept(PlanProposal, RevisionID)
        case lock(RecordID, Bool, RevisionID)
        case undo(RevisionID)
    }

    public init(initial plan: DailyPlan, revisionID: RevisionID) throws {
        versions = [PlanVersion(revision: try Revision(id: revisionID), plan: plan, cause: .initial)]
    }

    public var current: PlanVersion { versions[versions.count - 1] }


    public func propose(_ candidate: DailyPlan, reason: ReplanReason) -> PlanProposal {
        PlanProposal(baseRevision: current.revision.id, candidate: candidate, reason: reason,
                     diff: PlanDiff.between(current.plan, candidate))
    }


    @discardableResult
    public mutating func accept(_ proposal: PlanProposal, currentBlocks: [ProtectedBlock],
                                operationID: OperationID, newRevisionID: RevisionID) throws -> RevisionID {
        let operation = Operation.accept(proposal, newRevisionID)
        if let id = try replay(operation, operationID) { return id }
        guard proposal.baseRevision == current.revision.id else { throw PlanLedgerError.staleProposal }
        let candidate = proposal.candidate
        guard candidate.day == current.plan.day else { throw PlanLedgerError.dayMismatch }
        try Self.validate(candidate, against: currentBlocks)
        let done = Set(currentBlocks.filter { $0.kind == .completed }.map(\.id))
        let candidateLocks = Set(candidate.lockedPlacements)
        for lock in current.plan.lockedPlacements where !done.contains(lock.taskID) {
            guard candidateLocks.contains(lock) else { throw PlanLedgerError.lockNotKept(lock.taskID) }
        }
        return try append(candidate, cause: .accepted(proposal.reason),
                          revisionID: newRevisionID, operation: operation, operationID: operationID)
    }



    @discardableResult
    public mutating func setLocked(_ taskID: RecordID, locked: Bool, operationID: OperationID,
                                   newRevisionID: RevisionID) throws -> RevisionID {
        let operation = Operation.lock(taskID, locked, newRevisionID)
        if let id = try replay(operation, operationID) { return id }
        let plan = current.plan
        let items: [PlannedItem]
        var pending = plan.pendingLocks
        if let item = plan.items.first(where: { $0.taskID == taskID }) {
            items = plan.items.map {
                $0.taskID == taskID ? PlannedItem(taskID: taskID, range: item.range, origin: locked ? .locked : .scheduled) : $0
            }
        } else if !locked, pending.contains(where: { $0.taskID == taskID }) {

            pending.removeAll { $0.taskID == taskID }
            items = plan.items
        } else {
            throw PlanLedgerError.unknownItem
        }
        let lockedMinutes = DailyPlanner.unionMinutes(
            items.filter { $0.origin == .locked }.map(\.range) + pending.map(\.range))
        let scheduledMinutes = items.filter { $0.origin == .scheduled }.reduce(0) { $0 + $1.range.duration }
        let r = plan.rationale
        let rationale = PlanRationale(
            dayType: r.dayType, level: r.level, suggestedLevel: r.suggestedLevel,
            capacityMinutes: r.capacityMinutes, completedMinutes: r.completedMinutes,
            lockedMinutes: lockedMinutes, scheduledMinutes: scheduledMinutes,
            protectedBlockIDs: r.protectedBlockIDs, completedLockedTaskIDs: r.completedLockedTaskIDs,
            consideredOrder: r.consideredOrder)
        let updated = DailyPlan(day: plan.day, dayType: plan.dayType, level: plan.level, items: items,
                                pendingLocks: pending, overflow: plan.overflow, conflicts: plan.conflicts,
                                rationale: rationale, blocks: plan.blocks)
        return try append(updated, cause: .lockChanged(taskID, locked: locked),
                          revisionID: newRevisionID, operation: operation, operationID: operationID)
    }





    @discardableResult
    public mutating func undo(currentBlocks: [ProtectedBlock], operationID: OperationID,
                              newRevisionID: RevisionID) throws -> RevisionID {
        let operation = Operation.undo(newRevisionID)
        if let id = try replay(operation, operationID) { return id }
        guard let parent = current.revision.parents.first,
              let previous = versions.last(where: { $0.revision.id == parent }) else {
            throw PlanLedgerError.nothingToUndo
        }
        try Self.validate(previous.plan, against: currentBlocks)
        return try append(previous.plan, cause: .undo(restoring: previous.revision.id),
                          revisionID: newRevisionID, operation: operation, operationID: operationID)
    }



    static func validate(_ plan: DailyPlan, against currentBlocks: [ProtectedBlock]) throws {
        guard Set(plan.blocks) == Set(currentBlocks) else { throw PlanLedgerError.staleConstraints }
        let done = Set(currentBlocks.filter { $0.kind == .completed }.map(\.id))
        for item in plan.items {
            if done.contains(item.taskID) { throw PlanLedgerError.completedTaskPlanned(item.taskID) }
            if let block = currentBlocks.sorted(by: DailyPlanner.blockOrder).first(where: { $0.range.overlaps(item.range) }) {
                throw PlanLedgerError.overlapsProtected(task: item.taskID, block: block.id)
            }
        }
    }

    private func replay(_ operation: Operation, _ id: OperationID) throws -> RevisionID? {
        guard let prior = operations[id] else { return nil }
        guard prior == operation else { throw PlanLedgerError.operationIDReused }
        switch prior {
        case .accept(_, let revision), .lock(_, _, let revision), .undo(let revision): return revision
        }
    }

    private mutating func append(_ plan: DailyPlan, cause: PlanChangeCause, revisionID: RevisionID,
                                 operation: Operation, operationID: OperationID) throws -> RevisionID {
        guard !versions.contains(where: { $0.revision.id == revisionID }) else {
            throw PlanLedgerError.revisionIDReused
        }
        let revision = try Revision(id: revisionID, parents: [current.revision.id])
        versions.append(PlanVersion(revision: revision, plan: plan, cause: cause))
        operations[operationID] = operation
        return revisionID
    }
}
