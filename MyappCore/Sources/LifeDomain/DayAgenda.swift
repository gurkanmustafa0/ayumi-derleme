import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif








public struct DayAgenda: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {

        case event

        case calendar

        case fixed
    }




    public struct Entry: Equatable, Sendable {
        public var id: String
        public var kind: Kind
        public var title: String
        public var start: Int?

        public var end: Int?

        public var struck: Bool


        public var hoursText: String?

        public init(id: String, kind: Kind, title: String, start: Int?, end: Int?, struck: Bool = false, hoursText: String? = nil) {
            self.id = id
            self.kind = kind
            self.title = title
            self.start = start
            self.end = end
            self.struck = struck
            self.hoursText = hoursText
        }
    }


    public struct Item: Equatable, Sendable, Identifiable {
        public let id: String
        public let kind: Kind
        public let title: String

        public let start: Int

        public let end: Int

        public let endKnown: Bool
        public let fromDayBefore: Bool
        public let intoNextDay: Bool
        public let struck: Bool
        public let hoursText: String?


        public let drawStart: Int
        public let drawEnd: Int

        public let column: Int
        public let columns: Int
    }




    public struct Overflow: Equatable, Sendable, Identifiable {
        public let id: String
        public let drawStart: Int
        public let drawEnd: Int
        public let column: Int
        public let columns: Int
        public let items: [Item]
    }

    public struct AllDay: Equatable, Sendable, Identifiable {
        public let id: String
        public let kind: Kind
        public let title: String
    }

    public static let dayMinutes = 24 * 60

    public static let carriedMark = "@before"





    public static func fixedEntry(id: String, title: String, start: Int, end: Int, struck: Bool,
                                  fromPlanDayBefore: Bool) -> Entry? {
        guard end > start else { return nil }
        if fromPlanDayBefore {
            guard end > dayMinutes else { return nil }
            return Entry(id: id + carriedMark, kind: .fixed, title: title, start: start - dayMinutes, end: end - dayMinutes, struck: struck)
        }
        guard start < dayMinutes else { return nil }
        return Entry(id: id, kind: .fixed, title: title, start: start, end: end, struck: struck)
    }


    public static func eventID(_ id: String) -> UUID? { UUID(uuidString: String(id.prefix(36))) }

    public static let unknownLength = 60

    public static let shortestDrawn = 30

    public static let widestRow = 4

    public let allDay: [AllDay]
    public let timed: [Item]
    public let overflow: [Overflow]

    public var isEmpty: Bool { allDay.isEmpty && timed.isEmpty && overflow.isEmpty }

    public var firstStart: Int? { (timed.map(\.drawStart) + overflow.map(\.drawStart)).min() }

    public var everyTimed: [Item] { timed + overflow.flatMap(\.items) }

    public init(entries: [Entry], widestRow: Int = DayAgenda.widestRow) {
        let widest = max(widestRow, 2)
        let kept = entries
        allDay = kept.filter { $0.start == nil }.map { AllDay(id: $0.id, kind: $0.kind, title: $0.title) }

        struct Part {
            let entry: Entry; let start: Int; let end: Int; let endKnown: Bool; let before: Bool; let after: Bool
            var drawEnd: Int { min(max(end, start + DayAgenda.shortestDrawn), DayAgenda.dayMinutes) }
            var drawStart: Int { max(min(start, drawEnd - DayAgenda.shortestDrawn), 0) }
        }
        var parts: [Part] = []
        for entry in kept {
            guard let start = entry.start else { continue }
            let rawEnd = entry.end ?? start + Self.unknownLength
            guard rawEnd > start, rawEnd > 0, start < Self.dayMinutes else { continue }
            parts.append(Part(entry: entry, start: max(start, 0), end: min(rawEnd, Self.dayMinutes), endKnown: entry.end != nil,
                              before: start < 0, after: rawEnd > Self.dayMinutes && entry.end != nil))
        }
        parts.sort { ($0.drawStart, -$0.drawEnd, $0.entry.title, $0.entry.id) < ($1.drawStart, -$1.drawEnd, $1.entry.title, $1.entry.id) }



        var placed: [Item] = [], more: [Overflow] = [], group: [(Part, Int)] = [], columnEnds: [Int] = [], groupEnd = 0
        func close() {
            let fits = columnEnds.count <= widest
            let columns = fits ? columnEnds.count : widest
            func item(_ part: Part, _ column: Int) -> Item {
                Item(id: part.entry.id, kind: part.entry.kind, title: part.entry.title, start: part.start, end: part.end,
                     endKnown: part.endKnown, fromDayBefore: part.before, intoNextDay: part.after, struck: part.entry.struck,
                     hoursText: part.entry.hoursText, drawStart: part.drawStart, drawEnd: part.drawEnd, column: column, columns: columns)
            }
            let last = columns - 1
            placed += group.filter { fits || $0.1 < last }.map { item($0.0, $0.1) }
            let rest = fits ? [] : group.filter { $0.1 >= last }.map { item($0.0, last) }
            if let first = rest.first {
                more.append(Overflow(id: "more-" + first.id, drawStart: rest.map(\.drawStart).min() ?? first.drawStart,
                                     drawEnd: rest.map(\.drawEnd).max() ?? first.drawEnd, column: last, columns: columns, items: rest))
            }
            group = []; columnEnds = []
        }
        for part in parts {
            if !group.isEmpty, part.drawStart >= groupEnd { close() }
            let drawnEnd = part.drawEnd
            if let free = columnEnds.firstIndex(where: { $0 <= part.drawStart }) {
                columnEnds[free] = drawnEnd
                group.append((part, free))
            } else {
                columnEnds.append(drawnEnd)
                group.append((part, columnEnds.count - 1))
            }
            groupEnd = group.count == 1 ? drawnEnd : max(groupEnd, drawnEnd)
        }
        close()
        timed = placed
        overflow = more
    }




    public static func clock(at now: Date, in timeZone: TimeZone) -> (day: LocalDay, minute: Int)? {
        guard let day = try? LocalDay(containing: now, in: timeZone) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute], from: now)
        return (day, (c.hour ?? 0) * 60 + (c.minute ?? 0))
    }









    public static func calendarEntry(id: String, title: String, start: Date, end: Date, isAllDay: Bool,
                                     on day: LocalDay, in timeZone: TimeZone) -> Entry? {
        guard end >= start, let midnight = try? day.start(in: timeZone), let next = try? day.adding(days: 1),
              let nextMidnight = try? next.start(in: timeZone), start < nextMidnight,
              end > midnight || (end == start && start >= midnight) else { return nil }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if isAllDay { return Entry(id: id, kind: .calendar, title: name, start: nil, end: nil) }

        guard start >= midnight else {
            let to = end >= nextMidnight ? dayMinutes + (end > nextMidnight ? 1 : 0) : max(clock(at: end, in: timeZone)?.minute ?? 1, 1)
            return Entry(id: id, kind: .calendar, title: name, start: -1, end: to)
        }
        guard let from = clock(at: start, in: timeZone)?.minute else { return nil }
        if end > nextMidnight { return Entry(id: id, kind: .calendar, title: name, start: from, end: dayMinutes + 1) }
        let to = end == nextMidnight ? dayMinutes : (clock(at: end, in: timeZone)?.minute ?? from)
        let real = Int((end.timeIntervalSince(start) / 60).rounded(.up))
        let drawnEnd = min(from + max(real, 1), dayMinutes)
        if timeZone.secondsFromGMT(for: start) != timeZone.secondsFromGMT(for: end) {


            return Entry(id: id, kind: .calendar, title: name, start: from, end: to > from ? to : drawnEnd,
                         hoursText: clockText(from) + "–" + clockText(to) + " · saat değişti, gerçek süre \(real) dk")
        }
        if to > from { return Entry(id: id, kind: .calendar, title: name, start: from, end: to) }

        return Entry(id: id, kind: .calendar, title: name, start: from, end: drawnEnd,
                     hoursText: clockText(from) + (end == start ? " · süresiz" : " · bir dakikadan kısa"))
    }

    public static func clockText(_ minute: Int) -> String {
        let m = ((minute % dayMinutes) + dayMinutes) % dayMinutes
        return (m / 60 < 10 ? "0" : "") + "\(m / 60):" + (m % 60 < 10 ? "0" : "") + "\(m % 60)"
    }
}

extension LifePilotState {


    public func agendaEntries(on day: LocalDay) -> [DayAgenda.Entry] {
        let own = events(on: day).map { e in
            DayAgenda.Entry(id: e.id.uuidString, kind: .event, title: e.title, start: e.minute,
                            end: e.minute.flatMap { start in e.durationMinutes.map { start + $0 } })
        }
        let before = (try? day.adding(days: -1)).map { events(on: $0) } ?? []
        let carried: [DayAgenda.Entry] = before.compactMap { e in
            guard let start = e.minute, let length = e.durationMinutes, start + length > DayAgenda.dayMinutes else { return nil }

            return DayAgenda.Entry(id: e.id.uuidString + DayAgenda.carriedMark, kind: .event, title: e.title,
                                   start: start - DayAgenda.dayMinutes, end: start + length - DayAgenda.dayMinutes)
        }
        return carried + own
    }
}
