import Foundation
import SharedKernel

extension CoachPilotState {


    public enum FixedOccurrenceRemoval: Equatable, Sendable {
        case changed, missing, ambiguous, unchanged
    }




    @discardableResult
    public mutating func removeFixedOccurrence(named title: String, on day: LocalDay,
                                               expected: BlockRecord? = nil, operationID: OperationID) -> FixedOccurrenceRemoval {
        let key = TaskShaping.matchKey(title)
        guard !key.isEmpty else { return .missing }
        let matches = fixedBlocks(on: day).filter {
            TaskShaping.matchKey($0.title) == key && fixedMark($0.id, on: day) == nil
        }
        guard matches.count == 1, let block = matches.first else {
            return matches.isEmpty ? .missing : .ambiguous
        }
        if let expected, block != expected { return .unchanged }
        if settings.everyDay.contains(where: { $0.id == block.id && $0.isOn(day) }) {
            return markFixed(block.id, .skipped, on: day, operationID: operationID) ? .changed : .unchanged
        }
        guard record(for: day).fixed.contains(where: { $0.id == block.id }) else { return .unchanged }
        return removeFixedBlock(block.id, on: day, operationID: operationID) ? .changed : .unchanged
    }
}
