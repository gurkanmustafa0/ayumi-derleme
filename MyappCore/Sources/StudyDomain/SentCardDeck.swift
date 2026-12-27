import Foundation














public enum SentCardDeck {
    public struct Card: Equatable, Sendable {
        public let front: String
        public let back: String
        public let tags: [String]
        public let guid: String?

        public init(front: String, back: String, tags: [String] = [], guid: String? = nil) {
            self.front = front
            self.back = back
            self.tags = tags
            self.guid = guid
        }
    }


    public static func format(name: String) -> DeckImport.Format {
        .ankiText(fileName: name)
    }




    public static func ankiText(name: String, cards: [Card]) -> Data {
        var text = "#separator:tab\n#html:false\n#deck:" + oneLine(name) + "\n#guid column:1\n#tags column:4\n"
        for card in cards {
            let fields = [card.guid.map(oneLine) ?? "", card.front, card.back,
                          card.tags.map(oneLine).joined(separator: " ")]
            text += fields.map(quoted).joined(separator: "\t") + "\n"
        }
        return Data(text.utf8)
    }

    private static func quoted(_ field: String) -> String {
        "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }


    private static func oneLine(_ value: String) -> String {
        String(value.unicodeScalars.map { scalar -> Character in
            scalar == "\n" || scalar == "\r" || scalar == "\t" || scalar == "\u{2028}" || scalar == "\u{2029}"
                ? " " : Character(scalar)
        })
    }
}
