import Foundation
import SharedKernel




public struct StudyBookGlance: Equatable, Sendable {

    public enum Ask: Equatable, Sendable { case filled, firstRound }


    public let label: String

    public let value: String
    public var note: String? = nil
    public var percent: Int? = nil

    public let line: String

    public let row: String

    public var isDone = false

    public var asksVideoLength = false
    public var ask: Ask? = nil


    public static let hoursADay = 2



    public static func make(_ book: StudyBookShelf.Book, facts: StudyBookFacts, fill: StudyFillProgress,
                            second: StudyRoadmap.Coverage? = nil) -> StudyBookGlance {
        let filling = fill.book(book.id)
        if let filling, filling.kind == .questions { return questions(filling) }
        if fill.holdsReviews(of: book.id) {
            return video(filling, target: fill.bookTargets[book.id], today: facts.today, started: book.lastDay != nil)
        }
        var glance = reading(book, facts: facts, second: second)

        glance.asksVideoLength = !book.isFinished && book.lastDay == nil && (filling.map(unknownVideo) ?? true)
        return glance
    }

    private static func unknownVideo(_ b: StudyFillProgress.Book) -> Bool {
        !b.isDone && b.videoMinutes == nil && b.left == nil && b.videoCount == nil && !b.byChapter
    }

    private static func questions(_ b: StudyFillProgress.Book) -> StudyBookGlance {
        guard let total = b.questionTotal, total > 0 else {
            return StudyBookGlance(label: "Çözülen soru", value: String(b.solved), line: String(b.solved) + " soru çözüldü",
                                   row: b.solved > 0 ? String(b.solved) + " soru" : "Başlanmadı")
        }
        let count = String(b.solved) + " / " + String(total)

        let partial = b.questionTotalIsPartial
        return StudyBookGlance(label: "Çözülen soru", value: count, note: partial ? "Bazı bölümlerin soru sayısı yok" : nil,
                               percent: partial ? nil : (b.questionsComplete ? 100 : StudyFillProgress.Book.percent(min(b.solved, total), of: total)),
                               line: count + " soru", row: count, isDone: b.questionsComplete)
    }

    private static func video(_ filling: StudyFillProgress.Book?, target: StudyFillProgress.BookTarget?, today: LocalDay,
                              started: Bool) -> StudyBookGlance {
        let label = "Kalan video"
        guard let b = filling, !unknownVideo(b) else {
            let word = started ? "Başlandı" : "Başlanmadı"
            return StudyBookGlance(label: label, value: "Süre girilmedi", line: "Video süresi girilmedi", row: word, asksVideoLength: true)
        }
        if b.isDone {
            return StudyBookGlance(label: "Video", value: "Bitti", note: "Okuma bütün kitaplar dolunca başlar",
                                   percent: 100, line: "Videolar bitti", row: "Bitti", isDone: true)
        }
        if b.looksFinished {
            return StudyBookGlance(label: label, value: "Kalmadı", note: "Bittiyse işaretle", percent: b.fillPercent,
                                   line: "Videolar bitmiş görünüyor", row: "Bitti mi?", ask: .filled)
        }
        guard let left = b.left else {
            if let count = b.videoCountRemaining {
                return StudyBookGlance(label: label, value: String(count) + " video", percent: b.fillPercent,
                                       line: String(count) + " video kaldı", row: String(count) + " video")
            }
            let chapters = String(b.filledChapters) + " / " + String(b.chapters.count) + " bölüm"
            guard !b.chapters.isEmpty else {
                return StudyBookGlance(label: label, value: "Süre girilmedi", line: "Video süresi girilmedi",
                                       row: started ? "Başlandı" : "Başlanmadı", asksVideoLength: true)
            }
            return StudyBookGlance(label: "Dolan bölüm", value: chapters, percent: b.fillPercent, line: chapters + " doldu", row: chapters,
                                   asksVideoLength: b.videoMinutes == nil)
        }
        let time = (b.leftIsApproximate ? "~" : "") + StudyBookDelivery.short(left)
        return StudyBookGlance(label: label, value: time, note: note(left: left, target: target, today: today), percent: b.fillPercent,
                               line: time + " video kaldı", row: time)
    }


    private static func note(left: Int, target: StudyFillProgress.BookTarget?, today: LocalDay) -> String? {
        if let target {
            if target.byHours, let per = target.perDay {
                return "Günde " + StudyBookDelivery.short(per) + (target.day.map { " ile " + StudyTurkish.onDate($0, today: today) + " biter" } ?? "")
            }
            if let day = target.day {
                if day < today { return "Hedef günü geçti" }
                if let per = target.perDay {
                    return "Hedef " + StudyTurkish.shortDate(day, today: today) + ": günde " + StudyBookDelivery.short(per)
                }
            }
        }
        guard case let .finish(day, _) = StudyFillForecast.estimate(remaining: left, rate: hoursADay * 60, unit: .minutes, today: today) else { return nil }
        return "Günde " + String(hoursADay) + " saatle " + StudyTurkish.onDate(day, today: today) + " biter"
    }

