import Foundation




public struct CardDeck: Codable, Equatable, Sendable {
    public let id: UUID
    public let sourceID: UUID?
    public let topicID: UUID?
    public let externalID: String?
    public let title: String
    public let isArchived: Bool

    public init(id: UUID, sourceID: UUID? = nil, topicID: UUID? = nil,
                externalID: String? = nil, title: String, isArchived: Bool = false) {
        self.id = id; self.sourceID = sourceID; self.topicID = topicID
        self.externalID = externalID; self.title = title; self.isArchived = isArchived
    }

    private enum CodingKeys: String, CodingKey { case id, sourceID, topicID, externalID, title, isArchived }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: c.decode(UUID.self, forKey: .id),
                      sourceID: c.decodeIfPresent(UUID.self, forKey: .sourceID),
                      topicID: c.decodeIfPresent(UUID.self, forKey: .topicID),
                      externalID: c.decodeIfPresent(String.self, forKey: .externalID),
                      title: c.decode(String.self, forKey: .title),
                      isArchived: c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false)
    }

    func with(title: String? = nil, isArchived: Bool? = nil) -> CardDeck {
        CardDeck(id: id, sourceID: sourceID, topicID: topicID, externalID: externalID,
                 title: title ?? self.title, isArchived: isArchived ?? self.isArchived)
    }
}

public struct StudyCard: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable { case active, archived }
    public let id: UUID
    public let deckID: UUID
    public let topicID: UUID?
    public let externalID: String?
    public let front: String
    public let back: String
    public let revision: Int
    public let status: Status

    public init(id: UUID, deckID: UUID, topicID: UUID? = nil, externalID: String? = nil,
                front: String, back: String, revision: Int = 1, status: Status = .active) {
        self.id = id; self.deckID = deckID; self.topicID = topicID; self.externalID = externalID
        self.front = front; self.back = back; self.revision = revision; self.status = status
    }





    fileprivate enum CodingKeys: String, CodingKey { case i, d, t, x, f, b, r, s }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(from: c, deckID: c.decode(UUID.self, forKey: .d))
    }

    fileprivate init(from c: KeyedDecodingContainer<CodingKeys>, deckID: UUID) throws {
        let status: Status
        switch try c.decodeIfPresent(String.self, forKey: .s) {
        case nil: status = .active
        case Status.archived.rawValue?: status = .archived
        default: throw DecodingError.dataCorruptedError(forKey: .s, in: c, debugDescription: "status")
        }
        try self.init(id: c.decode(UUID.self, forKey: .i), deckID: deckID,
                      topicID: c.decodeIfPresent(UUID.self, forKey: .t),
                      externalID: c.decodeIfPresent(String.self, forKey: .x),
                      front: c.decode(String.self, forKey: .f), back: c.decode(String.self, forKey: .b),
                      revision: c.decodeIfPresent(Int.self, forKey: .r) ?? 1, status: status)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(deckID, forKey: .d)
        try encodeFields(&c)
    }

    fileprivate func encodeFields(_ c: inout KeyedEncodingContainer<CodingKeys>) throws {
        try c.encode(id, forKey: .i)
        try c.encodeIfPresent(topicID, forKey: .t)
        try c.encodeIfPresent(externalID, forKey: .x)
        try c.encode(front, forKey: .f)
        try c.encode(back, forKey: .b)
        if revision != 1 { try c.encode(revision, forKey: .r) }
        if status != .active { try c.encode(status.rawValue, forKey: .s) }
    }
}




public struct DeletedCardIdentity: Codable, Equatable, Sendable {
    public let id: UUID
    public let deckID: UUID
    public let externalID: String?
    public init(id: UUID, deckID: UUID, externalID: String? = nil) {
        self.id = id; self.deckID = deckID; self.externalID = externalID
    }


