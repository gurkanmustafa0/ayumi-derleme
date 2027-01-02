import Foundation
import SharedKernel










public struct StudyCoachRefusal: Error, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

public enum StudyCoachEdit {

    public static func key(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr"))
            .replacingOccurrences(of: "ı", with: "i")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }


    public static func book(_ name: String, in catalog: StudyCatalog) throws -> StudySourceDraft {
        let found = catalog.sources.filter { key($0.title) == key(name) }
        guard found.count == 1, let book = found.first else {
            throw StudyCoachRefusal(found.isEmpty ? "TUS'ta \"\(name)\" adlı kitap yok."
                                                  : "TUS'ta \(found.count) tane \"\(name)\" var; elle seç.")
        }
        return book
    }



    public static func topic(_ name: String, book: StudySourceDraft, in catalog: StudyCatalog,
                             mainOnly: Bool = false) throws -> StudyTopicDraft {
        let found = catalog.topics.filter {
            $0.sourceID == book.id && key($0.title) == key(name) && (!mainOnly || $0.parentID == nil)
        }
        guard found.count == 1, let topic = found.first else {
            if found.isEmpty, mainOnly,
               catalog.topics.contains(where: { $0.sourceID == book.id && key($0.title) == key(name) }) {
                throw StudyCoachRefusal("\"\(name)\" bir alt başlık; doldurma bilgisi ana bölüme yazılır.")
            }
            throw StudyCoachRefusal(found.isEmpty ? "\"\(book.title)\" kitabında \"\(name)\" bölümü yok."
                                                  : "\"\(book.title)\" kitabında \(found.count) tane \"\(name)\" var; elle seç.")
        }
        return topic
    }


    public static func deck(_ name: String, in store: StudyCardStore) throws -> CardDeck {
        let found = store.decks.filter { key($0.title) == key(name) }
        guard found.count == 1, let deck = found.first else {
            throw StudyCoachRefusal(found.isEmpty ? "\"\(name)\" adlı deste yok." : "\(found.count) tane \"\(name)\" destesi var; elle seç.")
        }
        return deck
    }


    public static func card(_ front: String, deck: CardDeck, in store: StudyCardStore) throws -> StudyCard {
        let found = store.cards.filter { $0.deckID == deck.id && key($0.front) == key(front) }
        guard found.count == 1, let card = found.first else {
            throw StudyCoachRefusal(found.isEmpty ? "\"\(deck.title)\" destesinde bu ön yüzle kart yok."
                                                  : "\"\(deck.title)\" destesinde bu ön yüzle \(found.count) kart var; elle seç.")
        }
        return card
    }


    public enum BookStatus: String, Sendable { case main, finished, notFinished }


    public enum ReviewTarget: Equatable, Sendable {
        case book, topic(String), pages(Int, Int)
    }



    public static func openSession(_ projection: PilotStudyProjection) -> StudyTimer? {
        if let id = projection.coordinator.activeSessionID, let t = projection.coordinator.sessions[id] { return t }
        let saved = Set(projection.records.map(\.id))
        let discarded = projection.coordinator.discardedSessionIDs
        return projection.coordinator.sessions.values
            .filter { !saved.contains($0.sessionID) && !discarded.contains($0.sessionID) }
            .sorted { $0.startedAt < $1.startedAt }.last
    }
}

extension PilotStudyWorkspace {
    private func coachBook(_ name: String) throws -> StudySourceDraft {
        try StudyCoachEdit.book(name, in: journal.catalog)
    }

    private func coachChapter(_ book: StudySourceDraft, _ name: String, mainOnly: Bool = true) throws -> StudyTopicDraft {
        try StudyCoachEdit.topic(name, book: book, in: journal.catalog, mainOnly: mainOnly)
    }





    @discardableResult
    public mutating func coachAddBook(title: String, course: String, group: StudyCourseGroup, pages: Int?,
                                      questionBook: Bool, id: UUID = UUID()) throws -> UUID {
        let catalog = journal.catalog
        guard !catalog.sources.contains(where: { StudyCoachEdit.key($0.title) == StudyCoachEdit.key(title) }) else {
            throw StudyCoachRefusal("\"\(title)\" adlı bir kitap zaten var.")
        }

        try addBook(StudySourceDraft(id: id, title: title, course: course, group: group, pageCount: pages),
                    questionBook: questionBook)
        return id
    }


    public mutating func coachAddTopic(book: String, title: String, parent: String?, first: Int?, last: Int?,
                                       id: UUID = UUID()) throws {
        let b = try coachBook(book)
        let catalog = journal.catalog
        let parentID = try parent.map { try coachChapter(b, $0, mainOnly: false).id }
        guard !catalog.topics.contains(where: { $0.sourceID == b.id && $0.parentID == parentID
                && StudyCoachEdit.key($0.title) == StudyCoachEdit.key(title) }) else {
            throw StudyCoachRefusal("\"\(b.title)\" kitabında aynı yerde \"\(title)\" zaten var.")
        }
        do {
            let next = try StudyCatalog(sources: catalog.sources, topics: catalog.topics + [
                StudyTopicDraft(id: id, sourceID: b.id, parentID: parentID, title: title, firstPage: first, lastPage: last)])
            try updateCatalog(next)
        } catch StudyCatalogError.outsideSource {
            throw StudyCoachRefusal("Sayfa aralığı kitabın sayfa sayısını aşıyor.")
        }
    }


    public mutating func coachSetPages(book: String, pages: Int) throws {
        let b = try coachBook(book)
        let catalog = journal.catalog
        let topicMax = catalog.topics.filter { $0.sourceID == b.id }.compactMap(\.lastPage).max() ?? 0
        let recordMax = try journal.projection().records.filter { $0.sourceID.rawValue == b.id }
            .compactMap { $0.pages?.last }.max() ?? 0
        guard pages >= max(topicMax, recordMax) else {
            throw StudyCoachRefusal("Bu kitapta \(max(topicMax, recordMax)). sayfaya kadar kayıt ya da konu var; sayfa sayısı ondan az olamaz.")
        }
        let sources = catalog.sources.map { s in
            s.id == b.id ? StudySourceDraft(id: s.id, title: s.title, course: s.course, group: s.group, pageCount: pages) : s
        }
        try updateCatalog(try StudyCatalog(sources: sources, topics: catalog.topics))
    }


