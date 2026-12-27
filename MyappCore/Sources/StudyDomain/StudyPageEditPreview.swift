import Foundation
import SharedKernel







public enum StudyPageEditPreview {
    public enum Candidate: Equatable, Sendable {
        case cleared
        case span(PageSpan)
        case invalid


        case outsideSource(pageCount: Int)
    }



    public static func candidate(first: String, last: String, pageCount: Int? = nil) -> Candidate {
        func number(_ text: String) -> Int?? {
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { return .some(nil) }
            guard let v = Int(t), v >= 0 else { return nil }
            return .some(v)
        }
        guard let a = number(first), let b = number(last) else { return .invalid }
        switch (a, b) {
        case (nil, nil): return .cleared
        case let (x?, y?):
            guard let span = try? PageSpan(first: x, last: y) else { return .invalid }
            if let pageCount, span.last > pageCount { return .outsideSource(pageCount: pageCount) }
            return .span(span)
        default: return .invalid
        }
    }


    public static func text(old: PageSpan?, candidate: Candidate, source: UUID,
                            open: Set<PilotReviewSubject>, completed: Set<PilotReviewSubject>) -> String? {
        switch candidate {
        case .invalid:
            return "Sayfa aralığı geçersiz: iki kutu da boş olmalı ya da ilk sayfa son sayfadan büyük olmamalı. Bu haliyle kaydedilemez."
        case .outsideSource(let count):
            return "Bu kaynak \(count) sayfa; son sayfa en fazla \(count) olabilir. Bu haliyle kaydedilemez."
        case .cleared, .span:
            break
        }
        let newSpan: PageSpan? = { if case .span(let s) = candidate { return s } else { return nil } }()
        guard newSpan != old else { return nil }
        var parts: [String] = []
        if let old {
            let subject = PilotReviewSubject.pages(source: source, first: old.first, last: old.last)
            let range = "s. \(old.first)–\(old.last)"
            if open.contains(subject) {
                parts.append(range + " bloğunun açık tekrarı olduğu gibi kalır; silinmez, başka bloğa taşınmaz.")
            } else if completed.contains(subject) {
                parts.append(range + " bloğunun tamamlanmış tekrar geçmişi korunur; taşınmaz.")
            } else {
                parts.append(range + " bloğu için kayıtlı tekrar yok; değişiklik tekrar listesine dokunmaz.")
            }
        }
        if let newSpan {
            let subject = PilotReviewSubject.pages(source: source, first: newSpan.first, last: newSpan.last)
            let range = "s. \(newSpan.first)–\(newSpan.last)"
            if open.contains(subject) {
                parts.append(range + " için zaten açık bir tekrar var; tamamlanmış sayılmaz.")
            } else {
                parts.append(range + " için tekrar kendiliğinden eklenmez; istersen Tekrar listesinden ekle.")
            }
        } else if old != nil {
            parts.append("Kayıttaki sayfa bilgisi kaldırılır.")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}
