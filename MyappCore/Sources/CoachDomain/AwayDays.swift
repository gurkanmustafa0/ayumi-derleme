import Foundation
import SharedKernel







extension CoachPilotState {
    public struct AwayDays: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID

        public var start: String
        public var end: String

        public var note: String?

        public init(id: UUID = UUID(), start: LocalDay, end: LocalDay, note: String? = nil) {
            self.id = id
            self.start = start.description
            self.end = end.description
            self.note = note
        }

        public func startDay() throws -> LocalDay { try CoachPilotState.day(fromKey: start) }
        public func endDay() throws -> LocalDay { try CoachPilotState.day(fromKey: end) }

        public func contains(_ day: LocalDay) -> Bool {
            guard let s = try? startDay(), let e = try? endDay() else { return false }
            return day >= s && day <= e
        }
    }

    public static let awayLimit = 100
    public static let awayLengths = 1...90
    public static let awayNoteLimit = 40


    public func away(on day: LocalDay) -> AwayDays? { (away ?? []).first { $0.contains(day) } }

    public func isAway(_ day: LocalDay) -> Bool { away(on: day) != nil }




    public func workoutDayTarget(_ target: Int, weekOf day: LocalDay) -> Int {
        guard (1...7).contains(target), let away, !away.isEmpty else { return target }
        let monday = day.startOfISOWeek
        guard let sunday = try? monday.adding(days: 6) else { return target }
        let intervals = away.filter { $0.start <= sunday.description && $0.end >= monday.description }
        guard !intervals.isEmpty else { return target }
        let off = (0..<7).filter { index in
            guard let key = (try? monday.adding(days: index))?.description else { return false }
            return intervals.contains { $0.start <= key && key <= $0.end }
        }.count
        return min(target, 7 - off)
    }


    public static func workoutWeekText(done: Int, target: Int) -> String {
        guard target > 0, (0...7).contains(done) else { return "\(done) antrenman" }
        let percent = Int((Double(done) * 100 / Double(target)).rounded())
        return "\(done)/\(target) · %\(percent)"
    }



    public func daysNotAway(since last: LocalDay, through today: LocalDay) -> Int {
        guard today > last else { return 0 }
        var count = 0, d = last
        for _ in 0..<min(today.days(since: last), 3660) {
            guard let next = try? d.adding(days: 1) else { break }
            d = next
            if !isAway(d) { count += 1 }
        }
        return count
    }



    public mutating func markAway(start: LocalDay, end: LocalDay, note: String?, operationID: OperationID) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        guard end >= start, Self.awayLengths.contains(end.days(since: start) + 1) else {
            throw CoachPilotError.invalidRecord("away")
        }
        let clean = try Self.cleanAwayNote(note)
        var list = away ?? []
        var s = start, e = end, keptNote = clean
        list.removeAll { a in
            guard let a0 = try? a.startDay(), let a1 = try? a.endDay(),
                  let before = try? s.adding(days: -1), let after = try? e.adding(days: 1),
                  a1 >= before, a0 <= after else { return false }
            s = min(s, a0); e = max(e, a1)
            if keptNote == nil { keptNote = a.note }
            return true
        }
        guard Self.awayLengths.upperBound * 4 >= e.days(since: s) + 1 else { throw CoachPilotError.invalidRecord("away") }
        list.append(AwayDays(start: s, end: e, note: keptNote))
        list.sort { $0.start < $1.start }
        guard list.count <= Self.awayLimit else { throw CoachPilotError.invalidRecord("away") }
        guard list != (away ?? []) else { return false }
        away = list
        remember(operationID)
        return true
    }


    public mutating func unmarkAway(id: UUID, operationID: OperationID) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        guard let list = away, list.contains(where: { $0.id == id }) else { return false }
        let rest = list.filter { $0.id != id }
        away = rest.isEmpty ? nil : rest
        remember(operationID)
        return true
    }

    static func cleanAwayNote(_ note: String?) throws -> String? {
        guard let t = note?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        guard t.count <= awayNoteLimit, !t.contains(where: { $0.isNewline }),
              !t.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw CoachPilotError.invalidRecord("away")
        }
        return t
    }

    func validateAway() throws {
        guard let list = away else { return }
        guard !list.isEmpty, list.count <= Self.awayLimit, Set(list.map(\.id)).count == list.count else {
            throw CoachPilotError.invalidRecord("away")
        }
        var lastEnd: LocalDay?
        for a in list {
            let s = try a.startDay(), e = try a.endDay()
            guard e >= s, e.days(since: s) < Self.awayLengths.upperBound * 4,
                  try Self.cleanAwayNote(a.note) == a.note else { throw CoachPilotError.invalidRecord("away") }
            if let lastEnd, s <= lastEnd { throw CoachPilotError.invalidRecord("away") }
            lastEnd = e
        }
    }
}