    public mutating func coachSetBookStatus(book: String, _ status: StudyCoachEdit.BookStatus, on day: LocalDay) throws {
        let b = try coachBook(book)
        let plan = bookPlan ?? PilotBookPlan(order: [])
        switch status {
        case .main:
            guard !isQuestionBook(b.id) else { throw StudyCoachRefusal("\"\(b.title)\" soru kitabı; çalışma sırasına girmez.") }
            let shelf = StudyBookShelf.make(try StudyBookFacts.read(self, on: day))
            let done = Set(shelf.books.filter(\.isFinished).map(\.id.rawValue))
            guard !done.contains(b.id) else { throw StudyCoachRefusal("\"\(b.title)\" bitmiş görünüyor; önce bitti işaretini kaldır.") }
            try setBookPlan(plan.makingMain(b.id, done: done))
        case .finished:
            try setBookPlan(plan.marking(b.id, finishedOn: day))
        case .notFinished:
            guard plan.finishedDay(b.id) != nil else { throw StudyCoachRefusal("\"\(b.title)\" bitti diye işaretli değil.") }
            try setBookPlan(plan.unmarking(b.id))
        }
    }



    public mutating func coachSetOrder(_ names: [String], fill: Bool) throws {
        var ids: [UUID] = []
        for n in names {
            let b = try coachBook(n)
            guard !ids.contains(b.id) else { throw StudyCoachRefusal("\"\(b.title)\" sırada iki kez var.") }
            if isQuestionBook(b.id) {
                throw StudyCoachRefusal("\"\(b.title)\" soru kitabı; " + (fill ? "doldurma" : "çalışma") + " sırasına girmez.")
            }
            ids.append(b.id)
        }
        if fill {



            var next = self
            try next.editFill { $0.settingOrder(ids) }
            try next.setStudyOrder(ids + next.studyOrder.filter { !ids.contains($0) })
            self = next
        } else {
            try setStudyOrder(ids)
        }
    }






    public mutating func coachStartTimer(book: String, topic: String?, phase given: PilotStudyPhase?, clock: PilotStudyClock,
                                         day: LocalDay? = nil, session: UUID = UUID()) throws {
        let b = try coachBook(book)
        let t = try topic.map { try coachChapter(b, $0, mainOnly: false) }
        try startTimer(source: b.id, topic: t?.id, phase: given, clock: clock, day: day, session: session)
    }







    public mutating func startTimer(source: UUID, topic: UUID? = nil, phase given: PilotStudyPhase?, clock: PilotStudyClock,
                                    day: LocalDay? = nil, session: UUID = UUID(), fillFirst: Bool = false) throws {
        guard journal.catalog.sources.contains(where: { $0.id == source }),
              topic.map({ t in journal.catalog.topics.contains { $0.id == t && $0.sourceID == source } }) ?? true else {
            throw StudyCoachRefusal("Kitap bulunamadı; TUS'tan seç.")
        }
        let filling = day.flatMap { fillingPhase(for: RecordID(source), on: $0) }
        if fillFirst, let given, let filling, given != filling {
            throw StudyCoachRefusal("Bu kitap önce doldurulacak (video); TUS'tan seç.")
        }
        let phase = given ?? filling ?? .bookFilling
        if StudyCoachEdit.openSession(try journal.projection()) != nil {
            throw StudyCoachRefusal("Açık bir TUS sayacı var; önce onu bitirip kaydet ya da sil.")
        }
        try appendStudy(PilotStudyEvent(operation: UUID(), mutation: .start(session: session, source: source, topic: topic,
                                                                             phase: phase, clock: clock)))
    }


    public mutating func coachControlTimer(pause: Bool, clock: PilotStudyClock) throws {
        guard let timer = StudyCoachEdit.openSession(try journal.projection()) else {
            throw StudyCoachRefusal("Açık bir TUS sayacı yok.")
        }
        switch (pause, timer.status) {
        case (true, .running), (false, .paused): break
        case (true, _): throw StudyCoachRefusal("Sayaç çalışmıyor; duraklatılacak bir şey yok.")
        case (false, _): throw StudyCoachRefusal("Sayaç duraklatılmış değil.")
        }
        try appendStudy(PilotStudyEvent(operation: UUID(), mutation: .control(session: timer.sessionID.rawValue,
                                                                               action: pause ? .pause : .resume, clock: clock)))
    }






    @discardableResult
    public mutating func coachFinishTimer(clock: PilotStudyClock, first: Int? = nil, last: Int? = nil,
                                          correct: Int? = nil, incorrect: Int? = nil, blank: Int? = nil,
                                          planReview: (PilotReviewSubject, PilotNotebookProjection, LocalDay) -> PilotReviewApproval? = { _, _, _ in nil }) throws -> Int {
        guard let open = StudyCoachEdit.openSession(try journal.projection()) else {
            throw StudyCoachRefusal("Açık bir TUS sayacı yok.")
        }
        guard let binding = journal.timerBinding(open.sessionID.rawValue) else {
            throw StudyCoachRefusal("Oturumun kitabı bulunamadı; TUS ekranından kaydet.")
        }
        let pages: PageSpan?
        if UnassignedStudy.isUnassigned(binding.source) {


            guard first == nil, last == nil, correct == nil, incorrect == nil, blank == nil else {
                throw StudyCoachRefusal("Bu oturuma kitap atanmadı; sayfa ya da soru yazmak için önce kitabını seç.")
            }
            pages = nil
        } else {
            guard let book = journal.catalog.sources.first(where: { $0.id == binding.source }) else {
                throw StudyCoachRefusal("Oturumun kitabı bulunamadı; TUS ekranından kaydet.")
            }
            pages = try pageSpan(first, last, book: book)
        }
        let q = try Self.questions(correct, incorrect, blank)

        var next = self
        if open.status != .finished {
            try next.appendStudy(PilotStudyEvent(operation: UUID(), mutation: .control(session: open.sessionID.rawValue,
                                                                                        action: .finish, clock: clock)))
        }
        guard let timer = try next.journal.projection().coordinator.sessions[open.sessionID],
              let snapshot = try? timer.snapshot(at: timer.lastTransitionAt), snapshot.isReadyToRecord else {
            throw StudyCoachRefusal("Sayacın süresi tam ölçülemedi (cihaz yeniden başlamış olabilir); TUS ekranında süreyi onaylayıp kaydet.")
        }
        let records = try next.saveSession(open.sessionID, pages: pages, questions: q,
                                           in: .current, operation: UUID())
        if pages != nil || q != nil, let first = records.first { try next.planReviewAfter(first, planReview) }
        self = next
        return Int((snapshot.confirmedTotalSeconds / 60).rounded())
    }