    fileprivate enum CodingKeys: String, CodingKey { case i, d, x }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(from: c, deckID: c.decode(UUID.self, forKey: .d))
    }

    fileprivate init(from c: KeyedDecodingContainer<CodingKeys>, deckID: UUID) throws {
        try self.init(id: c.decode(UUID.self, forKey: .i), deckID: deckID,
                      externalID: c.decodeIfPresent(String.self, forKey: .x))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(deckID, forKey: .d)
        try encodeFields(&c)
    }

    fileprivate func encodeFields(_ c: inout KeyedEncodingContainer<CodingKeys>) throws {
        try c.encode(id, forKey: .i)
        try c.encodeIfPresent(externalID, forKey: .x)
    }
}
public struct DeletedDeckIdentity: Codable, Equatable, Sendable {
    public let id: UUID
    public let externalID: String?
    public init(id: UUID, externalID: String? = nil) {
        self.id = id; self.externalID = externalID
    }
}

public enum CardStoreError: Error, Equatable, Sendable {
    case duplicateIdentity(UUID), duplicateDeckExternalID(String)
    case duplicateCardExternalID(UUID, String), invalidExternalID(UUID)
    case invalidText(UUID), invalidRevision(UUID), unknownDeck(UUID)
    case unknownSource(UUID), wrongTopic(UUID), missingCard(UUID)
    case staleCard(UUID), archivedCard(UUID), invalidInitialCard(UUID)
    case missingDeck(UUID)
}




public struct StudyCardStore: Codable, Equatable, Sendable {
    public let decks: [CardDeck]
    public let cards: [StudyCard]
    public let deletedDecks: [DeletedDeckIdentity]
    public let deletedCards: [DeletedCardIdentity]

