import Foundation
import SharedKernel


















public enum AheadPlan {


    public static let maxDaysAhead = 366

    public enum Kind: String, CaseIterable, Sendable {
        case internship, appointment, sport, tus, drums, other

        public var title: String {
            switch self {
            case .internship: return "Staj"
            case .appointment: return "Randevu"
            case .sport: return "Spor"
            case .tus: return "TUS"
            case .drums: return "Bateri"
            case .other: return "Diğer"
            }
        }

        var module: OwnerModule { self == .tus ? .study : .life }



        var isFixedWhenTimed: Bool { self == .internship || self == .appointment }
    }

    public struct Item: Equatable, Sendable {
        public var kind: Kind
        public var title: String

        public var minutes: Int


        public var start: Int?

        public init(kind: Kind, title: String? = nil, minutes: Int, start: Int? = nil) {
            self.kind = kind
            let given = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.title = given.isEmpty ? kind.title : given
            self.minutes = minutes
            self.start = start
        }
    }


    public struct Row: Equatable, Sendable {
        public let id: UUID
        public let title: String
        public let minutes: Int
        public let start: Int?

        public let fixed: Bool


        public let editable: Bool
        public let isStudy: Bool
    }

    public enum Problem: Error, Equatable, Sendable {

        case notFuture

        case tooFar
        case title, minutes, time


        case notAhead


        case editedSince



        case onCalendar



        case noOriginal




        case calendarUnverified
    }

    public static let minuteRange = 5...720

    public static func checkDay(_ day: LocalDay, today: LocalDay) throws {
        let ahead = day.days(since: today)
        guard ahead >= 1 else { throw Problem.notFuture }
        guard ahead <= maxDaysAhead else { throw Problem.tooFar }
    }

    static func check(_ item: Item) throws -> String {
        let title: String
        do { title = try DayIntent.cleanTitle(item.title) } catch { throw Problem.title }
        guard minuteRange.contains(item.minutes) else { throw Problem.minutes }
        if let s = item.start {
            guard s >= MinuteRange.rolloverMinute, s + item.minutes <= MinuteRange.maxEnd else { throw Problem.time }
        }
        return title
    }













    static let kindTagMark: (UInt8, UInt8) = (0x4B, 0x1D)

    static func code(_ kind: Kind) -> UInt8 {
        switch kind {
        case .internship: return 1
        case .appointment: return 2
        case .sport: return 3
        case .tus: return 4
        case .drums: return 5
        case .other: return 6
        }
    }




    public static func lineID(_ base: UUID, kind: Kind) -> UUID {
        var u = DayIntent.aheadTaskID(base).uuid
        (u.10, u.11, u.12) = (kindTagMark.0, kindTagMark.1, code(kind))
        return UUID(uuid: u)
    }



    public static func taggedKind(_ id: UUID) -> Kind? {
        guard DayIntent.isAheadTaskID(id) else { return nil }
        let u = id.uuid
        guard u.10 == kindTagMark.0, u.11 == kindTagMark.1 else { return nil }
        return Kind.allCases.first { code($0) == u.12 }
    }




    static func kind(ofUntagged module: String, fixed: Bool) -> Kind {
        if module == Codes.module(.study) { return .tus }
        return fixed ? .appointment : .other
    }



    public static func sameLine(_ a: UUID, _ b: UUID) -> Bool {
        let x = a.uuid, y = b.uuid
        return [x.0, x.1, x.2, x.3, x.4, x.5, x.6, x.7, x.8, x.9] == [y.0, y.1, y.2, y.3, y.4, y.5, y.6, y.7, y.8, y.9]
    }





    static func claudeDigest(_ item: Item) -> (UInt8, UInt8, UInt8) {
        let start: String = item.start.map(String.init) ?? "-"
        let text: String = "\(code(item.kind))|\(item.title)|\(item.minutes)|\(start)"
        var hash: UInt32 = 2_166_136_261
        for byte in text.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return (UInt8(truncatingIfNeeded: hash >> 16), UInt8(truncatingIfNeeded: hash >> 8), UInt8(truncatingIfNeeded: hash))
    }



    static func claudeLineID(_ requestID: UUID, item: Item) -> UUID {
        var u = lineID(requestID, kind: item.kind).uuid
        (u.13, u.14, u.15) = claudeDigest(item)
        return UUID(uuid: u)
    }







    static func isAsClaudeLeft(_ id: UUID, _ item: Item) -> Bool {
        guard taggedKind(id) == item.kind else { return false }
        let u = id.uuid, d = claudeDigest(item)
        return u.13 == d.0 && u.14 == d.1 && u.15 == d.2
    }
}

extension CoachPilotState {


