import Foundation












enum AnkiText {
    struct Parsed: Equatable {
        let deckID: String
        let title: String
        let cards: [DeckImport.Card]

        let skippedMedia: Int


        let duplicates: Int

        let skippedCards: Int

        let tooLong: Int
    }

    static let textLimit = 8192

    static func parse(_ text: String, fileName: String) throws -> Parsed {
        var header = Header()
        var body = Substring(text)

        while let first = body.first, first == "#" || first == "\n" || first == "\r" || first == "\r\n" {
            let end = body.firstIndex(where: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }) ?? body.endIndex
            if first == "#" { header.read(String(body[body.index(after: body.startIndex)..<end])) }
            body = end < body.endIndex ? body[body.index(after: end)...] : body[end...]
        }

        let records = Self.records(String(body), separator: header.separator)
        let skipped = Set([header.guidColumn, header.notetypeColumn, header.deckColumn, header.tagsColumn]
            .compactMap { $0 }.map { $0 - 1 })
        var cards: [DeckImport.Card] = []
        var seen = Set<String>()
        var media = 0, duplicates = 0, dropped = 0, tooLong = 0
        var deckNames: [String] = []
        for record in records where record.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            if let column = header.deckColumn, record.indices.contains(column - 1) {
                let name = clean(record[column - 1])
                if !name.isEmpty { deckNames.append(name) }
            }
            let guid = header.guidColumn.flatMap { record.indices.contains($0 - 1) ? clean(record[$0 - 1]) : nil } ?? ""
            let fields = record.enumerated().filter { !skipped.contains($0.offset) }.map(\.element)
            var front = fields.first.map { field(String($0), html: header.html, media: &media) } ?? ""
            var back = fields.count > 1 ? field(String(fields[1]), html: header.html, media: &media) : ""
            if let cloze = Cloze(front) {
                front = cloze.question
                back = back.isEmpty ? cloze.answer : cloze.answer + "\n\n" + back
            }
            guard !front.isEmpty, !back.isEmpty, !front.utf8.contains(0), !back.utf8.contains(0) else {
                dropped += 1
                continue
            }
            guard front.utf8.count <= textLimit, back.utf8.count <= textLimit else {
                tooLong += 1
                continue
            }


