import Foundation
import SharedKernel




extension LifePilotState {
    public static let maximumPieces = 60, maximumPieceMarks = 400, maximumPieceNote = 200
    public static let bpmRange = 30...300

    public struct DrumPiece: Codable, Equatable, Sendable, Identifiable {
        public struct Mark: Codable, Equatable, Sendable, Identifiable {
            public var id: UUID
            public var day: String

            public var bpm: Int
        }
        public var id: UUID
        public var title: String

        public var part: String?
        public var goalBPM: Int?
        public var hard: String?
        public var leftAt: String?
        public var next: String?
        public var marks: [Mark]
        public var finished: Bool?

        public init(id: UUID = UUID(), title: String, part: String? = nil, goalBPM: Int? = nil, hard: String? = nil, leftAt: String? = nil, next: String? = nil,
                    marks: [Mark] = [], finished: Bool? = nil) {
            self.id = id; self.title = title; self.part = part; self.goalBPM = goalBPM; self.hard = hard; self.leftAt = leftAt; self.next = next; self.marks = marks; self.finished = finished
        }

        public var name: String { title + (part.map { " · " + $0 } ?? "") }

        public var ordered: [Mark] { marks.enumerated().sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }.map(\.element) }
        public var best: Int? { marks.map(\.bpm).max() }


        public var progress: String? {
            let m = ordered
            guard let a = m.first, let b = m.last else { return nil }
            let days = Set(m.map(\.day)).count
            guard days > 1 else { return "\(b.bpm) BPM" }
            return a.bpm == b.bpm ? "\(b.bpm) BPM, \(days) çalışmadır aynı" : "\(a.bpm) → \(b.bpm) BPM, \(days) çalışmada"
        }


        public var nextStep: String? {
            if let next { return next }
            guard let last = ordered.last?.bpm else { return goalBPM.map { "Hedef \($0) BPM" } }
            guard let goal = goalBPM else { return "\(min(last + 5, LifePilotState.bpmRange.upperBound)) BPM'i dene" }
            return last >= goal ? "Hedef tempo tamam" : "\(min(last + 5, goal)) BPM'i dene (hedef \(goal))"
        }


        public var lastDay: String? { marks.map(\.day).max() }

        public var coachLine: String {
            var out = "Bateri parçası: " + name
            if let p = progress { out += "; " + p }
            if let hard { out += "; zor yeri: " + hard }
            if let leftAt { out += "; kaldığı yer: " + leftAt }
            if let n = nextStep { out += "; sonraki: " + n }
            return out
        }
    }

    static func pieceKey(_ p: DrumPiece) -> String { recipeKey(p.title) + "|" + recipeKey(p.part ?? "") }

    static func checkPiece(_ p: DrumPiece) throws {
        func note(_ s: String?, _ limit: Int) -> Bool { s.map { !$0.isEmpty && $0 == $0.trimmingCharacters(in: .whitespacesAndNewlines) && $0.count <= limit } ?? true }
        guard try cleanText(p.title, allowEmpty: false) == p.title, note(p.part, maximumTextLength), note(p.hard, maximumPieceNote),
              note(p.leftAt, maximumPieceNote), note(p.next, maximumPieceNote), p.goalBPM.map(bpmRange.contains) ?? true,
              p.marks.count <= maximumPieceMarks, Set(p.marks.map(\.id)).count == p.marks.count,
              p.marks.allSatisfy({ bpmRange.contains($0.bpm) }) else { throw LifePilotError.invalidInput("piece") }
        for m in p.marks { _ = try day(m.day) }
    }

    func validatePieces() throws {
        guard pieces.count <= Self.maximumPieces, Set(pieces.map(\.id)).count == pieces.count, Set(pieces.map(Self.pieceKey)).count == pieces.count else { throw LifePilotError.invalidRecord("piece") }
        for p in pieces { try Self.checkPiece(p) }
    }

    public func piece(_ id: UUID) -> DrumPiece? { pieces.first { $0.id == id } }


    public var sortedPieces: [DrumPiece] {
        pieces.enumerated().sorted { a, b in
            let x = (a.element.finished == true ? 1 : 0, b.element.finished == true ? 1 : 0)
            if x.0 != x.1 { return x.0 < x.1 }
            let d = (a.element.lastDay ?? "9999", b.element.lastDay ?? "9999")
            return d.0 != d.1 ? d.0 > d.1 : a.offset > b.offset
        }.map(\.element)
    }


    public mutating func savePiece(_ piece: DrumPiece, operationID: OperationID) throws -> Bool {
        func clean(_ s: String?) -> String? { s.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 } }
        var p = piece
        do { p.title = try Self.cleanText(piece.title, allowEmpty: false) } catch { throw LifePilotError.invalidInput("pieceName") }
        p.part = clean(p.part); p.hard = clean(p.hard); p.leftAt = clean(p.leftAt); p.next = clean(p.next)
        if p.finished == false { p.finished = nil }
        let there = self.piece(p.id)
        p.marks = there?.marks ?? []
        try Self.checkPiece(p)
        guard !pieces.contains(where: { $0.id != p.id && Self.pieceKey($0) == Self.pieceKey(p) }) else { throw LifePilotError.invalidInput("pieceDuplicate") }
        guard there != nil || pieces.count < Self.maximumPieces else { throw LifePilotError.invalidInput("tooManyPieces") }
        return try once(operationID) { s in
            if let i = s.pieces.firstIndex(where: { $0.id == p.id }) { s.pieces[i] = p } else { s.pieces.append(p) }
        }
    }



    public mutating func markPiece(_ id: UUID, bpm: Int, on day: LocalDay, markID: UUID = UUID(), operationID: OperationID) throws -> Bool {
        guard Self.bpmRange.contains(bpm) else { throw LifePilotError.invalidInput("bpm") }
        guard let p = piece(id) else { throw LifePilotError.unknownRecord }
        let same = p.marks.firstIndex { $0.day == day.description }
        guard same != nil || p.marks.count < Self.maximumPieceMarks else { throw LifePilotError.invalidInput("tooManyMarks") }
        return try once(operationID) { s in
            guard let i = s.pieces.firstIndex(where: { $0.id == id }) else { return }
            if let same { s.pieces[i].marks[same].bpm = bpm } else { s.pieces[i].marks.append(.init(id: markID, day: day.description, bpm: bpm)) }
        }
    }

    public mutating func removePieceMark(_ mark: UUID, of id: UUID, operationID: OperationID) throws -> Bool {
        guard piece(id)?.marks.contains(where: { $0.id == mark }) == true else { throw LifePilotError.unknownRecord }
        return try once(operationID) { s in if let i = s.pieces.firstIndex(where: { $0.id == id }) { s.pieces[i].marks.removeAll { $0.id == mark } } }
    }

    public mutating func removePiece(_ id: UUID, operationID: OperationID) throws -> Bool {
        guard piece(id) != nil else { throw LifePilotError.unknownRecord }
        return try once(operationID) { s in s.pieces.removeAll { $0.id == id } }
    }


    public var pieceLines: [String] { sortedPieces.filter { $0.finished != true }.prefix(4).map(\.coachLine) }
}
