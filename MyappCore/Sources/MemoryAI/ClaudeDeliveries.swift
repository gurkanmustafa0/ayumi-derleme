import Foundation







public enum ClaudeDeliveries {

    public static let byteLimit = 16 * 1024
    public static let lineLimit = 400
    public static let bookLimit = 80
    public static let itemLimit = 20
    public static let handledKeep = 200


    public static let deckNameLimit = 60
    public static let cardsLimit = 500
    public static let faceLimit = 2000
    public static let tagsLimit = 10
    public static let tagLimit = 40
    public static let guidLimit = 64
    public static let deckByteLimit = 256 * 1024


    public struct Card: Codable, Equatable, Sendable {
        public let front: String
        public let back: String
        public let tags: [String]?
        public let guid: String?
        public init(front: String, back: String, tags: [String]? = nil, guid: String? = nil) {
            self.front = front; self.back = back; self.tags = tags; self.guid = guid
        }
    }



    public struct Incoming: Decodable, Equatable, Sendable {
        public let id: String
        public let kind: String
        public let book: String
        public let text: String
        public let cards: [Card]?
        public init(id: String, kind: String, book: String, text: String, cards: [Card]? = nil) {
            self.id = id; self.kind = kind; self.book = book; self.text = text; self.cards = cards
        }
        private enum CodingKeys: String, CodingKey { case id, kind, book, text, cards }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(id: try c.decode(String.self, forKey: .id), kind: try c.decode(String.self, forKey: .kind),
                      book: try c.decodeIfPresent(String.self, forKey: .book) ?? "",
                      text: try c.decodeIfPresent(String.self, forKey: .text) ?? "",
                      cards: try c.decodeIfPresent([Card].self, forKey: .cards))
        }
    }






    public struct Listed: Decodable, Equatable, Sendable {
        public let deliveries: [Incoming]
        public let unreadable: Int
        public let more: Int
        public init(deliveries: [Incoming], unreadable: Int = 0, more: Int = 0) {
            self.deliveries = deliveries; self.unreadable = unreadable; self.more = max(0, more)
        }
        private enum CodingKeys: String, CodingKey { case deliveries, more }
        private struct Skip: Decodable { init(from decoder: Decoder) throws {} }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            var list = try c.nestedUnkeyedContainer(forKey: .deliveries)
            var read: [Incoming] = [], bad = 0
            while !list.isAtEnd {
                if let one = try? list.decode(Incoming.self) {
                    read.append(one)
                } else {

                    _ = try list.decode(Skip.self)
                    bad += 1
                }
            }
            self.init(deliveries: read, unreadable: bad, more: (try? c.decodeIfPresent(Int.self, forKey: .more)) ?? 0)
        }

        public var offered: Int { deliveries.count + unreadable }
    }
    public struct Ack: Encodable, Equatable, Sendable {
        public let ids: [String]
        public init(ids: [String]) { self.ids = ids }
    }
    public struct Acked: Decodable, Equatable, Sendable { public let acked: [String]? }

    public struct Item: Codable, Equatable, Sendable, Identifiable {
        public let id: String

        public let book: String
        public let text: String
        public let receivedAt: Date

        public let cards: [Card]?
        public init(id: String, book: String, text: String, receivedAt: Date, cards: [Card]? = nil) {
            self.id = id; self.book = book; self.text = text; self.receivedAt = receivedAt; self.cards = cards
        }
        public var isCardDeck: Bool { cards != nil }

        public var lineCount: Int { text.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }.count }
        public var cardCount: Int { cards?.count ?? 0 }

        public var title: String {
            isCardDeck ? "Claude'dan kart destesi: " + book + " — " + String(cardCount) + " kart"
                       : "Claude'dan içindekiler" + (book.isEmpty ? "" : ": " + book)
        }
    }


    public struct Inbox: Codable, Equatable, Sendable {
        public private(set) var items: [Item] = []

        public private(set) var handled: [String] = []
        public init() {}

        public var contents: [Item] { items.filter { !$0.isCardDeck } }
        public var cardDecks: [Item] { items.filter(\.isCardDeck) }





        public mutating func take(_ incoming: [Incoming], at date: Date) -> [String] {
            var hold: [String] = []
            for d in incoming {
                guard let ok = ClaudeDeliveries.accepted(d) else { continue }
                if items.contains(where: { $0.id == ok.id }) || handled.contains(ok.id) { hold.append(ok.id); continue }
                guard items.count < ClaudeDeliveries.itemLimit else { continue }
                items.append(Item(id: ok.id, book: ok.book, text: ok.text, receivedAt: date, cards: ok.cards))
                hold.append(ok.id)
            }
            return hold
        }








        public mutating func queueLocal(book: String, text: String, at date: Date, id: UUID = UUID()) -> String? {
            let key = id.uuidString.lowercased()
            if items.contains(where: { $0.id == key }) || handled.contains(key) { return nil }
            guard items.count < ClaudeDeliveries.itemLimit else {
                return "Gelen kutusu dolu (en çok \(ClaudeDeliveries.itemLimit)); önce bekleyenleri ekle ya da yoksay."
            }
            let incoming = Incoming(id: key, kind: "contents", book: book, text: text)
            guard let ok = ClaudeDeliveries.accepted(incoming) else {
                return "Metin gelen kutusuna sığmıyor (en çok \(ClaudeDeliveries.lineLimit) satır, 16 KB, kitap adı \(ClaudeDeliveries.bookLimit) karakter; görünmez karakter olmamalı)."
            }
            guard !items.contains(where: { $0.id == ok.id }), !handled.contains(ok.id) else { return "Bu gönderi zaten alınmış." }
            items.append(Item(id: ok.id, book: ok.book, text: ok.text, receivedAt: date))
            return nil
        }


        public mutating func finish(_ id: String) {
            guard items.contains(where: { $0.id == id }) else { return }
            items.removeAll { $0.id == id }
            handled.append(id)
            if handled.count > ClaudeDeliveries.handledKeep { handled.removeFirst(handled.count - ClaudeDeliveries.handledKeep) }
        }
    }





    public enum Loaded: Equatable, Sendable {
        case fresh
        case inbox(Inbox)
        case broken
    }

    public static func load(_ data: Data?, savedBefore: Bool, fileExists: Bool) -> Loaded {
        if let data {
            guard let inbox = try? JSONDecoder().decode(Inbox.self, from: data) else { return .broken }
            return .inbox(inbox)
        }
        return savedBefore || fileExists ? .broken : .fresh
    }




    public struct Placement: Equatable, Sendable {
        public let id: String
        public let text: String
        public let source: UUID
        public let parent: UUID?


        public let verified: Bool
        public init(id: String, text: String, source: UUID, parent: UUID?, verified: Bool) {
            self.id = id; self.text = text; self.source = source; self.parent = parent; self.verified = verified
        }
        public func releases(addedText: String, source: UUID, parent: UUID?) -> Bool {
            verified && addedText == text && source == self.source && parent == self.parent
        }
    }



    public static func bookMatches(sent: String, title: String) -> Bool {
        func key(_ s: String) -> String {
            s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr"))
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        let a = key(sent)
        return !a.isEmpty && a == key(title)
    }




    public struct RoundOutcome: Equatable, Sendable {
        public let problem: String?
        public let waiting: Int
    }



    public static func outcome(offered: Int, held: [String], acked: [String]?, more: Int = 0) -> RoundOutcome {
        let confirmed = Set(held).intersection(acked ?? [])
        let waiting = max(0, offered - confirmed.count) + max(0, more)
        if held.count < offered {
            return RoundOutcome(problem: "Claude'un \(offered - held.count) gönderisi alınamadı (gelen kutusu dolu ya da geçersiz); sunucuda bekliyor, kaybolmadı.", waiting: waiting)
        }
        if confirmed.count < held.count {
            return RoundOutcome(problem: "Claude'un gönderdikleri cihaza alındı ama sunucu hepsini onaylamadı (\(confirmed.count)/\(held.count)); sonra tekrar denenir.", waiting: waiting)
        }
        return RoundOutcome(problem: nil, waiting: waiting)
    }


    static func accepted(_ d: Incoming) -> Incoming? {
        guard d.id.count == 36,
              d.id.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) || $0 == "-" }) else { return nil }
        switch d.kind {




        case "contents", "book": return d.cards == nil ? acceptedContents(d) : nil
        case "cards": return acceptedDeck(d)
        default: return nil
        }
    }

    private static func acceptedContents(_ d: Incoming) -> Incoming? {
        guard d.book.count <= bookLimit, d.text.utf8.count <= byteLimit,
              d.text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count <= lineLimit,
              !d.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !hasControl(d.book), !hasControl(d.text, allowing: ["\n", "\r", "\t"]) else { return nil }
        return d
    }



    private static func acceptedDeck(_ d: Incoming) -> Incoming? {
        guard d.text.isEmpty, let cards = d.cards, (1...cardsLimit).contains(cards.count),
              !d.book.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              d.book.unicodeScalars.count <= deckNameLimit, !hasControl(d.book) else { return nil }
        var bytes = 0
        for card in cards {
            for face in [card.front, card.back] {
                guard !face.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      face.unicodeScalars.count <= faceLimit, !hasControl(face, allowing: ["\n", "\t"]) else { return nil }
                bytes += face.utf8.count
            }
            if let tags = card.tags {
                guard tags.count <= tagsLimit, tags.allSatisfy({ tag in
                    (1...tagLimit).contains(tag.unicodeScalars.count) && !hasControl(tag)
                        && !tag.unicodeScalars.contains { $0.properties.isWhitespace }
                }) else { return nil }
                bytes += tags.joined(separator: " ").utf8.count
            }
            if let guid = card.guid {
                guard (1...guidLimit).contains(guid.unicodeScalars.count),
                      guid.unicodeScalars.allSatisfy({ (0x21...0x7E).contains($0.value) }) else { return nil }
                bytes += guid.utf8.count
            }
        }
        return bytes <= deckByteLimit ? d : nil
    }

    private static func hasControl(_ s: String, allowing: Set<Unicode.Scalar> = []) -> Bool {


        s.unicodeScalars.contains {
            guard !allowing.contains($0) else { return false }
            switch $0.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: return true
            default: return false
            }
        }
    }
}
