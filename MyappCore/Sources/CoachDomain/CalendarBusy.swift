import Foundation
import SharedKernel











public struct CalendarEvent: Equatable, Sendable {
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool

    public init(title: String, start: Date, end: Date, isAllDay: Bool) {
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
    }
}


public struct CalendarBusy: Equatable, Sendable {


    public struct Entry: Equatable, Sendable {
        public let title: String
        public let start: Int
        public let end: Int


        public let openEnded: Bool

        public init(title: String, start: Int, end: Int, openEnded: Bool = false) {
            self.title = title
            self.start = start
            self.end = end
            self.openEnded = openEnded
        }
    }


    public static let eventLimit = 30

    public static let titleLimit = 80

    public static let blockTitle = "Takvim"


    public let entries: [Entry]

    public let allDay: [String]


    public private(set) var reservations: [Entry] = []

    private init(apple: CalendarBusy, local: [Entry]) {
        allDay = apple.allDay
        let filtered = local.filter { $0.start >= MinuteRange.rolloverMinute && $0.end <= MinuteRange.maxEnd && $0.start < $0.end }
        reservations = apple.reservations + filtered
        entries = (apple.entries + filtered).sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }
    }

    public func reserving(_ local: [Entry]) -> CalendarBusy {
        local.isEmpty ? self : CalendarBusy(apple: self, local: local)
    }



    public func reservationConflict(in input: CoachPilotState.InputRecord, fixed: [CoachPilotState.BlockRecord]) -> String? {
        guard !reservations.isEmpty else { return nil }
        let done = Set(input.completed.map(\.taskID))


        let pending = reservations.filter { $0.end > input.notBefore }.sorted { $0.start < $1.start }
        for (left, right) in zip(pending, pending.dropFirst()) where max(right.start, input.notBefore) < min(left.end, right.end)
            && !(left.openEnded && right.start > left.start) {
            let time = TodayText.clock(right.start)
            return "\(time) için iki etkinlik çakışıyor. Hangisinin saatini değiştirelim?"
        }
        for reservation in pending {



            let known = reservation.openEnded ? reservation.start + 1 : reservation.end
            func overlaps(_ start: Int, _ end: Int) -> Bool {
                start < known && end > max(input.notBefore, reservation.start)
            }




            func inTail(_ lock: CoachPilotState.TimedRecord) -> Bool {
                reservation.openEnded && lock.start < reservation.end && lock.end > max(input.notBefore, reservation.start)
                    && input.fixed.contains { Self.isCalendarBlock($0.id) && $0.start < lock.end && $0.end > lock.start }
            }
            let locked = input.locks.first { !done.contains($0.taskID) && (overlaps($0.start, $0.end) || inTail($0)) }
            let block = fixed.first { overlaps($0.start, $0.end)
                && !($0.start == reservation.start && $0.end == reservation.end && $0.title == reservation.title) }
            if let start = locked?.start ?? block?.start {
                let time = TodayText.clock(max(start, reservation.start))
                return "\(time) için takvimle çakışan \(locked == nil ? "sabit" : "kilitli") bir iş var. Hangi saati değiştirelim?"
            }
        }
        return nil
    }

    public static let none = CalendarBusy(entries: [], allDay: [])

    public var isEmpty: Bool { entries.isEmpty && allDay.isEmpty }





    public func missing<E>(_ events: [E], title: (E) -> String, minute: (E) -> Int?) -> [E] {
        var names = allDay, timed = entries
        return events.filter { event in
            let name = Self.clean(title(event))
            if let start = minute(event) {
                guard let i = timed.firstIndex(where: { $0.title == name && $0.start == start }) else { return true }
                timed.remove(at: i)
            } else {
                guard let i = names.firstIndex(of: name) else { return true }
                names.remove(at: i)
            }
            return false
        }
    }




    public init(entries: [Entry], allDay: [String]) {
        let names = allDay.map(Self.clean).prefix(Self.eventLimit)
        let timed = entries.compactMap { e -> Entry? in
            let s = min(max(e.start, 0), MinuteRange.maxEnd), t = min(max(e.end, 0), MinuteRange.maxEnd)
            return s < t ? Entry(title: Self.clean(e.title), start: s, end: t) : nil
        }.sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }
        self.allDay = Array(names)
        self.entries = Array(timed.prefix(max(0, Self.eventLimit - names.count)))
    }



    public init(events: [CalendarEvent], day: LocalDay, timeZone: TimeZone) {
        var timed: [Entry] = []
        var allDay: [String] = []
        for e in events.sorted(by: { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }) {
            guard e.end > e.start || (e.isAllDay && e.end >= e.start) else { continue }
            let s = Self.minute(of: e.start, on: day, timeZone: timeZone, roundUp: false)
            let t = Self.minute(of: e.end, on: day, timeZone: timeZone, roundUp: true)
            if e.isAllDay {

                if s < 24 * 60 && max(t, s + 1) > 0 { allDay.append(e.title) }
            } else if s < MinuteRange.maxEnd && t > 0 {
                timed.append(Entry(title: e.title, start: s, end: t))
            }
        }
        self.init(entries: timed, allDay: allDay)
    }




    public static func allTimed(events: [CalendarEvent], day: LocalDay, timeZone: TimeZone) -> [Entry] {
        events.compactMap { e -> Entry? in
            guard !e.isAllDay, e.end > e.start else { return nil }
            let s = min(max(minute(of: e.start, on: day, timeZone: timeZone, roundUp: false), 0), MinuteRange.maxEnd)
            let t = min(max(minute(of: e.end, on: day, timeZone: timeZone, roundUp: true), 0), MinuteRange.maxEnd)
            return s < t ? Entry(title: clean(e.title), start: s, end: t) : nil
        }.sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }
    }






    public func ranges(in window: MinuteRange, standing: [MinuteRange] = []) -> [MinuteRange] {
        var pieces: [(Int, Int)] = []
        for e in entries {
            var parts = [(e.start, e.end)]
            if e.openEnded {
                for lock in standing where lock.start > e.start {
                    parts = parts.flatMap { p -> [(Int, Int)] in
                        guard lock.start < p.1, lock.end > p.0 else { return [p] }
                        return [(p.0, lock.start), (lock.end, p.1)].filter { $0.0 < $0.1 }
                    }
                }
            }
            pieces += parts
        }
        var merged: [MinuteRange] = []
        for e in pieces.sorted(by: { ($0.0, $0.1) < ($1.0, $1.1) }) {
            let s = max(e.0, window.start), t = min(e.1, window.end)
            guard s < t else { continue }
            if let last = merged.last, s <= last.end {
                merged[merged.count - 1] = MinuteRange(checkedStart: last.start, end: max(last.end, t))
            } else {
                merged.append(MinuteRange(checkedStart: s, end: t))
            }
        }
        return merged
    }




    public func blocks(in window: MinuteRange, standing: [MinuteRange] = []) -> [CoachPilotState.BlockRecord] {
        ranges(in: window, standing: standing).map {
            CoachPilotState.BlockRecord(id: Self.blockID(start: $0.start, end: $0.end), title: Self.blockTitle,
                                        kind: .fixedObligation, start: $0.start, end: $0.end)
        }
    }




    public func coachLines(in window: MinuteRange, showTitles: Bool) -> [String] {
        if showTitles {
            return allDay.map { "Tüm gün (Takvim): \($0)" }
                + entries.map { "Takvim \(TodayText.clock($0.start))–\(TodayText.clock($0.end)): \($0.title)" }
        }
        var lines = ranges(in: window).map { "Meşgul \(TodayText.range($0)) (Takvim)" }
        if !allDay.isEmpty { lines.insert("Tüm gün etkinlik: \(allDay.count) (Takvim)", at: 0) }
        return lines
    }



    private static let idPrefix = "CA1E0DA5-0000-4000-8000-"


    public static func blockID(start: Int, end: Int) -> UUID {
        let s = min(max(start, 0), 0xFFFFFF), t = min(max(end, 0), 0xFFFFFF)
        return UUID(uuidString: idPrefix + String(format: "%06X%06X", s, t))!
    }

    public static func isCalendarBlock(_ id: UUID) -> Bool { id.uuidString.hasPrefix(idPrefix) }



    static func clean(_ title: String) -> String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines).joined(separator: " ")
        return t.isEmpty ? "Etkinlik" : String(t.prefix(titleLimit))
    }




    static func minute(of date: Date, on day: LocalDay, timeZone: TimeZone, roundUp: Bool) -> Int {
        guard let other = try? LocalDay(containing: date, in: timeZone) else { return roundUp ? 0 : MinuteRange.maxEnd }
        let days = other.days(since: day)
        if days < -1 { return -1 }
        if days > 2 { return MinuteRange.maxEnd + 1 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        var m = days * 24 * 60 + (c.hour ?? 0) * 60 + (c.minute ?? 0)
        if roundUp && ((c.second ?? 0) > 0 || (c.nanosecond ?? 0) > 0) { m += 1 }
        return m
    }
}



extension CoachPilotState {



    public func calendarItems(on day: LocalDay, timeZone: TimeZone) -> [CalendarWriteItem] {
        guard let plan = try? shownPlan(for: day) else { return [] }
        let done = Set(record(for: day).completed.map(\.taskID))

        let meals = mealIDs(on: day)
        return plan.items.filter { !done.contains($0.taskID.rawValue) && !meals.contains($0.taskID.rawValue) }.compactMap {
            calendarItem(taskID: $0.taskID, range: $0.range, on: day, timeZone: timeZone)
        }
    }



    public func calendarItem(taskID: RecordID, range: MinuteRange, on day: LocalDay,
                             timeZone: TimeZone) -> CalendarWriteItem? {
        CalendarWriteItem.timed(key: CalendarWriteKey.make(.plan, id: taskID.rawValue, day: day),
                                title: title(of: taskID, on: day) ?? "İş", day: day, minute: range.start,
                                minutes: range.duration, timeZone: timeZone)
    }
}

extension CalendarBusy {





    public static func isKnown(connected: Bool, fullAccess: Bool, readOnce: Bool) -> Bool {
        !connected || (fullAccess && readOnce)
    }
}
