import Foundation
import SharedKernel

public enum SchoolStudyError: Error, Equatable, Sendable {
    case invalidEntry, invalidLedger, staleEntry, retiredID, conflictingEdits
}



public struct SchoolStudyEntry: Codable, Equatable, Sendable {
    public let id: UUID
    public let day: String
    public let minutes: Int
    public let title: String

    public init(id: UUID, day: LocalDay, minutes: Int, title: String) throws {
        self.id = id
        self.day = day.description
        self.minutes = minutes
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        try validate()
    }

    func validate() throws {
        guard (try? CoachPilotState.day(fromKey: day)) != nil, (1...720).contains(minutes),
              !title.isEmpty, title.count <= 100, title == title.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw SchoolStudyError.invalidEntry
        }
    }
}



public struct SchoolStudyLedger: Codable, Equatable, Sendable {
    public private(set) var entries: [SchoolStudyEntry] = []
    public private(set) var deleted: [UUID] = []
    public init() {}

    public var isEmpty: Bool { entries.isEmpty && deleted.isEmpty }

    public func minutes(on day: LocalDay) -> Int {
        entries.filter { $0.day == day.description }.reduce(0) { $0 + $1.minutes }
    }

    func validate() throws {


        guard entries.count <= 8192, deleted.count <= 8192,
              Set(entries.map(\.id)).count == entries.count, Set(deleted).count == deleted.count,
              Set(entries.map(\.id)).isDisjoint(with: deleted) else { throw SchoolStudyError.invalidLedger }
        for entry in entries { try entry.validate() }
        let byDay = Dictionary(grouping: entries, by: \.day)
        guard byDay.values.allSatisfy({ $0.reduce(0) { $0 + $1.minutes } <= 1440 }) else {
            throw SchoolStudyError.invalidLedger
        }
    }

    private mutating func canonicalize() {
        entries.sort { $0.id.uuidString < $1.id.uuidString }
        deleted.sort { $0.uuidString < $1.uuidString }
    }

    fileprivate mutating func save(_ entry: SchoolStudyEntry, expected: SchoolStudyEntry?) throws -> Bool {
        try entry.validate()
        guard !deleted.contains(entry.id) else { throw SchoolStudyError.retiredID }
        let old = entries.first { $0.id == entry.id }


        if old == entry { return false }
        guard old == expected, expected == nil || expected?.id == entry.id else { throw SchoolStudyError.staleEntry }
        var next = self
        next.entries.removeAll { $0.id == entry.id }
        next.entries.append(entry)
        next.canonicalize()
        try next.validate()
        self = next
        return true
    }

    fileprivate mutating func remove(_ expected: SchoolStudyEntry) throws -> Bool {
        if deleted.contains(expected.id) { return false }
        guard entries.first(where: { $0.id == expected.id }) == expected else { throw SchoolStudyError.staleEntry }
        var next = self
        next.entries.removeAll { $0.id == expected.id }
        next.deleted.append(expected.id)
        next.canonicalize()
        try next.validate()
        self = next
        return true
    }





    static func joined(base: SchoolStudyLedger?, local: SchoolStudyLedger?, remote: SchoolStudyLedger?) throws -> SchoolStudyLedger {
        let b = base ?? .init(), l = local ?? .init(), r = remote ?? .init()
        for ledger in [b, l, r] { try ledger.validate() }
        let before = Dictionary(uniqueKeysWithValues: b.entries.map { ($0.id, $0) })
        let left = Dictionary(uniqueKeysWithValues: l.entries.map { ($0.id, $0) })
        let right = Dictionary(uniqueKeysWithValues: r.entries.map { ($0.id, $0) })
        let bd = Set(b.deleted), ld = Set(l.deleted), rd = Set(r.deleted)
        let ids = Set(before.keys).union(left.keys).union(right.keys).union(bd).union(ld).union(rd)
        var out = SchoolStudyLedger()
        for id in ids {
            let old = before[id], a = left[id], c = right[id]
            if bd.contains(id) { out.deleted.append(id); continue }
            if ld.contains(id) || rd.contains(id) {



                let other = ld.contains(id) ? c : a
                guard other == nil || other == old else { throw SchoolStudyError.conflictingEdits }
                out.deleted.append(id)
                continue
            }
            if old != nil && (a == nil || c == nil) { throw SchoolStudyError.conflictingEdits }
            let chosen: SchoolStudyEntry?
            if a == c { chosen = a }
            else if a == old { chosen = c }
            else if c == old { chosen = a }
            else { throw SchoolStudyError.conflictingEdits }
            if let chosen { out.entries.append(chosen) }
        }
        out.canonicalize()
        try out.validate()
        return out
    }
}



public struct AcademicStudyTotals: Equatable, Sendable {
    public let tusMinutes: Int?
    public let schoolMinutes: Int
    public var combinedRecordedMinutes: Int? {
        guard let tusMinutes, tusMinutes >= 0 else { return nil }
        let sum = tusMinutes.addingReportingOverflow(schoolMinutes)
        return sum.overflow ? nil : sum.partialValue
    }
}

extension CoachPilotState {
    public func schoolStudyMinutes(on day: LocalDay) -> Int { schoolStudy?.minutes(on: day) ?? 0 }

