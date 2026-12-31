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





    public static func fill(facts: StudyBookFacts, book: UUID) -> StudyGoalProgress {
        let chapters = facts.catalog.children(sourceID: book)
        guard !chapters.isEmpty else { return .init(pagesLeft: nil, pagesPerDay: nil, paceDays: 0) }
        let filled = chapters.compactMap { facts.fill?.topic($0.id)?.filled }
        let recent = filled.filter { !$0.beforeApp }.compactMap { try? $0.day.value() }
            .filter { (0..<14).contains(facts.today.days(since: $0)) }
        return .init(pagesLeft: chapters.count - filled.count, pagesPerDay: recent.isEmpty ? nil : Double(recent.count) / 14,
                     paceDays: Set(recent).count)
    }
}
