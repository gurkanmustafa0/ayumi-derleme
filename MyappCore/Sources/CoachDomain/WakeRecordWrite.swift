import Foundation
import SharedKernel




extension CoachPilotState {

    public mutating func setWoke(_ minute: Int?, on day: LocalDay, operationID: OperationID) throws -> Bool {
        if let minute, !(MinuteRange.rolloverMinute..<(24 * 60 + MinuteRange.rolloverMinute)).contains(minute) {
            throw CoachPilotError.invalidRecord("woke")
        }
        guard record(for: day).woke != minute else { return false }
        return change(day, operationID) { $0.woke = minute }
    }
}
