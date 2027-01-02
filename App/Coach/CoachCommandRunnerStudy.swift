import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif







extension CoachCommandRunner {
    func runStudy(_ c: CoachCommand, pastExpected: String? = nil) -> String? {
        guard let day = try? LocalDay(planningDayContaining: Date(), in: .current) else { return "Gün okunamadı." }
        let book = c.string("book") ?? ""
        let chapter = c.string("chapter")
        let next: (PilotReviewSubject, PilotNotebookProjection, LocalDay) -> PilotReviewApproval? = { subject, notebook, from in
            TUSReview.next(for: subject, notebook: notebook, from: from, workspace: self.study?.workspace)
        }
        switch c.kind {
        case .addBook:
            guard let title = c.title, let course = c.string("course") else { return "Eksik bilgi." }
            let group: StudyCourseGroup = switch c.string("group") {
            case "temel": .basic
            case "klinik": .clinical
            default: TUSCourses.group(of: course)
            }
            return studyApply { _ = try $0.coachAddBook(title: title, course: course, group: group, pages: c.int("pages"),
                                                        questionBook: c.string("kind") == "soru") }
        case .addTopic:
            guard let title = c.title else { return "Eksik bilgi." }
            return studyApply { try $0.coachAddTopic(book: book, title: title, parent: c.string("parent"),
                                                     first: c.int("firstPage"), last: c.int("lastPage")) }
        case .setBookPages:
            guard let pages = c.int("pages") else { return "Eksik bilgi." }
            return studyApply { try $0.coachSetPages(book: book, pages: pages) }
        case .setBookStatus:
            let status: StudyCoachEdit.BookStatus = switch c.string("status") {
            case "ana": .main
            case "bitti": .finished
            default: .notFinished
            }
            return studyApply { try $0.coachSetBookStatus(book: book, status, on: day) }
        case .setBookOrder, .setFillOrder:
            guard let books = c.strings("books") else { return "Eksik bilgi." }
            return studyApply { try $0.coachSetOrder(books, fill: c.kind == .setFillOrder) }
        case .studyTimer:
            let clock = PilotStudyClockSource.clock()
            switch c.string("action") {
            case "baslat":

                let phase = c.string("phase").map { Self.phases[$0] ?? .bookFilling }
                return studyApply { try $0.coachStartTimer(book: book, topic: c.string("topic"), phase: phase, clock: clock, day: day) }
            case "duraklat": return studyApply { try $0.coachControlTimer(pause: true, clock: clock) }
            case "devam": return studyApply { try $0.coachControlTimer(pause: false, clock: clock) }
            case "bitir" where c.string("stoppedAt") != nil:



                guard let minute = CoachCommand.minute(c.string("stoppedAt")) else { return "Saat anlaşılamadı." }
                guard let study, let timer = study.openTimer, timer.status != .finished else { return "Açık bir TUS sayacı yok." }
                study.stopProposal = .init(session: timer.sessionID.rawValue, minute: minute)
                return "Bitişi onaylaman için sayfayı açtım. Sen onaylayana kadar hiçbir şey yazılmadı, sayaç da durmadı."
            case "bitir":
                return studyApply {
                    _ = try $0.coachFinishTimer(clock: clock, first: c.int("firstPage"), last: c.int("lastPage"),
                                                correct: c.int("correct"), incorrect: c.int("incorrect"), blank: c.int("blank"),
                                                planReview: next)
                }
            case "sil": return studyApply { try $0.coachDiscardTimer(clock: clock) }
            default: return "İşlem anlaşılamadı."
            }
        case .logStudy:
            guard let d = CoachCommand.day(c.date) else { return "Tarih anlaşılamadı." }


            let id = c.requestID ?? CoachOperation.nextID() ?? UUID()
            let phase = c.string("phase").flatMap { Self.phases[$0] }
            return studyApply {
                try $0.coachLogStudy(book: c.string("book"), topic: c.string("topic"), day: d, first: c.int("firstPage"), last: c.int("lastPage"),
                                     correct: c.int("correct"), incorrect: c.int("incorrect"), blank: c.int("blank"),
                                     note: c.string("note") ?? "", exam: c.bool("exam") == true, minutes: c.minutes,
                                     phase: phase, planReview: next, id: id)
            }
        case .editStudyRecord:
            guard let d = CoachCommand.day(c.date) else { return "Tarih anlaşılamadı." }

            let chatOnly = fromAfar
            return studyApply {
                try $0.coachEditRecord(book: book, day: d, first: c.int("firstPage"), last: c.int("lastPage"),
                                       correct: c.int("correct"), incorrect: c.int("incorrect"), blank: c.int("blank"),
                                       note: c.string("note"), minutes: c.minutes, chatOnly: chatOnly)
            }
        case .attributePastReview:
            guard !fromAfar, let expected = pastExpected, c.checked(today: day) == c,
                  let d = CoachCommand.day(c.date), let moved = c.minutes,
                  let operation = CoachOperation.nextID() else { return "Geçmiş süre aktarımı yalnız doğrulanmış ve onaylanmış işlem kartından yapılabilir." }
            let recall = c.int("recall").flatMap { RecallRating(rawValue: $0) }
            if c.args["recall"] != nil && recall == nil { return "Hatırlama puanı doğrulanamadı." }
            return studyApply {
                _ = try $0.coachAttributePastReview(book: book, target: Self.reviewTarget(c), on: d,
                                                    originalMinutes: c.int("sourceMinutes"), movedMinutes: moved,
                                                    recall: recall, expectedStamp: expected, operation: operation, planReview: next)
            }
        case .completeReview:
            guard let recall = c.int("recall") else { return "Eksik bilgi." }
            let onlyDue = fromAfar
            return studyApply {
                try $0.coachCompleteReview(book: book, target: Self.reviewTarget(c), recall: recall, on: day, onlyDue: onlyDue,
                                           next: next)
            }
        case .scheduleReview:
            guard let due = CoachCommand.day(c.date) else { return "Tarih anlaşılamadı." }
            return studyApply { try $0.coachScheduleReview(book: book, target: Self.reviewTarget(c), due: due) }
        case .addWrongQuestion:
            let reason: PilotWrongReason? = switch c.string("reason") {
            case "bilgi": .knowledgeGap
            case "karistirma": .confusion
            case "dikkat": .attention
            case "sure": .time
            case "diger": .other
            default: nil
            }


            let ids = WrongQuestionIDs(operation: CoachOperation.nextID() ?? UUID(),
                                       note: CoachOperation.nextID() ?? UUID(),
                                       deck: CoachOperation.nextID() ?? UUID())
            return studyApply {
                try $0.coachAddWrong(book: book, topic: c.string("topic"), question: c.string("question") ?? "",
                                     answer: c.string("answer") ?? "", reason: reason, asCard: c.bool("asCard") == true, on: day, ids: ids)
            }
        case .askAgain:
            guard let course = c.string("course"), let question = c.string("question"), let answer = c.string("answer") else { return "Eksik bilgi." }

            let id = c.requestID ?? CoachOperation.nextID() ?? UUID(), sync = TUSCards.syncEnabled
            var outcome: AskedAgainCard.Outcome?
            let problem = studyApply {
                outcome = try $0.askAgain(AskedAgainCard(course: course, topic: c.string("topic"), question: question, answer: answer,
                                                         source: c.string("source")), id: id, onlyNew: c.onlyNew, on: day, syncEnabled: sync)
            }
            return problem ?? outcome.map { CoachLineResult.done($0.text) }
        case .setStudyGoal:
            guard let m = c.minutes, m == 0 || TUSGoal.choices.contains(m) else { return "Hedef seçeneklerden biri olmalı." }
            UserDefaults.standard.set(m, forKey: TUSGoal.key)
            return nil
        case .setStudyStrategy:
            return studyApply { ws in
                var settings = ws.studyStrategy ?? StudyStrategy(on: day)
                if c.bool("todayOnly") == true {
                    guard ws.studyStrategy?.enabled == true else { throw StudyCoachRefusal("Önce tur + kısa tekrar düzenini açmalısın; günlük değişiklik kalıcı modu açmadı.") }
                    var daily = (settings.daily.flatMap { (try? $0.day.value()) == day ? $0 : nil }) ?? StudyStrategy.Daily(on: day)
                    daily.fillReviewPercent = c.int("fillReviewPercent") ?? daily.fillReviewPercent
                    daily.tourReviewPercent = c.int("tourReviewPercent") ?? daily.tourReviewPercent
                    daily.questionPercent = c.int("questionPercent") ?? daily.questionPercent
                    daily.booksPerDay = c.int("booksPerDay") ?? daily.booksPerDay
                    settings.daily = daily
                } else if let name = c.string("book") {
                    let book = try StudyCoachEdit.book(name, in: ws.journal.catalog)
                    if c.bool("resetBookGaps") == true { settings.bookGaps[book.id] = nil }
                    else {
                        var gaps = settings.bookGaps[book.id] ?? settings.gaps
                        for index in gaps.indices { if let n = c.int("gap" + String(index + 1)) { gaps[index] = n } }
                        settings.bookGaps[book.id] = gaps
                    }
                } else {
                    if let enabled = c.bool("enabled") { settings.enabled = enabled }
                    if let n = c.int("fillReviewPercent") { settings.fillReviewPercent = n }
                    if let n = c.int("tourReviewPercent") { settings.tourReviewPercent = n }
                    if let n = c.int("questionPercent") { settings.questionPercent = n }
                    if let n = c.int("fillRecallEvery") { settings.fillRecallEvery = n }
                    if let n = c.int("fillRecallMinutes") { settings.fillRecallMinutes = n }
                    if let n = c.int("unratedGap") { settings.unratedGap = n }
                    if let n = c.int("targetTours") { settings.targetTours = n }
                    if let n = c.int("expectedBooks") { settings.expectedBooks = n }
                    if let n = c.int("booksPerDay") { settings.booksPerDay = n }
                    for index in settings.gaps.indices { if let n = c.int("gap" + String(index + 1)) { settings.gaps[index] = n } }
                }
                do { try ws.setStudyStrategy(settings) }
                catch { throw StudyCoachRefusal("Geçersiz tekrar ayarı; tur tekrar ve soru yüzdesi toplamı 100'ü aşamaz. Hiçbir şey değişmedi.") }
            }
        case .setExamSettings:
            if let d = c.date {
                guard TUSExam.parse(d) != nil else { return "Tarih anlaşılamadı." }
                UserDefaults.standard.set(d, forKey: TUSExam.key)
            }
            if let exact = c.bool("exact") { UserDefaults.standard.set(exact, forKey: TUSExam.exactKey) }
            if let auto = c.bool("autoReviews") { UserDefaults.standard.set(auto, forKey: TUSReview.autoKey) }
            return nil
        case .archiveDeck:
            guard let deck = c.string("deck"), let on = c.bool("on") else { return "Eksik bilgi." }
            return studyApply { try $0.coachArchiveDeck(deck, on) }
        case .deleteDeck:
            guard let deck = c.string("deck") else { return "Eksik bilgi." }
            return studyApply { _ = try $0.coachDeleteDeck(deck) }
        case .editCard:
            guard let deck = c.string("deck"), let front = c.string("front") else { return "Eksik bilgi." }
            return studyApply { try $0.coachEditCard(deck: deck, front: front, newFront: c.string("newFront"), newBack: c.string("newBack")) }
        case .archiveCard:
            guard let deck = c.string("deck"), let front = c.string("front"), let on = c.bool("on") else { return "Eksik bilgi." }
            return studyApply { try $0.coachArchiveCard(deck: deck, front: front, on) }
        case .deleteCard:
            guard let deck = c.string("deck"), let front = c.string("front") else { return "Eksik bilgi." }
            return studyApply { try $0.coachDeleteCard(deck: deck, front: front) }
        case .addStarterDeck:
            guard let title = c.title else { return "Eksik bilgi." }
            let sync = UserDefaults.standard.bool(forKey: DeviceSync.enabledKey)
            return studyApply { _ = try $0.coachAddStarterDeck(title, syncEnabled: sync) }
        case .setBookKind:
            return studyApply { try $0.coachSetBookKind(book: book, questions: c.string("kind") == "soru") }
        case .addVideo:
            guard let chapter, let minutes = c.minutes else { return "Eksik bilgi." }
            return studyApply { try $0.coachAddVideo(book: book, chapter: chapter, title: c.title, minutes: minutes) }
        case .setChapterVideos:
            guard let chapter, case .array(let items)? = c.json("videos") else { return "Eksik bilgi." }
            let videos: [(title: String?, minutes: Int)] = items.compactMap { item in

                guard case .object(let o) = item, case .number(let n)? = o["minutes"], let m = Int(exactly: n) else { return nil }
                if case .string(let t)? = o["title"] { return (title: t, minutes: m) }
                return (title: nil, minutes: m)
            }
            guard videos.count == items.count else { return "Video listesi anlaşılamadı." }
            return studyApply { _ = try $0.coachSetVideos(book: book, chapter: chapter, videos: videos) }
        case .setWatched:
            guard let minutes = c.minutes else { return "Eksik bilgi." }
            return studyApply { try $0.coachSetWatched(book: book, chapter: chapter, minutes: minutes) }
        case .setRemaining:
            if c.minutes == nil, c.bool("clear") != true { return "Eksik bilgi." }
            return studyApply { try $0.coachSetRemaining(book: book, chapter: chapter, minutes: c.minutes, on: day) }
        case .setBookVideo:
            guard let minutes = c.minutes else { return "Eksik bilgi." }
            return studyApply { try $0.coachSetBookVideo(book: book, minutes: minutes) }
        case .setFilled:
            guard let done = c.bool("done") else { return "Eksik bilgi." }
            return studyApply { try $0.coachSetFilled(book: book, chapter: chapter, done, on: day) }
        case .setFillTarget:
            if c.date == nil, c.bool("clear") != true { return "Eksik bilgi." }
            let target = CoachCommand.day(c.date)
            if c.date != nil, target == nil { return "Tarih anlaşılamadı." }
            return studyApply { try $0.coachSetFillTarget(target, book: c.string("book"), on: day) }
        case .setQuestionCounts:
            guard let chapter else { return "Eksik bilgi." }
            return studyApply { try $0.coachSetQuestionCounts(book: book, chapter: chapter, mustKnow: c.int("mustKnow"),
                                                              mustSolve: c.int("mustSolve")) }
        case .queueBook:

            guard let text = c.text else { return "Kitap paketi boş." }
            guard let link else { return "Kitap gelen kutusu burada yok; TUS sekmesinden elle ekle." }


            return TUSBookQueue.queue(text, workspace: study?.workspace, link: link, groupOf: { TUSCourses.group(of: $0) },
                                      id: CoachOperation.nextID() ?? UUID())
        case .reloadStudy:
            guard let study else { return "TUS burada yeniden okunamıyor." }
            if study.formOpen { return Self.formOpenText }
            study.load()
            return study.loadProblem
        default:
            return "Bu işlem bu sürümde yapılamıyor."
        }
    }


