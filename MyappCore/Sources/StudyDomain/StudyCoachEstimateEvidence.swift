import Foundation
import SharedKernel




public struct StudyCoachEstimateEvidence: Equatable, Sendable {
    public let fillParts: [String]
    public let bookParts: [RecordID: [String]]

    public static func make(facts: StudyBookFacts, shelf: StudyBookShelf,
                            fill: StudyFillProgress) -> Self {
        var fillParts: [String] = []
        if fill.isTracked && fill.fillingActive {
            if let pace = fill.pace, pace.isFinite, pace > 0 {
                fillParts.append("son en çok 14 takvim gününde kayıtlı video çalışma hızı ~\(decimal(pace)) dk/gün")
            } else {
                fillParts.append("kayıtlı video hızı için yeterli veri yok")
            }
            if fill.totalLeft == nil { fillParts.append("toplam kalan süre doğrulanamadı") }
            if fill.finish == nil { fillParts.append("güvenilir bitiş tarihi yok") }


            fillParts.append("hız tahmini, okul/izin takvimi dahil değil")
        }

        let sourceIDs = Set(facts.catalog.sources.prefix(StudyCoachLines.bookLimit).map { RecordID($0.id) })
        let grouped = Dictionary(grouping: facts.records, by: \.sourceID)
        var bookParts: [RecordID: [String]] = [:]
        for book in shelf.books where sourceIDs.contains(book.id) {
            let records = grouped[book.id] ?? []
            let questionBook = fill.book(book.id)?.kind == .questions
            if questionBook {

                if let pace = StudyMeasuredPace.make(records: records, source: book.id, on: facts.today, unit: .answeredQuestions),
                   (1...1200).contains(pace.minutesPerTen) {
                    bookParts[book.id] = ["son 14 günde \(pace.samples) uyumlu kayıt: 10 cevaplanmış soru ~\(decimal(pace.minutesPerTen)) dk (boşlar hariç)"]
                }
                continue
            }
            guard !book.isFinished, !fill.holdsReviews(of: book.id) else { continue }

            var parts: [String] = []
            if let count = book.pageCount,
               let estimate = StudyFinishEstimate.make(records: records.filter(StudyBookShelf.countsForFirstPass),
                                                        source: book.id, pageCount: count, today: facts.today),
               !estimate.isDone {
                parts.append("ilk okuma \(estimate.pagesRead)/\(count) s., kalan \(estimate.pagesLeft) s.")
                if let pace = estimate.pagesPerDay, pace.isFinite, pace > 0 {
                    parts.append("son 14 takvim gününde kaydedilen yeni sayfa/gün ~\(decimal(pace))")
                    if let finish = estimate.finishDay {
                        parts.append("bu kayıt hızında tahmini bitiş \(finish.description), okul takvimi dahil değil")
                    } else {
                        parts.append("bu hızla tarih hesaplanamadı")
                    }
                } else {
                    parts.append("son 14 günde yeni sayfa kaydı yok, bitiş tahmini yok")
                }
            } else if book.pageCount == nil {
                parts.append("sayfa toplamı bilinmiyor, bitiş tahmini yok")
            }
            if let pace = StudyMeasuredPace.make(records: records, source: book.id, on: facts.today, unit: .pages),
               (1...1200).contains(pace.minutesPerTen) {
                parts.append("son 14 günde \(pace.samples) uyumlu süre kaydı: 10 s. ~\(decimal(pace.minutesPerTen)) dk")
            } else {
                parts.append("10 s. için doğrulanmış süre tahmini yok")
            }
            if !parts.isEmpty { bookParts[book.id] = parts }
        }
        return Self(fillParts: fillParts, bookParts: bookParts)
    }


    private static func decimal(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}
