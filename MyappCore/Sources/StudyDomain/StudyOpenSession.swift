import Foundation
import SharedKernel






public struct StudyOpenSession: Equatable, Sendable {

    public enum Control: Equatable, Sendable { case pause, resume, finish }

    public let sessionID: RecordID
    public let source: UUID
    public let topic: UUID?
    public let status: TimerStatus


    public let hasPendingSegment: Bool
    public let startedAt: Date




    public static func timer(in projection: PilotStudyProjection) -> StudyTimer? {
        if let id = projection.coordinator.activeSessionID, let timer = projection.coordinator.sessions[id] {
            return timer
        }
        let saved = Set(projection.records.map(\.id))
        let unsaved: [StudyTimer] = projection.coordinator.sessions.values.filter { !saved.contains($0.sessionID) }
        return unsaved.sorted { $0.startedAt < $1.startedAt }.first
    }



    public static func read(_ journal: PilotStudyJournal) -> StudyOpenSession? {
        guard let projection = try? journal.projection(), let timer = timer(in: projection) else { return nil }
        guard let binding = journal.timerBinding(timer.sessionID.rawValue) else { return nil }
        return StudyOpenSession(sessionID: timer.sessionID, source: binding.source, topic: binding.topic,
                                status: timer.status, hasPendingSegment: timer.pendingSegment != nil,
                                startedAt: timer.startedAt)
    }




    public var controls: [Control] {
        switch status {
        case .running: return [.pause, .finish]
        case .paused: return hasPendingSegment ? [.finish] : [.resume, .finish]
        case .finished: return []
        }
    }


    public var allowsFocus: Bool { status != .finished }
}




public enum StudyNowChoice: Equatable, Sendable {

    case session(StudyOpenSession)

    case cards(count: Int)

    case planned(StudyDayPlan.Item)

    case wrongQuestions(StudyDayPlan.Item)

    case freeStudy(book: RecordID?)

    case addBook






    public static func choose(open: StudyOpenSession?, cardsWaiting: Int, plan: [StudyDayPlan.Item]?,
                              book: RecordID?, hasBooks: Bool) -> StudyNowChoice {
        if let open { return .session(open) }
        if cardsWaiting > 0 { return .cards(count: cardsWaiting) }
        guard hasBooks else { return .addBook }
        for item in plan ?? [] {
            if !item.kind.startsTimer { return .wrongQuestions(item) }
            if item.source != nil { return .planned(item) }
        }
        return .freeStudy(book: book)
    }
}
