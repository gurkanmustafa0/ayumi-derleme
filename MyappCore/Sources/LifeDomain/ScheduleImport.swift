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


        case calendarUnread



        case unsureSession(String)



        public var blocks: Bool {
            switch self {
            case .overlapsCalendar, .overlapsRow, .calendarUnread: return false
            default: return true
            }
        }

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
            case .overlapsCalendar(let title): return "aynı saatte \"\(title)\" var"
            case .overlapsRow: return "çizelgenin başka bir satırıyla aynı saatte"
            case .unsureSession(let there): return "bu dersin o gün daha önce eklenmiş oturumu var (\(there)); bu satır onun yeni saati mi, ayrı bir oturum mu belli değil. Çizelgenin o günü tam okunursa ya da takvimden elle düzeltirsen çözülür"
            case .calendarUnread: return "o günün takvimi okunamadı; çakışma olup olmadığı bilinmiyor"
            }
        }
    }


    public enum Status: Equatable, Sendable {

        case new

        case same


        case changed(was: String)

        case removedEarlier


        case editedByHim(now: String)
    }

    public struct Entry: Equatable, Sendable, Identifiable {

        public let id: Int


        public let eventID: UUID
        public let row: Row
        public let problems: [Problem]
        public let status: Status



        public var basis: String = ""
        public var blocked: Bool { problems.contains(where: \.blocks) }

        public var canAdd: Bool {
            guard !blocked else { return false }
            switch status {
            case .new, .changed, .removedEarlier: return true
            case .same, .editedByHim: return false
            }
        }

        public var preselected: Bool { status == .new && problems.isEmpty }
        public var title: String { (row.kind.map { $0.name + " · " } ?? "") + row.title }

        public var stamp: String { "\(eventID)|\(status)|\(problems)|\(basis)|" + ScheduleImport.signature(row) }
    }

    public struct Draft: Equatable, Sendable {

        public let entries: [Entry]

        public let repeated: Int

        public let cut: Int
        public var addable: [Entry] { entries.filter(\.preselected) }

        public var asked: [Entry] { entries.filter { $0.canAdd && !$0.preselected } }
        public var unclear: [Entry] { entries.filter(\.blocked) }
        public var alreadyThere: [Entry] { entries.filter { !$0.blocked && !$0.canAdd } }

        public var span: ClosedRange<LocalDay>? {
            let days = entries.filter(\.canAdd).compactMap(\.row.day)
            guard let first = days.min(), let last = days.max() else { return nil }
            return first...last
        }
    }






    public struct Picks: Equatable, Sendable {
        public private(set) var seen: [UUID: String] = [:]
        public init() {}
        public init(_ entries: [Entry]) { for e in entries where e.canAdd { seen[e.eventID] = e.stamp } }

        public func has(_ entry: Entry) -> Bool { seen[entry.eventID] == entry.stamp }
        public mutating func toggle(_ entry: Entry) {
            if has(entry) { seen[entry.eventID] = nil } else if entry.canAdd { seen[entry.eventID] = entry.stamp }
        }
        public mutating func add(_ entries: [Entry]) { for e in entries where e.canAdd { seen[e.eventID] = e.stamp } }



        public func stale(in draft: Draft) -> [UUID] {
            seen.filter { id, stamp in !draft.entries.contains { $0.eventID == id && $0.canAdd && $0.stamp == stamp } }.map(\.key).sorted { $0.uuidString < $1.uuidString }
        }

        public mutating func dropStale(in draft: Draft) { for id in stale(in: draft) { seen[id] = nil } }
    }


    public struct Kept: Equatable, Sendable {
        public let title: String
        public let range: Range<Int>
        public init(title: String, range: Range<Int>) { self.title = title; self.range = range }




        public init?(title: String, start: Int, end: Int) {
            let low = max(0, start), high = min(1440, end)
            guard low < high else { return nil }
            self.title = title; self.range = low..<high
        }
    }

    public static let rowLimit = 400

    static let sessionLimit = 12


    static func start(_ signature: String) -> Int {
        let parts = signature.split(separator: "|", omittingEmptySubsequences: false)
        return parts.count > 1 ? Int(parts[1]) ?? Int.max : Int.max
    }

    static func key(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "tr_TR")).lowercased()
            .replacingOccurrences(of: "ı", with: "i").filter { $0.isLetter || $0.isNumber }
    }





    static func session(_ r: Row) -> String {
        let day = r.day?.description ?? "?"
        if let code = r.code.map(key), !code.isEmpty { return "code|" + day + "|" + code }
        return "row|" + day + "|" + key(r.title) + "|" + (r.kind?.rawValue ?? "?")
    }



    static func signature(_ r: Row) -> String {
        "\(r.day?.description ?? "?")|\(r.start.map(String.init) ?? "?")|\(r.end.map(String.init) ?? "?")|\(key(r.title))|\(r.kind?.rawValue ?? "?")"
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

    static func range(_ r: Row) -> Range<Int>? {
        guard let s = r.start, let e = r.end, e > s else { return nil }
        return s..<e
    }

    static func clock(_ m: Int) -> String { String(format: "%02d:%02d", (m / 60) % 24, m % 60) }

    static func describe(_ e: LifePilotState.EventRecord) -> String {
        let hours = e.minute.map { m in clock(m) + (e.durationMinutes.map { "–" + clock(m + $0) } ?? "") } ?? "saatsiz"
        return "\(e.day) \(hours) \(e.title)"
    }




    public static func draft(rows all: [Row], state: LifePilotState, outside: (LocalDay) -> [Kept]?) -> Draft {
        let rows = Array(all.prefix(rowLimit))

        var seen: [Row] = [], repeated = 0
        for r in rows {
            var plain = r; plain.page = 0
            if seen.contains(where: { var s = $0; s.page = 0; return s == plain }) { repeated += 1 } else { seen.append(r) }
        }



        let ledger = state.scheduleImports ?? []
        let sessions = seen.map(session)
        var ids: [UUID] = Array(repeating: UUID(), count: seen.count)
        var unsure: [Int: String] = [:]
        for (name, group) in Dictionary(grouping: seen.indices, by: { sessions[$0] }) {
            func byStart(_ a: Int, _ b: Int) -> Bool { (seen[a].start ?? Int.max, a) < (seen[b].start ?? Int.max, b) }

            let numbers = (0..<sessionLimit).map { id(name + "#\($0)") }
            var known: [(id: UUID, seen: String)] = numbers.compactMap { n in ledger.last(where: { $0.id == n }).map { (n, $0.seen) } }
            var left: [Int] = []


            for i in group.sorted(by: byStart) {
                let r = seen[i], title = String(((r.kind.map { $0.name + " · " } ?? "") + r.title).prefix(LifePilotState.maximumTextLength))
                if let k = known.firstIndex(where: { k in
                    k.seen == signature(r) || state.events.contains { e in
                        guard let mine = range(r) else { return false }
                        return e.id == k.id && e.day == r.day?.description && e.minute == mine.lowerBound && e.durationMinutes == mine.count && e.title == title
                    }
                }) {
                    ids[i] = known[k].id; known.remove(at: k)
                } else {
                    left.append(i)
                }
            }
            if known.isEmpty {

                var free = numbers.filter { n in !ledger.contains { $0.id == n } }.makeIterator()
                for i in left { ids[i] = free.next() ?? id(name + "?" + signature(seen[i]) + "#\(i)") }
            } else if left.count == known.count, group.count == numbers.filter({ n in ledger.contains { $0.id == n } }).count {


                let order = known.sorted { (start($0.seen), $0.id.uuidString) < (start($1.seen), $1.id.uuidString) }
                for (i, k) in zip(left, order) { ids[i] = k.id }
            } else {



                let there = known.map { k in state.events.first { $0.id == k.id }.map(describe) ?? "kaldırılmış oturum" }.joined(separator: "; ")
                for i in left { ids[i] = id(name + "?" + signature(seen[i]) + "#\(i)"); unsure[i] = there }
            }
        }



        func events(on day: LocalDay, except: UUID) -> [Kept] {


            func kept(_ e: LifePilotState.EventRecord, carried: Bool) -> Kept? {
                guard e.id != except, let m = e.minute else { return nil }
                let start = m - (e.travelMinutes ?? 0), end = e.durationMinutes.map { m + $0 } ?? 1440
                if !carried { return Kept(title: e.title, range: max(0, start)..<max(max(0, start) + 1, min(1440, end))) }
                return end > 1440 ? Kept(title: e.title, range: 0..<min(1440, end - 1440)) : nil
            }
            let before: [LifePilotState.EventRecord] = (try? day.adding(days: -1)).map { state.events(on: $0) } ?? []
            return state.events(on: day).compactMap { kept($0, carried: false) } + before.compactMap { kept($0, carried: true) }
        }


        func held(_ i: Int) -> Range<Int>? {
            guard let mine = range(seen[i]) else { return nil }
            let travel = state.events.first { $0.id == ids[i] }?.travelMinutes ?? 0
            return max(0, mine.lowerBound - max(0, travel))..<mine.upperBound
        }
        let entries = seen.enumerated().map { i, r -> Entry in
            var problems: [Problem] = []
            if r.day == nil { problems.append(.noDate) }
            if let d = r.day, let w = r.weekday, d.isoWeekday != w { problems.append(.weekdayDisagrees) }
            if let u = r.unclear { problems.append(.unclear(u)) }
            if r.start == nil { if r.unclear == nil { problems.append(.noStart) } }
            else if r.end == nil { problems.append(.noEnd) }
            else if range(r) == nil { problems.append(.endNotAfterStart) }
            if r.kind == nil { problems.append(.unknownKind) }
            if key(r.title).isEmpty { problems.append(.noTitle) }
            if let there = unsure[i] { problems.append(.unsureSession(there)) }
            guard problems.isEmpty, let d = r.day, let mine = range(r) else {
                return Entry(id: i, eventID: ids[i], row: r, problems: problems, status: .new)
            }
            let title = String(((r.kind.map { $0.name + " · " } ?? "") + r.title).prefix(LifePilotState.maximumTextLength))
            var status = Status.new


            let hold = held(i) ?? mine
            if let there = state.events.first(where: { $0.id == ids[i] }) {
                if there.day == d.description, there.minute == mine.lowerBound, there.durationMinutes == mine.count, there.title == title {
                    status = .same
                } else if ledger.contains(where: { $0.id == ids[i] && $0.seen == signature(r) }) {
                    status = .editedByHim(now: describe(there))
                } else {
                    status = .changed(was: describe(there))
                }
            } else if ledger.contains(where: { $0.id == ids[i] }) {
                status = .removedEarlier
            }
            switch status {
            case .same, .editedByHim: break
            case .new, .changed, .removedEarlier:
                if let other = events(on: d, except: ids[i]).first(where: { $0.range.overlaps(hold) }) { problems.append(.overlapsCalendar(other.title)) }
                if let kept = outside(d) {
                    if let other = kept.first(where: { $0.range.overlaps(hold) }) { problems.append(.overlapsCalendar(other.title)) }
                } else {
                    problems.append(.calendarUnread)
                }
                if seen.indices.contains(where: { $0 != i && seen[$0].day == d && ids[$0] != ids[i] && (held($0)?.overlaps(hold) ?? false) }) {
                    problems.append(.overlapsRow)
                }
            }
            return Entry(id: i, eventID: ids[i], row: r, problems: problems, status: status,
                         basis: state.events.first { $0.id == ids[i] }.map(whole) ?? "")
        }
        return Draft(entries: entries, repeated: repeated, cut: all.count - rows.count)
    }


    public static func draft(rows: [Row], calendar: [LifePilotState.EventRecord]) -> Draft {
        var state = LifePilotState()
        state.events = calendar
        return draft(rows: rows, state: state, outside: { _ in [] })
    }



    public static func touchedDays(before: LifePilotState, after: LifePilotState) -> [LocalDay] {
        let ids = Set(before.events.map(\.id)).union(after.events.map(\.id))
        var days = Set<LocalDay>()
        for id in ids {
            let was = before.events.first { $0.id == id }, now = after.events.first { $0.id == id }
            guard was != now else { continue }
            for d in [was?.localDay, now?.localDay].compactMap({ $0 }) {
                for offset in -1...1 { if let n = try? d.adding(days: offset) { days.insert(n) } }
            }
        }
        return days.filter { before.reservations(on: $0) != after.reservations(on: $0) }.sorted()
    }




    public static func afterAdd(planWarning: String?) -> String? {
        guard let w = planWarning?.trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty else { return nil }
        return "Dersler takvime kaydedildi. Ama o günlerin planı düzenlenemedi: " + w
    }


    static func whole(_ e: LifePilotState.EventRecord) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(e)).flatMap { String(data: $0, encoding: .utf8) } ?? "\(e)"
    }





    static func event(_ e: Entry, over there: LifePilotState.EventRecord? = nil) -> LifePilotState.EventRecord? {
        guard let day = e.row.day, let mine = range(e.row) else { return nil }
        let title = String(e.title.prefix(LifePilotState.maximumTextLength))
        if var event = there {
            event.day = day.description; event.minute = mine.lowerBound; event.durationMinutes = mine.count; event.title = title
            return event
        }
        var event = LifePilotState.EventRecord(id: e.eventID, day: day, minute: mine.lowerBound, title: title, remindEveningBefore: false)
        event.durationMinutes = mine.count
        event.travelMinutes = 0
        return event
    }
}

