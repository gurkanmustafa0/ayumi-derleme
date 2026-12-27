import Foundation





public enum StudyCardImport {
    public enum Destination: Equatable, Sendable {
        case existing(UUID)
        case new(id: UUID, sourceID: UUID?, topicID: UUID?, title: String)



        case automatic(newDeckID: UUID, title: String?)
    }

    public enum Failure: Error, Equatable, Sendable {
        case missingDeck(UUID), externalDeckMismatch, staleWorkspace
        case invalidReplacementSelection, catalogIdentityCollision(UUID)
        case unexpectedChange(String), invalidRevision(UUID)


        case deletedDeck(String)
    }

    public struct Conflict: Equatable, Sendable {
        public let existing: StudyCard
        public let incoming: DeckImport.Card
    }

    public struct Preview: Sendable {
        public let deck: CardDeck
        public let createsDeck: Bool

        public let revivesDeletedDeck: Bool


        public var unarchivesDeck: Bool { !createsDeck && deck.isArchived }
        public let courseLabel: String
        public let topicLabel: String
        public let newCards: [DeckImport.Card]
        public let conflicts: [Conflict]
        public let unchanged: Int
        public let blocked: Int
        public let controlWarningRows: [Int]
        public let metadataControlWarning: Bool


        public var skippedMedia: Int { parsed.skippedMedia }
        public var duplicatesInFile: Int { parsed.duplicatesInFile }
        public var skippedCards: Int { parsed.skippedCards }
        public var tooLongCards: Int { parsed.tooLongCards }


        public var fileLabelsAreDisplayOnly: Bool { true }

        fileprivate let store: StudyCardStore
        fileprivate let catalog: StudyCatalog
        fileprivate let parsed: DeckImport.Preview
    }

    public struct Candidate: Sendable {
        public let store: StudyCardStore
        public let inserted: Int
        public let updated: Int
        public let createdDeck: Bool
        public var changed: Bool { createdDeck || inserted > 0 || updated > 0 }
    }



    public static func preview(_ data: Data, format: DeckImport.Format,
                               destination: Destination, store: StudyCardStore,
                               catalog: StudyCatalog, allowDeletedDeck: Bool = false) throws -> Preview {
        try validate(store, in: catalog)
        var resolvedDeck: CardDeck?
        var base = store
        var revives = false
        var automaticTitle = false
        let parsed = try DeckImport.preview(data, format: format) { externalID in
            let deck: CardDeck
            switch destination {
            case .existing(let id):
                guard let existing = store.decks.first(where: { $0.id == id }) else {
                    throw Failure.missingDeck(id)
                }
                guard existing.externalID == externalID else { throw Failure.externalDeckMismatch }
                deck = existing
            case .new(let id, let sourceID, let topicID, let title):
                deck = CardDeck(id: id, sourceID: sourceID, topicID: topicID,
                                externalID: externalID, title: title)


                try validate(store.adding(deck, in: catalog), in: catalog)
            case .automatic(let newID, let title):
                if let existing = store.decks.first(where: { $0.externalID == externalID }) {
                    deck = existing
                } else {
                    if store.deletedDeck(externalID: externalID) != nil {
                        guard allowDeletedDeck else { throw Failure.deletedDeck(externalID) }
                        base = store.forgettingDeletedDeck(externalID: externalID)
                        revives = true
                    }
                    automaticTitle = title == nil
                    deck = CardDeck(id: newID, externalID: externalID, title: title ?? "Deste")
                    try validate(base.adding(deck, in: catalog), in: catalog)
                }
            }
            resolvedDeck = deck
            return target(for: deck, in: base)
        }
        guard var deck = resolvedDeck else { throw Failure.externalDeckMismatch }
        if automaticTitle { deck = deck.with(title: parsed.topic) }
        let active = activeCards(for: deck.id, in: base)
        var conflicts: [Conflict] = []
        var labelOnly = 0
        for incoming in parsed.conflicts {
            guard let old = active[incoming.id] else { throw Failure.unexpectedChange(incoming.id) }


            if old.front == incoming.front && old.back == incoming.back {
                labelOnly += 1
            } else {
                conflicts.append(Conflict(existing: old, incoming: incoming))
            }
        }
        let createsDeck = !base.decks.contains { $0.id == deck.id }
        return Preview(deck: deck, createsDeck: createsDeck, revivesDeletedDeck: revives,
                       courseLabel: parsed.course, topicLabel: parsed.topic, newCards: parsed.newCards,
                       conflicts: conflicts, unchanged: parsed.unchanged + labelOnly,
                       blocked: parsed.blocked, controlWarningRows: parsed.controlWarningRows,
                       metadataControlWarning: parsed.metadataControlWarning,
                       store: base, catalog: catalog, parsed: parsed)
    }




