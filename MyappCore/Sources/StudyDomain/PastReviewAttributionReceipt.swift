import Foundation
import SharedKernel




public struct PastReviewAttributionReceipt: Equatable, Sendable {
    public let sourceRecord: UUID
    public let attributedRecord: UUID
    public let day: LocalDay
    public let movedMinutes: Int
    public let remainingMinutes: Int
    public let subject: PilotReviewSubject
    public let completedReview: UUID?
    public let next: PilotReviewApproval?
    public let currentRecordsMatch: Bool
}

extension PilotStudyWorkspace {






    public func pastReviewAttributionReceipt(operation: UUID, expectedSource: PilotStudyRecord,
                                              expectedReview: PilotReviewApproval, minutes: Int,
                                              recall: RecallRating?) -> PastReviewAttributionReceipt? {
        let ids = [operation] + (1...3).map { UnassignedStudy.partID(operation, $0) }
        guard Set(ids).count == ids.count,
              let first = journal.events.first(where: { $0.operation == ids[0] }),
              case let .replace(expected, updated) = first.mutation, expected == expectedSource,
              let old = try? expected.value(), let changed = try? updated.value(),
              UnassignedStudy.isUnassigned(old.sourceID.rawValue), expected.id == updated.id,
              expected.day == updated.day, old.secondsByPhase.count == 1,
              old.topicID == nil, old.pages == nil, old.questions == nil, old.recall == nil,
              let original = old.totalSeconds, original > 0, original <= 720 * 60,
              original.truncatingRemainder(dividingBy: 60) == 0,
              journal.sessionOfRecord(expected.id) == nil,
              let projection = try? journal.projection() else { return nil }
        let attributed: PilotStudyRecord
        let remaining: TimeInterval
        if UnassignedStudy.isUnassigned(updated.sourceID) {


            let wanted = ChatStudyTime.hasMark(old) ? ChatStudyTime.chatStudyID(operation) : operation
            guard let second = journal.events.first(where: { $0.operation == ids[1] }),
                  case let .save(record, fromTimer) = second.mutation, !fromTimer,
                  record.id == wanted, record.id != expected.id, record.day == expected.day,
                  changed.note == old.note, changed.sourceID == old.sourceID,
                  changed.topicID == nil, changed.pages == nil, changed.questions == nil, changed.recall == nil,
                  Set(changed.secondsByPhase.keys) == Set(old.secondsByPhase.keys),
                  let rest = changed.totalSeconds, rest > 0, rest < original else { return nil }
            attributed = record; remaining = rest
        } else {
            guard !journal.events.contains(where: { $0.operation == ids[1] }), updated.note == expected.note else { return nil }
            attributed = updated; remaining = 0
        }
        guard let value = try? attributed.value(), !UnassignedStudy.isUnassigned(attributed.sourceID),
              value.questions == nil, value.recall == recall, value.secondsByPhase.count == 1,
              let seconds = value.secondsByPhase[.review], seconds > 0,
              ChatStudyTime.minutes.contains(minutes), seconds == TimeInterval(minutes * 60),
              remaining + seconds == original, seconds.truncatingRemainder(dividingBy: 60) == 0 else { return nil }
        let subject: PilotReviewSubject
        if let f = attributed.firstPage, let l = attributed.lastPage, attributed.topicID == nil {
            subject = .pages(source: attributed.sourceID, first: f, last: l)
        } else if let topic = attributed.topicID, attributed.firstPage == nil, attributed.lastPage == nil {
            subject = .topic(topic)
        } else if attributed.topicID == nil, attributed.firstPage == nil, attributed.lastPage == nil {
            subject = .source(attributed.sourceID)
        } else { return nil }
        guard subject == expectedReview.subject else { return nil }
        let completed: UUID?, next: PilotReviewApproval?
        if let rating = attributed.recall {
            guard let event = notebookEvents.first(where: { $0.operation == ids[2] }),
                  case let .complete(approval, evidence) = event.mutation,
                  approval == expectedReview, evidence.day == expected.day, evidence.recall == rating,
                  evidence.correct == nil, evidence.incorrect == nil, evidence.blank == nil else { return nil }
            completed = approval.id
            if let event = notebookEvents.first(where: { $0.operation == ids[3] }) {
                guard case let .approve(approval) = event.mutation, approval.subject == subject,
                      let due = try? approval.due.value(), due >= old.day else { return nil }
                next = approval
            } else { next = nil }
        } else {
            guard !notebookEvents.contains(where: { $0.operation == ids[2] || $0.operation == ids[3] }) else { return nil }
            completed = nil; next = nil
        }
        let sameAttributed = projection.records.first(where: { $0.id.rawValue == attributed.id }).map { PilotStudyRecord($0) } == attributed
        let sameSource = projection.records.first(where: { $0.id.rawValue == updated.id }).map { PilotStudyRecord($0) } == updated
        return .init(sourceRecord: expected.id, attributedRecord: attributed.id, day: old.day,
                     movedMinutes: Int(seconds / 60), remainingMinutes: Int(remaining / 60), subject: subject,
                     completedReview: completed, next: next, currentRecordsMatch: sameAttributed && sameSource)
    }
}
