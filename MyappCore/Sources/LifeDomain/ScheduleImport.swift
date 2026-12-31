import Foundation
import SharedKernel







public enum ScheduleImport {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case theory, practical, exam
        public var name: String { self == .theory ? "Teorik" : self == .practical ? "Pratik" : "Sınav" }
    }


    public struct Row: Equatable, Sendable {
        public var page: Int
        public var day: LocalDay?

        public var weekday: Int?
        public var start: Int?
        public var end: Int?
        public var title: String
        public var kind: Kind?

        public var code: String?

        public var unclear: String?
        public init(page: Int = 1, day: LocalDay?, weekday: Int? = nil, start: Int?, end: Int?, title: String, kind: Kind?,
                    code: String? = nil, unclear: String? = nil) {
            self.page = page; self.day = day; self.weekday = weekday; self.start = start; self.end = end
            self.title = title; self.kind = kind; self.code = code; self.unclear = unclear
        }
    }

    public enum Problem: Equatable, Sendable {
        case noDate, weekdayDisagrees, noStart, noEnd, endNotAfterStart, unknownKind, noTitle
        case unclear(String)

        case overlapsCalendar(String)

        case overlapsRow

        case changedSinceAdded

        case conflictingCopies

        public var text: String {
            switch self {
            case .noDate: return "tarihi okunamadı"
            case .weekdayDisagrees: return "tarih ile yazılı gün uyuşmuyor"
            case .noStart: return "başlangıç saati yok"
            case .noEnd: return "bitiş saati yok"
            case .endNotAfterStart: return "bitiş başlangıçtan sonra değil"
            case .unknownKind: return "teorik mi, pratik mi, sınav mı belli değil"
            case .noTitle: return "adı okunamadı"
            case .unclear(let what): return "belirsiz: " + what
            case .overlapsCalendar(let title): return "takvimde aynı saatte \"\(title)\" var"
            case .overlapsRow: return "çizelgenin başka bir satırıyla aynı saatte"
            case .changedSinceAdded: return "takvimde başka saatle kayıtlı; hangisi doğru?"
            case .conflictingCopies: return "çizelgede iki farklı saatle geçiyor"
            }
        }
    }

    public struct Entry: Equatable, Sendable, Identifiable {

        public let id: UUID
        public let row: Row
        public let problems: [Problem]

        public let alreadyThere: Bool

        public var canAdd: Bool { problems.isEmpty && !alreadyThere }
        public var title: String { (row.kind.map { $0.name + " · " } ?? "") + row.title }
    }

    public struct Draft: Equatable, Sendable {

        public let entries: [Entry]

        public let repeated: Int
        public var addable: [Entry] { entries.filter(\.canAdd) }
        public var unclear: [Entry] { entries.filter { !$0.problems.isEmpty } }
        public var alreadyThere: [Entry] { entries.filter(\.alreadyThere) }

        public var span: ClosedRange<LocalDay>? {
            let days = addable.compactMap(\.row.day)
            guard let first = days.min(), let last = days.max() else { return nil }
            return first...last
        }
    }

    public static let rowLimit = 400

    static func key(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "tr_TR")).lowercased()
            .replacingOccurrences(of: "ı", with: "i").filter { $0.isLetter || $0.isNumber }
    }



    static func occurrence(_ r: Row) -> String {
        let day = r.day?.description ?? "?"
        if let code = r.code.map(key), !code.isEmpty { return "code|" + day + "|" + code }
        return "row|" + day + "|" + (r.start.map(String.init) ?? "?") + "|" + key(r.title) + "|" + (r.kind?.rawValue ?? "?")
    }



    static func id(_ occurrence: String) -> UUID {
        func sum(_ seed: UInt64) -> UInt64 {
            var h: UInt64 = 0xcbf29ce484222325 ^ seed
            for b in Array(("ayumi.schedule|" + occurrence).utf8) { h = (h ^ UInt64(b)) &* 0x100000001b3 }
            return h
        }
        let a = sum(0), b = sum(0x9e3779b97f4a7c15)
        var bytes = (0..<8).map { UInt8((a >> (8 * UInt64($0))) & 0xff) } + (0..<8).map { UInt8((b >> (8 * UInt64($0))) & 0xff) }
        bytes[6] = (bytes[6] & 0x0f) | 0x50; bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }


    public static func draft(rows: [Row], calendar: [LifePilotState.EventRecord]) -> Draft {
        let rows = Array(rows.prefix(rowLimit))

        var seen: [Row] = [], repeated = 0
        for r in rows {
            var plain = r; plain.page = 0
            if seen.contains(where: { var s = $0; s.page = 0; return s == plain }) { repeated += 1 } else { seen.append(r) }
        }
        let occurrences = seen.map(occurrence)
        func range(_ r: Row) -> Range<Int>? {
            guard let s = r.start, let e = r.end, e > s else { return nil }
            return s..<e
        }
        let entries = seen.enumerated().map { i, r -> Entry in
            let id = id(occurrences[i])
            var problems: [Problem] = []
            if r.day == nil { problems.append(.noDate) }
            if let d = r.day, let w = r.weekday, d.isoWeekday != w { problems.append(.weekdayDisagrees) }
            if let u = r.unclear { problems.append(.unclear(u)) }
            if r.start == nil { if r.unclear == nil { problems.append(.noStart) } }
            else if r.end == nil { problems.append(.noEnd) }
            else if range(r) == nil { problems.append(.endNotAfterStart) }
            if r.kind == nil { problems.append(.unknownKind) }
            if key(r.title).isEmpty { problems.append(.noTitle) }
            if occurrences.indices.contains(where: { $0 != i && occurrences[$0] == occurrences[i] }) { problems.append(.conflictingCopies) }
            let there = calendar.first { $0.id == id }
            var same = false
            if let there, let d = r.day, let mine = range(r) {
                same = there.day == d.description && there.minute == mine.lowerBound && there.durationMinutes == mine.count
                if !same { problems.append(.changedSinceAdded) }
            }
            if let d = r.day, let mine = range(r), !same {
                if let other = calendar.first(where: { e in
                    guard e.id != id, e.day == d.description, let m = e.minute else { return false }
                    return (m..<m + (e.durationMinutes ?? 1)).overlaps(mine)
                }) { problems.append(.overlapsCalendar(other.title)) }
                if seen.indices.contains(where: { $0 != i && seen[$0].day == d && occurrences[$0] != occurrences[i] && (range(seen[$0])?.overlaps(mine) ?? false) }) {
                    problems.append(.overlapsRow)
                }
            }
            return Entry(id: id, row: r, problems: same ? [] : problems, alreadyThere: same)
        }
        return Draft(entries: entries, repeated: repeated)
    }



    public static func events(_ draft: Draft, chosen: Set<UUID>) -> [LifePilotState.EventRecord] {
        draft.addable.filter { chosen.contains($0.id) }.compactMap { e in
            guard let day = e.row.day, let start = e.row.start, let end = e.row.end, end > start else { return nil }
            var event = LifePilotState.EventRecord(id: e.id, day: day, minute: start, title: String(e.title.prefix(LifePilotState.maximumTextLength)),
                                                   remindEveningBefore: false)
            event.durationMinutes = end - start
            event.travelMinutes = 0
            return event
        }
    }
}

