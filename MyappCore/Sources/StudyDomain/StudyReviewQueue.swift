import Foundation
import SharedKernel

public enum ReviewSubject: Hashable, Sendable {
    case topic(RecordID)
    case source(RecordID)
    case wrongQuestion(RecordID)

    case pages(RecordID, PageSpan)

    fileprivate var orderKey: String {
        switch self {
        case let .pages(id, span):
            return "pages:" + id.rawValue.uuidString + ":" + Self.padded(span.first) + "-" + Self.padded(span.last)
        case .topic(let id): return "topic:" + id.rawValue.uuidString
        case .source(let id): return "source:" + id.rawValue.uuidString
        case .wrongQuestion(let id): return "wrong:" + id.rawValue.uuidString
        }
    }

    private static func padded(_ n: Int) -> String {
        let s = String(n)
        return String(repeating: "0", count: max(0, 10 - s.count)) + s
    }
}


public struct ReviewEvidence: Hashable, Sendable {
    public let day: LocalDay
    public let recall: RecallRating?
    public let questions: QuestionResult?

    public init(day: LocalDay, recall: RecallRating? = nil, questions: QuestionResult? = nil) {
        self.day = day
        self.recall = recall
        self.questions = questions
    }
}



public enum ReviewSignal: Int, Hashable, Sendable {
    case wrongOrWeak = 0
    case partialRecall
    case unmeasured
    case successfulAttempt
}

public enum ReviewScheduleError: Error, Equatable, Sendable {
    case invalidIntervals
    case futureEvidence
}

public struct ReviewIntervalPolicy: Equatable, Sendable {
    public let unmeasuredDays: Int
    public let weakDays: Int
    public let partialDays: Int
    public let successfulDays: Int

    public init(unmeasuredDays: Int, weakDays: Int, partialDays: Int, successfulDays: Int) throws {
        let values = [unmeasuredDays, weakDays, partialDays, successfulDays]
        guard values.allSatisfy({ (1...365).contains($0) }),
              weakDays <= partialDays, partialDays <= successfulDays,
              weakDays <= unmeasuredDays, unmeasuredDays <= successfulDays else {
            throw ReviewScheduleError.invalidIntervals
        }
        self.unmeasuredDays = unmeasuredDays
        self.weakDays = weakDays
        self.partialDays = partialDays
        self.successfulDays = successfulDays
    }

    public func interval(for signal: ReviewSignal) -> Int {
        switch signal {
        case .wrongOrWeak: return weakDays
        case .partialRecall: return partialDays
        case .unmeasured: return unmeasuredDays
        case .successfulAttempt: return successfulDays
        }
    }
}

public struct ReviewSuggestion: Equatable, Sendable {
    public let subject: ReviewSubject
    public let signal: ReviewSignal
    public let suggestedDay: LocalDay
    public let intervalDays: Int
}




public enum ReviewScheduler {
    public static func signal(for subject: ReviewSubject, evidence: ReviewEvidence?) -> ReviewSignal {
        if let questions = evidence?.questions,
           questions.incorrect > 0 || questions.blank > 0 { return .wrongOrWeak }
        if let recall = evidence?.recall {
            switch recall {
            case .one, .two: return .wrongOrWeak
            case .three: return .partialRecall
            case .four, .five: return .successfulAttempt
            }
        }
        if evidence?.questions != nil { return .successfulAttempt }
        if case .wrongQuestion = subject { return .wrongOrWeak }
        return .unmeasured
    }

    public static func suggest(for subject: ReviewSubject, on day: LocalDay,
                               evidence: ReviewEvidence? = nil,
                               policy: ReviewIntervalPolicy) throws -> ReviewSuggestion {
        if let evidence, evidence.day > day { throw ReviewScheduleError.futureEvidence }
        let signal = signal(for: subject, evidence: evidence)
        let interval = policy.interval(for: signal)
        return ReviewSuggestion(subject: subject, signal: signal,
                                suggestedDay: try (evidence?.day ?? day).adding(days: interval), intervalDays: interval)
    }
}