    private static func reading(_ book: StudyBookShelf.Book, facts: StudyBookFacts, second: StudyRoadmap.Coverage?) -> StudyBookGlance {
        let due = book.overdue.count + book.dueToday.count

        func row(_ word: String) -> String { due > 0 ? String(due) + " tekrar" : word }
        if book.isFinished {
            if let second {


                guard let percent = second.percent else {
                    return StudyBookGlance(label: "2. tur", value: "Sürüyor", note: "Sayfa sayısı girilmedi",
                                           line: "2. tur sürüyor", row: row("Sürüyor"))
                }
                let pages = String(second.done) + " / " + String(second.total) + " sayfa"
                return StudyBookGlance(label: "2. tur", value: "%" + String(percent), note: pages, percent: percent,
                                       line: "2. tur · " + pages, row: row("%" + String(percent)), isDone: percent >= 100 && due == 0)
            }
            return StudyBookGlance(label: "1. tur", value: "Bitti", note: "2. tur, bütün kitapların 1. turu bitince açılır",
                                   percent: 100, line: "1. tur bitti", row: row("Bitti"), isDone: due == 0)
        }
        let begun = book.lastDay != nil
        let share = begun ? book.percent.map { "%" + String($0) } : nil
        let word = share ?? (begun ? "Başlandı" : "Başlanmadı")
        switch book.place {
        case .continueAt(let page):
            let place = "ayfa " + StudyTurkish.ablative(page) + " devam"
            let end = book.estimatedFinish.map { "tahmini bitiş " + StudyTurkish.shortDate($0, today: facts.today) }
            return StudyBookGlance(label: "1. tur", value: word, note: "S" + place + (end.map { " · " + $0 } ?? ""), percent: book.percent,
                                   line: share.map { $0 + " · s" + place } ?? "S" + place, row: row(word))
        case .noPageLeft:
            return StudyBookGlance(label: "1. tur", value: "Sayfalar bitti", note: "Bittiyse işaretle", percent: book.percent,
                                   line: "Sayfalar bitmiş görünüyor", row: row("Bitti mi?"), ask: .firstRound)
        case .waiting(let after):
            let title = facts.catalog.sources.first { $0.id == after.rawValue }?.title
            return StudyBookGlance(label: "1. tur", value: word, note: title.map { $0 + " bitince" }, percent: begun ? book.percent : nil,
                                   line: word, row: row(word))
        case .start, .notStarted, .firstPassDone:
            return StudyBookGlance(label: "1. tur", value: word, percent: begun ? book.percent : nil, line: word, row: row(word))
        }
    }
}




public struct StudyRoundInputs: Equatable, Sendable {
    private struct Review: Equatable, Sendable { let subject: ReviewSubject; let evidence: ReviewEvidence }
    private let needed: Bool
    private let today: LocalDay?
    private let catalog: StudyCatalog?
    private let records: [StudyWorkRecord]
    private let reviews: [Review]
    private let plan: PilotBookPlan?
    private let fill: PilotFillStage?


    public init(_ facts: StudyBookFacts, needed: Bool) {
        self.needed = needed
        today = needed ? facts.today : nil
        catalog = needed ? facts.catalog : nil
        records = needed ? facts.records : []
        reviews = needed ? facts.completed.map { Review(subject: $0.subject, evidence: $0.evidence) } : []
        plan = needed ? facts.plan : nil
        fill = needed ? facts.fill : nil
    }
}



public struct StudyLibrary: Equatable, Sendable {
    public let current: RecordID?
    public let next: [RecordID]
    public let finished: [RecordID]
    public let questionBooks: [RecordID]

    public static func make(_ shelf: StudyBookShelf, facts: StudyBookFacts, fill: StudyFillProgress) -> StudyLibrary {
        let filling = fill.fillingActive
        let order = facts.plan?.order.map { RecordID($0) } ?? fill.order
        let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let ids = shelf.books.map(\.id).enumerated().sorted {
            (place[$0.element] ?? Int.max, $0.offset) < (place[$1.element] ?? Int.max, $1.offset)
        }.map(\.element)
        let current = filling ? fill.current : shelf.main?.id
        func isQuestions(_ id: RecordID) -> Bool { fill.book(id)?.kind == .questions }
        func isDone(_ id: RecordID) -> Bool {
            filling ? fill.book(id)?.isDone == true : shelf.books.first { $0.id == id }?.isFinished == true
        }
        let rest = ids.filter { $0 != current }
        let subjects = rest.filter { !isQuestions($0) }
        return StudyLibrary(current: current, next: subjects.filter { !isDone($0) }, finished: subjects.filter(isDone),
                            questionBooks: rest.filter(isQuestions))
    }
}

extension StudyTurkish {

    public static func onDate(_ d: LocalDay, today: LocalDay) -> String {
        if d == today { return "bugün" }
        if d.days(since: today) == 1 { return "yarın" }
        if d.year != today.year {
            return date(d) + "'" + String(ablativeSuffix(d.year).dropLast())
        }
        let suffix = ["ta", "ta", "ta", "da", "ta", "da", "da", "ta", "de", "de", "da", "ta"][d.month - 1]
        return shortDate(d, today: today) + "'" + suffix
    }
}
