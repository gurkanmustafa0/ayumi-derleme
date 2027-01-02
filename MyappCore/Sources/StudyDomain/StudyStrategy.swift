import Foundation
import SharedKernel




public struct StudyStrategy: Codable, Equatable, Sendable {
    public var enabled: Bool = true
    public var fillReviewPercent: Int = 15
    public var tourReviewPercent: Int = 20
    public var questionPercent: Int = 20
    public var fillRecallEvery: Int = 7
    public var fillRecallMinutes: Int = 15
    public var gaps: [Int] = [1, 3, 8, 25, 50]
    public var unratedGap: Int = 7
    public var targetTours: Int = 10
    public var expectedBooks: Int = 11
    public var booksPerDay: Int = 1


    public let activatedOn: PilotStudyDay
    public var bookGaps: [UUID: [Int]] = [:]
    public struct Daily: Codable, Equatable, Sendable {
        public let day: PilotStudyDay
        public var fillReviewPercent: Int?
        public var tourReviewPercent: Int?
        public var questionPercent: Int?
        public var booksPerDay: Int?
        public init(on day: LocalDay) { self.day = PilotStudyDay(day) }
    }
    public var daily: Daily?
    public func effective(on day: LocalDay) -> StudyStrategy {
        guard let daily, (try? daily.day.value()) == day else { return self }
        var copy = self
        copy.fillReviewPercent = daily.fillReviewPercent ?? fillReviewPercent
        copy.tourReviewPercent = daily.tourReviewPercent ?? tourReviewPercent
        copy.questionPercent = daily.questionPercent ?? questionPercent
        copy.booksPerDay = daily.booksPerDay ?? booksPerDay
        return copy
    }

    public init(on day: LocalDay) { activatedOn = PilotStudyDay(day) }

    public enum Problem: Error, Equatable { case invalidSettings }

    public func validate() throws {
        func validGaps(_ v: [Int]) -> Bool {
            v.count == 5 && v.allSatisfy { (1...365).contains($0) }
        }
        guard (try? activatedOn.value()) != nil,
              (0...100).contains(fillReviewPercent),
              (0...100).contains(tourReviewPercent),
              (0...100).contains(questionPercent),
              tourReviewPercent + questionPercent <= 100,
              (1...365).contains(fillRecallEvery),
              (1...120).contains(fillRecallMinutes),
              (1...365).contains(unratedGap),
              (1...99).contains(targetTours), (0...99).contains(expectedBooks),
              (1...99).contains(booksPerDay),
              validGaps(gaps), bookGaps.values.allSatisfy(validGaps)
        else { throw Problem.invalidSettings }
        if let daily {
            guard let day = try? daily.day.value() else { throw Problem.invalidSettings }
            var copy = effective(on: day); copy.daily = nil
            try copy.validate()
        }
    }

    public func gap(recall: Int?, book: UUID? = nil) -> Int {
        guard let recall, (1...5).contains(recall) else { return unratedGap }
        let selected = book.flatMap { bookGaps[$0] } ?? gaps
        return selected.indices.contains(recall - 1) ? selected[recall - 1] : unratedGap
    }

    public var summary: String {
        guard enabled else { return "TUS stratejisi: eski düzen (tur + kısa tekrar kapalı)." }
        return "TUS stratejisi: kitap turları + kısa aktif hatırlama; doldurmada tekrar %\(fillReviewPercent), turlarda %\(tourReviewPercent), soru %\(questionPercent) (doldurmada soru bankası yok); 1–5 puan aralıkları \(gaps.map(String.init).joined(separator: "/")) gün, puansız \(unratedGap) gün; eski dolu kitap bakımı \(fillRecallEvery) günde \(fillRecallMinutes) dk; hedef \(targetTours) tur, doldurma kapsamı \(expectedBooks == 0 ? "kayıtlı kitaplar" : String(expectedBooks) + " konu kitabı"), bir planda en çok \(booksPerDay) paralel ana okuma kitabı. Bunlar değiştirilebilir tercihler, bitiş garantisi değil. Açık tekrar tarihleri değişmez."
    }
}

extension PilotStudyWorkspace {

    public func strategyBook(for subject: PilotReviewSubject) -> UUID? {
        switch subject {
        case .source(let book), .pages(let book, _, _): return book
        case .topic(let topic): return journal.catalog.topics.first { $0.id == topic }?.sourceID
        case .wrong: return nil
        }
    }
}
