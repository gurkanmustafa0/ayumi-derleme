import Foundation








public struct CalendarWriteItem: Equatable, Sendable {

    public let key: String
    public let title: String
    public let start: Date
    public let end: Date
    public let isAllDay: Bool


    public static let titleLimit = 120

    public init(key: String, title: String, start: Date, end: Date, isAllDay: Bool) {
        self.key = key
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = t.isEmpty ? "Myapp" : String(t.prefix(Self.titleLimit))
        self.start = start
        self.end = max(end, start)
        self.isAllDay = isAllDay
    }




    public static func timed(key: String, title: String, day: LocalDay, minute: Int, minutes: Int,
                             timeZone: TimeZone) -> CalendarWriteItem? {
        guard let start = wallClock(day: day, minute: minute, timeZone: timeZone),
              let end = wallClock(day: day, minute: minute + max(minutes, 1), timeZone: timeZone) else { return nil }
        return CalendarWriteItem(key: key, title: title, start: start, end: end, isAllDay: false)
    }



    public static func allDay(key: String, title: String, day: LocalDay, timeZone: TimeZone) -> CalendarWriteItem? {
        guard let start = try? day.start(in: timeZone) else { return nil }
        return CalendarWriteItem(key: key, title: title, start: start, end: start, isAllDay: true)
    }


    static func wallClock(day: LocalDay, minute: Int, timeZone: TimeZone) -> Date? {
        guard minute >= 0, let target = try? day.adding(days: minute / (24 * 60)),
              let start = try? target.start(in: timeZone) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let m = minute % (24 * 60)
        return calendar.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: start)
    }
}






public enum CalendarOwnCalendar {
    public static let title = "Ayumi"

    public static let legacyLocalTitle = "Myapp — bu cihaz"


    public enum SourceKind: Equatable, Sendable {
        case iCloud, local, other
    }



    public static func sourceKind(isLocal: Bool, isCalDAV: Bool, title: String) -> SourceKind {
        if isLocal { return .local }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if isCalDAV && t.caseInsensitiveCompare("iCloud") == .orderedSame { return .iCloud }
        return .other
    }

    public struct Source: Equatable, Sendable {
        public let id: String
        public let kind: SourceKind

        public init(id: String, kind: SourceKind) {
            self.id = id
            self.kind = kind
        }
    }

    public struct Candidate: Equatable, Sendable {
        public let id: String
        public let title: String
        public let sourceID: String?
        public let isWritable: Bool
        public let isLocal: Bool
        public let isICloud: Bool

        public init(id: String, title: String, sourceID: String?, isWritable: Bool = true, isLocal: Bool = false,
                    isICloud: Bool = false) {
            self.id = id
            self.title = title
            self.sourceID = sourceID
            self.isWritable = isWritable
            self.isLocal = isLocal
            self.isICloud = isICloud
        }
    }



    public static func verifiedID(_ calendars: [Candidate], storedID: String?) -> String? {
        guard let storedID, let candidate = calendars.first(where: { $0.id == storedID }),
              candidate.isWritable, candidate.isLocal || candidate.isICloud else { return nil }
        return storedID
    }


