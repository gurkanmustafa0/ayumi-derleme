import Foundation
import SharedKernel





public enum OwnerReviewPlanning {
    public static func next(for subject: PilotReviewSubject, notebook: PilotNotebookProjection,
                            from day: LocalDay, enabled: Bool, schedule: ReviewSchedule,
                            exam: ReviewSchedule.ExamDate?, progress: ReviewProgress = .standard,
                            id: UUID = UUID()) -> PilotReviewApproval? {
        guard enabled, !notebook.scheduled.contains(where: { $0.subject == subject }) else { return nil }
        let history: [(day: LocalDay, recall: Int?)] = notebook.completed
            .filter { $0.approval.subject == subject }
            .compactMap { c in (try? c.evidence.day.value()).map { (day: $0, recall: c.evidence.recall) } }
        var limit: Int?
        switch exam {
        case .exact(let e)?: if e.days(since: day) <= schedule.finalStretch { limit = schedule.finalGap }
        case .estimatedMonth(let first)?: if first.days(since: day) <= schedule.finalStretch { limit = schedule.finalGap }
        case nil: break
        }
        let decision = progress.decision(after: history, onOrBefore: day, intervals: schedule.intervals,
                                         plannedLimit: limit)
        guard var gap = schedule.gap(completed: decision.step, from: day, examDate: exam) else { return nil }
        if let cap = decision.maxGap { gap = min(gap, cap) }
        guard let due = try? day.adding(days: gap) else { return nil }
        return PilotReviewApproval(id: id, subject: subject, due: PilotStudyDay(due))
    }
}
