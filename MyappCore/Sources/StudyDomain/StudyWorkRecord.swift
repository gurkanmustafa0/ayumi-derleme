import Foundation
import SharedKernel

public enum StudyRecordError: Error, Equatable, Sendable {
    case invalidPageSpan
    case invalidQuestionCounts
    case invalidDuration
    case timerNotReady
    case operationIDReused
    case conflictingRecord
    case unknownRecord
    case recordIDChanged
    case staleRecord
}

public struct PageSpan: Hashable, Sendable {
    public let first: Int
    public let last: Int

    public init(first: Int, last: Int) throws {
        guard first > 0, last >= first else { throw StudyRecordError.invalidPageSpan }
        self.first = first
        self.last = last
    }


    public var count: Int { last - first + 1 }
}

public struct QuestionResult: Hashable, Sendable {
    public let correct: Int
    public let incorrect: Int
    public let blank: Int
    public let total: Int

    public init(correct: Int, incorrect: Int, blank: Int) throws {
        guard correct >= 0, incorrect >= 0, blank >= 0 else {
            throw StudyRecordError.invalidQuestionCounts
        }
        let (answered, aOverflow) = correct.addingReportingOverflow(incorrect)
        let (total, tOverflow) = answered.addingReportingOverflow(blank)
        guard !aOverflow, !tOverflow, total > 0 else { throw StudyRecordError.invalidQuestionCounts }
        self.correct = correct
        self.incorrect = incorrect
        self.blank = blank
        self.total = total
    }
}



public enum RecallRating: Int, CaseIterable, Hashable, Sendable {
    case one = 1, two, three, four, five
}



public struct StudyWorkRecord: Equatable, Sendable {
    public let id: RecordID
    public let day: LocalDay
    public let sourceID: RecordID
    public let topicID: RecordID?
    public let pages: PageSpan?
    public let secondsByPhase: [StudyPhase: TimeInterval]
    public let questions: QuestionResult?
    public let recall: RecallRating?
    public let note: String

    public init(id: RecordID, day: LocalDay, sourceID: RecordID, topicID: RecordID? = nil,
                pages: PageSpan? = nil, secondsByPhase: [StudyPhase: TimeInterval] = [:],
                questions: QuestionResult? = nil, recall: RecallRating? = nil, note: String = "") throws {
        guard secondsByPhase.values.allSatisfy({ $0.isFinite && $0 >= 0 }),
              StudyPhase.allCases.reduce(0.0, { $0 + (secondsByPhase[$1] ?? 0) }).isFinite else {
            throw StudyRecordError.invalidDuration
        }
        self.id = id
        self.day = day
        self.sourceID = sourceID
        self.topicID = topicID
        self.pages = pages
        self.secondsByPhase = secondsByPhase
        self.questions = questions
        self.recall = recall
        self.note = note
    }



    public init(timer snapshot: TimerSnapshot, day: LocalDay, sourceID: RecordID,
                topicID: RecordID? = nil, pages: PageSpan? = nil,
                questions: QuestionResult? = nil, recall: RecallRating? = nil, note: String = "") throws {
        guard snapshot.isReadyToRecord else { throw StudyRecordError.timerNotReady }
        try self.init(id: snapshot.sessionID, day: day, sourceID: sourceID, topicID: topicID,
                      pages: pages, secondsByPhase: snapshot.confirmedSecondsByPhase,
                      questions: questions, recall: recall, note: note)
    }


    public var totalSeconds: TimeInterval? {
        guard !secondsByPhase.isEmpty else { return nil }
        return StudyPhase.allCases.reduce(0) { $0 + (secondsByPhase[$1] ?? 0) }
    }
}

public enum StudyRecordMutation: Equatable, Sendable {
    case create(StudyWorkRecord)

    case replace(expected: StudyWorkRecord, updated: StudyWorkRecord)
}

public enum StudyRecordMutationResult: Equatable, Sendable {
    case applied, duplicate, unchanged
}



public struct StudyRecordLedger: Equatable, Sendable {
    public private(set) var records: [RecordID: StudyWorkRecord] = [:]
    private var operations: [OperationID: StudyRecordMutation] = [:]

    public init() {}

    @discardableResult
    public mutating func apply(_ mutation: StudyRecordMutation,
                               operationID: OperationID) throws -> StudyRecordMutationResult {
        if let prior = operations[operationID] {
            guard prior == mutation else { throw StudyRecordError.operationIDReused }
            return .duplicate
        }
        let result: StudyRecordMutationResult
        switch mutation {
        case .create(let record):
            if let existing = records[record.id] {
                guard existing == record else { throw StudyRecordError.conflictingRecord }
                result = .unchanged
            } else {
                records[record.id] = record
                result = .applied
            }
        case .replace(let expected, let updated):
            guard expected.id == updated.id else { throw StudyRecordError.recordIDChanged }
            guard let existing = records[expected.id] else { throw StudyRecordError.unknownRecord }
            guard existing == expected else { throw StudyRecordError.staleRecord }
            if existing == updated {
                result = .unchanged
            } else {
                records[updated.id] = updated
                result = .applied
            }
        }
        operations[operationID] = mutation
        return result
    }

    public func records(on day: LocalDay) -> [StudyWorkRecord] {
        records.values.filter { $0.day == day }
            .sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
    }
}