    private mutating func planReviewAfter(_ record: StudyWorkRecord,
                                          _ planReview: (PilotReviewSubject, PilotNotebookProjection, LocalDay) -> PilotReviewApproval?) throws {
        guard SessionReviewPolicy.plansReview(record) else { return }
        let source = record.sourceID.rawValue
        let subject: PilotReviewSubject = record.pages.map { .pages(source: source, first: $0.first, last: $0.last) }
            ?? record.topicID.map { .topic($0.rawValue) } ?? .source(source)
        let notebook = try notebook()
        guard !notebook.scheduled.contains(where: { $0.subject == subject || (studyStrategy?.enabled == true && overlapsHybridReview(subject, $0.subject)) }),
              let next = planReview(subject, notebook, record.day) else { return }
        try appendNotebook(PilotNotebookEvent(operation: UUID(), mutation: .approve(next)))
    }


    public mutating func coachDiscardTimer(clock: PilotStudyClock) throws {
        guard let open = StudyCoachEdit.openSession(try journal.projection()) else {
            throw StudyCoachRefusal("Açık bir TUS sayacı yok.")
        }
        try appendStudy(PilotStudyEvent(operation: UUID(), mutation: .discard(session: open.sessionID.rawValue, clock: clock)))
    }



    private func pageSpan(_ first: Int?, _ last: Int?, book: StudySourceDraft) throws -> PageSpan? {
        guard let first, let last else { return nil }
        guard let span = try? PageSpan(first: first, last: last) else { throw StudyCoachRefusal("Sayfa aralığı geçersiz.") }
        if let count = book.pageCount, last > count { throw StudyCoachRefusal("\"\(book.title)\" \(count) sayfa; son sayfa en fazla \(count) olabilir.") }
        return span
    }

    private static func questions(_ c: Int?, _ i: Int?, _ b: Int?) throws -> QuestionResult? {
        guard let c, let i, let b else { return nil }
        guard let q = try? QuestionResult(correct: c, incorrect: i, blank: b) else { throw StudyCoachRefusal("Soru sayıları geçersiz.") }
        return q
    }














    public mutating func coachLogStudy(book: String?, topic: String?, day: LocalDay, first: Int?, last: Int?,
                                       correct: Int?, incorrect: Int?, blank: Int?, note: String, exam: Bool,
                                       minutes: Int? = nil, phase: PilotStudyPhase? = nil,
                                       planReview: (PilotReviewSubject, PilotNotebookProjection, LocalDay) -> PilotReviewApproval? = { _, _, _ in nil },
                                       id: UUID = UUID()) throws {


        let named = book.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        if named == nil, exam, correct != nil {

            guard topic == nil, first == nil, last == nil else { throw StudyCoachRefusal("Denemede sayfa ya da konu yok; kitabını da söyle.") }
        } else if named == nil {
            guard minutes != nil else { throw StudyCoachRefusal("Hangi kitap? Kitapsız yalnız süre yazılabilir.") }
            guard topic == nil, first == nil, last == nil, correct == nil, incorrect == nil, blank == nil else {
                throw StudyCoachRefusal("Sayfa, konu ya da soru yazmak için kitabını da söyle.")
            }
        }
        let b = try named.map { try coachBook($0) } ?? UnassignedStudy.draft(exam: exam && correct != nil)
        let t = try topic.map { try coachChapter(b, $0, mainOnly: false) }
        let pages = try pageSpan(first, last, book: b)
        let q = try Self.questions(correct, incorrect, blank)
        var seconds: [StudyPhase: TimeInterval] = [:]
        var text = named != nil && exam && q != nil ? MockExams.markedNote(note) : note
        var recordID = id
        if let minutes {
            guard ChatStudyTime.minutes.contains(minutes) else { throw StudyCoachRefusal("Süre 1 dakika ile 12 saat arasında olmalı.") }

            recordID = ChatStudyTime.chatStudyID(id)
            let projection = try journal.projection()

            if projection.records.contains(where: { $0.id.rawValue == recordID }) { return }
            if StudyCoachEdit.openSession(projection) != nil {
                throw StudyCoachRefusal("Açık bir TUS sayacı var; süresi henüz kaydedilmedi. Önce onu bitirip kaydet ya da sil, sonra söylediğin süreyi yaz.")
            }









            if let twin = projection.records.first(where: {
                $0.day == day
                    && ($0.sourceID.rawValue == b.id || named == nil || UnassignedStudy.isUnassigned($0.sourceID.rawValue))
                    && Int((StudyDayShare.total($0.secondsByPhase) / 60).rounded()) == minutes
                    && ($0.topicID == nil || t == nil || $0.topicID?.rawValue == t?.id)
                    && ($0.pages == nil || pages == nil || $0.pages == pages)
            }) {
                let how = ChatStudyTime.isSaid(twin, in: projection) ? "elle söylenmiş" : "kayıtlı"
                let of = journal.catalog.sources.first { $0.id == twin.sourceID.rawValue }?.title ?? b.title
                throw StudyCoachRefusal("\(day.description) günü \"\(of)\" için \(minutes) dk zaten \(how); aynı çalışma olabilir diye ikinci kez yazmadım. Gerçekten ayrı bir çalışmaysa TUS ekranındaki kayıt formundan elle ekle.")
            }
            let p = phase ?? fillingPhase(for: RecordID(b.id), on: day)
                ?? (named != nil ? .bookFilling : exam ? .questions : UnassignedStudy.phase)
            seconds[p.domain] = TimeInterval(minutes * 60)
            text = ChatStudyTime.markedNote(text)
        } else {
            guard pages != nil || q != nil || !note.isEmpty else { throw StudyCoachRefusal("Kayıtta sayfa, soru ya da not olmalı.") }
        }
        let record = try StudyWorkRecord(id: RecordID(recordID), day: day, sourceID: RecordID(b.id), topicID: t.map { RecordID($0.id) },
                                         pages: pages, secondsByPhase: seconds, questions: q, note: text)
        try appendStudy(PilotStudyEvent(operation: id, mutation: .save(record: PilotStudyRecord(record), fromTimer: false)))
        if named != nil { try planReviewAfter(record, planReview) }
    }










