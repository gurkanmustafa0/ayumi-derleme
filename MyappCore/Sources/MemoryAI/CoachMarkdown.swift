import Foundation



public enum CoachMarkdown {
    public enum Block: Equatable, Sendable {
        case heading(level: Int, String)
        case bullet(depth: Int, String)
        case numbered(depth: Int, number: String, String)
        case table(header: [String], rows: [[String]])
        case code(String)
        case quote(String)
        case rule
        case text(String)
    }

    public static func blocks(_ source: String) -> [Block] {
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
                out.append(.code(code.joined(separator: "\n")))
            } else if t.isEmpty {
                flush()
            } else if t.contains("|"), i + 1 < lines.count, let columns = divider(lines[i + 1]), cells(t).count == columns {
                flush()
                let header = cells(t)
                var rows: [[String]] = []
                i += 2
                while i < lines.count, lines[i].contains("|"), !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {

                    var row = cells(lines[i].trimmingCharacters(in: .whitespaces))
                    if row.count > columns { row = Array(row[..<(columns - 1)]) + [row[(columns - 1)...].joined(separator: " | ")] }
                    while row.count < columns { row.append("") }
                    rows.append(row)
                    i += 1
                }
                i -= 1
                out.append(.table(header: header, rows: rows))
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

    public let answerSeconds: Double

    public let writeSeconds: Double
    public let inputTokens: Int
    public let outputTokens: Int
    public let costKurus: Int64

    public init(at: Date, model: String, answerSeconds: Double, writeSeconds: Double, inputTokens: Int, outputTokens: Int, costKurus: Int64,
                firstTextSeconds: Double? = nil) {
        self.firstTextSeconds = firstTextSeconds
        self.at = at; self.model = model; self.answerSeconds = answerSeconds; self.writeSeconds = writeSeconds
        self.inputTokens = inputTokens; self.outputTokens = outputTokens; self.costKurus = costKurus
    }

    public static let kept = 20

    public static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}
