import Foundation
import SharedKernel



public enum StudyContinuation {
    public static func latestDayRecords(_ records: [StudyWorkRecord]) -> [StudyWorkRecord] {
        guard let latest = records.map(\.day).max() else { return [] }
        return records.filter { $0.day == latest }
            .sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
    }
}

public enum StudyCorrectionError: Error, Equatable, Sendable { case emptyRecord }



public enum StudyRecordCorrection {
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