    public mutating func coachEditRecord(book: String, day: LocalDay, first: Int?, last: Int?,
                                         correct: Int?, incorrect: Int?, blank: Int?, note: String?,
                                         minutes: Int? = nil, chatOnly: Bool = false) throws {
        let said = chatOnly || minutes != nil
        if said {
            guard let minutes, first == nil, last == nil, correct == nil, incorrect == nil, blank == nil, note == nil else {
                throw StudyCoachRefusal("Sohbetten yazılan kayıtta yalnız süre düzeltilir; sayfa, soru ve notu TUS ekranında düzelt.")
            }
            guard minutes == 0 || ChatStudyTime.minutes.contains(minutes) else {
                throw StudyCoachRefusal("Süre 1 dakika ile 12 saat arasında olmalı (0: süreyi sil).")
            }
        }
        let b = UnassignedStudy.isName(book) ? try UnassignedStudy.draft() : try coachBook(book)
        let projection = try journal.projection()
        let found = projection.records.filter {
            ($0.sourceID.rawValue == b.id || UnassignedStudy.isUnassigned(b.id) && UnassignedStudy.isUnassigned($0.sourceID.rawValue)) && $0.day == day && (!said || ChatStudyTime.isSaid($0, in: projection))
        }
        guard found.count == 1, let old = found.first else {
            if said {
                throw StudyCoachRefusal(found.isEmpty ? "\(day.description) günü \"\(b.title)\" için sohbetten yazılmış bir süre yok."
                                                      : "\(day.description) günü \"\(b.title)\" için sohbetten yazılmış \(found.count) kayıt var; TUS ekranında elle düzelt.")
            }
            throw StudyCoachRefusal(found.isEmpty ? "\(day.description) günü \"\(b.title)\" kaydı yok."
                                                  : "\(day.description) günü \"\(b.title)\" için \(found.count) kayıt var; TUS ekranında elle düzelt.")
        }
        let pages = try pageSpan(first, last, book: b) ?? old.pages
        let q = try Self.questions(correct, incorrect, blank) ?? old.questions
        let recall = old.recall
        var seconds = old.secondsByPhase
        let text = note ?? old.note
        if let minutes {
            if minutes == 0 {




                seconds = [:]
            } else {
                let phase = old.secondsByPhase.max { $0.value < $1.value }?.key ?? .bookFilling
                seconds = [phase: TimeInterval(minutes * 60)]
            }
        }
        let updated = try StudyWorkRecord(id: old.id, day: old.day, sourceID: old.sourceID, topicID: old.topicID, pages: pages,
                                          secondsByPhase: seconds, questions: q, recall: recall, note: text)
        guard updated != old else { throw StudyCoachRefusal("Kayıt zaten böyle.") }
        try appendStudy(PilotStudyEvent(operation: UUID(), mutation: .replace(expected: PilotStudyRecord(old),
                                                                               updated: PilotStudyRecord(updated))))
    }



    func reviewSubject(_ b: StudySourceDraft, _ target: StudyCoachEdit.ReviewTarget) throws -> PilotReviewSubject {
        switch target {
        case .book: return .source(b.id)
        case .topic(let name): return .topic(try coachChapter(b, name, mainOnly: false).id)
        case let .pages(f, l):
            guard let span = try pageSpan(f, l, book: b) else { throw StudyCoachRefusal("Sayfa aralığı geçersiz.") }
            return .pages(source: b.id, first: span.first, last: span.last)
        }
    }







    public mutating func coachCompleteReview(book: String, target: StudyCoachEdit.ReviewTarget, recall: Int, on day: LocalDay,
                                             onlyDue: Bool = false,
                                             next: (PilotReviewSubject, PilotNotebookProjection, LocalDay) -> PilotReviewApproval?) throws {
        let b = try coachBook(book)
        let subject = try reviewSubject(b, target)
        let current = try notebook()
        if onlyDue, current.completed.contains(where: { $0.approval.subject == subject && $0.evidence.day == PilotStudyDay(day) }) {
            throw StudyCoachRefusal("Bu tekrar bugün zaten tamamlandı; bir sonrakinin günü gelmedi.")
        }
        guard let open = current.scheduled.first(where: { $0.subject == subject }) else {
            throw StudyCoachRefusal("Bunun açık bir tekrarı yok.")
        }
        if onlyDue {
            guard let due = try? open.due.value(), due <= day else {
                throw StudyCoachRefusal("Bu tekrarın günü henüz gelmedi; uzaktan erken tamamlanmaz.")
            }
        }
        let evidence = PilotRecallEvidence(day: PilotStudyDay(day), recall: recall)
        try appendNotebook(PilotNotebookEvent(operation: UUID(), mutation: .complete(expected: open, evidence: evidence)))
        if let n = next(subject, try notebook(), day) {
            try appendNotebook(PilotNotebookEvent(operation: UUID(), mutation: .approve(n)))
        }
    }


