import Foundation
import SharedKernel





public struct AskedAgainCard: Equatable, Sendable {
    public let course: String
    public let topic: String?
    public let question: String
    public let answer: String
    public let source: String?

    public init(course: String, topic: String? = nil, question: String, answer: String, source: String? = nil) {
        self.course = course; self.topic = topic; self.question = question; self.answer = answer; self.source = source
    }

    public enum Outcome: Equatable, Sendable {
        case added(deck: String)


        case already(deck: String, differs: Bool, next: String?)

        case back(deck: String)


        public var text: String {
            switch self {
            case let .added(deck): "\"\(deck)\" destesine eklendi; tekrar sırasına girdi."
            case let .already(deck, differs, next):
                "bu soru \"\(deck)\" destesinde zaten vardı; ikinci kez eklenmedi."
                    + (differs ? " Cevabı farklı ama değiştirilmedi." : "") + (next.map { " Sıradaki tekrarı: \($0)." } ?? "")
            case let .back(deck): "bu soru \"\(deck)\" destesinde arşivdeydi; yeniden sorulacak."
            }
        }
    }



    var back: String {
        let foot = [topic.map { "Konu: \($0)" }, source.map { "Kaynak: \($0)" }].compactMap { $0 }
        return foot.isEmpty ? answer : answer + "\n\n" + foot.joined(separator: "\n")
    }

    private static let mark = "tekrar-sor-"
    static func externalID(_ id: UUID) -> String { mark + id.uuidString }
    static func isMine(_ card: StudyCard) -> Bool { card.externalID?.hasPrefix(mark) == true }


    static func answerKey(_ back: String) -> String {
        let cut = ["\n\nKonu: ", "\n\nKaynak: "].compactMap { back.range(of: $0, options: .backwards)?.lowerBound }.min()
        return key(cut.map { String(back[..<$0]) } ?? back)
    }


    static func isLesson(_ deck: CardDeck, in catalog: StudyCatalog) -> Bool {
        let name = StudyCoachEdit.key(deck.title)
        return deck.sourceID != nil || catalog.sources.contains { StudyCoachEdit.key($0.title) == name || StudyCoachEdit.key($0.course) == name }
    }


    static func apart(_ a: String, _ b: String) -> Bool {
        func words(_ s: String) -> Set<Substring> { Set(s.split { !$0.isLetter && !$0.isNumber }) }
        let x = words(a), y = words(b)
        return !x.isSubset(of: y) && !y.isSubset(of: x)
    }


    static func topicKey(_ card: StudyCard, in catalog: StudyCatalog) -> String? {
        if let at = card.back.range(of: "\n\nKonu: ", options: .backwards) { return key(String(card.back[at.upperBound...].prefix { !$0.isNewline })) }
        return card.topicID.flatMap { id in catalog.topics.first { $0.id == id } }.map { key($0.title) }
    }


    static func isDeck(_ deck: CardDeck, of course: String, in catalog: StudyCatalog) -> Bool {
        let name = StudyCoachEdit.key(course), book = deck.sourceID.flatMap { id in catalog.sources.first { $0.id == id } }
        return [name, StudyCoachEdit.key(course + " · genel")].contains(StudyCoachEdit.key(deck.title)) || book.map { StudyCoachEdit.key($0.title) == name || StudyCoachEdit.key($0.course) == name } == true
    }


    static func key(_ text: String) -> String {
        StudyCoachEdit.key(text).split(whereSeparator: { $0.isWhitespace || "?.!:…".contains($0) }).joined(separator: " ")
    }
}






public struct NoteCard: Codable, Equatable, Sendable {
    public let note: UUID
    public let card: UUID
    public var own: Bool
    enum CodingKeys: String, CodingKey { case note = "n", card = "c", own = "o" }
}

extension PilotStudyWorkspace {



    @discardableResult



    public mutating func askAgain(_ card: AskedAgainCard, id: UUID, onlyNew: Bool = false, on day: LocalDay? = nil, syncEnabled: Bool = true) throws -> AskedAgainCard.Outcome {
        try placeAsked(card, id: id, note: nil, onlyNew: onlyNew, on: day, syncEnabled: syncEnabled).0
    }






    @discardableResult
    public mutating func askAgain(_ card: AskedAgainCard, ofNote note: UUID, on day: LocalDay? = nil, syncEnabled: Bool = true) throws -> AskedAgainCard.Outcome {
        var next = self
        let (outcome, id) = try next.placeAsked(card, id: note, note: note, onlyNew: false, on: day, syncEnabled: syncEnabled)
        var own = true
        if case let .already(_, differs, _) = outcome {
            if differs { return outcome }
            own = false
        }
        let links = next.noteCards ?? []
        if id == note {

            let kept = links.filter { $0.note != note || $0.card != id }.map { $0.card == id ? NoteCard(note: $0.note, card: id, own: false) : $0 }
                + [NoteCard(note: note, card: note, own: true)]
            if kept != links { try next.setNoteCards(kept) }
        } else {
            if let i = links.firstIndex(where: { $0.note == note && $0.card == id }) {
                if own, !links[i].own { var all = links; all[i].own = true; try next.setNoteCards(all) }
            } else { try next.setNoteCards(links + [NoteCard(note: note, card: id, own: own)]) }
        }
        self = next
        return outcome
    }


