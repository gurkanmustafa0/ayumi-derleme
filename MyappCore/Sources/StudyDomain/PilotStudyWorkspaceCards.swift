import Foundation
import SharedKernel

public enum PilotCardError: Error, Equatable, Sendable {

    case catalogIdentityCollision(UUID)

    case unknownCard(UUID)

    case conflictingOperation(UUID)

    case staleCard(UUID)

    case inactiveCard(UUID)


    case tooLargeForSync(CardImportSize)


    case tooLargeForDevice(CardImportSize)
}




extension PilotStudyWorkspace {
    public var cardStore: StudyCardStore { cards ?? .empty }

    public var cardReviewEvents: [CardReviewEvent] { cardReviews ?? [] }

    public var cardReviewHistory: CardReviewHistory {
        CardReviewHistory(folded: cardHistory ?? [], recent: cardReviewEvents)
    }




    func validateCards() throws {
        let store = cardStore
        let catalog = journal.catalog
        try store.validate(in: catalog)
        let catalogIDs = Set(catalog.sources.map(\.id) + catalog.topics.map(\.id))
        for id in store.allIdentities where catalogIDs.contains(id) {
            throw PilotCardError.catalogIdentityCollision(id)
        }
        let revisions = Dictionary(uniqueKeysWithValues: store.cards.map { ($0.id, $0.revision) })
        var operations = Set(journal.events.map(\.operation)).union(notebookEvents.map(\.operation))
        for event in cardReviewEvents {
            try event.validate()
            guard operations.insert(event.id).inserted else { throw PilotCardError.conflictingOperation(event.id) }
            guard let revision = revisions[event.cardID] else { throw PilotCardError.unknownCard(event.cardID) }
            guard event.cardRevision <= revision else { throw PilotCardError.staleCard(event.cardID) }
        }
        var linked = Set<[UUID]>()
        for link in noteCards ?? [] {
            guard revisions[link.card] != nil else { throw PilotCardError.unknownCard(link.card) }
            guard linked.insert([link.note, link.card]).inserted else { throw PilotCardError.conflictingOperation(link.card) }
        }
        var foldedCards = Set<UUID>()
        for entry in cardHistory ?? [] {
            try entry.validate()
            guard revisions[entry.cardID] != nil else { throw PilotCardError.unknownCard(entry.cardID) }
            guard foldedCards.insert(entry.cardID).inserted else { throw CardFoldedProgress.Problem.duplicate(entry.cardID) }
        }
    }




    public func cardSchedule(on day: LocalDay) throws -> CardSchedule {
        try CardSchedule(store: cardStore, history: cardReviewHistory, today: day)
    }


    public func cardTopics(in deck: UUID) -> [(id: UUID, title: String, count: Int)] {
        let named = cardStore.cards.filter { $0.deckID == deck && $0.status == .active }.compactMap(\.topicID)
        let count = Dictionary(named.map { ($0, 1) }, uniquingKeysWith: +)
        return journal.catalog.topics.compactMap { t in count[t.id].map { (t.id, t.title, $0) } }
    }


    public func cards(inDeck deck: UUID?, topic: UUID?) -> [UUID] {
        cardStore.cards.filter { (deck == nil || $0.deckID == deck) && (topic == nil || $0.topicID == topic) }.map(\.id)
    }


    public func cardDaySummary(on day: LocalDay) -> CardDaySummary? {
        (try? cardSchedule(on: day))?.summary
    }



    public func previewCardImport(_ data: Data, format: DeckImport.Format, newDeckID: UUID = UUID(),
                                  title: String? = nil,
                                  allowDeletedDeck: Bool = false) throws -> StudyCardImport.Preview {
        try StudyCardImport.preview(data, format: format,
                                    destination: .automatic(newDeckID: newDeckID, title: title),
                                    store: cardStore, catalog: journal.catalog,
                                    allowDeletedDeck: allowDeletedDeck)
    }








    @discardableResult
    public mutating func importCards(_ preview: StudyCardImport.Preview, replacing ids: Set<String> = [],
                                     syncEnabled: Bool = true,
                                     makeID: () -> UUID = { UUID() }) throws -> StudyCardImport.Candidate {
        var next = self
        let candidate = try next.applyImport(preview, replacing: ids, makeID: makeID)
        if candidate.changed {
            let size = try next.importSize(deck: preview.deck.id, syncEnabled: syncEnabled)
            guard !size.overLocalLimit else { throw PilotCardError.tooLargeForDevice(size) }
            guard !(syncEnabled && size.overSyncBudget) else { throw PilotCardError.tooLargeForSync(size) }
        }
        self = next
        return candidate
    }




    public func cardImportSize(_ preview: StudyCardImport.Preview, replacing ids: Set<String> = [],
                               syncEnabled: Bool = true) throws -> CardImportSize {
        var next = self
        _ = try next.applyImport(preview, replacing: ids, makeID: { UUID() })
        return try next.importSize(deck: preview.deck.id, syncEnabled: syncEnabled)
    }

