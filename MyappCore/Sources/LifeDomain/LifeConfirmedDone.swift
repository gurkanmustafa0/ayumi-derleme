import Foundation
import SharedKernel












extension LifePilotState {




    public mutating func recordConfirmedWorkout(on day: LocalDay, id: UUID,
                                                operationID: OperationID) throws -> Bool {
        try markWorkoutDone(on: day, id: id, operationID: operationID)
    }



    public mutating func takeBackConfirmedWorkout(id: UUID, on day: LocalDay, operationID: OperationID) throws -> Bool {
        guard let w = workout(on: day), w.id == id, w.exercises.isEmpty else { return false }
        return try once(operationID) { s in s.workouts.removeAll { $0.id == id && $0.day == day.description } }
    }



    public mutating func recordConfirmedDrums(minutes: Int, on day: LocalDay, id: UUID,
                                              operationID: OperationID) throws -> Bool {
        guard (1...Self.practiceMinutesRange.upperBound).contains(minutes) else {
            throw LifePilotError.invalidInput("practiceMinutes")
        }
        guard practice(.drums, on: day) == nil else { return false }
        return try setPracticeMinutes(minutes, .drums, on: day, id: id, operationID: operationID)
    }




    public mutating func takeBackConfirmedDrums(id: UUID, minutes: Int, on day: LocalDay,
                                                operationID: OperationID) throws -> Bool {
        guard let p = practice(.drums, on: day), p.id == id, p.minutes == minutes, !p.done else { return false }
        return try once(operationID) { s in s.practices.removeAll { $0.id == id } }
    }
}
