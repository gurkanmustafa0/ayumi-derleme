import Foundation
import SharedKernel

public enum StudyCorrectionError: Error, Equatable, Sendable { case emptyRecord }



public enum StudyRecordCorrection {



    public static let minuteRange = 0...720

    public static func canChangeTime(_ record: StudyWorkRecord, in journal: PilotStudyJournal) -> Bool {
        record.secondsByPhase.count == 1 && journal.sessionOfRecord(record.id.rawValue) == nil
    }

    public static func changingTime(_ record: StudyWorkRecord, minutes: Int, in journal: PilotStudyJournal) throws -> StudyWorkRecord {
        guard canChangeTime(record, in: journal), minuteRange.contains(minutes), let phase = record.secondsByPhase.keys.first else {
            throw StudyRecordError.invalidDuration
        }
        return try StudyWorkRecord(id: record.id, day: record.day, sourceID: record.sourceID, topicID: record.topicID,
                                   pages: record.pages, secondsByPhase: [phase: TimeInterval(minutes * 60)],
                                   questions: record.questions, recall: record.recall, note: record.note)
    }

    public static func updating(_ record: StudyWorkRecord, pages: PageSpan?,
                                questions: QuestionResult?, recall: RecallRating?,
                                note: String) throws -> StudyWorkRecord {
        guard record.totalSeconds != nil || pages != nil || questions != nil || recall != nil ||
            !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw StudyCorrectionError.emptyRecord
        }
        return try StudyWorkRecord(id: record.id, day: record.day, sourceID: record.sourceID,
                                   topicID: record.topicID, pages: pages,
                                   secondsByPhase: record.secondsByPhase,
                                   questions: questions, recall: recall, note: note)
    }
}
