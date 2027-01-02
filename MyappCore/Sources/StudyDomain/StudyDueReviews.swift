import Foundation
import SharedKernel








public struct StudyDueReviews: Equatable, Sendable {

    public let overdue: [StudyReviewEntry]

    public let today: [StudyReviewEntry]

    public let held: [StudyReviewEntry]


    public var actionableCount: Int { overdue.count + today.count }
    public func isHeld(_ id: RecordID) -> Bool { held.contains { $0.id == id } }

    public init(overdue: [StudyReviewEntry], today: [StudyReviewEntry], held: [StudyReviewEntry]) {
        self.overdue = overdue; self.today = today; self.held = held
    }


    public static func split(_ queue: ReviewQueueSnapshot, facts: StudyBookFacts,
                             progress: StudyFillProgress) -> StudyDueReviews {
        func held(_ e: StudyReviewEntry) -> Bool { StudyDayPlan.isHeldWhileFilling(e, facts: facts, progress: progress) }
        return StudyDueReviews(overdue: queue.overdue.filter { !held($0) }, today: queue.today.filter { !held($0) },
                               held: (queue.overdue + queue.today).filter(held))
    }




    public static func make(_ facts: StudyBookFacts) -> StudyDueReviews {
        let queue = facts.queue
        guard facts.strategy != nil || couldHold(queue, stage: facts.fill) else {
            return StudyDueReviews(overdue: queue.overdue, today: queue.today, held: [])
        }
        return split(queue, facts: facts, progress: StudyFillProgress.make(facts))
    }



    public static func read(_ workspace: PilotStudyWorkspace, on day: LocalDay,
                            queue known: ReviewQueueSnapshot? = nil) throws -> StudyDueReviews {
        let queue = try known ?? workspace.notebook().queue(on: day)
        guard workspace.studyStrategy?.enabled == true || couldHold(queue, stage: workspace.fillStage) else {
            return StudyDueReviews(overdue: queue.overdue, today: queue.today, held: [])
        }
        return make(try StudyBookFacts.read(workspace, on: day))
    }


    static func couldHold(_ queue: ReviewQueueSnapshot, stage: PilotFillStage?) -> Bool {
        guard let stage, !stage.isEmpty else { return false }
        return (queue.overdue + queue.today).contains { e in
            if case .wrongQuestion = e.subject { return false }
            return true
        }
    }
}