    public func liveCards(ofNote note: UUID) -> [StudyCard] {
        let links = (noteCards ?? []).filter { $0.note == note }
        var ids = Set(links.map(\.card)).union([note])
        if links.contains(where: { $0.card == note && !$0.own }) { ids.remove(note) }
        let open = Set(cardStore.decks.filter { !$0.isArchived }.map(\.id))
        return cardStore.cards.filter { ids.contains($0.id) && $0.status == .active && open.contains($0.deckID) }
    }



    public struct NoteTrace: Equatable, Sendable {
        let cards: StudyCardStore
        let links: [NoteCard]
    }
    public var noteTrace: NoteTrace { .init(cards: cardStore, links: noteCards ?? []) }



    public var notesWithCards: Set<UUID> {
        let open = Set(cardStore.decks.filter { !$0.isArchived }.map(\.id))
        let live = Set(cardStore.cards.filter { $0.status == .active && open.contains($0.deckID) }.map(\.id))
        let links = noteCards ?? [], free = Set(links.filter { $0.note == $0.card && !$0.own }.map(\.note))
        return live.subtracting(free).union(links.filter { live.contains($0.card) && $0.note != $0.card }.map(\.note))
    }



    public func noteMadeCard(_ note: UUID) -> Bool {
        liveCards(ofNote: note).contains { owns(note, $0.id) }
    }



    private func owns(_ note: UUID, _ card: UUID) -> Bool {
        let links = noteCards ?? []
        return (card == note || links.contains { $0.note == note && $0.card == card && $0.own }) && !links.contains { $0.card == card && $0.note != note && ($0.note != card || $0.own) }
    }




    public mutating func retireCards(ofNote note: UUID) throws {
        var next = self
        for c in liveCards(ofNote: note) {


            if owns(note, c.id) { try next.setCardArchived(c.id, true) }
            let links = (next.noteCards ?? []).filter { $0.note != note || $0.card != c.id }
            try next.setNoteCards(c.id == note ? links + [NoteCard(note: note, card: note, own: false)] : links)
        }
        self = next
    }

