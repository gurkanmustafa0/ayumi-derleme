import Foundation
import SharedKernel






extension CoachPilotSession {
    public func wakeOffer(_ intent: DayIntent, ownerText: String, receivedOn: LocalDay?, currentDay: LocalDay,
                          currentMinute: Int) -> WakeRecordConfirmation? {
        guard receivedOn == currentDay, state.record(for: currentDay).woke == nil,
              let clock = intent.woke, let minute = try? DayIntent.minute(clock) else { return nil }
        do {
            guard try intent.laterDay(saidOn: currentDay, ownerText: ownerText) == nil else { return nil }
        } catch { return nil }
        return prepareWakeConfirmation(day: currentDay, proposedMinute: minute, currentDay: currentDay, currentMinute: currentMinute)
    }
}






public struct WakeSeen: Equatable, Sendable {
    public let day: LocalDay
    public let woke: Int?
    public let operations: [UUID]
    public init(day: LocalDay, woke: Int?, operations: [UUID]) { self.day = day; self.woke = woke; self.operations = operations }
}

extension CoachPilotSession {
    public func wakeSeen(currentDay: LocalDay) -> WakeSeen { 
        .init(day: currentDay, woke: state.record(for: currentDay).woke, operations: state.appliedOperations)
    }

    public enum WakeEntry: Equatable, Sendable {
        case ready(WakeRecordConfirmation)

        case changed(WakeSeen)

        case same
        case invalidClock
    }

    public func wakeEntry(seen: WakeSeen, minute: Int, currentDay: LocalDay, currentMinute: Int) -> WakeEntry {
        let now = wakeSeen(currentDay: currentDay)
        guard now == seen else { return .changed(now) }
        if seen.woke == minute { return .same }
        guard let shown = prepareWakeConfirmation(day: currentDay, proposedMinute: minute, currentDay: currentDay,
                                                  currentMinute: currentMinute) else { return .invalidClock }
        return .ready(shown)
    }
}



public enum WakeAttempt: Equatable, Sendable {

    case written

    case writtenThenChanged(now: Int?)


    case notWritten



    case unverified
}

extension CoachPilotState {




    public func wakeAttempt(_ shown: WakeRecordConfirmation, seen: [UUID]) -> WakeAttempt {
        guard appliedOperations.contains(shown.id) else {
            let known = Set(appliedOperations)
            let whole = appliedOperations.count < Self.operationMemory && seen.allSatisfy(known.contains)
            return whole ? .notWritten : .unverified
        }
        let now = record(for: shown.day).woke
        return now == shown.minute ? .written : .writtenThenChanged(now: now)
    }
}
