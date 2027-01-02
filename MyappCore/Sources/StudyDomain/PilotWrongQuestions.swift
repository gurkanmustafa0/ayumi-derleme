import Foundation
import SharedKernel




public struct WrongQuestionDraft: Equatable, Sendable {
    public let sourceID: UUID
    public let topicID: UUID?
    public let day: PilotStudyDay
    public let question: String
    public let answer: String

    public let reason: PilotWrongReason?
    public let asCard: Bool

    public init(sourceID: UUID, topicID: UUID?, day: PilotStudyDay, question: String = "",
                answer: String = "", reason: PilotWrongReason? = nil, asCard: Bool = false) {
        self.sourceID = sourceID; self.topicID = topicID; self.day = day
        self.question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        self.answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        self.reason = reason; self.asCard = asCard
    }



    public var noteText: String {
        switch (question.isEmpty, answer.isEmpty) {
        case (false, false): return question + "\nDoğru cevap: " + answer
        case (false, true): return question
        case (true, false): return "Doğru cevap: " + answer
        case (true, true): return WrongQuestionDraft.placeholder
        }
    }
    public static let placeholder = "Yanlış soru"



    public static func mayLackQuestion(_ note: String) -> Bool {
        note == placeholder || note.hasPrefix("Doğru cevap: ")
    }






    public static func needsQuestion(_ text: String, editing stored: String, bookless: Bool) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if bookless && t == stored { return false }
        return mayLackQuestion(t) || !bookless && mayLackQuestion(stored)
    }



    public static func noteText(_ note: String, withQuestion question: String) -> String? {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines), n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, q != placeholder else { return nil }
        if n.isEmpty || n == placeholder { return q }
        return n == q || n.hasPrefix(q + "\n") ? n : q + "\n" + n
    }

    public static let answerInNotebook = "Cevabı defterde"
}



public struct WrongQuestionIDs: Equatable, Sendable {
    public let operation: UUID
    public let note: UUID
    public let card: UUID

    public let deck: UUID


    public init(operation: UUID = UUID(), note: UUID = UUID(), card: UUID? = nil, deck: UUID = UUID()) {
        self.operation = operation; self.note = note; self.card = card ?? Self.card(of: note); self.deck = deck
    }

    static func card(of note: UUID) -> UUID {
        var b = note.uuid
        b.0 ^= 0xCA; b.1 ^= 0x4D
        return UUID(uuid: b)
    }
}


public struct WrongTopicTally: Equatable, Hashable, Sendable {
    public let sourceID: UUID

    public let topicID: UUID?
    public let count: Int
    public let lastDay: LocalDay

    public init(sourceID: UUID, topicID: UUID?, count: Int, lastDay: LocalDay) {
        self.sourceID = sourceID; self.topicID = topicID; self.count = count; self.lastDay = lastDay
    }



    public static func make(_ notes: [PilotWrongNote]) -> [WrongTopicTally] {
        struct Key: Hashable { let source: UUID; let topic: UUID? }
        var counts: [Key: (Int, LocalDay)] = [:]
        for note in notes {
            guard let day = try? note.day.value() else { continue }
            let key = Key(source: note.sourceID, topic: note.topicID)
            let prior = counts[key]
            counts[key] = ((prior?.0 ?? 0) + 1, max(prior?.1 ?? day, day))
        }
        return counts.map { WrongTopicTally(sourceID: $0.key.source, topicID: $0.key.topic,
                                            count: $0.value.0, lastDay: $0.value.1) }
            .sorted {
                if $0.count != $1.count { return $0.count > $1.count }
                if $0.lastDay != $1.lastDay { return $0.lastDay > $1.lastDay }
                if $0.sourceID != $1.sourceID { return $0.sourceID.uuidString < $1.sourceID.uuidString }
                return ($0.topicID?.uuidString ?? "") < ($1.topicID?.uuidString ?? "")
            }
    }

    public func matches(_ note: PilotWrongNote) -> Bool {
        note.sourceID == sourceID && note.topicID == topicID
    }
}

extension PilotStudyWorkspace {




    public static let wrongDeckExternalID = "myapp.yanlislarim"
    public static let wrongDeckTitle = "Yanlışlarım"


    public var wrongQuestionDeck: CardDeck? {
        cardStore.decks.first { $0.externalID == Self.wrongDeckExternalID }
    }