    public mutating func coachScheduleReview(book: String, target: StudyCoachEdit.ReviewTarget, due: LocalDay) throws {
        let b = try coachBook(book)
        let subject = try reviewSubject(b, target)
        guard !(try notebook().scheduled.contains { $0.subject == subject }) else {
            throw StudyCoachRefusal("Bunun zaten açık bir tekrarı var.")
        }
        try appendNotebook(PilotNotebookEvent(operation: UUID(), mutation: .approve(
            PilotReviewApproval(id: UUID(), subject: subject, due: PilotStudyDay(due)))))
    }


    public mutating func coachAddWrong(book: String, topic: String?, question: String, answer: String,
                                       reason: PilotWrongReason?, asCard: Bool, on day: LocalDay,
                                       ids: WrongQuestionIDs = WrongQuestionIDs()) throws {
        let b = try coachBook(book)
        let t = try topic.map { try coachChapter(b, $0, mainOnly: false) }
        if asCard, question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw StudyCoachRefusal("Kart için soru metni gerekli.")
        }
        try addWrongQuestion(WrongQuestionDraft(sourceID: b.id, topicID: t?.id, day: PilotStudyDay(day), question: question,
                                                answer: answer, reason: reason, asCard: asCard), ids: ids)
    }



    public mutating func coachArchiveDeck(_ name: String, _ archived: Bool) throws {
        let deck = try StudyCoachEdit.deck(name, in: cardStore)
        guard deck.isArchived != archived else { throw StudyCoachRefusal(archived ? "Deste zaten arşivde." : "Deste arşivde değil.") }
        try setDeckArchived(deck.id, archived)
    }


    @discardableResult
    public mutating func coachDeleteDeck(_ name: String) throws -> Int {
        let deck = try StudyCoachEdit.deck(name, in: cardStore)
        let count = cardStore.cards.filter { $0.deckID == deck.id }.count
        try deleteDeck(deck.id)
        return count
    }

    public mutating func coachEditCard(deck: String, front: String, newFront: String?, newBack: String?) throws {
        let d = try StudyCoachEdit.deck(deck, in: cardStore)
        let card = try StudyCoachEdit.card(front, deck: d, in: cardStore)
        try editCard(card.id, expectedRevision: card.revision, front: newFront ?? card.front, back: newBack ?? card.back)
    }

    public mutating func coachArchiveCard(deck: String, front: String, _ archived: Bool) throws {
        let d = try StudyCoachEdit.deck(deck, in: cardStore)
        let card = try StudyCoachEdit.card(front, deck: d, in: cardStore)
        try setCardArchived(card.id, archived)
    }

    public mutating func coachDeleteCard(deck: String, front: String) throws {
        let d = try StudyCoachEdit.deck(deck, in: cardStore)
        let card = try StudyCoachEdit.card(front, deck: d, in: cardStore)
        try deleteCard(card.id)
    }


    @discardableResult
    public mutating func coachAddStarterDeck(_ title: String, syncEnabled: Bool) throws -> Int {
        guard let starter = StarterCardDecks.all.first(where: { StudyCoachEdit.key($0.title) == StudyCoachEdit.key(title) }) else {
            throw StudyCoachRefusal("\"\(title)\" adlı hazır deste yok; hazır desteler: "
                                    + StarterCardDecks.all.map(\.title).joined(separator: ", ") + ".")
        }
        struct Head: Decodable { let deckId: String }
        if let ext = (try? JSONDecoder().decode(Head.self, from: starter.data))?.deckId,
           cardStore.decks.contains(where: { $0.externalID == ext }) {
            throw StudyCoachRefusal("\"\(starter.title)\" destesi zaten Kartlar'da.")
        }
        let preview: StudyCardImport.Preview
        do {
            preview = try previewCardImport(starter.data, format: .json, title: starter.title)
        } catch StudyCardImport.Failure.deletedDeck(_) {

            preview = try previewCardImport(starter.data, format: .json, title: starter.title, allowDeletedDeck: true)
        }
        _ = try importCards(preview, syncEnabled: syncEnabled)
        return preview.newCards.count
    }



    public mutating func coachSetBookKind(book: String, questions: Bool) throws {
        let b = try coachBook(book)
        try setBookKind(b.id, questions: questions)
    }


    public mutating func coachAddVideo(book: String, chapter: String, title: String?, minutes: Int) throws {
        let b = try coachBook(book)
        let c = try coachChapter(b, chapter)
        guard (fillStage?.topic(c.id)?.videos.count ?? 0) < PilotFillStage.videosPerTopic else {
            throw StudyCoachRefusal("Bir bölümde en çok \(PilotFillStage.videosPerTopic) video olur.")
        }
        try editFill { $0.updatingTopic(c.id) { $0.replaceVideos($0.videos + [.init(title: title, minutes: minutes)]) } }
    }



    @discardableResult
    public mutating func coachSetVideos(book: String, chapter: String,
                                        videos: [(title: String?, minutes: Int)]) throws -> [PilotFillStage.Video] {
        let b = try coachBook(book)
        let c = try coachChapter(b, chapter)
        let old = fillStage?.topic(c.id)?.videos ?? []
        let new = Self.sameVideos(old, in: videos.map { .init(title: $0.title, minutes: $0.minutes) })
        try editFill { $0.updatingTopic(c.id) { $0.replaceVideos(new) } }
        return old
    }





    static func sameVideos(_ old: [PilotFillStage.Video], in written: [PilotFillStage.Video]) -> [PilotFillStage.Video] {
        var result = written
        var left = old
        var open = Set(written.indices)
        func keep(_ i: Int, as j: Int) {
            let v = left.remove(at: j)
            result[i] = .init(id: v.id, title: written[i].title, minutes: written[i].minutes, watched: v.watched)
            open.remove(i)
        }
        func same(_ a: PilotFillStage.Video, _ b: PilotFillStage.Video) -> Bool { a.title == b.title && a.minutes == b.minutes }


        func rank(_ v: PilotFillStage.Video) -> (Int, Int, Int, Int) {
            v.watched.map { ($0.day.year, $0.day.month, $0.day.day, $0.seen) } ?? (0, 0, 0, 0)
        }
        for i in written.indices {
            if let j = left.indices.filter({ same(left[$0], written[i]) }).min(by: { rank(left[$0]) < rank(left[$1]) }) { keep(i, as: j) }
        }
        for i in written.indices where open.contains(i) && written[i].title != nil {
            let title = written[i].title
            if open.filter({ written[$0].title == title }).count == 1, left.filter({ $0.title == title }).count == 1,
               let j = left.firstIndex(where: { $0.title == title }), left[j].isAlone(in: old) { keep(i, as: j) }
        }
        return result
    }


    public mutating func coachSetWatched(book: String, chapter: String?, minutes: Int) throws {
        let b = try coachBook(book)
        let value = minutes > 0 ? minutes : nil
        if let chapter {
            let c = try coachChapter(b, chapter)
            try editFill { $0.updatingTopic(c.id) { $0.watchedBefore = value } }
        } else {
            try editFill { $0.updatingBook(b.id) { $0.watchedBefore = value } }
        }
    }


    public mutating func coachSetRemaining(book: String, chapter: String?, minutes: Int?, on day: LocalDay) throws {
        let b = try coachBook(book)
        let c = try chapter.map { try coachChapter(b, $0) }
        try setRemaining(minutes, source: b.id, chapter: c?.id, on: day)
    }


    public mutating func coachSetBookVideo(book: String, minutes: Int) throws {
        let b = try coachBook(book)
        try editFill { $0.updatingBook(b.id) { $0.videoMinutes = minutes > 0 ? minutes : nil } }
    }


    public mutating func coachSetFilled(book: String, chapter: String?, _ filled: Bool, on day: LocalDay) throws {
        let b = try coachBook(book)
        if let chapter {
            let c = try coachChapter(b, chapter)
            guard (fillStage?.topic(c.id)?.filled != nil) != filled else {
                throw StudyCoachRefusal(filled ? "\"\(c.title)\" zaten dolduruldu işaretli." : "\"\(c.title)\" dolduruldu işaretli değil.")
            }
            try setChapterFilled(filled, chapter: c.id, beforeApp: true, on: day)
        } else {
            guard (fillStage?.book(b.id)?.filled != nil) != filled else {
                throw StudyCoachRefusal(filled ? "\"\(b.title)\" zaten dolduruldu işaretli." : "\"\(b.title)\" kitabın tamamı dolduruldu işaretli değil.")
            }
            try setBookFilled(filled, source: b.id, beforeApp: true, on: day)
        }
    }






    public mutating func coachSetFillTarget(_ day: LocalDay?, book: String? = nil, on today: LocalDay) throws {
        let id = try coachFillTargetBook(book, on: today)
        let set = fillStage?.book(id)
        guard set?.target != day.map(PilotStudyDay.init) || day == nil && set?.dailyMinutes != nil else {
            throw StudyCoachRefusal(day == nil ? "Bu kitabın hedef günü yok." : "Bu kitabın hedef günü zaten o gün.")
        }
        try setBookTarget(day, source: id)
    }

    private func coachFillTargetBook(_ book: String?, on today: LocalDay) throws -> UUID {
        if let book, !book.isEmpty {
            let b = try coachBook(book)
            guard !isQuestionBook(b.id) else { throw StudyCoachRefusal("\"\(b.title)\" soru kitabı; hedef günü konu kitabına verilir.") }
            return b.id
        }
        guard let now = try fillProgress(on: today).current else {
            throw StudyCoachRefusal("Doldurulan bir kitap yok; hedef günü kitabın sayfasından verilir.")
        }
        return now.rawValue
    }



    public func coachFillTargetStamp(book: String?, on today: LocalDay) -> String? {
        guard let id = try? coachFillTargetBook(book, on: today) else { return nil }
        let t = fillStage?.book(id)?.target
        return "fillTarget|\(id.uuidString)|" + (t.map { "\($0.year)-\($0.month)-\($0.day)" } ?? fillStage?.book(id)?.dailyMinutes.map { "\($0)dk" } ?? "-")
    }



    public mutating func coachSetQuestionCounts(book: String, chapter: String, mustKnow: Int?, mustSolve: Int?) throws {
        let b = try coachBook(book)
        let c = try coachChapter(b, chapter)
        guard fillStage?.kind(b.id) == .questions else {
            throw StudyCoachRefusal("\"\(b.title)\" soru kitabı değil; önce türünü soru kitabı yap.")
        }
        var catalog = journal.catalog
        var stage = fillStage ?? PilotFillStage()
        for (part, value) in [(PilotFillStage.Part.mustKnow, mustKnow), (.mustSolve, mustSolve)] {
            guard let value else { continue }
            let kids = catalog.children(sourceID: b.id, parentID: c.id)
            let id: UUID
            if let found = kids.first(where: { stage.topic($0.id)?.part == part }) ?? kids.first(where: { $0.title == part.title }) {
                id = found.id
            } else {
                id = UUID()
                catalog = try StudyCatalog(sources: catalog.sources, topics: catalog.topics + [
                    StudyTopicDraft(id: id, sourceID: b.id, parentID: c.id, title: part.title)])
            }
            stage = stage.updatingTopic(id) { $0.part = part; $0.questions = value }
        }
        try updateCatalog(catalog, fillStage: stage)
    }
}