    nonisolated static func reviewTarget(_ c: CoachCommand) -> StudyCoachEdit.ReviewTarget {
        if let f = c.int("firstPage"), let l = c.int("lastPage") { return .pages(f, l) }
        return c.string("topic").map { .topic($0) } ?? .book
    }

    nonisolated static let phases: [String: PilotStudyPhase] = [
        "video": .video, "okuma": .bookFilling, "ilkogrenme": .firstLearning, "aktifhatirlama": .activeRecall,
        "soru": .questions, "yanlisanalizi": .errorAnalysis, "tekrar": .review,
    ]

    nonisolated static let formOpenText = "TUS'ta kaydedilmemiş bir giriş ya da cevabı açık bir kart var; önce onu kaydet ya da vazgeç, sonra yeniden dene."



    private func studyApply(_ change: (inout PilotStudyWorkspace) throws -> Void) -> String? {
        guard let study else { return "TUS burada değiştirilemiyor; TUS sekmesinden elle yap." }

        return study.applyEdit(change)
    }

    static func studyProblem(_ error: Error) -> String {
        switch error {
        case let r as StudyCoachRefusal: return r.message
        case PastReviewAttributionError.operationAlreadyUsed:
            return "Bu işlem kimliği daha önce kullanılmış; bu denemede yeni kayıt yazılmadı. Kayıtlarını kontrol et."
        case PilotStudyOwnerError.staleWorkspace, PilotStudyOwnerError.changedOnDisk:
            return "TUS verisi bu arada değişti; hiçbir şey yazılmadı. Yeniden dene."
        case UnassignedStudyError.alreadyWritten:
            return "Bu işlerden birinin süresi bu arada yazılmış; yeni süre eklenmedi. TUS › Kayıtlar'dan bak."
        case is CardStoreError, is PilotCardError: return TUSCards.problemText(error)
        default: return "TUS'ta kaydedilemedi; hiçbir şey yazılmadı."
        }
    }
}