    private struct ExternalCardKey: Hashable {
        let deckID: UUID
        let externalID: String
    }
    private static func validID(_ s: String) -> Bool {
        (1...96).contains(s.utf8.count) && s.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) ||
            (48...57).contains($0) || $0 == 45 || $0 == 46 || $0 == 95
        }
    }
    private static let blank = CharacterSet.whitespacesAndNewlines


    private static func validText(_ s: String, limit: Int) -> Bool {
        s.utf8.count <= limit && !hasNUL(s) && s.unicodeScalars.contains { !blank.contains($0) }
    }

    private static func hasNUL(_ s: String) -> Bool {
        var s = s
        return s.withUTF8 { bytes in
            guard let base = bytes.baseAddress, !bytes.isEmpty else { return false }
            return memchr(base, 0, bytes.count) != nil
        }
    }

    public init(decks: [CardDeck] = [], cards: [StudyCard] = [],
                deletedDecks: [DeletedDeckIdentity] = [], deletedCards: [DeletedCardIdentity] = []) throws {
        var identities = Set<UUID>(), deckExternal = Set<String>()
        var liveDeckIDs = Set<UUID>(), deletedDeckIDs = Set<UUID>()
        var cardExternal = Set<ExternalCardKey>()
        func claim(_ id: UUID) throws {
            guard identities.insert(id).inserted else { throw CardStoreError.duplicateIdentity(id) }
        }
        func claimDeck(_ id: UUID, _ externalID: String?) throws {
            try claim(id)
            if let externalID {
                guard Self.validID(externalID) else { throw CardStoreError.invalidExternalID(id) }
                guard deckExternal.insert(externalID).inserted else {
                    throw CardStoreError.duplicateDeckExternalID(externalID)
                }
            }
        }
        func claimCard(_ id: UUID, _ deckID: UUID, _ externalID: String?) throws {
            try claim(id)
            if let externalID {
                guard Self.validID(externalID) else { throw CardStoreError.invalidExternalID(id) }
                guard cardExternal.insert(ExternalCardKey(deckID: deckID, externalID: externalID)).inserted else {
                    throw CardStoreError.duplicateCardExternalID(deckID, externalID)
                }
            }
        }
        for deck in decks {
            try claimDeck(deck.id, deck.externalID)
            guard Self.validText(deck.title, limit: 256) else { throw CardStoreError.invalidText(deck.id) }
            liveDeckIDs.insert(deck.id)
        }
        for marker in deletedDecks {
            try claimDeck(marker.id, marker.externalID)
            deletedDeckIDs.insert(marker.id)
        }
        for card in cards {
            try claimCard(card.id, card.deckID, card.externalID)
            guard liveDeckIDs.contains(card.deckID) else { throw CardStoreError.unknownDeck(card.id) }
            guard card.revision > 0 else { throw CardStoreError.invalidRevision(card.id) }
            guard Self.validText(card.front, limit: 8192), Self.validText(card.back, limit: 8192) else {
                throw CardStoreError.invalidText(card.id)
            }
        }
        for marker in deletedCards {
            try claimCard(marker.id, marker.deckID, marker.externalID)
            guard liveDeckIDs.contains(marker.deckID) || deletedDeckIDs.contains(marker.deckID) else {
                throw CardStoreError.unknownDeck(marker.id)
            }
        }
        self.decks = decks; self.cards = cards
        self.deletedDecks = deletedDecks; self.deletedCards = deletedCards
    }

    private init(uncheckedDecks decks: [CardDeck], cards: [StudyCard],
                 deletedDecks: [DeletedDeckIdentity], deletedCards: [DeletedCardIdentity]) {
        self.decks = decks; self.cards = cards
        self.deletedDecks = deletedDecks; self.deletedCards = deletedCards
    }


    public static let empty = StudyCardStore(uncheckedDecks: [], cards: [], deletedDecks: [], deletedCards: [])




    private enum CodingKeys: String, CodingKey { case decks, cards, deletedDecks, deletedCards }
    private enum RunKeys: String, CodingKey { case d, c }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        let cards = try Self.decodeRuns(c, .cards) { (item: KeyedDecodingContainer<StudyCard.CodingKeys>, deck) in
            try StudyCard(from: item, deckID: deck)
        }
        let deleted = try Self.decodeRuns(c, .deletedCards) { (item: KeyedDecodingContainer<DeletedCardIdentity.CodingKeys>, deck) in
            try DeletedCardIdentity(from: item, deckID: deck)
        }
        try self.init(decks: c.decode([CardDeck].self, forKey: .decks), cards: cards,
                      deletedDecks: c.decode([DeletedDeckIdentity].self, forKey: .deletedDecks),
                      deletedCards: deleted)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(decks, forKey: .decks)
        try c.encode(deletedDecks, forKey: .deletedDecks)
        try Self.encodeRuns(cards, deck: \.deckID, into: &c, .cards) {
            (card: StudyCard, keyed: inout KeyedEncodingContainer<StudyCard.CodingKeys>) in try card.encodeFields(&keyed)
        }
        try Self.encodeRuns(deletedCards, deck: \.deckID, into: &c, .deletedCards) {
            (marker: DeletedCardIdentity, keyed: inout KeyedEncodingContainer<DeletedCardIdentity.CodingKeys>) in
            try marker.encodeFields(&keyed)
        }
    }

    private static func decodeRuns<T, K: CodingKey>(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys,
                                                    _ make: (KeyedDecodingContainer<K>, UUID) throws -> T) throws -> [T] {
        var runs = try c.nestedUnkeyedContainer(forKey: key)
        var result: [T] = []
        while !runs.isAtEnd {
            let run = try runs.nestedContainer(keyedBy: RunKeys.self)
            let deck = try run.decode(UUID.self, forKey: .d)
            var items = try run.nestedUnkeyedContainer(forKey: .c)
            guard items.count != 0 else {
                throw DecodingError.dataCorruptedError(forKey: .c, in: run, debugDescription: "empty run")
            }
            while !items.isAtEnd { result.append(try make(items.nestedContainer(keyedBy: K.self), deck)) }
        }
        return result
    }

    private static func encodeRuns<T, K: CodingKey>(_ items: [T], deck: (T) -> UUID,
                                                    into c: inout KeyedEncodingContainer<CodingKeys>, _ key: CodingKeys,
                                                    _ write: (T, inout KeyedEncodingContainer<K>) throws -> Void) throws {
        var runs = c.nestedUnkeyedContainer(forKey: key)
        var start = items.startIndex
        while start < items.endIndex {
            let id = deck(items[start])
            let end = items[start...].firstIndex { deck($0) != id } ?? items.endIndex
            var run = runs.nestedContainer(keyedBy: RunKeys.self)
            try run.encode(id, forKey: .d)
            var list = run.nestedUnkeyedContainer(forKey: .c)
            for item in items[start..<end] {
                var keyed = list.nestedContainer(keyedBy: K.self)
                try write(item, &keyed)
            }
            start = end
        }
    }


    static func storedSize(of cards: [StudyCard]) throws -> Int {
        struct Cards: Encodable {
            let cards: [StudyCard]
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: StudyCardStore.CodingKeys.self)
                try StudyCardStore.encodeRuns(cards, deck: \.deckID, into: &c, .cards) {
                    (card: StudyCard, keyed: inout KeyedEncodingContainer<StudyCard.CodingKeys>) in try card.encodeFields(&keyed)
                }
            }
        }
        return try JSONEncoder().encode(Cards(cards: cards)).count
    }


    public func validate(in catalog: StudyCatalog) throws {
        let sourceIDs = Set(catalog.sources.map(\.id))
        let topicSources = Dictionary(uniqueKeysWithValues: catalog.topics.map { ($0.id, $0.sourceID) })
        let deckSources = Dictionary(uniqueKeysWithValues: decks.map { ($0.id, $0.sourceID) })
        for deck in decks {
            if let sourceID = deck.sourceID, !sourceIDs.contains(sourceID) {
                throw CardStoreError.unknownSource(deck.id)
            }

            if let topicID = deck.topicID, deck.sourceID == nil || topicSources[topicID] != deck.sourceID {
                throw CardStoreError.wrongTopic(deck.id)
            }
        }
        for card in cards {
            guard let sourceID = deckSources[card.deckID] else { throw CardStoreError.unknownDeck(card.id) }
            if let topicID = card.topicID, sourceID == nil || topicSources[topicID] != sourceID {
                throw CardStoreError.wrongTopic(card.id)
            }
        }
    }

    public func adding(_ deck: CardDeck, in catalog: StudyCatalog) throws -> Self {
        let candidate = try Self(decks: decks + [deck], cards: cards,
                                 deletedDecks: deletedDecks, deletedCards: deletedCards)
        try candidate.validate(in: catalog)
        return candidate
    }

    public func adding(_ card: StudyCard, in catalog: StudyCatalog) throws -> Self {
        guard card.revision == 1, card.status == .active else { throw CardStoreError.invalidInitialCard(card.id) }
        let candidate = try Self(decks: decks, cards: cards + [card],
                                 deletedDecks: deletedDecks, deletedCards: deletedCards)
        try candidate.validate(in: catalog)
        return candidate
    }



    public func updatingContent(id: UUID, expectedRevision: Int, front: String,
                                back: String, in catalog: StudyCatalog) throws -> Self {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { throw CardStoreError.missingCard(id) }
        let old = cards[i]
        guard old.revision == expectedRevision else { throw CardStoreError.staleCard(id) }
        guard old.status == .active else { throw CardStoreError.archivedCard(id) }
        try validate(in: catalog)
        if old.front.utf8.elementsEqual(front.utf8) && old.back.utf8.elementsEqual(back.utf8) { return self }
        guard old.revision < Int.max else { throw CardStoreError.invalidRevision(id) }
        var updated = cards
        updated[i] = StudyCard(id: old.id, deckID: old.deckID, topicID: old.topicID,
                               externalID: old.externalID, front: front, back: back,
                               revision: old.revision + 1, status: old.status)
        let candidate = try Self(decks: decks, cards: updated,
                                 deletedDecks: deletedDecks, deletedCards: deletedCards)
        try candidate.validate(in: catalog)
        return candidate
    }



    public func settingStatus(id: UUID, expectedRevision: Int, expectedStatus: StudyCard.Status,
                              status: StudyCard.Status, in catalog: StudyCatalog) throws -> Self {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { throw CardStoreError.missingCard(id) }
        let old = cards[i]
        guard old.revision == expectedRevision, old.status == expectedStatus else {
            throw CardStoreError.staleCard(id)
        }
        try validate(in: catalog)
        guard old.status != status else { return self }
        var updated = cards
        updated[i] = StudyCard(id: old.id, deckID: old.deckID, topicID: old.topicID,
                               externalID: old.externalID, front: old.front, back: old.back,
                               revision: old.revision, status: status)
        return try Self(decks: decks, cards: updated, deletedDecks: deletedDecks, deletedCards: deletedCards)
    }





    public func settingDeckArchived(_ id: UUID, _ archived: Bool) throws -> Self {
        guard let i = decks.firstIndex(where: { $0.id == id }) else { throw CardStoreError.missingDeck(id) }
        guard decks[i].isArchived != archived else { return self }
        var updated = decks
        updated[i] = decks[i].with(isArchived: archived)
        return try Self(decks: updated, cards: cards, deletedDecks: deletedDecks, deletedCards: deletedCards)
    }


    public func renamingDeck(_ id: UUID, to title: String) throws -> Self {
        guard let i = decks.firstIndex(where: { $0.id == id }) else { throw CardStoreError.missingDeck(id) }
        guard decks[i].title != title else { return self }
        var updated = decks
        updated[i] = decks[i].with(title: title)
        return try Self(decks: updated, cards: cards, deletedDecks: deletedDecks, deletedCards: deletedCards)
    }



    public func deletingCard(_ id: UUID) throws -> Self {
        guard let card = cards.first(where: { $0.id == id }) else { throw CardStoreError.missingCard(id) }
        return try Self(decks: decks, cards: cards.filter { $0.id != id }, deletedDecks: deletedDecks,
                        deletedCards: deletedCards + [DeletedCardIdentity(id: card.id, deckID: card.deckID,
                                                                          externalID: card.externalID)])
    }




    public func deletingDeck(_ id: UUID) throws -> Self {
        guard let deck = decks.first(where: { $0.id == id }) else { throw CardStoreError.missingDeck(id) }
        let removed = cards.filter { $0.deckID == id }
        return try Self(decks: decks.filter { $0.id != id },
                        cards: cards.filter { $0.deckID != id },
                        deletedDecks: deletedDecks + [DeletedDeckIdentity(id: deck.id, externalID: deck.externalID)],
                        deletedCards: deletedCards + removed.map {
                            DeletedCardIdentity(id: $0.id, deckID: $0.deckID, externalID: $0.externalID)
                        })
    }


    public func deletedDeck(externalID: String) -> DeletedDeckIdentity? {
        deletedDecks.first { $0.externalID == externalID }
    }




    public func forgettingDeletedDeck(externalID: String) -> Self {
        guard let marker = deletedDeck(externalID: externalID) else { return self }

        return (try? Self(decks: decks, cards: cards,
                          deletedDecks: deletedDecks.filter { $0.id != marker.id },
                          deletedCards: deletedCards.filter { $0.deckID != marker.id })) ?? self
    }


    public var isEmpty: Bool { decks.isEmpty && cards.isEmpty && deletedDecks.isEmpty && deletedCards.isEmpty }


    public var allIdentities: [UUID] {
        decks.map(\.id) + cards.map(\.id) + deletedDecks.map(\.id) + deletedCards.map(\.id)
    }
}
