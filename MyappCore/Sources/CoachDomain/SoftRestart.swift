import Foundation
import SharedKernel

public enum SoftRestartPolicyError: Error, Equatable, Sendable {
    case thresholdTooSmall
}



public struct SoftRestartPolicy: Sendable {
    public let isEnabled: Bool
    public let thresholdDays: Int

    public init(isEnabled: Bool = true, thresholdDays: Int = 3) throws {
        guard thresholdDays >= 1 else { throw SoftRestartPolicyError.thresholdTooSmall }
        self.isEnabled = isEnabled
        self.thresholdDays = thresholdDays
    }
}

public struct ActivitySnapshot: Sendable {

    public let activityDays: Set<LocalDay>

    public let exemptDays: Set<LocalDay>

    public let trackingStart: LocalDay

    public let hasPendingSync: Bool

    public let suggestionDeclined: Bool

    public init(activityDays: Set<LocalDay>, exemptDays: Set<LocalDay> = [],
                trackingStart: LocalDay, hasPendingSync: Bool = false,
                suggestionDeclined: Bool = false) {
        self.activityDays = activityDays
        self.exemptDays = exemptDays
        self.trackingStart = trackingStart
        self.hasPendingSync = hasPendingSync
        self.suggestionDeclined = suggestionDeclined
    }
}





public struct SoftRestartDecline: Equatable, Sendable {
    public private(set) var isDeclined: Bool

    public init(isDeclined: Bool = false) {
        self.isDeclined = isDeclined
    }

    public mutating func decline() {
        isDeclined = true
    }


    public mutating func recordAccepted(_ id: RecordID, alreadyKnown: Bool) {
        if !alreadyKnown { isDeclined = false }
    }
}

public enum SoftRestartStatus: Equatable, Sendable {
    case disabled

    case waitingForSync

    case dismissed
    case notNeeded(missedDays: Int)

    case suggest(missedDays: Int, firstMissedDay: LocalDay)
}

public enum SoftRestart {



    public static func evaluate(_ snapshot: ActivitySnapshot, today: LocalDay,
                                policy: SoftRestartPolicy) -> SoftRestartStatus {
        guard policy.isEnabled else { return .disabled }
        guard !snapshot.hasPendingSync else { return .waitingForSync }
        if snapshot.activityDays.contains(today) { return .notNeeded(missedDays: 0) }

        var missed = 0
        var firstMissed: LocalDay?
        var cursor = try? today.adding(days: -1)
        while let day = cursor, day >= snapshot.trackingStart {
            if snapshot.activityDays.contains(day) { break }
            if !snapshot.exemptDays.contains(day) {
                missed += 1
                firstMissed = day
            }
            cursor = try? day.adding(days: -1)
        }

        guard missed >= policy.thresholdDays, let first = firstMissed else {
            return .notNeeded(missedDays: missed)
        }
        if snapshot.suggestionDeclined { return .dismissed }
        return .suggest(missedDays: missed, firstMissedDay: first)
    }
}
