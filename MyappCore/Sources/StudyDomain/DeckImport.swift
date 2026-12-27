import Foundation


public enum DeckImport {


    public enum Format: Sendable { case json, csv, ankiText(fileName: String) }
    public enum Failure: Error, Equatable {
        case tooLarge, invalidEncoding, malformedJSON, unsupportedVersion
        case invalidHeader, malformedCSV(Int), mixedDeck(Int), invalidDeck
        case invalidCount, invalidCard(Int), duplicateID(Int), stalePreview, invalidSelection
    }
    public static let byteLimit = 2 * 1024 * 1024
    public static let cardLimit = 5000

    public struct Card: Decodable, Equatable, Sendable {
        public let id: String
        public let subtopic: String?
        public let front: String
        public let back: String

        public init(id: String, subtopic: String? = nil, front: String, back: String) {
            self.id = id
            self.subtopic = subtopic
            self.front = front
            self.back = back
        }
    }

    private struct FileDeck: Decodable {
        let contentVersion: Int
        let deckId: String
        let course: String
        let topic: String
        let cards: [Card]
    }


    public struct Target: Equatable, Sendable {
        public let destination: UUID
        public let deckID: String
        public let active: [String: Card]
        public let blocked: Set<String>

        public init(destination: UUID, deckID: String, active: [String: Card], blocked: Set<String>) {
            self.destination = destination
            self.deckID = deckID
            self.active = active
            self.blocked = blocked
        }
    }

    public struct Changes: Sendable {
        public let inserts: [Card]
        public let updates: [Card]
    }

    public struct Preview: Sendable {
        public let target: Target
        public let course: String
        public let topic: String
        public let newCards: [Card]
        public let conflicts: [Card]
        public let unchanged: Int
        public let blocked: Int

        public let controlWarningRows: [Int]
        public let metadataControlWarning: Bool



        public let skippedMedia: Int
        public let duplicatesInFile: Int
        public let skippedCards: Int
        public let tooLongCards: Int


        public func changes(current: Target, replacing ids: Set<String> = []) throws -> Changes {
            guard current == target else { throw Failure.stalePreview }
            guard ids.isSubset(of: Set(conflicts.map(\.id))) else { throw Failure.invalidSelection }
            return Changes(inserts: newCards, updates: conflicts.filter { ids.contains($0.id) })
        }
    }