    public func academicStudyTotals(on day: LocalDay, recordedTUSMinutes: Int?) -> AcademicStudyTotals {
        .init(tusMinutes: recordedTUSMinutes, schoolMinutes: schoolStudyMinutes(on: day))
    }

    @discardableResult
    public mutating func saveSchoolStudy(_ entry: SchoolStudyEntry, expected: SchoolStudyEntry? = nil,
                                          operationID: OperationID) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        var next = schoolStudy ?? .init()
        guard try next.save(entry, expected: expected) else { return false }
        schoolStudy = next
        remember(operationID)
        return true
    }

    @discardableResult
    public mutating func removeSchoolStudy(_ expected: SchoolStudyEntry, operationID: OperationID) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        var next = schoolStudy ?? .init()
        guard try next.remove(expected) else { return false }
        schoolStudy = next
        remember(operationID)
        return true
    }
}

extension SchoolStudyLedger {



    public func matching(on day: LocalDay, title: String, minutes: Int? = nil) -> [SchoolStudyEntry] {
        let key = SchoolStudyEntry.key(title)
        return entries.filter {
            $0.day == day.description && SchoolStudyEntry.key($0.title) == key
                && (minutes == nil || $0.minutes == minutes)
        }
    }




    fileprivate static func undo(before: SchoolStudyLedger?, after: SchoolStudyLedger?, newID: (UUID) -> UUID?) throws -> SchoolStudyLedger {
        let b = before ?? .init(), a = after ?? .init()
        try b.validate(); try a.validate()
        let oldIDs = Set(b.entries.map(\.id)), currentIDs = Set(a.entries.map(\.id))
        let retired = Set(b.deleted).union(a.deleted).union(currentIDs.subtracting(oldIDs))
        var out = SchoolStudyLedger()
        out.deleted = Array(retired)
        var occupied = oldIDs.union(currentIDs).union(retired)
        for entry in b.entries {
            if currentIDs.contains(entry.id) {
                out.entries.append(entry)
            } else {
                guard retired.contains(entry.id), let d = try? CoachPilotState.day(fromKey: entry.day) else {
                    throw SchoolStudyError.conflictingEdits
                }
                guard let id = newID(entry.id), occupied.insert(id).inserted else { throw SchoolStudyError.conflictingEdits }
                out.entries.append(try .init(id: id, day: d, minutes: entry.minutes, title: entry.title))
            }
        }
        out.canonicalize()
        try out.validate()
        return out
    }
}

extension SchoolStudyEntry {
    fileprivate static func key(_ title: String) -> String {
        title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr_TR"))
    }



    public static func reportedID(on day: LocalDay, title: String, minutes: Int) -> UUID? {
        let normalized = key(title)
        return stableID("school-report|\(day.description)|\(minutes)|\(normalized.utf8.count)|\(normalized)")
    }


    public static func restoredID(for retired: UUID) -> UUID? {
        stableID("school-restore|\(retired.uuidString)")
    }

    private static func stableID(_ text: String) -> UUID? {
        var a: UInt64 = 0xcbf29ce484222325, b: UInt64 = 0x84222325cbf29ce4
        for byte in text.utf8 {
            a ^= UInt64(byte); a = a &* 0x100000001b3
            b ^= UInt64(byte); b = b &* 0x100000001b3 &+ 7
        }
        let h = Array(String(format: "%016llx%016llx", a, b))
        guard h.count == 32 else { return nil }
        return UUID(uuidString: [String(h[0..<8]), String(h[8..<12]), String(h[12..<16]), String(h[16..<20]), String(h[20..<32])].joined(separator: "-"))
    }



    public var coachStamp: String {
        "school|\(id.uuidString)|\(day)|\(minutes)|\(title.utf8.count)|\(title)"
    }
}

extension CoachPilotState {




    public func preservingSchoolStudyUndo(after: CoachPilotState, newID: (UUID) -> UUID? = { SchoolStudyEntry.restoredID(for: $0) }) throws -> CoachPilotState {
        guard schoolStudy != after.schoolStudy else { return self }
        var previous = self
        previous.schoolStudy = try SchoolStudyLedger.undo(before: schoolStudy, after: after.schoolStudy, newID: newID)
        for id in after.appliedOperations where !previous.appliedOperations.contains(id) {
            previous.remember(OperationID(id))
        }
        return previous
    }



    public func schoolStudyAddStamp(on day: LocalDay, title: String, minutes: Int, separate: Bool) -> String? {
        guard (1...720).contains(minutes) else { return nil }
        let matches = (schoolStudy ?? .init()).matching(on: day, title: title, minutes: minutes)
        if !separate {
            guard matches.isEmpty, let id = SchoolStudyEntry.reportedID(on: day, title: title, minutes: minutes),
                  schoolStudy?.deleted.contains(id) != true, schoolStudy?.entries.contains(where: { $0.id == id }) != true else { return nil }
        }
        return "school-add|" + matches.map(\.coachStamp).sorted().map { "\($0.utf8.count):\($0)" }.joined()
    }

    public func schoolStudyTarget(on day: LocalDay, title: String, originalMinutes: Int?) -> SchoolStudyEntry? {
        let matches = (schoolStudy ?? .init()).matching(on: day, title: title, minutes: originalMinutes)
        return matches.count == 1 ? matches[0] : nil
    }
}
