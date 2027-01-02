import Foundation
import SharedKernel





public enum OwnerReviewPlanning {
    public static func next(for subject: PilotReviewSubject, notebook: PilotNotebookProjection,
                            from day: LocalDay, enabled: Bool, schedule: ReviewSchedule,
                            exam: ReviewSchedule.ExamDate?, progress: ReviewProgress = .standard,
                            id: UUID = UUID()) -> PilotReviewApproval? {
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