    public func aheadRows(on day: LocalDay) -> [AheadPlan.Row] {
        let r = record(for: day)
        var lockStart: [UUID: Int] = [:]
        for l in r.locks { lockStart[l.taskID] = l.start }
        let tasks = r.tasks.map { t in
            AheadPlan.Row(id: t.id, title: t.title, minutes: t.minutes, start: lockStart[t.id], fixed: false,
                          editable: DayIntent.isAheadTaskID(t.id), isStudy: t.module == Codes.module(.study))
        }
        let blocks = r.fixed.map { b in
            AheadPlan.Row(id: b.id, title: b.title, minutes: b.end - b.start, start: b.start, fixed: true,
                          editable: DayIntent.isAheadTaskID(b.id), isStudy: false)
        }
        let all = blocks + tasks
        return all.enumerated().sorted { a, b in
            let x = a.element.start ?? Int.max, y = b.element.start ?? Int.max
            return x != y ? x < y : a.offset < b.offset
        }.map(\.element)
    }



    public func plannedRows(on day: LocalDay) -> [(row: AheadPlan.Row, weekly: Bool)] {
        let own = aheadRows(on: day), kept = Set(fixedBlocks(on: day).map(\.id))
        let weekly = weeklyFixed(on: day).filter { kept.contains($0.id) }.map {
            AheadPlan.Row(id: $0.id, title: $0.title, minutes: $0.end - $0.start, start: $0.start, fixed: true, editable: false, isStudy: false)
        }
        let all = weekly.map { (row: $0, weekly: true) } + own.map { (row: $0, weekly: false) }
        return all.enumerated().sorted { a, b in
            let x = a.element.row.start ?? Int.max, y = b.element.row.start ?? Int.max
            return x != y ? x < y : a.offset < b.offset
        }.map(\.element)
    }



    public func aheadItem(_ id: UUID, on day: LocalDay) -> AheadPlan.Item? {
        guard DayIntent.isAheadTaskID(id) else { return nil }
        let r = record(for: day)
        let tagged: AheadPlan.Kind? = AheadPlan.taggedKind(id)
        if let b = r.fixed.first(where: { $0.id == id }) {
            let kind: AheadPlan.Kind = tagged ?? AheadPlan.kind(ofUntagged: Codes.module(.life), fixed: true)
            return .init(kind: kind, title: b.title, minutes: b.end - b.start, start: b.start)
        }
        guard let t = r.tasks.first(where: { $0.id == id }) else { return nil }
        let start = r.locks.first { $0.taskID == id }?.start
        let kind: AheadPlan.Kind = tagged ?? AheadPlan.kind(ofUntagged: t.module, fixed: false)
        return .init(kind: kind, title: t.title, minutes: t.minutes, start: start)
    }





    public func aheadWarnings(_ item: AheadPlan.Item, on day: LocalDay, editing id: UUID? = nil) -> [String] {
        var out: [String] = []
        let name = item.title
        for i in routine?.items ?? [] where i.isDue(on: day) && Self.sameFixedName(i.task.title, name) {
            out.append("Her gün gelen “\(i.task.title)” o gün ayrıca eklenmez; yerine bu iş kalır.")
            break
        }
        if weeklyFixed(on: day).contains(where: { Self.sameFixedName($0.title, name) }) {
            out.append("O gün haftalık sabit “\(name)” zaten var.")
        }
        let r = record(for: day)
        let lines = r.tasks.map { ($0.id, $0.title) } + r.fixed.map { ($0.id, $0.title) }
        if lines.contains(where: { $0.0 != id && Self.sameFixedName($0.1, name) }) {
            out.append("O gün “\(name)” zaten planlı.")
        }
        return out
    }




    @discardableResult
    public mutating func addAhead(_ item: AheadPlan.Item, on day: LocalDay, today: LocalDay, id: UUID = UUID(),
                                  operationID: OperationID) throws -> Bool {
        try AheadPlan.checkDay(day, today: today)
        let title = try AheadPlan.check(item)
        let wanted = AheadPlan.Item(kind: item.kind, title: title, minutes: item.minutes, start: item.start)
        let same = aheadRows(on: day).contains { row in
            guard row.editable, let there = aheadItem(row.id, on: day) else { return false }
            return Self.sameAhead(there, wanted)
        }
        guard !same else { return false }
        return write(wanted, id: AheadPlan.lineID(id, kind: wanted.kind), replacing: nil, on: day,
                     operationID: operationID)
    }












