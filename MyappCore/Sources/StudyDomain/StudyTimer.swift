import Foundation
import SharedKernel

public enum StudyPhase: CaseIterable, Hashable, Sendable {
    case bookFilling, video, firstLearning, activeRecall, questions, errorAnalysis, review
}

public enum TimerStatus: Equatable, Sendable {
    case running, paused, finished
}

public enum StudyTimerError: Error, Equatable, Sendable {
    case invalidTimestamp, invalidEvidence, invalidThreshold, invalidTransition
    case operationIDReused, invalidDuration, confirmationRequired, confirmationExceedsEvidence
}



public struct ElapsedEvidence: Equatable, Sendable {
    public let bootSessionID: UUID
    public let uptimeSeconds: TimeInterval

    public init(bootSessionID: UUID, uptimeSeconds: TimeInterval) throws {
        guard uptimeSeconds.isFinite, uptimeSeconds >= 0 else {
            throw StudyTimerError.invalidEvidence
        }
        self.bootSessionID = bootSessionID
        self.uptimeSeconds = uptimeSeconds
    }
}

public enum UncertainDurationReason: Equatable, Sendable {
    case missingEvidence, wallClockMovedBackward, bootChanged, monotonicMovedBackward, longSegment
}

public struct UncertainStudySegment: Equatable, Sendable {
    public let phase: StudyPhase
    public let startedAt: Date
    public let observedAt: Date
    public let observedWallSeconds: TimeInterval?
    public let observedMonotonicSeconds: TimeInterval?
    public let reason: UncertainDurationReason


    public var trustedUpperBound: TimeInterval? {
        observedMonotonicSeconds
    }
}

public struct ResolvedStudySegment: Equatable, Sendable {
    public let observation: UncertainStudySegment
    public let confirmedSeconds: TimeInterval
}



public struct StudyInterval: Equatable, Sendable {
    public let phase: StudyPhase
    public let start: Date
    public let end: Date
    public let seconds: TimeInterval
}

public struct TimerCommand: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case pause
        case resume
        case changePhase(StudyPhase)
        case finish
        case confirmUncertainSeconds(TimeInterval)
    }

    public let id: OperationID
    public let kind: Kind
    public let at: Date
    public let evidence: ElapsedEvidence?

    public init(id: OperationID, kind: Kind, at: Date, evidence: ElapsedEvidence? = nil) {
        self.id = id
        self.kind = kind
        self.at = at
        self.evidence = evidence
    }
}

public enum TimerCommandResult: Equatable, Sendable {
    case applied, duplicate, unchanged
}

public struct TimerSnapshot: Equatable, Sendable {
    public let sessionID: RecordID
    public let status: TimerStatus
    public let phase: StudyPhase

    public let secondsByPhase: [StudyPhase: TimeInterval]

    public let confirmedSecondsByPhase: [StudyPhase: TimeInterval]
    public let pendingSegment: UncertainStudySegment?

    public var totalSeconds: TimeInterval {
        StudyPhase.allCases.reduce(0) { $0 + (secondsByPhase[$1] ?? 0) }
    }

    public var confirmedTotalSeconds: TimeInterval {
        StudyPhase.allCases.reduce(0) { $0 + (confirmedSecondsByPhase[$1] ?? 0) }
    }

    public var isReadyToRecord: Bool { status == .finished && pendingSegment == nil }
}



public struct StudyTimer: Equatable, Sendable {
    public let sessionID: RecordID
    public let startedAt: Date
    public let longSegmentThreshold: TimeInterval
    public private(set) var phase: StudyPhase
    public private(set) var status: TimerStatus
    public private(set) var lastTransitionAt: Date
    public private(set) var pendingSegment: UncertainStudySegment?
    public private(set) var resolutions: [ResolvedStudySegment] = []

    public private(set) var closedIntervals: [StudyInterval] = []

    private struct Anchor: Equatable, Sendable {
        let at: Date
        let evidence: ElapsedEvidence?
    }
    private enum Observation {
        case reliable(TimeInterval)
        case uncertain(UncertainStudySegment)
    }

    private var anchor: Anchor?
    private var secondsByPhase: [StudyPhase: TimeInterval] = [:]
    private var acceptedCommands: [OperationID: TimerCommand] = [:]