public struct StudyReviewEntry: Hashable, Sendable {
    public let id: RecordID
    public let subject: ReviewSubject
    public let dueDay: LocalDay
    public let evidence: ReviewEvidence?

    public init(id: RecordID, subject: ReviewSubject, dueDay: LocalDay, evidence: ReviewEvidence? = nil) {
        self.id = id
        self.subject = subject
        self.dueDay = dueDay
        self.evidence = evidence
    }
}

public struct ReviewQueueSnapshot: Equatable, Sendable {
    public let overdue: [StudyReviewEntry]
    public let today: [StudyReviewEntry]
    public let upcoming: [StudyReviewEntry]


    public let conflicts: [[StudyReviewEntry]]

    public let futureEvidence: [StudyReviewEntry]
}



public enum StudyReviewQueue {
    public static func evaluate(_ entries: [StudyReviewEntry], on day: LocalDay) -> ReviewQueueSnapshot {
        let unique = Array(Set(entries))
        let byID = Dictionary(grouping: unique, by: \.id)
        let bySubject = Dictionary(grouping: unique, by: \.subject)
        let badIDs = Set(byID.filter { $0.value.count > 1 }.keys)
        let badSubjects = Set(bySubject.filter { $0.value.count > 1 }.keys)


        var unmatched = Set(unique.filter { badIDs.contains($0.id) || badSubjects.contains($0.subject) })
        var conflicts: [[StudyReviewEntry]] = []
        while let seed = unmatched.min(by: canonicalOrder) {
            var group: Set<StudyReviewEntry> = [seed]
            unmatched.remove(seed)
            var expanded = true
            while expanded {
                let matching = unmatched.filter { candidate in
                    group.contains { $0.id == candidate.id || $0.subject == candidate.subject }
                }
                expanded = !matching.isEmpty
                group.formUnion(matching)
                unmatched.subtract(matching)
            }
            conflicts.append(group.sorted(by: canonicalOrder))
        }

        let accepted = unique.filter { !badIDs.contains($0.id) && !badSubjects.contains($0.subject) }
        let future = accepted.filter { ($0.evidence?.day ?? day) > day }.sorted(by: canonicalOrder)
        let eligible = accepted.filter { ($0.evidence?.day ?? day) <= day }.sorted(by: queueOrder)
        return ReviewQueueSnapshot(overdue: eligible.filter { $0.dueDay < day },
                                   today: eligible.filter { $0.dueDay == day },
                                   upcoming: eligible.filter { $0.dueDay > day },
                                   conflicts: conflicts, futureEvidence: future)
    }

    private static func queueOrder(_ lhs: StudyReviewEntry, _ rhs: StudyReviewEntry) -> Bool {
        if lhs.dueDay != rhs.dueDay { return lhs.dueDay < rhs.dueDay }
        let left = ReviewScheduler.signal(for: lhs.subject, evidence: lhs.evidence)
        let right = ReviewScheduler.signal(for: rhs.subject, evidence: rhs.evidence)
        if left != right { return left.rawValue < right.rawValue }
        return canonicalOrder(lhs, rhs)
    }


    private static func canonicalOrder(_ lhs: StudyReviewEntry, _ rhs: StudyReviewEntry) -> Bool {
        if lhs.id != rhs.id { return lhs.id.rawValue.uuidString < rhs.id.rawValue.uuidString }
        if lhs.subject != rhs.subject { return lhs.subject.orderKey < rhs.subject.orderKey }
        if lhs.dueDay != rhs.dueDay { return lhs.dueDay < rhs.dueDay }
        if lhs.evidence == nil { return rhs.evidence != nil }
        guard let l = lhs.evidence, let r = rhs.evidence else { return false }
        if l.day != r.day { return l.day < r.day }
        let lr = l.recall?.rawValue ?? 0, rr = r.recall?.rawValue ?? 0
        if lr != rr { return lr < rr }
        let lq = l.questions, rq = r.questions
        let left: (Int, Int, Int) = (lq?.correct ?? -1, lq?.incorrect ?? -1, lq?.blank ?? -1)
        let right: (Int, Int, Int) = (rq?.correct ?? -1, rq?.incorrect ?? -1, rq?.blank ?? -1)
        return left < right
    }
}