    public static func confirm(_ preview: Preview, replacing ids: Set<String> = [],
                               current: StudyCardStore, catalog: StudyCatalog,
                               makeID: () -> UUID = { UUID() }) throws -> Candidate {
        let base = preview.revivesDeletedDeck
            ? current.forgettingDeletedDeck(externalID: preview.deck.externalID ?? "") : current
        guard preview.store == base, preview.catalog == catalog else {
            throw Failure.staleWorkspace
        }
        try validate(base, in: catalog)
        guard ids.isSubset(of: Set(preview.conflicts.map { $0.incoming.id })) else {
            throw Failure.invalidReplacementSelection
        }

        let deck = preview.deck
        let changes = try preview.parsed.changes(current: target(for: deck, in: base), replacing: ids)
        if changes.inserts.isEmpty && changes.updates.isEmpty && !preview.createsDeck {
            return Candidate(store: current, inserted: 0, updated: 0, createdDeck: false)
        }

        let replacements = Dictionary(uniqueKeysWithValues: changes.updates.map { ($0.id, $0) })
        var updated = 0
        var cards = try base.cards.map { old -> StudyCard in
            guard old.deckID == deck.id, old.status == .active,
                  let ext = old.externalID, let incoming = replacements[ext] else { return old }
            guard old.revision < Int.max else { throw Failure.invalidRevision(old.id) }
            updated += 1
            return StudyCard(id: old.id, deckID: old.deckID, topicID: old.topicID,
                             externalID: ext, front: incoming.front, back: incoming.back,
                             revision: old.revision + 1, status: old.status)
        }
        guard updated == changes.updates.count else {
            throw Failure.unexpectedChange("selected card is no longer active")
        }

        cards.reserveCapacity(cards.count + changes.inserts.count)
        for incoming in changes.inserts {
            cards.append(StudyCard(id: makeID(), deckID: deck.id, topicID: deck.topicID,
                                   externalID: incoming.id, front: incoming.front, back: incoming.back))
        }
        let decks = preview.createsDeck ? base.decks + [deck] : base.decks
        let candidate = try StudyCardStore(decks: decks, cards: cards,
                                           deletedDecks: base.deletedDecks,
                                           deletedCards: base.deletedCards)
        try validate(candidate, in: catalog)
        return Candidate(store: candidate, inserted: changes.inserts.count,
                         updated: updated, createdDeck: preview.createsDeck)
    }

    private static func activeCards(for deckID: UUID, in store: StudyCardStore) -> [String: StudyCard] {
        Dictionary(uniqueKeysWithValues: store.cards.compactMap { card -> (String, StudyCard)? in
            guard card.deckID == deckID, card.status == .active, let ext = card.externalID else { return nil }
            return (ext, card)
        })
    }

    private static func target(for deck: CardDeck, in store: StudyCardStore) -> DeckImport.Target {

        let active = activeCards(for: deck.id, in: store).mapValues {
            DeckImport.Card(id: $0.externalID ?? "", front: $0.front, back: $0.back)
        }
        let archived = store.cards.compactMap { card -> String? in
            guard card.deckID == deck.id, card.status == .archived else { return nil }
            return card.externalID
        }
        let deleted = store.deletedCards.compactMap { $0.deckID == deck.id ? $0.externalID : nil }
        return DeckImport.Target(destination: deck.id, deckID: deck.externalID ?? "",
                                 active: active, blocked: Set(archived + deleted))
    }


    static func validate(_ store: StudyCardStore, in catalog: StudyCatalog) throws {
        try store.validate(in: catalog)
        let catalogIDs = Set(catalog.sources.map(\.id) + catalog.topics.map(\.id))
        for id in store.allIdentities where catalogIDs.contains(id) {
            throw Failure.catalogIdentityCollision(id)
        }
    }
}