extension LifePilotState {



    public struct ScheduleSession: Codable, Equatable, Sendable {
        public var id: UUID
        public var seen: String
    }

    static let scheduleMemory = 3000








    public mutating func addSchedule(rows: [ScheduleImport.Row], chosen: [UUID: String],
                                     outside: (LocalDay) -> [ScheduleImport.Kept]?, operationID: OperationID) throws -> Bool {
        if appliedOperations.contains(operationID.rawValue) { return false }
        guard !chosen.isEmpty else { return false }
        let draft = ScheduleImport.draft(rows: rows, state: self, outside: outside)
        var picked: [ScheduleImport.Entry] = []
        for (id, stamp) in chosen {
            let found = draft.entries.filter { $0.eventID == id }
            guard found.count == 1, let entry = found.first, entry.canAdd, entry.stamp == stamp else {
                throw LifePilotError.invalidInput("scheduleChanged")
            }
            picked.append(entry)
        }
        let events = try picked.sorted { $0.id < $1.id }.map { entry -> EventRecord in
            guard let event = ScheduleImport.event(entry, over: self.events.first { $0.id == entry.eventID }) else { throw LifePilotError.invalidInput("scheduleChanged") }
            try Self.checkEvent(event)
            return event
        }
        return try once(operationID) { s in
            var ledger = s.scheduleImports ?? []
            for (event, entry) in zip(events, picked.sorted { $0.id < $1.id }) {
                if let i = s.events.firstIndex(where: { $0.id == event.id }) { s.events[i] = event } else { s.events.append(event) }
                ledger.removeAll { $0.id == event.id }
                ledger.append(.init(id: event.id, seen: ScheduleImport.signature(entry.row)))
            }
            if ledger.count > Self.scheduleMemory { ledger.removeFirst(ledger.count - Self.scheduleMemory) }
            s.scheduleImports = ledger
        }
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
            var unclear = text("unclear")

            if weekday == nil, let written = text("weekday") { unclear = unclear ?? "gün \(written) yazılmış" }
            let page = (o["page"] as? Int) ?? Int(text("page") ?? "") ?? 1

            if day == nil, let written = text("date") { unclear = unclear ?? "tarih \(written) yazılmış" }
            let start = text("start").flatMap { ScheduleText.time(Substring($0)) }, end = text("end").flatMap { ScheduleText.time(Substring($0)) }
            if start == nil, let written = text("start") { unclear = unclear ?? "saat \(written) yazılmış" }
            return Row(page: max(1, page), day: day, weekday: weekday, start: start, end: end,
                       title: String((text("title") ?? "").prefix(LifePilotState.maximumTextLength)),
                       kind: text("kind").flatMap { kinds[ScheduleText.fold($0).filter(\.isLetter)] }, code: text("code"), unclear: unclear)
        }
    }
}