extension LifePilotState {


    public mutating func addSchedule(_ new: [EventRecord], operationID: OperationID) throws -> Bool {
        let fresh = try new.filter { e in !events.contains { $0.id == e.id } }.map { e -> EventRecord in
            var c = e
            c.title = try Self.cleanText(e.title, allowEmpty: false)
            try Self.checkEvent(c)
            return c
        }
        guard Set(fresh.map(\.id)).count == fresh.count else { throw LifePilotError.invalidInput("eventTiming") }
        if fresh.isEmpty, !appliedOperations.contains(operationID.rawValue) { return false }
        return try once(operationID) { $0.events.append(contentsOf: fresh) }
    }
}

extension ScheduleImport {




    public static func rows(json: String) -> [Row]? {
        guard let list = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]], list.count <= rowLimit else { return nil }
        let kinds: [String: Kind] = ["teorik": .theory, "pratik": .practical, "sinav": .exam]
        return list.map { o in
            func text(_ key: String) -> String? {
                (o[key] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
            }
            let day = text("date").flatMap { try? LifePilotState.day($0) }
            let weekday = text("weekday").flatMap { ScheduleText.weekdays.firstIndex(of: ScheduleText.fold($0).filter(\.isLetter)) }.map { $0 + 1 }
            let page = (o["page"] as? Int) ?? Int(text("page") ?? "") ?? 1
            var unclear = text("unclear")

            if day == nil, let written = text("date") { unclear = unclear ?? "tarih \(written) yazılmış" }
            let start = text("start").flatMap { ScheduleText.time(Substring($0)) }, end = text("end").flatMap { ScheduleText.time(Substring($0)) }
            if start == nil, let written = text("start") { unclear = unclear ?? "saat \(written) yazılmış" }
            return Row(page: max(1, page), day: day, weekday: weekday, start: start, end: end,
                       title: String((text("title") ?? "").prefix(LifePilotState.maximumTextLength)),
                       kind: text("kind").flatMap { kinds[ScheduleText.fold($0).filter(\.isLetter)] }, code: text("code"), unclear: unclear)
        }
    }
}