    public init(sessionID: RecordID, phase: StudyPhase, startedAt: Date,
                evidence: ElapsedEvidence? = nil, longSegmentThreshold: TimeInterval = 21_600) throws {
        guard startedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw StudyTimerError.invalidTimestamp
        }
        guard longSegmentThreshold.isFinite, longSegmentThreshold > 0 else {
            throw StudyTimerError.invalidThreshold
        }
        self.sessionID = sessionID
        self.startedAt = startedAt
        self.longSegmentThreshold = longSegmentThreshold
        self.phase = phase
        self.status = .running
        self.lastTransitionAt = startedAt
        self.anchor = Anchor(at: startedAt, evidence: evidence)
    }

    @discardableResult
    public mutating func apply(_ command: TimerCommand) throws -> TimerCommandResult {
        if let prior = acceptedCommands[command.id] {
            guard prior == command else { throw StudyTimerError.operationIDReused }
            return .duplicate
        }
        try Self.validateTimestamp(command.at)
        var next = self
        let result = try next.perform(command)
        if result == .applied { next.lastTransitionAt = command.at }
        next.acceptedCommands[command.id] = command

        _ = try next.snapshot(at: command.at, evidence: command.evidence)
        self = next
        return result
    }



    public func snapshot(at: Date, evidence: ElapsedEvidence? = nil) throws -> TimerSnapshot {
        try Self.validateTimestamp(at)
        var totals = secondsByPhase
        var unresolved = pendingSegment
        if let anchor {
            switch observe(anchor, at: at, evidence: evidence) {
            case .reliable(let elapsed):
                let updated = (totals[phase] ?? 0) + elapsed
                guard updated.isFinite else { throw StudyTimerError.invalidDuration }
                totals[phase] = updated
            case .uncertain(let segment):
                unresolved = segment
            }
        }
        let result = TimerSnapshot(sessionID: sessionID, status: status, phase: phase,
                                   secondsByPhase: totals, confirmedSecondsByPhase: secondsByPhase,
                                   pendingSegment: unresolved)
        guard result.totalSeconds.isFinite, result.confirmedTotalSeconds.isFinite else {
            throw StudyTimerError.invalidDuration
        }
        return result
    }



    public func intervals(at: Date, evidence: ElapsedEvidence? = nil) -> [StudyInterval] {
        guard let anchor, case .reliable(let elapsed) = observe(anchor, at: at, evidence: evidence) else {
            return closedIntervals
        }
        return closedIntervals + [StudyInterval(phase: phase, start: anchor.at, end: at, seconds: elapsed)]
    }

    private static func validateTimestamp(_ at: Date) throws {
        guard at.timeIntervalSinceReferenceDate.isFinite else {
            throw StudyTimerError.invalidTimestamp
        }
    }

    private func observe(_ start: Anchor, at: Date, evidence: ElapsedEvidence?) -> Observation {
        let wall = at.timeIntervalSince(start.at)
        func uncertain(_ reason: UncertainDurationReason,
                       _ monotonic: TimeInterval? = nil) -> Observation {
            .uncertain(UncertainStudySegment(phase: phase, startedAt: start.at, observedAt: at,
                     observedWallSeconds: wall.isFinite ? wall : nil,
                     observedMonotonicSeconds: monotonic, reason: reason))
        }
        guard let first = start.evidence, let last = evidence else {
            return uncertain(wall < 0 ? .wallClockMovedBackward : .missingEvidence)
        }
        guard first.bootSessionID == last.bootSessionID else { return uncertain(.bootChanged) }
        let elapsed = last.uptimeSeconds - first.uptimeSeconds
        guard elapsed.isFinite, elapsed >= 0 else { return uncertain(.monotonicMovedBackward) }
        if elapsed >= longSegmentThreshold { return uncertain(.longSegment, elapsed) }

        return .reliable(elapsed)
    }

    private mutating func add(_ elapsed: TimeInterval, to phase: StudyPhase) throws {
        let updated = (secondsByPhase[phase] ?? 0) + elapsed
        guard elapsed.isFinite, elapsed >= 0, updated.isFinite else {
            throw StudyTimerError.invalidDuration
        }
        secondsByPhase[phase] = updated
    }

    private mutating func closeRunning(_ command: TimerCommand, allowUncertain: Bool) throws {
        guard let anchor else { throw StudyTimerError.invalidTransition }
        switch observe(anchor, at: command.at, evidence: command.evidence) {
        case .reliable(let elapsed):
            try add(elapsed, to: phase)
            closedIntervals.append(StudyInterval(phase: phase, start: anchor.at, end: command.at, seconds: elapsed))
        case .uncertain(let segment):
            guard allowUncertain else { throw StudyTimerError.confirmationRequired }
            pendingSegment = segment
        }
        self.anchor = nil
    }

    private mutating func perform(_ command: TimerCommand) throws -> TimerCommandResult {
        switch (status, command.kind) {
        case (.running, .pause):
            try closeRunning(command, allowUncertain: true)
            status = .paused
        case (.running, .finish):
            try closeRunning(command, allowUncertain: true)
            status = .finished
        case (.paused, .finish):

            status = .finished
        case (.paused, .resume):
            guard pendingSegment == nil else { throw StudyTimerError.confirmationRequired }
            anchor = Anchor(at: command.at, evidence: command.evidence)
            status = .running
        case (.running, .changePhase(let nextPhase)):
            guard phase != nextPhase else { return .unchanged }
            try closeRunning(command, allowUncertain: false)
            phase = nextPhase
            anchor = Anchor(at: command.at, evidence: command.evidence)
        case (.paused, .changePhase(let nextPhase)):
            guard phase != nextPhase else { return .unchanged }
            guard pendingSegment == nil else { throw StudyTimerError.confirmationRequired }
            phase = nextPhase
        case (.paused, .confirmUncertainSeconds(let seconds)),
             (.finished, .confirmUncertainSeconds(let seconds)):
            guard let segment = pendingSegment else { throw StudyTimerError.invalidTransition }
            guard seconds.isFinite, seconds >= 0 else { throw StudyTimerError.invalidDuration }
            if let bound = segment.trustedUpperBound, seconds > bound {
                throw StudyTimerError.confirmationExceedsEvidence
            }


            try add(seconds, to: segment.phase)
            closedIntervals.append(StudyInterval(phase: segment.phase, start: segment.startedAt, end: segment.observedAt,
                                                 seconds: seconds))
            resolutions.append(ResolvedStudySegment(observation: segment, confirmedSeconds: seconds))
            pendingSegment = nil
        default:
            throw StudyTimerError.invalidTransition
        }
        return .applied
    }
}