    public func wrongTopics() throws -> [WrongTopicTally] {
        WrongTopicTally.make(try notebook().wrongNotes)
    }

    private func reads(_ c: StudyCard, as note: PilotWrongNote) -> Bool {
        c.front + "\nDoğru cevap: " + c.back == note.note
            || (c.front == note.note && c.back == WrongQuestionDraft.answerInNotebook)
    }






    public func wrongQuestionCard(_ note: PilotWrongNote) -> StudyCard? {
        guard let deck = wrongQuestionDeck else { return nil }
        let id = WrongQuestionIDs.card(of: note.id)
        return cardStore.cards.first { $0.id == id && $0.deckID == deck.id && reads($0, as: note) }
    }






    public func unlinkedWrongCard(_ note: PilotWrongNote) -> StudyCard? {
        guard let deck = wrongQuestionDeck, wrongQuestionCard(note) == nil else { return nil }
        let same = cardStore.cards.filter { $0.deckID == deck.id && reads($0, as: note) }
        var notes = Set<UUID>(), owned = Set<UUID>()
        for event in notebookEvents {
            switch event.mutation {
            case .addWrong(let n), .editWrong(_, let n):
                owned.insert(WrongQuestionIDs.card(of: n.id))
                if n.note == note.note { notes.insert(n.id) }
            default: break
            }
        }
        guard same.count == 1, notes.count <= 1, !owned.contains(same[0].id) else { return nil }
        return same[0]
    }





    @discardableResult
    public mutating func removeWrongQuestion(_ note: PilotWrongNote, operation: UUID, alsoCard: UUID? = nil) throws -> Bool {
        var next = self
        guard try next.appendNotebook(.init(operation: operation, mutation: .removeWrong(note))) else { return false }
        if let card = wrongQuestionCard(note) { try next.deleteCard(card.id) }
        else if let alsoCard {
            guard unlinkedWrongCard(note)?.id == alsoCard else { throw CardStoreError.missingCard(alsoCard) }
            try next.deleteCard(alsoCard)
        }
        self = next
        return true
    }







    @discardableResult
    public mutating func addWrongQuestion(_ draft: WrongQuestionDraft, ids: WrongQuestionIDs) throws -> Bool {
        if UnassignedStudy.isUnassigned(draft.sourceID) {
            guard draft.topicID == nil else { throw PilotNotebookError.invalidReference }
            guard !draft.question.isEmpty else { throw PilotNotebookError.emptyNote }
        }
        let note = PilotWrongNote(id: ids.note, sourceID: draft.sourceID, topicID: draft.topicID, day: draft.day,
                                  reason: draft.reason ?? .other, note: draft.noteText)
        let event = PilotNotebookEvent(operation: ids.operation, mutation: .addWrong(note))
        if let prior = notebookEvents.first(where: { $0.operation == ids.operation }) {
            guard prior == event, !draft.asCard || cardStore.cards.contains(where: { $0.id == ids.card }) else {
                throw PilotNotebookError.conflictingOperation
            }
            return false
        }
        var next = self
        if draft.asCard {
            guard !draft.question.isEmpty else { throw CardStoreError.invalidText(ids.card) }
            let catalog = journal.catalog
            var store = cardStore
            let deckID: UUID
            if let deck = next.wrongQuestionDeck {
                deckID = deck.id
                if deck.isArchived { store = try store.settingDeckArchived(deck.id, false) }
            } else {


                store = store.forgettingDeletedDeck(externalID: Self.wrongDeckExternalID)
                store = try store.adding(CardDeck(id: ids.deck, externalID: Self.wrongDeckExternalID,
                                                  title: Self.wrongDeckTitle), in: catalog)
                deckID = ids.deck
            }
            store = try store.adding(StudyCard(id: ids.card, deckID: deckID, front: draft.question,
                                               back: draft.answer.isEmpty ? WrongQuestionDraft.answerInNotebook : draft.answer),
                                     in: catalog)

            let reviewIDs = Set(cardReviewEvents.map(\.id))
            if let reused = [ids.card, deckID].first(where: { reviewIDs.contains($0) }) {
                throw PilotCardError.conflictingOperation(reused)
            }
            try next.replaceCards(store, reviews: cardReviewEvents)
        }
        try next.appendNotebook(event)
        self = next
        return true
    }
}