    public static func unusedTitle(_ calendars: [Candidate]) -> String {
        let names = Set(calendars.map { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        if !names.contains(title.lowercased()) { return title }

        for suffix in 2...(names.count + 2) {
            let proposed = "\(title) (\(suffix))"
            if !names.contains(proposed.lowercased()) { return proposed }
        }
        return "\(title) (\(UUID().uuidString))"
    }



    public static func isAppGivenTitle(_ name: String) -> Bool {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for base in [title.lowercased(), legacyLocalTitle.lowercased()] {
            if t == base { return true }
            guard t.hasPrefix(base + " ("), t.hasSuffix(")") else { continue }
            let number = t.dropFirst(base.count + 2).dropLast()
            if !number.isEmpty, number.allSatisfy(\.isASCII), number.allSatisfy(\.isNumber) { return true }
        }
        return false
    }


    public enum Setup: Equatable, Sendable {

        case use(id: String, renameTo: String?)

        case create(sourceID: String, title: String)



        case migrate(fromID: String, toSourceID: String, title: String)


        case resumeMigration(fromID: String, toID: String)



        case adopt(id: String)


        case migrateIntoAdopted(fromID: String, toID: String)



        case confirmAdoption(id: String, title: String)
        case blocked(Blocked)
    }

    public enum Blocked: Equatable, Sendable {

        case ownershipLost

        case legacy

        case noSource
    }




    public static func appTitleOrder(_ name: String) -> Int? {
        if name == title { return 1 }
        guard name.hasPrefix(title + " ("), name.hasSuffix(")") else { return nil }
        let digits = String(name.dropFirst(title.count + 2).dropLast())
        guard !digits.isEmpty, digits.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) }),
              let n = Int(digits), n >= 2, String(n) == digits else { return nil }
        return n
    }




    public static func isAdoptable(_ calendar: Candidate) -> Bool {
        calendar.isICloud && calendar.isWritable && appTitleOrder(calendar.title) != nil
    }





    public static func provesAppCalendar(markers: [URL?]) -> Bool {
        !markers.isEmpty && markers.allSatisfy(isAppMarker)
    }


    public static func adoptionWindow(around now: Date) -> (start: Date, end: Date) {
        (now.addingTimeInterval(-366 * 24 * 3600), now.addingTimeInterval(2 * 366 * 24 * 3600))
    }






    public static func adoptionCandidate(_ calendars: [Candidate], provenIDs: Set<String>,
                                         declinedIDs: Set<String> = [], acceptedID: String? = nil) -> Candidate? {
        let eligible = calendars.filter { isAdoptable($0) && provenIDs.contains($0.id) && !declinedIDs.contains($0.id) }
        if let accepted = eligible.first(where: { $0.id == acceptedID }) { return accepted }
        return eligible.min { (appTitleOrder($0.title) ?? .max, $0.id) < (appTitleOrder($1.title) ?? .max, $1.id) }
    }






    public static func setup(calendars: [Candidate], sources: [Source], storedID: String?,
                             migrationTargetID: String?, hasLegacyState: Bool,
                             provenIDs: Set<String> = [], declinedIDs: Set<String> = [],
                             acceptedID: String? = nil) -> Setup {
        let iCloud = sources.first { $0.kind == .iCloud }
        let candidate = iCloud == nil ? nil
            : adoptionCandidate(calendars, provenIDs: provenIDs, declinedIDs: declinedIDs, acceptedID: acceptedID)


        func adoptOrAsk(_ step: (String) -> Setup) -> Setup? {
            guard let candidate else { return nil }
            return candidate.id == acceptedID ? step(candidate.id) : .confirmAdoption(id: candidate.id, title: candidate.title)
        }
        if storedID != nil {
            guard let id = verifiedID(calendars, storedID: storedID),
                  let own = calendars.first(where: { $0.id == id }) else {


                return adoptOrAsk { .adopt(id: $0) } ?? .blocked(.ownershipLost)
            }
            guard !own.isICloud, let iCloud else {
                let others = calendars.filter { $0.id != own.id }
                let wanted = unusedTitle(others)
                let rename = isAppGivenTitle(own.title) && own.title != wanted ? wanted : nil
                return .use(id: own.id, renameTo: rename)
            }
            if let target = migrationTargetID, target != own.id,
               let made = calendars.first(where: { $0.id == target }), made.isWritable, made.isICloud {
                return .resumeMigration(fromID: own.id, toID: target)
            }
            if let step = adoptOrAsk({ .migrateIntoAdopted(fromID: own.id, toID: $0) }) { return step }
            return .migrate(fromID: own.id, toSourceID: iCloud.id, title: unusedTitle(calendars))
        }
        if hasLegacyState { return .blocked(.legacy) }
        if let step = adoptOrAsk({ .adopt(id: $0) }) { return step }
        guard let source = iCloud ?? sources.first(where: { $0.kind == .local }) else { return .blocked(.noSource) }
        return .create(sourceID: source.id, title: unusedTitle(calendars))
    }




    public static func movesOnMigration(_ map: CalendarWriteMap, now: Date) -> (move: [String], forget: [String]) {
        var move: [String] = []
        var forget: [String] = []
        for (key, r) in map.records.sorted(by: { $0.key < $1.key }) {
            let end = r.isAllDay ? max(r.end, r.start + 24 * 3600) : r.end
            if end > now.timeIntervalSince1970 { move.append(key) } else { forget.append(key) }
        }
        return (move, forget)
    }



    public enum EventAlarm: Hashable, Sendable {
        case relative(Double)
        case absolute(Date)
        case other
    }




    public struct EventShape: Equatable, Sendable {
        public let title: String
        public let start: Date
        public let end: Date
        public let isAllDay: Bool
        public let notes: String?
        public let location: String?
        public let alarms: [EventAlarm]
        public let isRecurring: Bool


        public let hasMapPlace: Bool

        public init(title: String, start: Date, end: Date, isAllDay: Bool, notes: String? = nil,
                    location: String? = nil, alarms: [EventAlarm] = [], isRecurring: Bool = false,
                    hasMapPlace: Bool = false) {
            self.title = title
            self.start = start
            self.end = end
            self.isAllDay = isAllDay
            self.notes = Self.text(notes)
            self.location = Self.text(location)
            self.alarms = alarms
            self.isRecurring = isRecurring
            self.hasMapPlace = hasMapPlace
        }

        private static func text(_ value: String?) -> String? {
            let t = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return t.isEmpty ? nil : t
        }


        func isEquivalent(to other: EventShape) -> Bool {
            title == other.title && isAllDay == other.isAllDay
                && abs(start.timeIntervalSince(other.start)) < 1 && abs(end.timeIntervalSince(other.end)) < 1
        }


        func isSame(as item: CalendarWriteItem) -> Bool {
            isEquivalent(to: EventShape(title: item.title, start: item.start, end: item.end, isAllDay: item.isAllDay))
        }





        func covers(_ local: EventShape) -> Bool {
            if local.isRecurring || local.hasMapPlace { return false }
            if local.notes != nil && local.notes != notes { return false }
            if local.location != nil && local.location != location { return false }
            if local.alarms.isEmpty { return true }
            if local.alarms.contains(.other) { return false }
            return Set(local.alarms) == Set(alarms)
        }
    }


    public struct MarkerEvent: Equatable, Sendable {
        public let id: String?
        public let shape: EventShape

        public init(id: String?, shape: EventShape) {
            self.id = id
            self.shape = shape
        }
    }


    public enum MoveStep: Equatable, Sendable {


        case copy



        case dropLocal



        case keepLocal
    }




    public static func moveStep(local: EventShape, targets: [EventShape]) -> MoveStep {
        if local.isRecurring { return .keepLocal }
        if targets.isEmpty { return .copy }
        guard targets.count == 1, let target = targets.first, target.isEquivalent(to: local),
              target.covers(local) else { return .keepLocal }
        return .dropLocal
    }





    public static func linkAfterMove(local: EventShape, targets: [MarkerEvent]) -> String? {
        guard targets.count == 1, let target = targets.first, let id = target.id,
              target.shape.isEquivalent(to: local) else { return nil }
        return id
    }





    public static func markerWindow(forDay day: LocalDay, timeZone: TimeZone) -> (start: Date, end: Date)? {
        guard let first = try? day.adding(days: -366), let last = try? day.adding(days: 732),
              let start = try? first.start(in: timeZone), let end = try? last.start(in: timeZone) else { return nil }
        return (start, end)
    }





    public static func marker(for key: String) -> URL? {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 3, CalendarWriteKey.Kind(rawValue: String(parts[0])) != nil,
              UUID(uuidString: String(parts[2])) != nil else { return nil }
        let date = parts[1].split(separator: "-").compactMap { Int($0) }
        guard date.count == 3, let day = try? LocalDay(year: date[0], month: date[1], day: date[2]),
              day.description == String(parts[1]) else { return nil }
        return URL(string: "myapp-calendar-export://local/\(parts[0])/\(parts[1])/\(parts[2])")
    }

    public static func ownsEvent(calendarID: String?, verifiedID: String?, marker: URL?, key: String) -> Bool {
        guard let verifiedID, calendarID == verifiedID, let expected = Self.marker(for: key) else { return false }
        return marker == expected
    }


    public enum ExistingMatch: Equatable, Sendable {

        case absent

        case mapped(eventID: String)


        case ambiguous
    }




    public static func existingMatch(markerMatchIDs: [String?], mappedID: String?) -> ExistingMatch {
        guard markerMatchIDs.count <= 1 else { return .ambiguous }
        guard let mappedID else { return markerMatchIDs.isEmpty ? .absent : .ambiguous }
        if let first = markerMatchIDs.first, first != mappedID { return .ambiguous }
        return .mapped(eventID: mappedID)
    }







    public static func existingMatch(markerEvents: [MarkerEvent], mappedID: String?, writing item: CalendarWriteItem?,
                                     remapAllowed: Bool) -> ExistingMatch {
        if mappedID == nil, remapAllowed, let item, markerEvents.count == 1, let only = markerEvents.first,
           let id = only.id, only.shape.isSame(as: item) {
            return .mapped(eventID: id)
        }
        return existingMatch(markerMatchIDs: markerEvents.map(\.id), mappedID: mappedID)
    }


    public static func isExport(calendarID: String?, verifiedID: String?, marker: URL?) -> Bool {
        guard let verifiedID, calendarID == verifiedID else { return false }
        return isAppMarker(marker)
    }


    public static func isAppMarker(_ marker: URL?) -> Bool {
        guard let marker, marker.scheme == "myapp-calendar-export", marker.host == "local",
              marker.query == nil, marker.fragment == nil else { return false }
        let key = marker.path.split(separator: "/").joined(separator: "|")
        return Self.marker(for: key) == marker
    }
}


