import Foundation
import SharedKernel






public struct WakeRecordConfirmation: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let day: LocalDay
    public let minute: Int
    public let previousMinute: Int?
    public let shownAtMinute: Int



    fileprivate let operationsAtPresentation: [UUID]

    fileprivate init(id: UUID, day: LocalDay, minute: Int, previousMinute: Int?, shownAtMinute: Int,
                     operationsAtPresentation: [UUID]) {
        self.id = id; self.day = day; self.minute = minute
        self.previousMinute = previousMinute; self.shownAtMinute = shownAtMinute
        self.operationsAtPresentation = operationsAtPresentation
    }


    fileprivate static func isRealDayMinute(_ minute: Int) -> Bool {
        (MinuteRange.rolloverMinute..<(24 * 60 + MinuteRange.rolloverMinute)).contains(minute)
    }
}




public struct WakeRecordReceipt: Equatable, Sendable {
    public let operationID: UUID
    public let day: LocalDay
    public let previousMinute: Int?
    public let savedMinute: Int

    fileprivate init(operationID: UUID, day: LocalDay, previousMinute: Int?, savedMinute: Int) {
        self.operationID = operationID; self.day = day
        self.previousMinute = previousMinute; self.savedMinute = savedMinute
    }
}

public enum WakeRecordOutcome: Equatable, Sendable {
    case saved(WakeRecordReceipt)

    case alreadyRecorded
    case stale
    case dayChanged
    case invalidClock
}

extension CoachPilotSession {



    public func prepareWakeConfirmation(day: LocalDay, proposedMinute: Int, currentDay: LocalDay,
                                        currentMinute: Int, operationID: UUID = UUID()) -> WakeRecordConfirmation? {
        guard day == currentDay,
              WakeRecordConfirmation.isRealDayMinute(currentMinute),
              WakeRecordConfirmation.isRealDayMinute(proposedMinute), proposedMinute <= currentMinute,
              !state.appliedOperations.contains(operationID) else { return nil }
        return .init(id: operationID, day: day, minute: proposedMinute,
                     previousMinute: state.record(for: day).woke, shownAtMinute: currentMinute,
                     operationsAtPresentation: state.appliedOperations)
    }





    public mutating func confirmWake(_ shown: WakeRecordConfirmation, currentDay: LocalDay,
                                     currentMinute: Int) throws -> WakeRecordOutcome {
        guard shown.day == currentDay else { return .dayChanged }
        guard WakeRecordConfirmation.isRealDayMinute(currentMinute), currentMinute >= shown.shownAtMinute,
              WakeRecordConfirmation.isRealDayMinute(shown.minute), shown.minute <= currentMinute else { return .invalidClock }
        let present = state.record(for: shown.day).woke

        if state.appliedOperations.contains(shown.id) {
            return present == shown.minute ? .alreadyRecorded : .stale
        }
        guard present == shown.previousMinute, state.appliedOperations == shown.operationsAtPresentation else { return .stale }
        guard present != shown.minute else { return .alreadyRecorded }
        let changed = try apply { next in
            try next.setWoke(shown.minute, on: shown.day, operationID: OperationID(shown.id))
        }
        guard changed, state.record(for: shown.day).woke == shown.minute,
              state.appliedOperations.contains(shown.id) else { return .stale }
        return .saved(.init(operationID: shown.id, day: shown.day, previousMinute: present, savedMinute: shown.minute))
    }
}
