import Foundation
import SharedKernel


public struct StudyReviewOutcome: Equatable, Sendable {

    public var next: PilotReviewApproval?

    public var completed = false

    public var keptOpen = false
    public init() {}
}


public struct StudyPlanLink: Equatable, Sendable {

    public let review: UUID?
    public init(review: UUID?) { self.review = review }
}

extension PilotStudyWorkspace {
    public typealias ReviewPlanner = (PilotReviewSubject, PilotNotebookProjection, LocalDay) -> PilotReviewApproval?



    public func originalDue(_ review: UUID) -> LocalDay? {
        for event in notebookEvents {
            if case .approve(let a) = event.mutation, a.id == review { return try? a.due.value() }
        }
        return nil
    }


    public mutating func postponeReview(_ review: UUID, to day: LocalDay, operation: UUID) throws {
        guard let now = try notebook().scheduled.first(where: { $0.id == review }) else { throw PilotNotebookError.staleValue }
        let next = PilotReviewApproval(id: now.id, subject: now.subject, due: PilotStudyDay(day), evidence: now.evidence)
        guard next != now else { return }
        try appendNotebook(PilotNotebookEvent(operation: operation, mutation: .reschedule(expected: now, updated: next)))
    }













    func overlapsHybridReview(_ a: PilotReviewSubject, _ b: PilotReviewSubject) -> Bool {
        if case let .pages(source, first, last) = a,
           case let .pages(other, f, l) = b { return source == other && first <= l && f <= last }
        return a == b
    }

    public mutating func settleReviews(source: UUID, topic: UUID?, pages: PageSpan?, studied day: LocalDay,
                                       evidence: PilotRecallEvidence, plan: StudyPlanLink?,
                                       planReview: ReviewPlanner) throws -> StudyReviewOutcome {
        var outcome = StudyReviewOutcome()
        var notebook = try notebook()
        if let id = plan?.review, let target = notebook.scheduled.first(where: { $0.id == id }) {
            let matches: Bool
            switch target.subject {
            case let .pages(s, f, l): matches = s == source && pages?.first == f && pages?.last == l
            case .topic(let t): matches = topic == t
            case .source(let s): matches = s == source
            case .wrong: matches = false
            }
            if matches, evidence.recall != nil, let due = try? target.due.value(), due <= day {
                try appendNotebook(.init(operation: UUID(), mutation: .complete(expected: target, evidence: evidence)))
                outcome.completed = true
                notebook = try self.notebook()
                if let next = planReview(target.subject, notebook, day) {
                    try appendNotebook(.init(operation: UUID(), mutation: .approve(next)))
                    outcome.next = next
                }
                return outcome
            }
        }
        let subject: PilotReviewSubject
        if let pages {
            subject = .pages(source: source, first: pages.first, last: pages.last)
        } else {
            subject = topic.map(PilotReviewSubject.topic) ?? .source(source)
        }
        if let open = notebook.scheduled.first(where: { $0.subject == subject }) {
            let isDue = (try? open.due.value()).map { $0 <= day } ?? false
            guard plan == nil, isDue else { outcome.next = open; return outcome }
            guard evidence.recall != nil else { outcome.next = open; outcome.keptOpen = true; return outcome }
            try appendNotebook(.init(operation: UUID(), mutation: .complete(expected: open, evidence: evidence)))
            outcome.completed = true
            notebook = try self.notebook()
        }
        if studyStrategy?.enabled == true,
           notebook.scheduled.contains(where: { overlapsHybridReview(subject, $0.subject) }) {



            outcome.keptOpen = true
            return outcome
        }
        if let next = planReview(subject, notebook, day) {
            try appendNotebook(.init(operation: UUID(), mutation: .approve(next)))
            outcome.next = next
        }
        return outcome
    }





    @discardableResult
    public mutating func saveFinished(_ draft: StudyFinishDraft, pages: PageSpan?, questions: QuestionResult? = nil,
                                      recall: RecallRating? = nil, plan: StudyPlanLink? = nil, automaticReviews: Bool = true,
                                      in zone: TimeZone, operation: UUID, assignOperation: UUID,
                                      planReview: ReviewPlanner) throws -> (records: [StudyWorkRecord], reviews: StudyReviewOutcome) {
        var next = self
        let session = RecordID(draft.session)
        let already = try next.journal.projection().records.contains { $0.id == session }
        guard !already else {
            return (try next.saveSession(session, in: zone, operation: operation), StudyReviewOutcome())
        }
        try next.assignSession(session, source: draft.source ?? (draft.isExam ? MockExams.sourceID : UnassignedStudy.sourceID), topic: draft.source == nil ? nil : draft.topic,
                               phase: draft.source == nil ? (draft.isExam ? .questions : nil) : draft.phase, operation: assignOperation)
        let records = try next.saveSession(session, day: try draft.day?.value(), pages: draft.source == nil ? nil : pages,
                                           questions: questions, recall: recall, note: draft.note, in: zone, operation: operation)
        var outcome = StudyReviewOutcome()
        let detailed = pages != nil || questions != nil || recall != nil
        if automaticReviews, detailed, let source = draft.source, let first = records.first, SessionReviewPolicy.plansReview(first) {
            let evidence = PilotRecallEvidence(day: PilotStudyDay(first.day), recall: recall?.rawValue, correct: questions?.correct,
                                               incorrect: questions?.incorrect, blank: questions?.blank)
            outcome = try next.settleReviews(source: source, topic: draft.topic, pages: pages, studied: first.day,
                                             evidence: evidence, plan: plan, planReview: planReview)
        }
        self = next
        return (records, outcome)
    }
}
