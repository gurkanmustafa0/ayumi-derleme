import Foundation




public struct StudyTimerLivePresentation: Equatable, Sendable {
    public enum Mode: String, Equatable, Sendable { case running, paused, needsConfirmation }

    public let sessionID: UUID
    public let mode: Mode
    public let seconds: Int


    public let displayStart: Date?


    public let reliableUntil: Date?

    public static func make(_ timer: StudyTimer, at now: Date,
                            evidence: ElapsedEvidence?) -> Self? {
        guard timer.status != .finished, now.timeIntervalSinceReferenceDate.isFinite,
              let snapshot = try? timer.snapshot(at: now, evidence: evidence),
              let seconds = Int(exactly: snapshot.totalSeconds.rounded(.down)), seconds >= 0 else { return nil }
        let id = timer.sessionID.rawValue
        if snapshot.pendingSegment != nil {
            return Self(sessionID: id, mode: .needsConfirmation, seconds: seconds,
                        displayStart: nil, reliableUntil: nil)
        }
        if snapshot.status == .paused {
            return Self(sessionID: id, mode: .paused, seconds: seconds,
                        displayStart: nil, reliableUntil: nil)
        }
        let running = max(0, snapshot.totalSeconds - snapshot.confirmedTotalSeconds)
        let remaining = timer.longSegmentThreshold - running
        guard remaining > 0 else { return nil }
        let start = now.addingTimeInterval(-snapshot.totalSeconds)
        let until = now.addingTimeInterval(remaining)
        guard start.timeIntervalSinceReferenceDate.isFinite, until.timeIntervalSinceReferenceDate.isFinite,
              start <= now, until > now else { return nil }
        return Self(sessionID: id, mode: .running, seconds: seconds, displayStart: start, reliableUntil: until)
    }
}
