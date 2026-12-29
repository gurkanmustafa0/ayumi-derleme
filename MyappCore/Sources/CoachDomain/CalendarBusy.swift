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

        public init(title: String, start: Int, end: Int) {
            self.title = title
            self.start = start
            self.end = end
        }
    }


    public static let eventLimit = 30

    public static let titleLimit = 80

    public static let blockTitle = "Takvim"


    public let entries: [Entry]

    public let allDay: [String]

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


    public func ranges(in window: MinuteRange) -> [MinuteRange] {
        var merged: [MinuteRange] = []
        for e in entries {
            let s = max(e.start, window.start), t = min(e.end, window.end)
            guard s < t else { continue }
            if let last = merged.last, s <= last.end {
                merged[merged.count - 1] = MinuteRange(checkedStart: last.start, end: max(last.end, t))
            } else {
                merged.append(MinuteRange(checkedStart: s, end: t))
            }
        }
        return merged
    }




    public func blocks(in window: MinuteRange) -> [CoachPilotState.BlockRecord] {
        ranges(in: window).map {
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
