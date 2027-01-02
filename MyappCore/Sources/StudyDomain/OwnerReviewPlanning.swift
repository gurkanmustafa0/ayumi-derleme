import Foundation
import SharedKernel





public enum OwnerReviewPlanning {
    public static func next(for subject: PilotReviewSubject, notebook: PilotNotebookProjection,
                            from day: LocalDay, enabled: Bool, schedule: ReviewSchedule,
                            exam: ReviewSchedule.ExamDate?, progress: ReviewProgress = .standard,
                            id: UUID = UUID(), strategy: StudyStrategy? = nil,
                            book: UUID? = nil, initialRecall: Int? = nil) -> PilotReviewApproval? {
        guard !notebook.scheduled.contains(where: { $0.subject == subject }) else { return nil }
        let wrong: Bool
        if case .wrong(let note) = subject {
            guard notebook.wrongNotes.contains(where: { $0.id == note }) else { return nil }
            wrong = true
        } else { wrong = false }


        guard enabled || wrong else { return nil }
        let selectedSchedule = wrong ? ReviewSchedule.wrongQuestions : schedule


        let selectedProgress = wrong ? ReviewProgress(weakAtOrBelow: 3, holdAtOrBelow: 3) : progress
        let history: [(day: LocalDay, recall: Int?)] = notebook.completed
            .filter { $0.approval.subject == subject }
            .compactMap { c in (try? c.evidence.day.value()).map { (day: $0, recall: c.evidence.recall) } }




        if !wrong, let strategy, strategy.enabled, (try? strategy.validate()) != nil {
            let rated = history.enumerated().filter { $0.element.day <= day && $0.element.recall != nil }
                .sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }
            let last = rated.last?.element.recall
            let requested = strategy.gap(recall: initialRecall ?? last, book: book)
            let gap = initialRecall == nil && rated.last?.element.day != day
                ? min(requested, strategy.unratedGap) : requested
            let custom = ReviewSchedule(intervals: [gap], finalStretch: selectedSchedule.finalStretch,
                                        finalGap: selectedSchedule.finalGap)
            guard let days = custom.gap(completed: 0, from: day, examDate: exam),
                  let due = try? day.adding(days: days) else { return nil }
            return PilotReviewApproval(id: id, subject: subject, due: PilotStudyDay(due))
        }
        var limit: Int?
        switch exam {
        case .exact(let e)?: if e.days(since: day) <= selectedSchedule.finalStretch { limit = selectedSchedule.finalGap }
        case .estimatedMonth(let first)?: if first.days(since: day) <= selectedSchedule.finalStretch { limit = selectedSchedule.finalGap }
        case nil: break
        }
        let decision = selectedProgress.decision(after: history, onOrBefore: day, intervals: selectedSchedule.intervals,
                                         plannedLimit: limit, weakGap: wrong ? 3 : 1)
        guard var gap = selectedSchedule.gap(completed: decision.step, from: day, examDate: exam) else { return nil }
        if let cap = decision.maxGap { gap = min(gap, cap) }
        guard let due = try? day.adding(days: gap) else { return nil }
        return PilotReviewApproval(id: id, subject: subject, due: PilotStudyDay(due))
    }
}
