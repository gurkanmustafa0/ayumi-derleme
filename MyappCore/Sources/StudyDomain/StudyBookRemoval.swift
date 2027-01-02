import Foundation
import SharedKernel

public enum StudyBookRemovalError: Error, Equatable, Sendable {
    case unknownBook


    case inUse
}




extension PilotStudyWorkspace {
    public mutating func removeBook(_ id: UUID) throws {
        let catalog = journal.catalog
        guard catalog.sources.contains(where: { $0.id == id }) else { throw StudyBookRemovalError.unknownBook }
        let topics = Set(catalog.topics.filter { $0.sourceID == id }.map(\.id))
        guard try !isMentioned(topics.union([id])), !hasFillProgress(id, topics) else { throw StudyBookRemovalError.inUse }

        var next = self
        if let plan = bookPlan {
            try next.setBookPlan(PilotBookPlan(order: plan.order.filter { $0 != id }, finished: plan.finished.filter { $0.source != id }))
        }
        let stage = fillStage.map { s in
            PilotFillStage(books: s.books.filter { $0.source != id }, topics: s.topics.filter { !topics.contains($0.topic) },
                           order: s.order.map { $0.filter { $0 != id } }, target: s.target,
                           targetUsesVideoCount: s.targetUsesVideoCount, dailyVideoCountGoal: s.dailyVideoCountGoal)
        }
        try next.updateCatalog(StudyCatalog(sources: catalog.sources.filter { $0.id != id },
                                            topics: catalog.topics.filter { !topics.contains($0.id) }), fillStage: stage)
        self = next
    }


    private func hasFillProgress(_ id: UUID, _ topics: Set<UUID>) -> Bool {
        guard let stage = fillStage else { return false }
        if let b = stage.book(id), b.filled != nil || (b.watchedBefore ?? 0) > 0 || b.remaining != nil
            || b.videoCounts?.contains(where: { ($0.watched ?? 0) > 0 || ($0.watchedToday ?? 0) > 0 }) == true { return true }
        return stage.topics.contains { t in
            topics.contains(t.topic) && (t.filled != nil || (t.watchedBefore ?? 0) > 0 || t.remaining != nil || t.usesMarks
                || t.videos.contains { $0.watched != nil })
        }
    }



    private func isMentioned(_ ids: Set<UUID>) throws -> Bool {
        struct Kept: Encodable {
            let events: [PilotStudyEvent]; let notebook: [PilotNotebookEvent]; let cards: StudyCardStore?
            let goal: StudyContentGoal?; let goals: [StudyContentGoal]?
        }
        let data = try JSONEncoder().encode(Kept(events: journal.events, notebook: notebookEvents, cards: cards,
                                                 goal: contentGoal, goals: contentGoalHistory))
        let text = String(decoding: data, as: UTF8.self)
        return ids.contains { text.contains($0.uuidString) }
    }
}
