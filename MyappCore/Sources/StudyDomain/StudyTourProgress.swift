import Foundation
import SharedKernel






public struct StudyTourProgress: Equatable, Sendable {
    public struct Book: Equatable, Sendable {
        public let id: RecordID
        public let total: Int
        public let spans: [PageSpan]
        public var covered: Int { StudyFinishEstimate.covered(spans, within: total) }
        public var finished: Bool { covered >= total }
        public func next(size: Int) -> PageSpan? { StudyAgenda.nextBlock(spans: spans, pageCount: total, size: size) }
    }
    public let round: Int
    public let books: [Book]
    public let startsOn: LocalDay
    public let today: LocalDay
    public var ready: Bool { today >= startsOn }
    public var finishedBooks: Int { books.filter(\.finished).count }
    public var line: String {
        "\(round). tur · \(finishedBooks)/\(books.count) kitap tamamlandı" + (ready ? "" : " · sonraki gün başlar")
    }




    public static func make(_ facts: StudyBookFacts, shelf: StudyBookShelf,
                            fill: StudyFillProgress) -> StudyTourProgress? {
        guard let strategy = facts.strategy, !fill.fillingActive,
              let activated = try? strategy.activatedOn.value() else { return nil }
        let order = Set(facts.plan?.order ?? [])

        let subjects = shelf.books.filter {
            (fill.book($0.id)?.kind ?? .subject) == .subject &&
            (order.isEmpty || order.contains($0.id.rawValue))
        }
        guard !subjects.isEmpty, subjects.count >= strategy.expectedBooks, subjects.allSatisfy({ $0.isFinished && ($0.pageCount ?? 0) > 0 && $0.finishedOn != nil }),
              let end = subjects.compactMap(\.finishedOn).max(),
              let start = try? max(max(end, activated), fill.books.compactMap(\.completedOn).max() ?? end).adding(days: 1) else { return nil }
        let counts: [RecordID: Int] = Dictionary(uniqueKeysWithValues: subjects.compactMap { b in b.pageCount.map { (b.id, $0) } })
        let records = facts.records.filter { r in
            r.day >= start && r.pages != nil && r.questions == nil && counts[r.sourceID] != nil &&
            r.secondsByPhase[.firstLearning] != nil &&
            r.secondsByPhase.allSatisfy { $0.key == .firstLearning || $0.value == 0 }
        }
        var number = 2, since = start
        var spans: [RecordID: [PageSpan]] = [:]
        let byDay = Dictionary(grouping: records, by: \.day)
        for day in byDay.keys.sorted() {
            for r in byDay[day] ?? [] {
                if let page = r.pages { spans[r.sourceID, default: []].append(page) }
            }
            if subjects.allSatisfy({ b in
                guard let total = counts[b.id] else { return false }
                return StudyFinishEstimate.covered(spans[b.id] ?? [], within: total) >= total
            }), let next = try? day.adding(days: 1) {
                number += 1; since = next; spans = [:]
            }
        }
        let rows = subjects.compactMap { b in counts[b.id].map { Book(id: b.id, total: $0, spans: spans[b.id] ?? []) } }
        return StudyTourProgress(round: number, books: rows, startsOn: since, today: facts.today)
    }
}
