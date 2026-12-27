import Foundation
import SharedKernel

public struct StartSessionCommand: Equatable, Sendable {
    public let operationID: OperationID
    public let sessionID: RecordID
    public let phase: StudyPhase
    public let at: Date
    public let evidence: ElapsedEvidence?
    public let longSegmentThreshold: TimeInterval

    public init(operationID: OperationID, sessionID: RecordID, phase: StudyPhase, at: Date,
                evidence: ElapsedEvidence? = nil, longSegmentThreshold: TimeInterval = 21_600) {
        self.operationID = operationID
        self.sessionID = sessionID
        self.phase = phase
        self.at = at
        self.evidence = evidence
        self.longSegmentThreshold = longSegmentThreshold
    }
}

public enum StartSessionResult: Equatable, Sendable {
    case started(RecordID)
    case duplicate(RecordID)
}


public struct DiscardSessionCommand: Equatable, Sendable {
    public let operationID: OperationID
    public let sessionID: RecordID
    public let at: Date
    public let confirmed: Bool


    public let finishedUnsaved: Bool

    public init(operationID: OperationID, sessionID: RecordID, at: Date, confirmed: Bool,
                finishedUnsaved: Bool = false) {
        self.operationID = operationID
        self.sessionID = sessionID
        self.at = at
        self.confirmed = confirmed
        self.finishedUnsaved = finishedUnsaved
    }
}

public enum DiscardSessionResult: Equatable, Sendable {
    case discarded(RecordID)
    case duplicate(RecordID)
}

public enum SessionCoordinatorError: Error, Equatable, Sendable {
    case activeSessionExists(RecordID)
    case sessionIDReused
    case operationIDReused
    case unknownSession
    case sessionDiscarded
    case discardConfirmationRequired
    case invalidDiscardTimestamp
    case notActiveSession
}




public struct StudySessionCoordinator: Equatable, Sendable {
    public private(set) var activeSessionID: RecordID?
    public private(set) var sessions: [RecordID: StudyTimer] = [:]


    public private(set) var discardedSessionIDs: Set<RecordID> = []
    private var acceptedDiscards: [OperationID: DiscardSessionCommand] = [:]
    private var acceptedStarts: [OperationID: StartSessionCommand] = [:]

    private struct Control: Equatable, Sendable {
        let sessionID: RecordID
        let command: TimerCommand
    }
    private var acceptedControls: [OperationID: Control] = [:]

    public init() {}

    @discardableResult
    public mutating func start(_ command: StartSessionCommand) throws -> StartSessionResult {
        if let prior = acceptedStarts[command.operationID] {
            guard prior == command else { throw SessionCoordinatorError.operationIDReused }
            return .duplicate(prior.sessionID)
        }
        guard acceptedControls[command.operationID] == nil,
              acceptedDiscards[command.operationID] == nil else {
            throw SessionCoordinatorError.operationIDReused
        }
        if let activeSessionID { throw SessionCoordinatorError.activeSessionExists(activeSessionID) }
        guard sessions[command.sessionID] == nil,
              !discardedSessionIDs.contains(command.sessionID) else { throw SessionCoordinatorError.sessionIDReused }
        let timer = try StudyTimer(sessionID: command.sessionID, phase: command.phase,
                                   startedAt: command.at, evidence: command.evidence,
                                   longSegmentThreshold: command.longSegmentThreshold)
        sessions[command.sessionID] = timer
        activeSessionID = command.sessionID
        acceptedStarts[command.operationID] = command
        return .started(command.sessionID)
    }

    @discardableResult
    public mutating func apply(_ command: TimerCommand, to sessionID: RecordID) throws -> TimerCommandResult {
        let control = Control(sessionID: sessionID, command: command)
        if let prior = acceptedControls[command.id] {
            guard prior == control else { throw SessionCoordinatorError.operationIDReused }
            return .duplicate
        }
        guard acceptedStarts[command.id] == nil,
              acceptedDiscards[command.id] == nil else { throw SessionCoordinatorError.operationIDReused }
        guard !discardedSessionIDs.contains(sessionID) else { throw SessionCoordinatorError.sessionDiscarded }
        guard var timer = sessions[sessionID] else { throw SessionCoordinatorError.unknownSession }
        let result = try timer.apply(command)
        sessions[sessionID] = timer
        if activeSessionID == sessionID && timer.status == .finished { activeSessionID = nil }
        acceptedControls[command.id] = control
        return result
    }





    @discardableResult
    public mutating func discard(_ command: DiscardSessionCommand) throws -> DiscardSessionResult {
        if let prior = acceptedDiscards[command.operationID] {
            guard prior == command else { throw SessionCoordinatorError.operationIDReused }
            return .duplicate(prior.sessionID)
        }
        guard acceptedStarts[command.operationID] == nil,
              acceptedControls[command.operationID] == nil else {
            throw SessionCoordinatorError.operationIDReused
        }
        guard command.confirmed else { throw SessionCoordinatorError.discardConfirmationRequired }
        guard command.at.timeIntervalSinceReferenceDate.isFinite else {
            throw SessionCoordinatorError.invalidDiscardTimestamp
        }
        guard !discardedSessionIDs.contains(command.sessionID) else {
            throw SessionCoordinatorError.sessionDiscarded
        }
        guard let timer = sessions[command.sessionID] else { throw SessionCoordinatorError.unknownSession }
        if timer.status == .finished {
            guard command.finishedUnsaved else { throw SessionCoordinatorError.notActiveSession }
        } else {
            guard activeSessionID == command.sessionID else { throw SessionCoordinatorError.notActiveSession }
        }
        sessions.removeValue(forKey: command.sessionID)
        discardedSessionIDs.insert(command.sessionID)
        if activeSessionID == command.sessionID { activeSessionID = nil }
        acceptedDiscards[command.operationID] = command
        return .discarded(command.sessionID)
    }
}