public enum CalendarWriteKey {
    public enum Kind: String, Sendable {
        case plan, event, reminder
    }

    public static func make(_ kind: Kind, id: UUID, day: LocalDay) -> String {
        "\(kind.rawValue)|\(day.description)|\(id.uuidString)"
    }


    public static func day(of key: String) -> String? {
        let parts = key.split(separator: "|")
        guard parts.count == 3, Kind(rawValue: String(parts[0])) != nil else { return nil }
        return String(parts[1])
    }
}


public enum CalendarWriteAction: Equatable, Sendable {

    case create

    case update(eventID: String)

    case unchanged(eventID: String)
}



public struct CalendarWriteMap: Codable, Equatable, Sendable {
    public struct Record: Codable, Equatable, Sendable {
        public var eventID: String
        public var title: String
        public var start: Double
        public var end: Double
        public var isAllDay: Bool

        public init(eventID: String, item: CalendarWriteItem) {
            self.eventID = eventID
            title = item.title
            start = item.start.timeIntervalSince1970
            end = item.end.timeIntervalSince1970
            isAllDay = item.isAllDay
        }

        func matches(_ item: CalendarWriteItem) -> Bool {
            title == item.title && isAllDay == item.isAllDay
                && abs(start - item.start.timeIntervalSince1970) < 1 && abs(end - item.end.timeIntervalSince1970) < 1
        }
    }