    private static func validID(_ s: String) -> Bool {
        (1...96).contains(s.utf8.count) && s.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) ||
            (48...57).contains($0) || $0 == 45 || $0 == 46 || $0 == 95
        }
    }

    private static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func hasControls(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 9, 10, 13: return false
            default:
                let category = scalar.properties.generalCategory
                return category == .control || category == .format
            }
        }
    }

    private static func valid(_ s: String, limit: Int) -> Bool {
        !s.isEmpty && s.utf8.count <= limit && !s.utf8.contains(0)
    }

    public static func preview(_ data: Data, format: Format, target: Target) throws -> Preview {
        try preview(data, format: format) { _ in target }
    }


    public static func readBounded(_ handle: FileHandle) throws -> Data {
        var bytes = Data()
        while bytes.count <= byteLimit {
            let count = min(65536, byteLimit + 1 - bytes.count)
            guard let chunk = try handle.read(upToCount: count), !chunk.isEmpty else { return bytes }
            bytes.append(chunk)
        }
        throw Failure.tooLarge
    }

    public static func preview(_ data: Data, format: Format,
                               lookup: (String) throws -> Target) throws -> Preview {
        guard data.count <= byteLimit else { throw Failure.tooLarge }
        guard var text = String(data: data, encoding: .utf8) else { throw Failure.invalidEncoding }
        if text.first == "\u{FEFF}" { text.removeFirst() }
        let deck: FileDeck
        var anki: AnkiText.Parsed?
        switch format {
        case .json:
            do { deck = try JSONDecoder().decode(FileDeck.self, from: Data(text.utf8)) }
            catch { throw Failure.malformedJSON }
        case .csv:
            deck = try csv(text)
        case .ankiText(let fileName):
            let parsed = try AnkiText.parse(text, fileName: fileName)
            anki = parsed
            deck = FileDeck(contentVersion: 1, deckId: parsed.deckID, course: "Anki",
                            topic: parsed.title, cards: parsed.cards)
        }
        guard deck.contentVersion == 1 else { throw Failure.unsupportedVersion }
        guard (1...cardLimit).contains(deck.cards.count) else { throw Failure.invalidCount }
        let course = clean(deck.course), topic = clean(deck.topic)
        guard validID(deck.deckId),
              valid(course, limit: 256), valid(topic, limit: 256) else { throw Failure.invalidDeck }
        let target = try lookup(deck.deckId)
        guard target.deckID == deck.deckId,
              target.active.allSatisfy({ $0.key == $0.value.id && !target.blocked.contains($0.key) })
        else { throw Failure.invalidDeck }
        var warnings = [Int]()
        var seen = Set<String>()
        var additions = [Card](), conflicts = [Card]()
        var unchanged = 0, blocked = 0
        for (index, raw) in deck.cards.enumerated() {
            let sub = clean(raw.subtopic ?? "")
            let card = Card(id: raw.id, subtopic: sub.isEmpty ? nil : sub,
                            front: clean(raw.front), back: clean(raw.back))
            guard validID(card.id), valid(card.front, limit: 8192), valid(card.back, limit: 8192),
                  sub.isEmpty || valid(sub, limit: 256) else { throw Failure.invalidCard(index + 1) }
            guard seen.insert(card.id).inserted else { throw Failure.duplicateID(index + 1) }
            if hasControls(raw.front) || hasControls(raw.back) || hasControls(raw.subtopic ?? "") {
                warnings.append(index + 1)
            }
            if target.blocked.contains(card.id) { blocked += 1 }
            else if let old = target.active[card.id] {
                if old == card { unchanged += 1 } else { conflicts.append(card) }
            } else { additions.append(card) }
        }
        return Preview(target: target, course: course, topic: topic, newCards: additions,
                       conflicts: conflicts, unchanged: unchanged, blocked: blocked, controlWarningRows: warnings,
                       metadataControlWarning: hasControls(deck.course) || hasControls(deck.topic),
                       skippedMedia: anki?.skippedMedia ?? 0, duplicatesInFile: anki?.duplicates ?? 0,
                       skippedCards: anki?.skippedCards ?? 0, tooLongCards: anki?.tooLong ?? 0)
    }


    private static func csv(_ text: String) throws -> FileDeck {
        enum State { case plain, quoted, closed }
        var state = State.plain
        var field = "", row = [String](), number = 1
        var deckID = "", course = "", topic = "", cards = [Card]()
        func finishRow() throws {
            row.append(field)
            guard row.count == 7 else { throw Failure.malformedCSV(number) }
            if number == 1 {
                guard row == ["deckId","course","topic","id","subtopic","front","back"]
                else { throw Failure.invalidHeader }
            } else {
                guard cards.count < cardLimit else { throw Failure.invalidCount }
                if number == 2 { deckID = row[0]; course = row[1]; topic = row[2] }
                guard row[0] == deckID, row[1] == course, row[2] == topic
                else { throw Failure.mixedDeck(number) }
                cards.append(Card(id: row[3], subtopic: row[4], front: row[5], back: row[6]))
            }
            number += 1
            row.removeAll(keepingCapacity: true)
            field = ""
            state = .plain
        }
        var skipLF = false
        var trailingBlank = false
        for ch in text.unicodeScalars {
            if skipLF {
                skipLF = false
                if ch == "\n" { continue }
            }
            if trailingBlank {
                if ch == "\n" || ch == "\r" { continue }
                throw Failure.malformedCSV(number)
            }
            if state == .quoted {
                if ch == "\"" { state = .closed } else { field.unicodeScalars.append(ch) }
            } else if ch == "\"" {
                if state == .closed { field.unicodeScalars.append(ch) }
                else if !field.isEmpty { throw Failure.malformedCSV(number) }
                state = .quoted
            } else if ch == "," {
                guard row.count < 6 else { throw Failure.malformedCSV(number) }
                row.append(field)
                field = ""
                state = .plain
            } else if ch == "\n" || ch == "\r" {
                skipLF = ch == "\r"
                if number > 1 && row.isEmpty && field.isEmpty && state == .plain {
                    trailingBlank = true
                } else {
                    try finishRow()
                }
            } else {
                guard state == .plain else { throw Failure.malformedCSV(number) }
                field.unicodeScalars.append(ch)
            }
        }
        guard state != .quoted else { throw Failure.malformedCSV(number) }
        if !row.isEmpty || !field.isEmpty || state == .closed { try finishRow() }
        return FileDeck(contentVersion: 1, deckId: deckID, course: course, topic: topic, cards: cards)
    }
}
