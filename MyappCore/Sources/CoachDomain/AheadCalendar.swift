import Foundation
import SharedKernel














extension CoachPilotState {



    public func hasAheadWork(on day: LocalDay, today: LocalDay) -> Bool {
        guard (try? AheadPlan.checkDay(day, today: today)) != nil else { return false }
        let r = record(for: day)
        return r.tasks.contains { DayIntent.isAheadTaskID($0.id) } || r.fixed.contains { DayIntent.isAheadTaskID($0.id) }
    }


    public func aheadDays(from first: LocalDay, through last: LocalDay, today: LocalDay) -> Set<LocalDay> {
        var out = Set<LocalDay>()
        let count = last.days(since: first)
        guard count >= 0 else { return out }
        for offset in 0...min(count, AheadPlan.maxDaysAhead + 1) {
            guard let d = try? first.adding(days: offset) else { continue }
            if hasAheadWork(on: d, today: today) { out.insert(d) }
        }
        return out
    }



    public static func aheadCalendarKey(_ id: UUID, on day: LocalDay) -> String? {
        guard DayIntent.isAheadTaskID(id) else { return nil }
        return CalendarWriteKey.make(.plan, id: id, day: day)
    }





    public func aheadCalendarItem(_ id: UUID, on day: LocalDay, today: LocalDay,
                                  timeZone: TimeZone) -> CalendarWriteItem? {
        guard (try? AheadPlan.checkDay(day, today: today)) != nil, let key = Self.aheadCalendarKey(id, on: day),
              let row = aheadRows(on: day).first(where: { $0.id == id && $0.editable }), let start = row.start
        else { return nil }
        return CalendarWriteItem.timed(key: key, title: row.title, day: day, minute: start, minutes: row.minutes,
                                       timeZone: timeZone)
    }
}



public enum FutureDayCalendar {


    public struct ReadEvent: Equatable, Sendable {
        public let title: String
        public let start: Date
        public let end: Date
        public let isAllDay: Bool
        public let marker: URL?

        public init(title: String, start: Date, end: Date, isAllDay: Bool, marker: URL? = nil) {
            self.title = title
            self.start = start
            self.end = end
            self.isAllDay = isAllDay
            self.marker = marker
        }
    }


    public struct Line: Equatable, Sendable {
        public let title: String
        public let start: Int?
        public let end: Int?

        public init(title: String, start: Int?, end: Int?) {
            self.title = title
            self.start = start
            self.end = end
        }
    }





    public static func readWindow(for day: LocalDay, today: LocalDay, timeZone: TimeZone) -> (start: Date, end: Date)? {
        guard (try? AheadPlan.checkDay(day, today: today)) != nil, let start = try? day.start(in: timeZone),
              let next = try? day.adding(days: 1), let nextStart = try? next.start(in: timeZone) else { return nil }
        return (start, nextStart.addingTimeInterval(TimeInterval(LocalDay.planningRolloverMinutes * 60)))
    }





    public static func lines(_ events: [ReadEvent], day: LocalDay, rows: [AheadPlan.Row], lifeEventIDs: [UUID] = [],
                             timeZone: TimeZone) -> [Line] {
        let keys: [String] = rows.map { CalendarWriteKey.make(.plan, id: $0.id, day: day) }
            + lifeEventIDs.map { CalendarWriteKey.make(.event, id: $0, day: day) }
        let shown = Set(keys.compactMap(CalendarOwnCalendar.marker(for:)))
        let others = events.filter { e in e.marker.map { !shown.contains($0) } ?? true }
        let busy = CalendarBusy(events: others.map {
            CalendarEvent(title: $0.title, start: $0.start, end: $0.end, isAllDay: $0.isAllDay)
        }, day: day, timeZone: timeZone)
        let timed = rows.filter { $0.start != nil }
        let entries = busy.entries.filter { e in
            !timed.contains { r in
                r.start == e.start && (r.start ?? 0) + r.minutes == e.end && CoachPilotState.sameFixedName(r.title, e.title)
            }
        }
        return busy.allDay.map { Line(title: $0, start: nil, end: nil) }
            + entries.map { Line(title: $0.title, start: $0.start, end: $0.end) }
    }





    public static func removalKey(_ id: UUID, on day: LocalDay, map: CalendarWriteMap) -> String? {
        guard let key = CoachPilotState.aheadCalendarKey(id, on: day), map.isWritten(key) else { return nil }
        return key
    }
}









extension AheadPlan {

    public enum CalendarLookup: Equatable, Sendable {

        case found

        case notFound


        case unavailable
    }


    public enum CalendarState: Equatable, Sendable {

        case free
        case onCalendar

        case cannotVerify
    }


    public static func calendarState(localHit: Bool, lookup: CalendarLookup) -> CalendarState {
        if localHit { return .onCalendar }
        switch lookup {
        case .found: return .onCalendar
        case .notFound: return .free
        case .unavailable: return .cannotVerify
        }
    }

    static func requireOffCalendar(_ state: CalendarState) throws {
        switch state {
        case .free: return
        case .onCalendar: throw Problem.onCalendar
        case .cannotVerify: throw Problem.calendarUnverified
        }
    }
}

extension FutureDayCalendar {



    public static func lineState(_ id: UUID, on day: LocalDay, map: CalendarWriteMap,
                                 lookup: (String) -> AheadPlan.CalendarLookup) -> AheadPlan.CalendarState {
        guard let key = CoachPilotState.aheadCalendarKey(id, on: day) else { return .free }
        let local: Bool = map.isWritten(key)
        return AheadPlan.calendarState(localHit: local, lookup: local ? .found : lookup(key))
    }
}
