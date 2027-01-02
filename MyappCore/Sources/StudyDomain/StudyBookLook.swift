import Foundation
import SharedKernel




public struct StudyBookLook: Equatable, Sendable {
    public let title: String
    public let lines: [String]
}

extension StudyBookFacts {

    public func lookBooks(lastRecords: Int = 3) -> [StudyBookLook] {
        let shelf = StudyBookShelf.make(self)


        let filling = StudyFillProgress.make(self)
        func name(_ id: RecordID) -> String { catalog.sources.first { $0.id == id.rawValue }?.title ?? "kitap" }
        func length(_ minutes: Int) -> String {
            minutes < 60 ? "\(minutes) dk" : (minutes % 60 == 0 ? "\(minutes / 60) sa" : "\(minutes / 60) sa \(minutes % 60) dk")
        }

        func chapter(of page: Int, in book: RecordID) -> String? {
            topic(source: book, page: page).flatMap { id in catalog.topics.first { $0.id == id.rawValue }?.title }
        }
        return shelf.books.map { b in
            var out: [String] = []
            if filling.fillingActive {
                out.append("Doldurma aşaması sürüyor: şu an çalışılan iş doldurma olabilir ve doldurma ilerlemesi bu okumada yok. Aşağıdakiler yalnız ilk tur ve tekrar kayıtlarıdır; bunlardan \"şu an şunu çalışıyor\" sonucu çıkmaz.")
            }
            switch b.role {
            case .main where filling.fillingActive: out.append("Durum: ilk tur sırasında en öndeki kitap")
            case .main:
                out.append(shelf.mainIsGuess ? "Durum: şu an okunan kitap (çalışma sırası ayarlanmamış; son kayıtlardan çıkarıldı)" : "Durum: şu an okunan kitap")
            case .queued(let after): out.append("Durum: sırada bekliyor, \(name(after)) bitince")
            case .finished(let marked):
                let day = marked ?? b.finishedOn
                out.append("Durum: ilk tur bitti" + (day.map { " (\($0.description))" } ?? ""))
            case .unplanned: out.append(b.lastDay == nil ? "Durum: başlanmadı, çalışma sırasında değil" : "Durum: çalışma sırasında değil")
            }
            if let t = filling.bookTargets[b.id], filling.book(b.id)?.isDone == false {
                if t.byHours {
                    out.append("Doldurma hedefi: günde " + (t.perDay.map(length) ?? "0 dk") + " video (kendisi seçti)" + (t.day.map { "; bu tempoyla \($0.description) biter" } ?? ""))
                } else if let d = t.day {
                    out.append("Doldurma hedef günü: \(d.description)" + (d < today ? " (geçti)"
                        : t.perDay.map { "; yetişmek için günde \(length($0)) video (kalan süre ÷ kalan gün, her gün yenilenir)" } ?? "; kalan süresi bilinmiyor"))
                }
            }
            if let count = b.pageCount {
                out.append("Sayfa: \(count) sayfanın \(min(b.pagesRead, count)) sayfası okundu" + (b.percent.map { " (%\($0))" } ?? ""))
            } else if b.pagesRead > 0 {
                out.append("Sayfa: \(b.pagesRead) sayfa okundu (kitabın sayfa sayısı girilmemiş)")
            }
            if !b.isFinished {
                switch b.place {
                case .start(let page), .continueAt(let page):
                    out.append("Kaldığı yer: sıradaki sayfa \(page)" + (chapter(of: page, in: b.id).map { " (bölüm: \($0))" } ?? ""))
                case .noPageLeft: out.append("Kaldığı yer: kayıtlı sayfalar kitabın sonuna geldi; ilk tur bitti diye işaretlenmemiş")
                case .waiting, .notStarted, .firstPassDone:
                    if let page = b.nextPage, b.lastDay != nil {
                        out.append("Kaldığı yer: sıradaki sayfa \(page)" + (chapter(of: page, in: b.id).map { " (bölüm: \($0))" } ?? ""))
                    }
                }
            }


            let mine = records.filter { $0.sourceID == b.id }.sorted { ($0.day, $0.id.rawValue.uuidString) > ($1.day, $1.id.rawValue.uuidString) }



            let asked = max(0, lastRecords)
            var count = min(asked, mine.count)
            while count > 0, count < mine.count, count < asked + 5, mine[count].day == mine[count - 1].day { count += 1 }
            let cutsADay = count < mine.count && count > 0 && mine[count].day == mine[count - 1].day
            for r in mine.prefix(count) {

                var parts: [String] = [StudyBookShelf.countsForFirstPass(r) ? "ilk tur" : "tekrar ya da soru (ilk turu ilerletmez)"]
                if let p = r.pages { parts.append(p.first == p.last ? "sayfa \(p.first)" : "sayfa \(p.first)–\(p.last)") }
                if let t = r.topicID, let title = catalog.topics.first(where: { $0.id == t.rawValue })?.title { parts.append("konu \(title)") }
                if let s = r.totalSeconds, s.isFinite, s >= 60 { parts.append(length(Int(s / 60))) } else if r.totalSeconds == nil { parts.append("süresi yok") }
                if let q = r.questions { parts.append("\(q.total) soru (\(q.correct) doğru, \(q.incorrect) yanlış, \(q.blank) boş)") }
                out.append("Kayıt \(r.day.description): " + (parts.isEmpty ? "ayrıntı yok" : parts.joined(separator: ", ")))
            }
            if mine.count > count {
                out.append("Gösterilmeyen \(mine.count - count) kayıt daha var" + (cutsADay ? "; bir kısmı son gösterilen günle aynı günden." : ", hepsi daha eski günlerden."))
            }
            if Set(mine.prefix(count).map(\.day)).count < count { out.append("Aynı günün kayıtlarının kendi aralarındaki sırası bilinmiyor.") }
            var reviews: [String] = []
            if filling.holdsReviews(of: b.id) {
                let waiting = b.overdue.count + b.dueToday.count
                if waiting > 0 { out.append("Tekrar: \(waiting) tekrar bekliyor; doldurma bitince başlar, gecikmiş sayılmaz") }
            } else {
                if !b.overdue.isEmpty { reviews.append("\(b.overdue.count) gecikmiş") }
                if !b.dueToday.isEmpty { reviews.append("\(b.dueToday.count) bugün") }
                if let next = b.upcoming.first { reviews.append("sıradaki \(next.dueDay.description)") }
                if !reviews.isEmpty { out.append("Tekrar: " + reviews.joined(separator: ", ")) }
            }
            if b.wrongQuestionsDue > 0 { out.append("Bekleyen yanlış soru: \(b.wrongQuestionsDue)") }
            if b.minutes > 0 { out.append("Toplam kayıtlı süre: \(length(b.minutes))") }
            if !filling.fillingActive, let end = b.estimatedFinish { out.append("Bitiş tahmini (son 14 günün hızıyla): \(end.description)") }
            return StudyBookLook(title: name(b.id), lines: out)
        }
    }
}
