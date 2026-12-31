import Foundation
import SharedKernel





public struct StudyGoalProgress: Equatable, Sendable {


    public let pagesLeft: Int?

    public let pagesPerDay: Double?

    public let paceDays: Int

    public static func make(facts: StudyBookFacts, shelf: StudyBookShelf, book: UUID) -> StudyGoalProgress {
        let id = RecordID(book)
        guard let on = shelf.books.first(where: { $0.id == id }) else { return .init(pagesLeft: nil, pagesPerDay: nil, paceDays: 0) }

        if on.isFinished { return .init(pagesLeft: 0, pagesPerDay: nil, paceDays: 0) }
        let records = facts.records.filter { $0.sourceID == id }.filter(StudyBookShelf.countsForFirstPass)
        let days = StudyFinishEstimate.paceDays(records: records, source: id, today: facts.today)
        guard let count = on.pageCount,
              let estimate = StudyFinishEstimate.make(records: records, source: id, pageCount: count, today: facts.today) else {
            return .init(pagesLeft: nil, pagesPerDay: nil, paceDays: days)
        }
        return .init(pagesLeft: estimate.pagesLeft, pagesPerDay: estimate.pagesPerDay, paceDays: days)
    }
}