public enum StudyCoachLines {
    public static let bookLimit = 30
    public static let chapterNames = 6

    private static func short(_ m: Int) -> String { StudyBookDelivery.short(m) }

    public static func lines(_ workspace: PilotStudyWorkspace, on day: LocalDay, plan: StudyDayPlan?,
                             studiedToday: Int?, goalMinutes: Int) -> [String] {
        lines(workspace, on: day, plan: plan, studied: studiedToday.map { .exact(minutes: $0) } ?? .unknown,
              goalMinutes: goalMinutes)
    }



    public static func lines(_ workspace: PilotStudyWorkspace, on day: LocalDay, plan: StudyDayPlan?,
                             studied: StudyTimeToday, goalMinutes: Int) -> [String] {
        guard let facts = try? StudyBookFacts.read(workspace, on: day) else { return ["TUS kayıtları doğrulanamadı."] }
        let catalog = facts.catalog
        func title(_ id: RecordID?) -> String {
            guard let id else { return "" }
            return catalog.sources.first { $0.id == id.rawValue }?.title ?? catalog.topics.first { $0.id == id.rawValue }?.title ?? "?"
        }
        var out: [String] = []
        if let projection = try? workspace.journal.projection(), let open = StudyCoachEdit.openSession(projection) {
            let state: String
            switch open.status {
            case .running: state = "çalışıyor"
            case .paused: state = "duraklatıldı"
            case .finished: state = "bitti, kaydedilmedi"
            }
            var book = ""
            if let b = workspace.journal.timerBinding(open.sessionID.rawValue) {
                book = UnassignedStudy.isUnassigned(b.source) ? "kitap atanmadı"
                    : title(RecordID(b.source)) + (b.topic.map { " · " + title(RecordID($0)) } ?? "")
            }
            out.append("Sayaç: \(book) · \(phaseName(PilotStudyPhase(open.phase))) · \(state)")
        }
        var head = "Bugün TUS: " + (studied.text { short($0) } ?? "süre doğrulanamadı")
        if goalMinutes > 0 { head += " / hedef " + short(goalMinutes) }
        if studied.isLowerBound {
            head += " (bazı kayıtların süresi yok: bu yalnız alt sınır; hedefe kalan süre bilinmiyor)"
        }
        out.append(head)
        if let strategy = facts.strategy {
            out.append(strategy.summary)
            if let base = workspace.studyStrategy, let daily = base.daily, (try? daily.day.value()) == day {
                out.append("Bugünkü geçici ayar etkin; yarından itibaren kalıcı paylar: doldurma %\(base.fillReviewPercent), tur %\(base.tourReviewPercent), soru %\(base.questionPercent), kitap \(base.booksPerDay).")
            }
            for (id, gaps) in strategy.bookGaps.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
                if let book = catalog.sources.first(where: { $0.id == id }) {
                    out.append("Özel tekrar aralığı: " + book.title + " · " + gaps.map(String.init).joined(separator: "/") + " gün")
                }
            }
        }