    private mutating func placeAsked(_ card: AskedAgainCard, id asked: UUID, note: UUID?, onlyNew: Bool, on day: LocalDay?, syncEnabled: Bool) throws -> (AskedAgainCard.Outcome, UUID) {
        let store = cardStore
        func deck(_ c: StudyCard) -> CardDeck? { store.decks.first { $0.id == c.deckID } }
        let key = AskedAgainCard.key(card.question), typed = note != nil

        let id = typed && store.allIdentities.contains(asked) ? UUID() : asked

        let own = note.map { liveCards(ofNote: $0) } ?? store.cards.filter { $0.id == asked }
        let mine = own.first { AskedAgainCard.key($0.front) == key && AskedAgainCard.answerKey($0.back) == AskedAgainCard.key(card.answer) } ?? own.first
        let same = mine ?? {



            let topic = card.topic.map(AskedAgainCard.key)
            let all = store.cards.filter { c in
                guard AskedAgainCard.key(c.front) == key else { return false }
                let its = AskedAgainCard.topicKey(c, in: journal.catalog)
                if let topic, let its, AskedAgainCard.apart(topic, its) { return false }



                let same = AskedAgainCard.answerKey(c.back) == AskedAgainCard.key(card.answer)
                guard let home = deck(c) else { return false }
                if typed && !same || onlyNew, c.status == .archived || home.isArchived { return false }
                if AskedAgainCard.isDeck(home, of: card.course, in: journal.catalog) { return same || topic == its }
                return same && !AskedAgainCard.isMine(c) && !AskedAgainCard.isLesson(home, in: journal.catalog)
            }
            return all.first { $0.status == .active && deck($0)?.isArchived == false } ?? all.first
        }()
        if let same, let home = deck(same) {
            guard same.status == .active && !home.isArchived || onlyNew else {


                var next = store, title = home.title
                if home.isArchived {
                    let target: CardDeck, place = askedPlace(card)


                    let own = same.topicID.flatMap { id in journal.catalog.topics.first { $0.id == id }?.sourceID }
                    let source = own ?? (AskedAgainCard.isDeck(home, of: card.course, in: journal.catalog) ? home.sourceID : nil) ?? place.source
                    if let open = askedDeck(card.course, source: source, strict: true, many: place.many) { target = open }
                    else {
                        target = CardDeck(id: UUID(), sourceID: source, title: askedDeckTitle(card.course, source: source))
                        next = try next.adding(target, in: journal.catalog)
                    }
                    title = target.title

                    let topic = same.topicID.flatMap { id in journal.catalog.topics.first { $0.id == id } }.flatMap { $0.sourceID == target.sourceID ? $0.id : nil }
                        ?? place.topic.flatMap { $0.sourceID == target.sourceID ? $0.id : nil }
                    let moved = StudyCard(id: same.id, deckID: target.id, topicID: topic, externalID: AskedAgainCard.externalID(same.id), front: same.front, back: same.back,
                                              revision: same.revision, status: .active)
                    next = try StudyCardStore(decks: next.decks, cards: next.cards.filter { $0.id != same.id } + [moved],
                                              deletedDecks: next.deletedDecks, deletedCards: next.deletedCards)
                    var candidate = self
                    try candidate.replaceCards(next, reviews: cardReviewEvents)
                    self = candidate
                } else { try setCardArchived(same.id, false) }
                return (.back(deck: title), same.id)
            }
            let was = AskedAgainCard.answerKey(same.back), now = AskedAgainCard.key(card.answer)
            var due: LocalDay?
            if let day, let state = try? cardSchedule(on: day).states[same.id] {
                switch state {
                case .due, .new: due = day
                case .notDue(let next): due = next
                }
            }

            let moved = own.contains(same) && !AskedAgainCard.isDeck(home, of: card.course, in: journal.catalog)
                && (AskedAgainCard.isMine(same) || AskedAgainCard.isLesson(home, in: journal.catalog))
            let other = was != now || (typed && (AskedAgainCard.key(same.front) != key || moved))
            return (.already(deck: home.title, differs: other, next: due.map { $0 == day ? "bugün" : $0.description }), same.id)
        }
        let catalog = journal.catalog
        let place = askedPlace(card)
        var next = store, home = askedDeck(card.course, source: place.source, strict: place.topic != nil, many: place.many)
        if home == nil {
            let made = CardDeck(id: UUID(), sourceID: place.source, title: askedDeckTitle(card.course, source: place.source))
            next = try next.adding(made, in: catalog)
            home = made
        }
        guard let home else { throw StudyCoachRefusal("Deste açılamadı.") }
        let topic = place.topic.flatMap { $0.sourceID == home.sourceID ? $0.id : nil }
        next = try next.adding(StudyCard(id: id, deckID: home.id, topicID: topic, externalID: AskedAgainCard.externalID(id), front: card.question, back: card.back), in: catalog)
        var candidate = self
        try candidate.replaceCards(next, reviews: cardReviewEvents)
        let size = try candidate.importSize(deck: home.id, syncEnabled: syncEnabled)
        guard !size.overLocalLimit else { throw PilotCardError.tooLargeForDevice(size) }
        guard !(syncEnabled && size.overSyncBudget) else { throw PilotCardError.tooLargeForSync(size) }
        self = candidate
        return (.added(deck: home.title), id)
    }





    private func askedDeck(_ course: String, source: UUID?, strict: Bool, many: Bool) -> CardDeck? {
        let names = Set([course, askedDeckTitle(course, source: source, always: true)].map(StudyCoachEdit.key))
        let open = cardStore.decks.filter { !$0.isArchived && names.contains(StudyCoachEdit.key($0.title)) }
        guard let source else { return open.first { $0.sourceID == nil } ?? (many ? nil : open.first) }
        return open.first { $0.sourceID == source } ?? (strict ? nil : open.first { $0.sourceID == nil })
    }


    private func askedDeckTitle(_ course: String, source: UUID?, always: Bool = false) -> String {
        let taken = cardStore.decks.contains { !$0.isArchived && StudyCoachEdit.key($0.title) == StudyCoachEdit.key(course) }
        guard always || taken else { return course }
        let book = source.flatMap { id in journal.catalog.sources.first { $0.id == id }?.title } ?? "genel"
        return String((course + " · " + book).prefix(120))
    }


    private func askedPlace(_ card: AskedAgainCard) -> (source: UUID?, topic: StudyTopicDraft?, many: Bool) {
        let name = StudyCoachEdit.key(card.course), catalog = journal.catalog
        let books = Set(catalog.sources.filter { StudyCoachEdit.key($0.title) == name || StudyCoachEdit.key($0.course) == name }.map(\.id))
        let topics = card.topic.map { t in catalog.topics.filter { books.contains($0.sourceID) && StudyCoachEdit.key($0.title) == StudyCoachEdit.key(t) } } ?? []
        return topics.count == 1 ? (topics[0].sourceID, topics[0], books.count > 1) : (books.count == 1 ? books.first : nil, nil, books.count > 1)
    }
}
