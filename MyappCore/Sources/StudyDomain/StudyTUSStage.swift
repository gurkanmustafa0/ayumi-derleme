import Foundation
import SharedKernel








public struct StudyTUSStage: Equatable, Sendable {
    public struct Book: Equatable, Sendable, Identifiable {
        public let id: RecordID
        public let title: String

        public let percent: Int?
        public let finished: Bool
        public let isMain: Bool
    }


    public struct Fill: Equatable, Sendable {

        public let filled: Int
        public let total: Int

        public let current: String?
    }


    public let books: [Book]
    public let finished: Int

    public var fill: Fill? = nil
    public var laterTour: StudyTourProgress? = nil
    public var total: Int { books.count }
    public var main: Book? { books.first(where: \.isMain) }



    public var line: String {
        if let fill { return "Doldurma: \(fill.filled)/\(fill.total) kitap doldu · 1. tur hepsi dolunca başlar" }
        if let laterTour { return laterTour.line }
        return finished == total ? "1. tur bitti, \(finished)/\(total) kitap" : "1. tur, \(finished)/\(total) kitap bitti"
    }



    public var mainLine: String? {
        if let fill { return fill.current.map { "Şimdi dolduruluyor: \($0)" } }
        if let laterTour {
            guard let b = laterTour.books.first(where: { !$0.finished }), let row = books.first(where: { $0.id == b.id }) else { return nil }
            return "Şimdi: " + row.title + " \(b.covered)/\(b.total) sayfa"
        }
        guard let m = main else { return nil }
        return "Şimdi: \(m.title)" + (m.percent.map { " %\($0)" } ?? "")
    }



    public static func make(_ shelf: StudyBookShelf, catalog: StudyCatalog,
                            fill progress: StudyFillProgress? = nil, laterTour: StudyTourProgress? = nil) -> StudyTUSStage? {
        let planned = shelf.planIsSet ? shelf.books.filter { $0.role != .unplanned } : shelf.books
        guard !planned.isEmpty else { return nil }
        let books = planned.map { b in
            Book(id: b.id, title: catalog.sources.first { $0.id == b.id.rawValue }?.title ?? "Kitap",
                 percent: b.isFinished ? 100 : b.percent, finished: b.isFinished, isMain: b.role == .main)
        }
        var fill: Fill?
        if let progress, progress.fillingActive {
            let count = progress.filledBooks
            let current = progress.order.first { progress.book($0).map { !$0.isDone } ?? false }
                .flatMap { id in catalog.sources.first { $0.id == id.rawValue }?.title }
            fill = Fill(filled: count.done, total: count.total, current: current)
        }
        return StudyTUSStage(books: books, finished: books.filter(\.finished).count, fill: fill, laterTour: laterTour)
    }
}