        let fill = StudyFillProgress.make(facts)
        let shelf = StudyBookShelf.make(facts)
        if facts.strategy != nil, fill.fillingActive {
            let count = fill.filledBooks
            out.append("Doldurma kapsamı: \(count.done)/\(count.total) konu kitabı doldu; henüz eklenmeyen kitaplar tamamlanmış sayılmaz.")
        }
        if let tour = StudyTourProgress.make(facts, shelf: shelf, fill: fill) {
            out.append(tour.line)
            if let next = tour.books.first(where: { !$0.finished }) {
                out.append("Turda sıradaki: " + title(next.id) + " · \(next.covered)/\(next.total) sayfa")
            }
        }


        let evidence = StudyCoachEstimateEvidence.make(facts: facts, shelf: shelf, fill: fill)





        var fillLine: String?
        var books: [(rank: Int, line: String)] = []
        if fill.isTracked {
            var parts: [String] = []


            let now = fill.current.flatMap(fill.book)
            if let now, let title = catalog.sources.first(where: { $0.id == now.id.rawValue })?.title {
                parts.append("şimdiki kitap \(title)" + (now.left.map { ", kalan " + short($0) } ?? ", kalan süresi bilinmiyor"))
            }
            if let count = fill.videoCountPlan {
                parts.append("bugünkü kaydedilen adet \(count.recordedToday)/\(count.goal); dakika bütçesinden ayrı")
            }
            if let n = fill.perDayVideoCountForTarget { parts.append("tarihe günde \(n) video gerekiyor") }
            let hours = now.flatMap { fill.bookTargets[$0.id] }.flatMap { $0.byHours ? $0 : nil }
            if let hours, let per = hours.perDay {
                parts.append("hedefi günde \(short(per))" + (hours.day.map { " (kendisi seçti; bu tempoyla \($0.description))" } ?? " (kendisi seçti)"))
            }
            if hours == nil, let t = fill.target {
                parts.append(fill.targetPassed ? "hedef \(t.description) geçti" : "hedef \(t.description)")

                if let per = fill.perDayForTarget {
                    parts.append("günde \(short(per)) gerekiyor (kalan süre ÷ kalan gün, her gün yenilenir)")
                }
            }
            if fill.perDayForTarget != nil, let now, let y = try? day.adding(days: -1) {
                let m = facts.records.filter { $0.day == y && $0.sourceID == now.id }
                    .reduce(0.0) { $0 + StudyFillProgress.videoMinutes($1) }
                parts.append("bu kitapta dün " + (m >= 1 ? short(Int(m)) : "video kaydı yok"))
            }
            if let f = now?.finish { parts.append("bu hızla \(f.description)") }
            if fill.todayMinutes > 0 { parts.append("bugün \(short(fill.todayMinutes)) video") }
            parts += evidence.fillParts
            fillLine = "Doldurma: " + (parts.isEmpty ? "başladı" : parts.joined(separator: ", "))
        }