    private mutating func applyImport(_ preview: StudyCardImport.Preview, replacing ids: Set<String>,
                                      makeID: () -> UUID) throws -> StudyCardImport.Candidate {
        var candidate = try StudyCardImport.confirm(preview, replacing: ids, current: cardStore,
                                                    catalog: journal.catalog, makeID: makeID)


        if preview.unarchivesDeck, candidate.changed,
           candidate.store.decks.contains(where: { $0.id == preview.deck.id && $0.isArchived }) {
            candidate = StudyCardImport.Candidate(store: try candidate.store.settingDeckArchived(preview.deck.id, false),
                                                  inserted: candidate.inserted, updated: candidate.updated,
                                                  createdDeck: candidate.createdDeck)
        }

        let reviewIDs = Set(cardReviewEvents.map(\.id))
        if let reused = candidate.store.allIdentities.first(where: { reviewIDs.contains($0) }) {
            throw PilotCardError.conflictingOperation(reused)
        }
        if candidate.store != cardStore { try replaceCards(candidate.store, reviews: cardReviewEvents) }
        return candidate
    }

    func importSize(deck: UUID, syncEnabled: Bool) throws -> CardImportSize {
        let store = cardStore
        let deckBytes = try StudyCardStore.storedSize(of: store.cards.filter { $0.deckID == deck })
        let payload = try PilotStudyOwnerSession.encode(self)
        let folded = Set(cardHistory?.map(\.cardID) ?? [])
        let reserve = store.cards.filter { !folded.contains($0.id) }.count * CardImportSize.foldedEntryBytes
        let payloadBytes = payload.data.count + reserve
        return CardImportSize(deckBytes: deckBytes, projectedPayloadBytes: payloadBytes,
                              projectedSyncBytes: Self.syncDocumentSize(schema: payload.schema, payloadBytes: payloadBytes),
                              syncEnabled: syncEnabled)
    }



    public static func syncDocumentSize(schema: Int, payloadBytes: Int) -> Int {

        let base64 = (max(0, payloadBytes) + 2) / 3 * 4
        return base64 + (base64 + 63) / 64 + #"{"payload":"","schemaVersion":}"#.utf8.count + String(schema).count
    }




    @discardableResult
    public mutating func recordCardReview(_ event: CardReviewEvent) throws -> Bool {
        if let prior = cardReviewEvents.first(where: { $0.id == event.id }) {
            guard prior == event else { throw PilotCardError.conflictingOperation(event.id) }
            return false
        }
        let store = cardStore
        guard let card = store.cards.first(where: { $0.id == event.cardID }) else {
            throw PilotCardError.unknownCard(event.cardID)
        }
        guard card.status == .active,
              store.decks.contains(where: { $0.id == card.deckID && !$0.isArchived }) else {
            throw PilotCardError.inactiveCard(card.id)
        }
        guard card.revision == event.cardRevision else { throw PilotCardError.staleCard(card.id) }
        try replaceCards(store, reviews: cardReviewEvents + [event])
        return true
    }




    @discardableResult
    public mutating func undoCardReview(_ id: UUID) throws -> Bool {
        guard let event = cardReviewEvents.first(where: { $0.id == id }) else { return false }
        let later = cardReviewEvents.filter { $0.cardID == event.cardID && $0.id != id }
        let key = { (e: CardReviewEvent) in (e.day.year, e.day.month, e.day.day, e.atSeconds) }
        guard !later.contains(where: { key($0) >= key(event) }) else {
            throw PilotCardError.conflictingOperation(id)
        }
        try replaceCards(cardStore, reviews: cardReviewEvents.filter { $0.id != id })
        return true
    }


    public mutating func editCard(_ id: UUID, expectedRevision: Int, front: String, back: String) throws {
        let next = try cardStore.updatingContent(id: id, expectedRevision: expectedRevision,
                                                 front: front, back: back, in: journal.catalog)
        try replaceCards(next, reviews: cardReviewEvents)
    }


    public mutating func setCardArchived(_ id: UUID, _ archived: Bool) throws {
        guard let card = cardStore.cards.first(where: { $0.id == id }) else { throw CardStoreError.missingCard(id) }
        let next = try cardStore.settingStatus(id: id, expectedRevision: card.revision, expectedStatus: card.status,
                                               status: archived ? .archived : .active, in: journal.catalog)
        try replaceCards(next, reviews: cardReviewEvents)
    }


    public mutating func setDeckArchived(_ id: UUID, _ archived: Bool) throws {
        try replaceCards(cardStore.settingDeckArchived(id, archived), reviews: cardReviewEvents)
    }

    public mutating func renameDeck(_ id: UUID, to title: String) throws {
        try replaceCards(cardStore.renamingDeck(id, to: title), reviews: cardReviewEvents)
    }


    public mutating func deleteCard(_ id: UUID) throws {
        try replaceCards(cardStore.deletingCard(id), reviews: cardReviewEvents.filter { $0.cardID != id })
    }



    public mutating func deleteDeck(_ id: UUID) throws {
        let gone = Set(cardStore.cards.filter { $0.deckID == id }.map(\.id))
        try replaceCards(cardStore.deletingDeck(id), reviews: cardReviewEvents.filter { !gone.contains($0.cardID) })
    }
}













public struct CardImportSize: Equatable, Sendable {

    static let foldedEntryBytes = 42

    public static let limitBytes = PilotStudyWorkspace.syncDocumentLimit
    public static let budgetBytes = PilotStudyWorkspace.syncDocumentLimit * 8 / 10

    public static let localLimitBytes = 8_000_000


    public let deckBytes: Int

    public let projectedPayloadBytes: Int

    public let projectedSyncBytes: Int

    public let syncEnabled: Bool

    public var overSyncBudget: Bool { projectedSyncBytes > Self.budgetBytes }
    public var overLocalLimit: Bool { projectedPayloadBytes > Self.localLimitBytes }

    public var fits: Bool { !overLocalLimit && !(syncEnabled && overSyncBudget) }
}