            let id = "anki-" + fnv1a64(guid.isEmpty ? normalizedKey(front) : guid)
            guard seen.insert(id).inserted else {
                duplicates += 1
                continue
            }
            cards.append(DeckImport.Card(id: id, front: front, back: back))
        }
        let title = deckTitle(commonDeck(deckNames) ?? header.deckName, fileName: fileName)
        return Parsed(deckID: "anki-" + fnv1a64(normalizedKey(title)), title: title, cards: cards,
                      skippedMedia: media, duplicates: duplicates, skippedCards: dropped, tooLong: tooLong)
    }




    static func commonDeck(_ names: [String]) -> String? {
        let paths = names.map { $0.components(separatedBy: "::").map { clean($0) } }
        guard var common = paths.first else { return nil }
        for path in paths.dropFirst() {
            var shared = 0
            while shared < min(common.count, path.count), common[shared] == path[shared] { shared += 1 }
            common = Array(common.prefix(shared))
        }
        let name = common.joined(separator: "::")
        return common.isEmpty || name.isEmpty ? nil : name
    }



    struct Header {
        var separator: Unicode.Scalar = "\t"
        var html = true
        var guidColumn: Int?
        var notetypeColumn: Int?
        var deckColumn: Int?
        var tagsColumn: Int?

        var deckName: String?

        mutating func read(_ line: String) {
            guard let colon = line.firstIndex(of: ":") else { return }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let raw = String(line[line.index(after: colon)...])
            let value = raw.trimmingCharacters(in: .whitespaces).lowercased()
            switch key {
            case "separator":
                switch value {
                case "tab", "\t": separator = "\t"
                case "comma", ",": separator = ","
                case "semicolon", ";": separator = ";"
                case "pipe", "|": separator = "|"
                case "space": separator = " "
                default:
                    if raw == "\t" { separator = "\t" }
                }
            case "html": html = value != "false"
            case "deck":
                let name = AnkiText.clean(raw)
                if !name.isEmpty { deckName = name }
            case "guid column": guidColumn = Int(value).flatMap { $0 > 0 ? $0 : nil }
            case "notetype column": notetypeColumn = Int(value).flatMap { $0 > 0 ? $0 : nil }
            case "deck column": deckColumn = Int(value).flatMap { $0 > 0 ? $0 : nil }
            case "tags column": tagsColumn = Int(value).flatMap { $0 > 0 ? $0 : nil }
            case "columns":

                let names = raw.unicodeScalars.split(whereSeparator: { $0 == separator || $0 == "\t" })
                    .map { String(String.UnicodeScalarView($0)).trimmingCharacters(in: .whitespaces).lowercased() }
                if tagsColumn == nil, let i = names.firstIndex(of: "tags") { tagsColumn = i + 1 }
            default: break
            }
        }
    }





    static func records(_ text: String, separator: Unicode.Scalar) -> [[String]] {
        var records: [[String]] = []
        var record: [String] = []
        var field = String.UnicodeScalarView()
        var quoted = false, atFieldStart = true, afterQuote = false
        var scalars = Array(text.unicodeScalars)[...]
        func endField() {
            record.append(String(field))
            field = String.UnicodeScalarView()
            atFieldStart = true; afterQuote = false
        }
        func endRecord() {
            endField()
            records.append(record)
            record = []
        }
        while let c = scalars.popFirst() {
            if quoted {
                if c == "\"" {
                    if scalars.first == "\"" { scalars.removeFirst(); field.append("\"") }
                    else { quoted = false; afterQuote = true }
                } else {
                    field.append(c)
                }
                continue
            }
            if c == separator { endField(); continue }
            if c == "\n" || c == "\r" {
                if c == "\r", scalars.first == "\n" { scalars.removeFirst() }
                endRecord()
                continue
            }
            if c == "\"" && atFieldStart && !afterQuote {
                quoted = true
                atFieldStart = false
                continue
            }
            atFieldStart = false
            field.append(c)
        }
        if !field.isEmpty || !record.isEmpty || quoted || afterQuote { endRecord() }
        return records
    }





    static func field(_ raw: String, html: Bool, media: inout Int) -> String {
        var text = dropSounds(raw, count: &media)
        if html { text = decodeEntities(stripTags(text, images: &media)) }
        return clean(text)
    }

    static func dropSounds(_ text: String, count: inout Int) -> String {
        var out = ""
        var rest = Substring(text)
        while let start = rest.range(of: "[sound:") {
            guard let end = rest[start.upperBound...].firstIndex(of: "]") else { break }
            out += rest[..<start.lowerBound]
            count += 1
            rest = rest[rest.index(after: end)...]
        }
        return out + rest
    }


    private static let blockTags: Set<String> = ["div", "/div", "p", "/p", "li", "/li", "tr", "/tr"]

    static func stripTags(_ text: String, images: inout Int) -> String {
        var out = ""
        var i = text.startIndex
        var skipUntil: String?
        while i < text.endIndex {
            let c = text[i]
            guard c == "<", let close = text[i...].firstIndex(of: ">") else {
                if skipUntil == nil { out.append(c) }
                i = text.index(after: i)
                continue
            }
            var inner = Substring(text[text.index(after: i)..<close].trimmingCharacters(in: .whitespaces).lowercased())
            let closing = inner.first == "/"
            if closing { inner = inner.dropFirst() }
            let tag = (closing ? "/" : "") + String(inner.prefix { $0.isLetter || $0.isNumber })
            if let end = skipUntil {
                if tag == end { skipUntil = nil }
            } else if tag == "style" || tag == "script" {
                skipUntil = "/" + tag
            } else if tag == "img" || tag == "audio" || tag == "video" {
                images += 1
            } else if tag == "br" {
                out.append("\n")
            } else if blockTags.contains(tag), let last = out.last, last != "\n" {
                out.append("\n")
            }
            i = text.index(after: close)
        }
        return out
    }


    private static let basic: [String: String] = [
        "nbsp": " ", "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "#39": "'"
    ]


    private static let named: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "mu": "μ", "micro": "µ",
        "Alpha": "Α", "Beta": "Β", "Gamma": "Γ", "Delta": "Δ",
        "deg": "°", "plusmn": "±", "times": "×", "divide": "÷",
        "le": "≤", "ge": "≥", "ne": "≠",
        "rarr": "→", "larr": "←", "harr": "↔", "uarr": "↑", "darr": "↓",
        "middot": "·", "hellip": "…", "ndash": "–", "mdash": "—", "laquo": "«", "raquo": "»",
        "copy": "©", "reg": "®"
    ]

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            if c == "&", let semi = text[i...].prefix(12).firstIndex(of: ";") {
                let name = String(text[text.index(after: i)..<semi])
                if let value = named[name] ?? basic[name.lowercased()] ?? numericEntity(name) {
                    out += value
                    i = text.index(after: semi)
                    continue
                }
            }
            out.append(c)
            i = text.index(after: i)
        }
        return out
    }

    private static func numericEntity(_ name: String) -> String? {
        guard name.hasPrefix("#") else { return nil }
        let digits = name.dropFirst()
        let value: UInt32?
        if digits.first == "x" || digits.first == "X" { value = UInt32(digits.dropFirst(), radix: 16) }
        else { value = UInt32(digits, radix: 10) }
        guard let value, value != 0, let scalar = Unicode.Scalar(value) else { return nil }
        return String(Character(scalar))
    }



    static func clean(_ text: String) -> String {
        let unified = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines: [String] = []
        for line in unified.split(separator: "\n", omittingEmptySubsequences: false) {
            let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" })
            let tidy = words.joined(separator: " ")
            if tidy.isEmpty, lines.last?.isEmpty ?? true { continue }
            lines.append(tidy)
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }




    struct Cloze {
        let question: String
        let answer: String

        init?(_ text: String) {
            var question = "", answer = ""
            var rest = Substring(text)
            var found = false
            while let open = rest.range(of: "{{c") {
                var cursor = open.upperBound
                let digits = rest[cursor...].prefix { $0.isASCII && $0.isNumber }
                guard !digits.isEmpty else {
                    question += rest[..<open.upperBound]; answer += rest[..<open.upperBound]
                    rest = rest[open.upperBound...]
                    continue
                }
                cursor = digits.endIndex
                guard rest[cursor...].hasPrefix("::"),
                      let close = rest[cursor...].range(of: "}}") else {
                    question += rest[..<open.upperBound]; answer += rest[..<open.upperBound]
                    rest = rest[open.upperBound...]
                    continue
                }
                let inner = rest[rest.index(cursor, offsetBy: 2)..<close.lowerBound]
                let parts = inner.components(separatedBy: "::")
                let shown = parts[0]
                let hint = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
                question += rest[..<open.lowerBound] + (hint.isEmpty ? "[...]" : "[" + hint + "]")
                answer += rest[..<open.lowerBound] + shown
                rest = rest[close.upperBound...]
                found = true
            }
            guard found else { return nil }
            self.question = AnkiText.clean(question + rest)
            self.answer = AnkiText.clean(answer + rest)
        }
    }




    static func normalizedKey(_ text: String) -> String {
        text.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }


    static func fnv1a64(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }

    static func deckTitle(_ deckName: String?, fileName: String) -> String {
        var title = deckName.map { $0.replacingOccurrences(of: "::", with: " › ") } ?? ""
        if title.isEmpty {
            var base = (fileName as NSString).lastPathComponent
            let ext = (base as NSString).pathExtension
            if !ext.isEmpty { base = String(base.dropLast(ext.count + 1)) }
            title = clean(base)
        }
        if title.isEmpty { title = "Anki destesi" }
        return String(title.prefix(60))
    }
}
