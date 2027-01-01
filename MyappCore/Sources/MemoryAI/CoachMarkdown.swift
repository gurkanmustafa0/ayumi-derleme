import Foundation



public enum CoachMarkdown {
    public enum Block: Equatable, Sendable {
        case heading(level: Int, String)
        case bullet(depth: Int, String)
        case numbered(depth: Int, number: String, String)
        case table(header: [String], rows: [[String]])
        case code(String)

        case visual(CoachVisual)
        case quote(String)
        case rule
        case text(String)
    }



    public static func liveText(_ source: String) -> String {
        guard let first = source.firstIndex(where: { !$0.isWhitespace }) else { return "" }
        let content = source[first...]
        if content.hasPrefix("```") {
            guard let newline = content.firstIndex(where: { $0.isNewline }),
                  content[newline...].contains(where: { !$0.isWhitespace && $0 != "`" }) else { return "" }
        }

        if !content.contains(where: { !$0.isWhitespace && !"#*-_`>|~".contains($0) }) {
            guard let left = content.firstIndex(of: "`"), let right = content.lastIndex(of: "`"),
                  left < right, content[left..<right].contains(where: { !$0.isWhitespace && $0 != "`" })
            else { return "" }
        }
        let start = source.lastIndex(where: { $0.isNewline }).map { source.index(after: $0) } ?? source.startIndex
        let line = source[start...]
        guard !line.contains("\\"), !line.drop(while: { $0.isWhitespace }).hasPrefix("```") else { return source }


        let markersOnly = line.allSatisfy { $0.isWhitespace || "#*-_>|~".contains($0) }
        guard markersOnly || line.contains("*") else { return source }
        if source.contains("```") {
            var inCode = false
            for prior in source[..<start].split(whereSeparator: { $0.isNewline })
                where prior.drop(while: { $0.isWhitespace }).hasPrefix("```") {
                inCode.toggle()
            }
            if inCode { return source }
        }
        if markersOnly { return String(source[..<start]) }


        var rest = line
        var open: Range<String.Index>?
        while let mark = rest.firstIndex(where: { $0 == "`" || $0 == "*" }) {
            if source[mark] == "`" {

                let width = rest[mark...].prefix { $0 == "`" }.count
                rest = rest[mark...].dropFirst(width)
                while true {
                    guard let next = rest.firstIndex(of: "`") else { return source }
                    let count = rest[next...].prefix { $0 == "`" }.count
                    rest = rest[next...].dropFirst(count)
                    if count == width { break }
                }
                continue
            }
            rest = rest[mark...].dropFirst()
            guard rest.first == "*" else { continue }
            let pair = mark..<rest.index(after: rest.startIndex)
            open = open == nil ? pair : nil
            rest = rest[pair.upperBound...]
        }
        if let open {
            let tail = source[open.upperBound...]
            return String(source[..<open.lowerBound]) + String(tail.last == "*" ? tail.dropLast() : tail)
        }
        return line.last == "*" && !line.hasSuffix("**") && line.dropLast().last?.isWhitespace != false
            ? String(source.dropLast()) : source
    }



    static let maxTableCells = 4096




