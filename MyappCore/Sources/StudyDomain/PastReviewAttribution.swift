import Foundation
import SharedKernel

public enum PastReviewAttributionError: Error, Equatable, Sendable {
    case invalidDuration, staleSource, measuredSource, unsupportedSource
    case staleReview, reviewNotDue, unsupportedReview, laterReviewExists
    case operationAlreadyUsed, invalidNextReview
}



public struct PastReviewAttribution: Equatable, Sendable {
    public let attributedRecord: RecordID
    public let remainingMinutes: Int
    public let reviews: StudyReviewOutcome
}

extension PilotStudyWorkspace {










    public mutating func attributePastReview(from expectedSource: PilotStudyRecord,
                                              to expectedReview: PilotReviewApproval,
                                              minutes: Int, recall: RecallRating?,
                                              operation: UUID,
                                              planReview: ReviewPlanner) throws -> PastReviewAttribution {
        guard ChatStudyTime.minutes.contains(minutes) else { throw PastReviewAttributionError.invalidDuration }
        let operations = [operation] + (1...3).map { UnassignedStudy.partID(operation, $0) }
        guard Set(operations).count == operations.count,
              !journal.events.contains(where: { operations.contains($0.operation) }),
              !notebookEvents.contains(where: { operations.contains($0.operation) }),
              !cardReviewEvents.contains(where: { operations.contains($0.id) }) else {
            throw PastReviewAttributionError.operationAlreadyUsed
        }
        let projection = try journal.projection()
        guard let old = projection.records.first(where: { $0.id.rawValue == expectedSource.id }),
              PilotStudyRecord(old) == expectedSource else { throw PastReviewAttributionError.staleSource }
        guard journal.sessionOfRecord(old.id.rawValue) == nil,
              projection.coordinator.sessions[old.id] == nil else { throw PastReviewAttributionError.measuredSource }
        guard UnassignedStudy.isUnassigned(old.sourceID.rawValue), old.topicID == nil,
              old.pages == nil, old.questions == nil, old.recall == nil,
              old.secondsByPhase.count == 1, let phase = old.secondsByPhase.first else {
            throw PastReviewAttributionError.unsupportedSource
        }
        let seconds = TimeInterval(minutes * 60)
        guard phase.value.isFinite, phase.value.truncatingRemainder(dividingBy: 60) == 0,
              phase.value >= seconds, phase.value <= 720 * 60 else { throw PastReviewAttributionError.invalidDuration }
        let remaining = phase.value - seconds

        let current = try notebook()
        guard current.scheduled.contains(expectedReview) else { throw PastReviewAttributionError.staleReview }
        guard try expectedReview.due.value() <= old.day else { throw PastReviewAttributionError.reviewNotDue }


        guard !current.completed.contains(where: { completion in
            guard completion.approval.subject == expectedReview.subject else { return false }
            return (try? completion.evidence.day.value()).map { $0 >= old.day } ?? true
        }) else { throw PastReviewAttributionError.laterReviewExists }

        let source: UUID, topic: UUID?, pages: PageSpan?
        switch expectedReview.subject {
        case .source(let id): source = id; topic = nil; pages = nil
        case .topic(let id):
            guard let t = journal.catalog.topics.first(where: { $0.id == id }) else {
                throw PastReviewAttributionError.unsupportedReview
            }
            source = t.sourceID; topic = id; pages = nil
        case let .pages(id, first, last):
            source = id; topic = nil; pages = try PageSpan(first: first, last: last)
        case .wrong: throw PastReviewAttributionError.unsupportedReview
        }

        let said = ChatStudyTime.hasMark(old)
        let newID = remaining == 0 ? old.id : RecordID(said ? ChatStudyTime.chatStudyID(operation) : operation)
        if remaining > 0, projection.records.contains(where: { $0.id == newID }) {
            throw PastReviewAttributionError.operationAlreadyUsed
        }
        let attributed = try StudyWorkRecord(id: newID, day: old.day, sourceID: RecordID(source),
                                              topicID: topic.map { RecordID($0) }, pages: pages,
                                              secondsByPhase: [PilotStudyPhase.review.domain: seconds], recall: recall,
                                              note: remaining == 0 ? old.note : (said ? ChatStudyTime.noteMark : ""))
        var candidate = self
        if remaining == 0 {
            try candidate.appendStudy(.init(operation: operations[0], mutation: .replace(
                expected: expectedSource, updated: PilotStudyRecord(attributed))))
        } else {
            let remainder = try StudyWorkRecord(id: old.id, day: old.day, sourceID: old.sourceID,
                                                secondsByPhase: [phase.key: remaining], note: old.note)
            try candidate.appendStudy(.init(operation: operations[0], mutation: .replace(
                expected: expectedSource, updated: PilotStudyRecord(remainder))))
            try candidate.appendStudy(.init(operation: operations[1], mutation: .save(
                record: PilotStudyRecord(attributed), fromTimer: false)))
        }
        var outcome = StudyReviewOutcome()
        if let recall {
            let evidence = PilotRecallEvidence(day: PilotStudyDay(old.day), recall: recall.rawValue)
            try candidate.appendNotebook(.init(operation: operations[2], mutation: .complete(expected: expectedReview, evidence: evidence)))
            outcome.completed = true
            if let approval = planReview(expectedReview.subject, try candidate.notebook(), old.day) {
                guard approval.subject == expectedReview.subject, try approval.due.value() >= old.day else {
                    throw PastReviewAttributionError.invalidNextReview
                }
                try candidate.appendNotebook(.init(operation: operations[3], mutation: .approve(approval)))
                outcome.next = approval
            }
        } else {
            outcome.keptOpen = true
            outcome.next = expectedReview
        }
        self = candidate
        return PastReviewAttribution(attributedRecord: newID, remainingMinutes: Int(remaining / 60), reviews: outcome)
    }
}
