import Foundation




public enum CoachImage {

    public static let maxEdge = 1024
    public static let jpegQuality = 0.7

    public static let maxBytes = 1_500_000



    public static func scaledSize(width: Double, height: Double, maxEdge: Int = maxEdge) -> (width: Int, height: Int)? {
        guard width.isFinite, height.isFinite, width >= 1, height >= 1 else { return nil }
        let longer = max(width, height)
        let scale = min(1, Double(maxEdge) / longer)
        return (max(1, Int((width * scale).rounded())), max(1, Int((height * scale).rounded())))
    }
}




public enum CoachPreparedPrompt {

    public static let studyLineLimit = 8
    public static let lineLength = 160

    static func clip(_ lines: [String], _ limit: Int) -> [String] {
        lines.prefix(limit).map { line in
            let one = line.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            return one.count <= lineLength ? one : String(one.prefix(lineLength - 1)) + "…"
        }.filter { !$0.isEmpty }
    }


    public static func nightQuiz(studyLines: [String]) -> String? {
        let lines = clip(studyLines, studyLineLimit)
        guard !lines.isEmpty else { return nil }
        return "Gece soruları: bugün çalıştığım konulardan bana 5 soru sor. Soruları tek tek, TUS tarzında "
            + "(5 şıklı) sor; cevabımı bekle, sonra doğrusunu ve kısa nedenini söyle. Bugünkü çalışmalarım:\n"
            + lines.map { "- " + $0 }.joined(separator: "\n")
    }


    public static func weeklyReview(reportLines: [String]) -> String {
        let lines = clip(reportLines, 16)
        var text = "Haftaya bakalım: bu hafta neler iyi gitti, nerede zorlandım? Önce bana kısa bir soru sor, "
            + "sonra gelecek hafta için tek somut değişiklik öner."
        if !lines.isEmpty { text += " Haftalık raporum:\n" + lines.map { "- " + $0 }.joined(separator: "\n") }
        return text
    }
}



public struct AppIssueList: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable, Identifiable {
        public let id: UUID
        public let text: String
        public let at: Date
    }

    public private(set) var items: [Item] = []
    public static let limit = 50

    public init() {}



    @discardableResult
    public mutating func add(_ texts: [String], at now: Date, makeID: () -> UUID = { UUID() }) -> Int {
        var added = 0
        for raw in texts {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = MemoryPilotState.normalized(t)
            guard !t.isEmpty, !items.contains(where: { MemoryPilotState.normalized($0.text) == key }) else { continue }
            items.append(Item(id: makeID(), text: t, at: now))
            added += 1
        }
        if items.count > Self.limit { items.removeFirst(items.count - Self.limit) }
        return added
    }

    public mutating func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }


    public var newestFirst: [Item] { items.reversed() }
}