    public static func blocks(_ source: String, live: Bool = false, charts: [String: [String]] = [:]) -> [Block] {
        var out: [Block] = []
        var text: [String] = []
        func flush() {
            let joined = text.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !joined.trimmingCharacters(in: .whitespaces).isEmpty { out.append(.text(joined)) }
            text = []
        }
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let line = lines[i], t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") {
                flush()
                var code: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") { code.append(lines[i]); i += 1 }


                let fence = String(t.dropFirst(3))
                let closed = i < lines.count && lines[i].trimmingCharacters(in: .whitespaces) == "```"
                if closed, CoachVisual.kind(fence) == "grafik", let request = CoachVisual.request(code) {

                    if let chart = charts[request.key].flatMap(CoachVisual.frozen) { out.append(.visual(.chart(chart))) }
                    else { out.append(.text(live ? CoachVisual.drawing : CoachVisual.noRecords)) }
                }
                else if closed, let visual = CoachVisual.parse(fence: fence, body: code) { out.append(.visual(visual)) }
                else if live, i >= lines.count, CoachVisual.kind(fence) != nil { out.append(.text(CoachVisual.drawing)) }
                else { out.append(.code(code.joined(separator: "\n"))) }
            } else if t.isEmpty {
                flush()
            } else if t.contains("|"), i + 1 < lines.count, let columns = divider(lines[i + 1]), cells(t).count == columns {
                flush()
                let start = i
                i += 2
                while i < lines.count, lines[i].contains("|") {


                    let next = lines[i].trimmingCharacters(in: .whitespaces)
                    if !next.hasPrefix("|"), headingLevel(next) != nil || bullet(next) != nil
                        || numbered(next) != nil || next.hasPrefix(">") || next.hasPrefix("```") { break }
                    i += 1
                }
                guard i - start - 1 <= maxTableCells / columns else {
                    out.append(.text(lines[start..<i].joined(separator: "\n")))
                    continue
                }
                let header = cells(t)
                var rows: [[String]] = []
                for line in lines[(start + 2)..<i] {

                    var row = cells(line.trimmingCharacters(in: .whitespaces))
                    if row.count > columns { row = Array(row[..<(columns - 1)]) + [row[(columns - 1)...].joined(separator: " | ")] }
                    while row.count < columns { row.append("") }
                    rows.append(row)
                }
                out.append(.table(header: header, rows: rows))
                continue
            } else if let level = headingLevel(t) {
                flush()
                out.append(.heading(level: level, String(t.dropFirst(level)).trimmingCharacters(in: CharacterSet(charactersIn: " #"))))
            } else if ["---", "***", "___"].contains(t) {
                flush(); out.append(.rule)
            } else if let item = bullet(t) {
                flush(); out.append(.bullet(depth: depth(line), item))
            } else if let (number, item) = numbered(t) {
                flush(); out.append(.numbered(depth: depth(line), number: number, item))
            } else if t.hasPrefix(">") {
                flush(); out.append(.quote(String(t.dropFirst()).trimmingCharacters(in: .whitespaces)))
            } else {
                text.append(line)
            }
            i += 1
        }
        flush()
        return out
    }

    private static func depth(_ line: String) -> Int {
        min(line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2, 4)
    }

    private static func headingLevel(_ t: String) -> Int? {
        let n = t.prefix { $0 == "#" }.count
        guard (1...6).contains(n), t.dropFirst(n).first == " " else { return nil }
        return n
    }

    private static func bullet(_ t: String) -> String? {
        for mark in ["- ", "* ", "• "] where t.hasPrefix(mark) { return String(t.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
        return nil
    }

    private static func numbered(_ t: String) -> (String, String)? {
        let digits = t.prefix { $0.isASCII && $0.isNumber }
        guard (1...3).contains(digits.count) else { return nil }
        let rest = t.dropFirst(digits.count)
        guard rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
        return (String(digits), rest.dropFirst(2).trimmingCharacters(in: .whitespaces))
    }

    private static func cells(_ line: String) -> [String] {
        var t = Substring(line)
        if t.hasPrefix("|") { t = t.dropFirst() }
        if t.hasSuffix("|") { t = t.dropLast() }
        return t.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    }


    private static func divider(_ line: String) -> Int? {
        let parts = cells(line.trimmingCharacters(in: .whitespaces))
        guard parts.count >= 2, parts.allSatisfy({ p in p.contains("-") && p.allSatisfy { $0 == "-" || $0 == ":" } }) else { return nil }
        return parts.count
    }
}


public struct CoachTiming: Codable, Equatable, Sendable {
    public let at: Date
    public let model: String


    public var firstTextSeconds: Double?

    public var queueSeconds: Double?


    public var firstChunkSeconds: Double?

    public var incomplete: Bool?


    public var preparationSeconds: Double?

    public let answerSeconds: Double

    public let writeSeconds: Double
    public let inputTokens: Int
    public let outputTokens: Int
    public let costKurus: Int64

    public init(at: Date, model: String, answerSeconds: Double, writeSeconds: Double, inputTokens: Int, outputTokens: Int, costKurus: Int64,
                firstTextSeconds: Double? = nil, queueSeconds: Double? = nil,
                firstChunkSeconds: Double? = nil, incomplete: Bool? = nil, preparationSeconds: Double? = nil) {
        self.preparationSeconds = preparationSeconds
        self.queueSeconds = queueSeconds
        self.firstChunkSeconds = firstChunkSeconds
        self.incomplete = incomplete
        self.firstTextSeconds = firstTextSeconds
        self.at = at; self.model = model; self.answerSeconds = answerSeconds; self.writeSeconds = writeSeconds
        self.inputTokens = inputTokens; self.outputTokens = outputTokens; self.costKurus = costKurus
    }



    private var orderedMarkers: Bool {
        guard let chunk = firstChunkSeconds, let text = firstTextSeconds else { return true }
        return chunk <= text
    }

    public var measuredFirstChunk: Double? {
        guard orderedMarkers, let value = firstChunkSeconds, value.isFinite,
              value >= 0, value <= answerSeconds else { return nil }
        return value
    }

    public var measuredFirstText: Double? {
        guard orderedMarkers, let value = firstTextSeconds, value.isFinite,
              value >= 0, value <= answerSeconds else { return nil }
        return value
    }

    public static func durationLabel(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "—" }
        if seconds < 0.1 { return "<0,1 sn" }
        return String(format: "%.1f sn", seconds).replacingOccurrences(of: ".", with: ",")
    }



    public var timeToReadableChunk: Double? {
        guard let chunk = firstChunkSeconds, let text = firstTextSeconds,
              chunk.isFinite, text.isFinite, chunk >= 0, text >= chunk,
              text <= answerSeconds else { return nil }
        return text - chunk
    }

    public static let kept = 20



    public static func recent(_ calls: [CoachTiming]) -> [CoachTiming] {
        calls.suffix(kept).filter { call in
            (0...(Int.max / kept)).contains(call.inputTokens)
                && (0...(Int.max / kept)).contains(call.outputTokens)
                && (0...(Int64.max / Int64(kept))).contains(call.costKurus)
                && call.answerSeconds.isFinite && call.answerSeconds >= 0
                && call.writeSeconds.isFinite && call.writeSeconds >= 0
        }
    }


    public static func median(_ values: [Double]) -> Double? {
        let s = values.filter { $0.isFinite && $0 >= 0 }.sorted()
        guard !s.isEmpty else { return nil }
        let middle = s.count / 2
        if s.count % 2 == 1 { return s[middle] }
        let lower = s[middle - 1]
        return lower + (s[middle] - lower) / 2
    }
}