    public static let limit = 600

    public private(set) var records: [String: Record]

    public init(records: [String: Record] = [:]) { self.records = records }


    public static func decode(_ data: Data?) -> CalendarWriteMap {
        guard let data, let map = try? JSONDecoder().decode(CalendarWriteMap.self, from: data) else { return .init() }
        return map
    }

    public func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }

    public func isWritten(_ key: String) -> Bool { records[key] != nil }

    public func eventID(for key: String) -> String? { records[key]?.eventID }



    public func isOutdated(_ item: CalendarWriteItem) -> Bool {
        guard let r = records[item.key] else { return false }
        return !r.matches(item)
    }




    public func action(for item: CalendarWriteItem, eventExists: Bool) -> CalendarWriteAction {
        guard let r = records[item.key], eventExists else { return .create }
        return r.matches(item) ? .unchanged(eventID: r.eventID) : .update(eventID: r.eventID)
    }

    public mutating func recordWrite(_ item: CalendarWriteItem, eventID: String) {
        records[item.key] = Record(eventID: eventID, item: item)
        trim()
    }

    public mutating func forget(_ key: String) { records[key] = nil }



    public mutating func remap(_ key: String, eventID: String) { records[key]?.eventID = eventID }



    public static let keepEndedDays = 31









    @discardableResult
    public mutating func makeRoom(for newKeys: Int, today: LocalDay) -> Bool {
        let over = records.count + newKeys - Self.limit
        guard over > 0 else { return true }
        guard let cutoff = try? today.adding(days: -Self.keepEndedDays) else { return false }
        let ended = records.keys.compactMap { key -> (String, String)? in
            guard let day = CalendarWriteKey.day(of: key), day < cutoff.description else { return nil }
            return (day, key)
        }.sorted { $0 < $1 }
        guard ended.count >= over else { return false }
        for (_, key) in ended.prefix(over) { records[key] = nil }
        return true
    }


    mutating func trim() {
        guard records.count > Self.limit else { return }
        let ordered = records.keys.sorted { (CalendarWriteKey.day(of: $0) ?? "", $0) > (CalendarWriteKey.day(of: $1) ?? "", $1) }
        for key in ordered.dropFirst(Self.limit) { records[key] = nil }
    }
}
