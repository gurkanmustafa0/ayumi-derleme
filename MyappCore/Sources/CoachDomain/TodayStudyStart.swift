import Foundation

















public enum TodayStudyStart: Equatable, Sendable {
    case resume(book: String?, sameAsTask: Bool)
    case start(book: UUID, phase: Phase?, topic: UUID?)
    case goToTUS



    public enum Phase: String, CaseIterable, Equatable, Sendable {
        case bookFilling, video, firstLearning, activeRecall, questions, errorAnalysis, review
    }

    public struct Topic: Equatable, Sendable {
        public let id: UUID
        public let title: String
        public init(id: UUID, title: String) {
            self.id = id
            self.title = title
        }
    }



    public struct Book: Equatable, Sendable {
        public let id: UUID
        public let names: [String]
        public let topics: [Topic]
        public let fillFirst: Bool
        public init(id: UUID, names: [String], topics: [Topic] = [], fillFirst: Bool = false) {
            self.id = id
            self.names = names
            self.topics = topics
            self.fillFirst = fillFirst
        }
    }



    public struct OpenSession: Equatable, Sendable {
        public let book: UUID?
        public let title: String?
        public init(book: UUID?, title: String?) {
            self.book = book
            self.title = title
        }
    }


    static let fillerWords: Set<String> = [
        "tus", "calis", "calisma", "calismasi", "oku", "okuma", "ders", "dersi", "kitap", "kitabi",
        "not", "notu", "notlar", "notlari", "konu", "konusu", "konulari",
    ]



    static let phaseWords: [String: Phase] = [
        "tekrar": .review, "tekrari": .review, "tekrarlar": .review, "tekrarlari": .review,
        "soru": .questions, "sorular": .questions, "sorulari": .questions, "sorusu": .questions,
        "coz": .questions, "cozme": .questions, "cozum": .questions, "cozumu": .questions,
        "video": .video, "videolar": .video, "videolari": .video, "videosu": .video,
        "doldur": .video, "doldurma": .video, "dolum": .video,
    ]


    static let phasePairs: [[String]: Phase] = [
        ["yanlis", "analizi"]: .errorAnalysis, ["yanlis", "analiz"]: .errorAnalysis,
        ["aktif", "hatirlama"]: .activeRecall, ["ilk", "ogrenme"]: .firstLearning,
    ]

    public static func decide(taskTitle: String, open: OpenSession?, books: [Book]) -> TodayStudyStart {
        var matched: [Book] = []
        for book in books where !matched.contains(where: { $0.id == book.id }) && LessonChain.links(taskTitle, to: book.names) {
            matched.append(book)
        }
        let book: Book? = matched.count == 1 ? matched[0] : nil
        if let open {
            let same = book != nil && open.book == book?.id
            return .resume(book: open.title, sameAsTask: same)
        }
        guard let book else { return .goToTUS }
        return verifiedStart(TaskShaping.words(taskTitle), book: book) ?? .goToTUS
    }


    private static func verifiedStart(_ title: [String], book: Book) -> TodayStudyStart? {


        let names = book.names.map(TaskShaping.words).filter { !$0.isEmpty }.sorted { $0.count > $1.count }
        var segments: [[String]] = [title]
        if let name = names.first(where: { range(of: $0, in: title) != nil }) {
            segments = cut(name, from: segments)
        } else if names.contains(where: { range(of: title, in: $0) != nil }) {
            segments = []
        } else {
            return nil
        }

        var topic: UUID?
        let topics = book.topics.filter { t in
            let words = TaskShaping.words(t.title)
            let named = words.contains { !fillerWords.contains($0) && phaseWords[$0] == nil }
            return named && segments.contains { range(of: words, in: $0) != nil }
        }
        if topics.count > 1 { return nil }
        if let only = topics.first {
            topic = only.id
            segments = cut(TaskShaping.words(only.title), from: segments)
        }

        var phases: Set<Phase> = []
        for segment in segments {
            var i = 0
            while i < segment.count {
                if i + 1 < segment.count, let p = phasePairs[[segment[i], segment[i + 1]]] {
                    phases.insert(p)
                    i += 2
                } else if let p = phaseWords[segment[i]] {
                    phases.insert(p)
                    i += 1
                } else if fillerWords.contains(segment[i]) {
                    i += 1
                } else {
                    return nil
                }
            }
        }
        if phases.count > 1 { return nil }
        let phase = phases.first

        if book.fillFirst, let phase, phase != .video { return nil }
        return .start(book: book.id, phase: phase, topic: topic)
    }

    private static func range(of part: [String], in words: [String]) -> Range<Int>? {
        guard !part.isEmpty, part.count <= words.count else { return nil }
        for start in 0...(words.count - part.count) where Array(words[start..<(start + part.count)]) == part {
            return start..<(start + part.count)
        }
        return nil
    }


    private static func cut(_ part: [String], from segments: [[String]]) -> [[String]] {
        var out: [[String]] = []
        var done = false
        for segment in segments {
            if !done, let r = range(of: part, in: segment) {
                out.append(Array(segment[..<r.lowerBound]))
                out.append(Array(segment[r.upperBound...]))
                done = true
            } else {
                out.append(segment)
            }
        }
        return out.filter { !$0.isEmpty }
    }

    public var label: String {
        switch self {
        case .resume(let book, let same):
            if same { return "Devam" }
            guard let book, !book.isEmpty else { return "Açık oturuma dön" }
            return "\(book) oturumuna dön"
        case .start: return "Başlat"
        case .goToTUS: return "TUS'a geç"
        }
    }
}