        for source in catalog.sources {
            let id = RecordID(source.id)
            var parts: [String] = []
            var rank = 2
            if let s = shelf.books.first(where: { $0.id == id }) {
                if s.role == .main { rank = 0 }
                switch s.role {
                case .main: parts.append("ana kitap")
                case .finished: parts.append("ilk tur bitti")
                default: break
                }
                if let p = s.percent { parts.append("okuma %\(p)") }
            }
            if let b = fill.book(id) {
                if b.kind == .questions {
                    let shown = b.parts.filter { $0.questions != nil || $0.solved > 0 }.prefix(chapterNames * 2)
                    let counts: [String] = shown.map { p in
                        let label: String = p.part == .mustKnow ? "BO" : "ÇO"
                        let total: String = p.questions.map { "/\($0)" } ?? ""
                        return "\(title(p.chapter)) \(label) \(p.solved)\(total)"
                    }
                    parts.append("soru kitabı" + (counts.isEmpty ? ", soru sayısı yok" : ": " + counts.joined(separator: ", ")))
                } else if b.isDone {
                    parts.append("dolduruldu")
                } else if fill.isTracked && (b.byChapter || b.watched > 0 || b.left != nil || b.videoMinutes != nil || b.videoCount != nil || b.watchedVideoCount != nil) {
                    rank = min(rank, 1)
                    var f: [String] = []
                    if !b.chapters.isEmpty { f.append("\(b.filledChapters)/\(b.chapters.count) bölüm dolu") }
                    if let left = b.left { f.append("kalan " + (b.leftIsApproximate ? "~" : "") + short(left)) }
                    if let v = b.videoMinutes { f.append("video " + short(v)) }
                    if b.watched > 0 { f.append("izlendi " + short(b.watched)) }
                    if let n = b.videoCount { f.append("toplam \(n) video") }
                    if let n = b.watchedVideoCount { f.append("\(n) video izlendi") }
                    if let n = b.videoCountRemaining { f.append("\(n) video kaldı") }
                    if let e = b.finish { f.append("bu hızla \(e.description)") }

                    if b.id != fill.current, let t = fill.bookTargets[b.id] {
                        let per = t.perDay.map { "günde \(short($0))" }
                        if t.byHours { f.append("hedefi " + (per ?? "doldu")) }
                        else if let d = t.day { f.append(d < day ? "hedef \(d.description) geçti" : "hedef \(d.description)" + (per.map { ", " + $0 } ?? "")) }
                    }
                    let open = b.chapters.filter { $0.filled == nil }.prefix(chapterNames).map { c in
                        c.title + (c.left.map { " " + short($0) } ?? "")
                    }
                    if !open.isEmpty { f.append("doldurulacak: " + open.joined(separator: ", ")) }
                    parts.append("doldurma " + f.joined(separator: ", "))
                }
            }
            parts += evidence.bookParts[id] ?? []
            books.append((rank, source.title + (parts.isEmpty ? "" : ": " + parts.joined(separator: "; "))))
        }

        if let plan {
            let items = plan.items.prefix(8).map { item -> String in
                var t = kindName(item.kind) + ", " + short(item.minutes)
                let what = [item.source, item.topic].compactMap { $0 }.map { title($0) }
                if !what.isEmpty { t += " — " + what.joined(separator: " · ") }
                if let p = item.pages { t += " s. \(p.first)–\(p.last)" }
                return t
            }
            out.append("Bugünün TUS planı: " + (items.isEmpty ? (plan.needsQuestionCounts ? "soru sayıları girilmeli" : "boş")
                                                              : items.joined(separator: "; ")))
        }
        let late = facts.queue.overdue.count, due = facts.queue.today.count
        let week = try? day.adding(days: 7)
        let soon = facts.queue.upcoming.filter { entry in week.map { entry.dueDay <= $0 } ?? false }


        let counts = "\(late) gecikmiş, \(due) bugün, 7 gün içinde \(soon.count)"
        var reviews = "Tekrarlar: " + counts
        if fill.fillingActive || plan?.fillingActive == true {
            let held = plan?.heldReviews ?? (facts.queue.overdue + facts.queue.today).filter { e in
                StudyDayPlan.isHeldWhileFilling(e, facts: facts, progress: fill)
            }.count
            reviews = (facts.strategy == nil ? "Tekrarlar bekliyor: doldurma sürüyor" : "Doldurma öncelikli, kısa bakım açık") + " (\(held) tekrar tutuluyor); " + counts
        }
        let names = (facts.queue.overdue + facts.queue.today + soon).prefix(5).map { e -> String in
            let name: String
            switch e.subject {
            case .source(let s): name = title(s)
            case .topic(let t): name = title(t)
            case .wrongQuestion: name = "yanlış soru"
            case let .pages(s, span): name = title(s) + " s. \(span.first)–\(span.last)"
            }
            return name + " (\(e.dueDay.description))"
        }
        if !names.isEmpty { reviews += ": " + names.joined(separator: ", ") }
        out.append(reviews)
        if let fillLine { out.append(fillLine) }

        let ranked = (0...2).flatMap { rank in books.filter { $0.rank == rank }.map(\.line) }
        out += ranked.prefix(bookLimit)
        if ranked.count > bookLimit { out.append("(\(ranked.count - bookLimit) kitap daha)") }
        return out
    }

    public static func phaseName(_ phase: PilotStudyPhase) -> String {
        switch phase {
        case .bookFilling: return "Yeni sayfa (okuma)"
        case .video: return "Video / Doldurma"
        case .firstLearning: return "İlk öğrenme / okuma"
        case .activeRecall: return "Aktif hatırlama"
        case .questions: return "Soru çözme"
        case .errorAnalysis: return "Yanlış analizi"
        case .review: return "Tekrar"
        }
    }

    static func kindName(_ kind: StudyDayPlan.Kind) -> String {
        switch kind {
        case .review(let n, let late): return "Tekrar \(n)" + (late > 0 ? " (\(late) gün gecikmiş)" : "")
        case .newPages: return "Yeni sayfa"
        case .tour(let number): return "\(number). tur okuma"
        case .maintenance: return "Kısa aktif hatırlama"
        case .wrongQuestions(let count, _): return "Yanlış sorular (\(count))"
        case .video: return "Video / Doldurma"
        case let .questions(part, count): return part.title + " \(count) soru"
        }
    }
}