    @discardableResult
    public mutating func updateAhead(_ id: UUID, to item: AheadPlan.Item, on day: LocalDay, today: LocalDay,
                                     operationID: OperationID,
                                     calendar: (UUID) -> AheadPlan.CalendarState = { _ in .free }) throws -> Bool {
        try AheadPlan.checkDay(day, today: today)
        guard let old = aheadItem(id, on: day), !record(for: day).completed.contains(where: { $0.taskID == id })
        else { throw AheadPlan.Problem.notAhead }
        let title = try AheadPlan.check(item)
        let wanted = AheadPlan.Item(kind: item.kind, title: title, minutes: item.minutes, start: item.start)
        guard !(Self.sameAhead(old, wanted) && old.title == wanted.title) else { return false }
        let newID: UUID = AheadPlan.taggedKind(id) == wanted.kind ? id : AheadPlan.lineID(id, kind: wanted.kind)
        if newID != id { try AheadPlan.requireOffCalendar(calendar(id)) }
        return write(wanted, id: newID, replacing: id, on: day, operationID: operationID)
    }


    @discardableResult
    public mutating func removeAhead(_ id: UUID, on day: LocalDay, today: LocalDay,
                                     operationID: OperationID) throws -> Bool {
        try AheadPlan.checkDay(day, today: today)
        guard aheadItem(id, on: day) != nil, !record(for: day).completed.contains(where: { $0.taskID == id })
        else { throw AheadPlan.Problem.notAhead }
        return change(day, operationID) { r in Self.clear(id, in: &r) }
    }





    public mutating func markDone(_ taskID: RecordID, start: Int, end: Int, on day: LocalDay, today: LocalDay,
                                  operationID: OperationID) throws -> Bool {
        guard day <= today else { throw CoachPilotError.invalidRecord("notYet") }
        return try markDone(taskID, start: start, end: end, on: day, operationID: operationID)
    }


    public mutating func markDoneSaid(_ taskID: RecordID, minutes: Int, on day: LocalDay, today: LocalDay,
                                      operationID: OperationID) throws -> Bool {
        guard day <= today else { throw CoachPilotError.invalidRecord("notYet") }
        return try markDoneSaid(taskID, minutes: minutes, on: day, operationID: operationID)
    }


    public mutating func markFixed(_ id: UUID, _ mark: FixedMark?, on day: LocalDay, today: LocalDay,
                                   operationID: OperationID) throws -> Bool {
        guard day <= today else { throw CoachPilotError.invalidRecord("notYet") }
        return markFixed(id, mark, on: day, operationID: operationID)
    }






    func withoutAheadDuplicates(_ due: [TaskRecord], on day: LocalDay) -> [TaskRecord] {
        let r = record(for: day)
        let ahead = (r.tasks.map { ($0.id, $0.title) } + r.fixed.map { ($0.id, $0.title) })
            .filter { DayIntent.isAheadTaskID($0.0) }.map(\.1)
        guard !ahead.isEmpty else { return due }
        return due.filter { copy in !ahead.contains { Self.sameFixedName($0, copy.title) } }
    }



    static func sameAhead(_ a: AheadPlan.Item, _ b: AheadPlan.Item) -> Bool {
        let fixedA = a.start != nil && a.kind.isFixedWhenTimed, fixedB = b.start != nil && b.kind.isFixedWhenTimed
        return fixedA == fixedB && a.kind == b.kind && sameFixedName(a.title, b.title)
            && a.minutes == b.minutes && a.start == b.start
    }

    static func clear(_ id: UUID, in r: inout DayRecord) {
        r.tasks.removeAll { $0.id == id }
        r.locks.removeAll { $0.taskID == id }
        r.fixed.removeAll { $0.id == id }
        if var marks = r.fixedMarks {
            marks[id.uuidString] = nil
            r.fixedMarks = marks.isEmpty ? nil : marks
        }
    }




    private mutating func write(_ item: AheadPlan.Item, id: UUID, replacing old: UUID?, on day: LocalDay,
                                operationID: OperationID) -> Bool {
        let gone: UUID = old ?? id
        let r0 = record(for: day)
        let oldPriority = r0.tasks.first { $0.id == gone }?.priority
        let others = r0.tasks.filter { $0.id != gone && $0.id != id }.map(\.priority)
        let priority = oldPriority ?? (others.min().map { max($0 - 1, -10_000) } ?? 10)
        return change(day, operationID) { r in
            Self.clear(gone, in: &r)
            Self.clear(id, in: &r)
            if let s = item.start, item.kind.isFixedWhenTimed {
                r.fixed.append(BlockRecord(id: id, title: item.title, kind: .fixedObligation, start: s,
                                           end: s + item.minutes))
                return
            }
            r.tasks.append(TaskRecord(id: id, title: item.title, minutes: item.minutes, priority: priority,
                                      tier: .normal, module: item.kind.module))
            if let s = item.start {
                r.locks.append(TimedRecord(taskID: id, start: s, end: s + item.minutes))
            }
        }
    }
}
