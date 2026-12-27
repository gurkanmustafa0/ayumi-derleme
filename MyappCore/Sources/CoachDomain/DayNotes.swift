import Foundation
import SharedKernel





extension CoachPilotState {
    public struct DayNotes: Codable, Equatable, Sendable {

        public var obstacle: String?

        public var ifThen: String?

        public var closed: Bool?

        public var firstTomorrow: String?

        public var closingNote: String?

        public init(obstacle: String? = nil, ifThen: String? = nil, closed: Bool? = nil,
                    firstTomorrow: String? = nil, closingNote: String? = nil) {
            self.obstacle = obstacle
            self.ifThen = ifThen
            self.closed = closed
            self.firstTomorrow = firstTomorrow
            self.closingNote = closingNote
        }

        var isEmpty: Bool {
            obstacle == nil && ifThen == nil && closed != true && firstTomorrow == nil && closingNote == nil
        }

        func validate() throws {
            for t in [obstacle, ifThen, firstTomorrow, closingNote].compactMap({ $0 }) {
                guard (try? DayNotes.clean(t)) == t else { throw CoachPilotError.invalidRecord("notes") }
            }
        }

        public static let textLimit = 160



        public static func clean(_ text: String?) throws -> String? {
            guard let text else { return nil }
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { return nil }
            guard t.count <= textLimit,
                  !t.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                throw CoachPilotError.invalidRecord("notes")
            }
            return t
        }
    }

    public func notes(for day: LocalDay) -> DayNotes {
        record(for: day).notes ?? DayNotes()
    }


    public mutating func setMorning(obstacle: String?, ifThen: String?, on day: LocalDay,
                                    operationID: OperationID) throws -> Bool {
        let o = try DayNotes.clean(obstacle), p = try DayNotes.clean(ifThen)
        return change(day, operationID) { r in
            var n = r.notes ?? DayNotes()
            n.obstacle = o
            n.ifThen = p
            r.notes = n.isEmpty ? nil : n
        }
    }



    public mutating func closeDay(firstTomorrow: String?, note: String?, on day: LocalDay,
                                  operationID: OperationID) throws -> Bool {
        let f = try DayNotes.clean(firstTomorrow), c = try DayNotes.clean(note)
        return change(day, operationID) { r in
            var n = r.notes ?? DayNotes()
            n.closed = true
            n.firstTomorrow = f
            n.closingNote = c
            r.notes = n
        }
    }


    public mutating func reopenDay(_ day: LocalDay, operationID: OperationID) -> Bool {
        change(day, operationID) { r in
            guard var n = r.notes else { return }
            n.closed = nil
            n.firstTomorrow = nil
            n.closingNote = nil
            r.notes = n.isEmpty ? nil : n
        }
    }
}




public enum DayClose {
    static let goodLabel = "İyi: "
    static let hardLabel = "Zor: "
    static let separator = " · "

    public static let answerLimit = 70

    public static func note(good: String, hard: String) -> String? {
        func clean(_ s: String) -> String {
            let one = s.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
            return String(one.prefix(answerLimit))
        }
        let g = clean(good), h = clean(hard)
        var parts: [String] = []
        if !g.isEmpty { parts.append(goodLabel + g) }
        if !h.isEmpty { parts.append(hardLabel + h) }
        return parts.isEmpty ? nil : parts.joined(separator: separator)
    }



    public static func answers(_ note: String?) -> (good: String, hard: String) {
        guard let note, !note.isEmpty else { return ("", "") }
        if note.hasPrefix(hardLabel) { return ("", String(note.dropFirst(hardLabel.count))) }
        guard note.hasPrefix(goodLabel) else { return (note, "") }
        let rest = String(note.dropFirst(goodLabel.count))
        if let r = rest.range(of: separator + hardLabel) {
            return (String(rest[..<r.lowerBound]), String(rest[r.upperBound...]))
        }
        return (rest, "")
    }
}
