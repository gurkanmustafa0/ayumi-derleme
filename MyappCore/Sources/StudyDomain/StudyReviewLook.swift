import Foundation
import SharedKernel



extension StudyBookFacts {
    private func bookName(_ id: RecordID?) -> String {
        id.flatMap { id in catalog.sources.first { $0.id == id.rawValue }?.title } ?? "Kitabı belli olmayan"
    }
    private func topicName(_ id: RecordID?) -> String? {
        id.flatMap { id in catalog.topics.first { $0.id == id.rawValue }?.title }
    }
    private func subjectText(_ s: ReviewSubject) -> String {
        let topic = topicName(topic(of: s))
        switch s {
        case .source: return "kitabın tamamı"
        case .topic: return "konu " + (topic ?? "adı kayıtta yok")
        case .pages(_, let p): return (p.first == p.last ? "sayfa \(p.first)" : "sayfa \(p.first)–\(p.last)") + (topic.map { " (bölüm: \($0))" } ?? "")
        case .wrongQuestion: return "yanlış soru" + (topic.map { " (konu: \($0))" } ?? "")
        }
    }



    public func lookReviews(upcoming limit: Int = 15) -> [StudyBookLook] {
        let due = StudyDueReviews.make(self)
        var order: [RecordID?] = [], lines: [RecordID?: [String]] = [:]
        func put(_ e: StudyReviewEntry, _ text: String) {
            let book = source(of: e.subject)
            if lines[book] == nil { order.append(book) }
            lines[book, default: []].append("\(subjectText(e.subject)): \(text)")
        }
        for e in due.overdue { put(e, "gecikmiş, günü \(e.dueDay.description) idi") }
        for e in due.today { put(e, "bugün") }
        for e in due.held { put(e, "doldurma bitince; gecikmiş sayılmaz") }
        for e in queue.upcoming.prefix(limit) { put(e, e.dueDay.description) }
        var out = order.map { StudyBookLook(title: bookName($0), lines: lines[$0] ?? []) }
        var rest: [String] = []
        if queue.upcoming.count > limit { rest.append("Daha ileri tarihli \(queue.upcoming.count - limit) tekrar gösterilmedi.") }
        let unsure = queue.conflicts.count + queue.futureEvidence.count
        if unsure > 0 { rest.append("\(unsure) tekrarın kaydı çelişkili; günü bilinmiyor.") }
        if !rest.isEmpty { out.append(StudyBookLook(title: "Not", lines: rest)) }
        return out
    }



    public func lookWrongs(_ notes: [PilotWrongNote], newest limit: Int = 15) -> [StudyBookLook] {
        func why(_ r: PilotWrongReason) -> String? {
            switch r {
            case .knowledgeGap: return "bilgi eksiği"
            case .confusion: return "karıştırma"
            case .attention: return "dikkat"
            case .time: return "süre"
            case .other: return nil
            }
        }
        var order: [UUID] = []
        for t in WrongTopicTally.make(notes) where !order.contains(t.sourceID) { order.append(t.sourceID) }
        return order.map { book in
            let mine = notes.filter { $0.sourceID == book }
            var out = ["Toplam \(mine.count) yanlış soru"]
            for t in WrongTopicTally.make(mine) {
                out.append((t.topicID.flatMap { topicName(RecordID($0)) }.map { "Konu \($0)" } ?? "Konusu yazılmamış") + ": \(t.count), son \(t.lastDay.description)")
            }
            let dated = mine.compactMap { n in (try? n.day.value()).map { (day: $0, note: n) } }
                .sorted { ($0.day, $0.note.id.uuidString) > ($1.day, $1.note.id.uuidString) }
            for d in dated.prefix(limit) {
                var parts = [d.day.description]
                if let t = d.note.topicID.flatMap({ topicName(RecordID($0)) }) { parts.append(t) }
                if let w = why(d.note.reason) { parts.append("neden: " + w) }
                parts.append(d.note.note == WrongQuestionDraft.placeholder ? "sorunun metni yazılmamış" : d.note.note)
                out.append(parts.joined(separator: " · "))
            }
            if dated.count > limit { out.append("Daha eski \(dated.count - limit) yanlış sorunun metni gösterilmedi.") }
            return StudyBookLook(title: bookName(RecordID(book)), lines: out)
        }
    }



    public func lookDays() -> [String: [String]] {
        var out: [String: [String]] = [:]
        for r in records.sorted(by: { ($0.day, $0.id.rawValue.uuidString) < ($1.day, $1.id.rawValue.uuidString) }) {
            var parts = ["TUS kaydı: " + bookName(r.sourceID)]
            if let t = topicName(r.topicID) { parts.append("konu \(t)") }
            if let p = r.pages { parts.append(p.first == p.last ? "sayfa \(p.first)" : "sayfa \(p.first)–\(p.last)") }
            if let s = r.totalSeconds, s.isFinite, s >= 60 { parts.append("\(Int(s / 60)) dk") } else if r.totalSeconds == nil { parts.append("süresi yok") }
            if let q = r.questions { parts.append("\(q.total) soru (\(q.correct) doğru, \(q.incorrect) yanlış, \(q.blank) boş)") }
            out[r.day.description, default: []].append(parts.joined(separator: ", "))
        }
        return out
    }
}
