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


    static func isDeck(_ deck: CardDeck, of course: String, in catalog: StudyCatalog) -> Bool {
        let name = StudyCoachEdit.key(course), book = deck.sourceID.flatMap { id in catalog.sources.first { $0.id == id } }
        return StudyCoachEdit.key(deck.title) == name || book.map { StudyCoachEdit.key($0.title) == name || StudyCoachEdit.key($0.course) == name } == true
    }


    static func key(_ text: String) -> String {
        StudyCoachEdit.key(text).split(whereSeparator: { $0.isWhitespace || "?.!:…".contains($0) }).joined(separator: " ")
    }
}

extension PilotStudyWorkspace {



    @discardableResult
    public mutating func askAgain(_ card: AskedAgainCard, id: UUID, on day: LocalDay? = nil, syncEnabled: Bool = true) throws -> AskedAgainCard.Outcome {
        let store = cardStore
        func deck(_ c: StudyCard) -> CardDeck? { store.decks.first { $0.id == c.deckID } }
        let key = AskedAgainCard.key(card.question)
        let same = store.cards.first { $0.id == id } ?? {


            let all = store.cards.filter { c in
                guard AskedAgainCard.key(c.front) == key else { return false }
                return AskedAgainCard.answerKey(c.back) == AskedAgainCard.key(card.answer) || deck(c).map { AskedAgainCard.isDeck($0, of: card.course, in: journal.catalog) } == true
            }
            return all.first { $0.status == .active && deck($0)?.isArchived == false } ?? all.first
        }()
        if let same, let home = deck(same) {
            guard same.status == .active, !home.isArchived else {


                var next = store, title = home.title
                if home.isArchived {
                    let target: CardDeck
                    if let open = store.decks.first(where: { !$0.isArchived && StudyCoachEdit.key($0.title) == StudyCoachEdit.key(card.course) }) { target = open }
                    else {
                        target = CardDeck(id: UUID(), title: card.course)
                        next = try next.adding(target, in: journal.catalog)
                    }
                    title = target.title
                    let moved = try StudyCard(id: same.id, deckID: target.id, externalID: AskedAgainCard.externalID(same.id), front: same.front, back: same.back,
                                              revision: same.revision, status: .active)
                    next = try StudyCardStore(decks: next.decks, cards: next.cards.filter { $0.id != same.id } + [moved],
                                              deletedDecks: next.deletedDecks, deletedCards: next.deletedCards)
                    var candidate = self
                    try candidate.replaceCards(next, reviews: cardReviewEvents)
                    self = candidate
                } else { try setCardArchived(same.id, false) }
                return .back(deck: title)
            }
            let was = AskedAgainCard.answerKey(same.back), now = AskedAgainCard.key(card.answer)
            var due: LocalDay?
            if let day, let state = try? cardSchedule(on: day).states[same.id] {
                switch state {
                case .due, .new: due = day
                case .notDue(let next): due = next
                }
            }
            return .already(deck: home.title, differs: was != now, next: due.map { $0 == day ? "bugün" : $0.description })
        }
        let name = StudyCoachEdit.key(card.course)
        let catalog = journal.catalog
        let books = Set(catalog.sources.filter { StudyCoachEdit.key($0.title) == name || StudyCoachEdit.key($0.course) == name }.map(\.id))

        let topics = card.topic.map { t in catalog.topics.filter { books.contains($0.sourceID) && StudyCoachEdit.key($0.title) == StudyCoachEdit.key(t) } } ?? []
        var next = store, home = store.decks.first { !$0.isArchived && StudyCoachEdit.key($0.title) == name }
        if home == nil {
            let made = CardDeck(id: UUID(), sourceID: topics.count == 1 ? topics[0].sourceID : books.count == 1 ? books.first : nil, title: card.course)
            next = try next.adding(made, in: catalog)
            home = made
        }
        guard let home else { throw StudyCoachRefusal("Deste açılamadı.") }
        let topic = topics.count == 1 && home.sourceID == topics[0].sourceID ? topics[0].id : nil
        next = try next.adding(StudyCard(id: id, deckID: home.id, topicID: topic, externalID: AskedAgainCard.externalID(id), front: card.question, back: card.back), in: catalog)
        var candidate = self
        try candidate.replaceCards(next, reviews: cardReviewEvents)
        let size = try candidate.importSize(deck: home.id, syncEnabled: syncEnabled)
        guard !size.overLocalLimit else { throw PilotCardError.tooLargeForDevice(size) }
        guard !(syncEnabled && size.overSyncBudget) else { throw PilotCardError.tooLargeForSync(size) }
        self = candidate
        return .added(deck: home.title)
    }
}
