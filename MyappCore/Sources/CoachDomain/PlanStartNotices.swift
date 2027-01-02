import Foundation
import SharedKernel





public enum PlanStartNotices {

    public static let leadKey = "notifications.planLead"

    public static let leads = [0, 5, 10, 15, 30]
    public static let defaultLead = 10


    public static func lead(stored: Int?) -> Int {
        stored.flatMap { leads.contains($0) ? $0 : nil } ?? defaultLead
    }

    public static func leadText(_ minutes: Int) -> String {
        minutes == 0 ? "Başlayınca" : "\(minutes) dk önce"
    }



    public struct Job: Equatable, Sendable {
        public let key: String
        public let title: String
        public let start: Date
        public let end: Date

        public init(key: String, title: String, start: Date, end: Date) {
            self.key = key
            self.title = title
            self.start = start
            self.end = end
        }
    }

    public struct Notice: Equatable, Sendable {



        public let key: String
        public let title: String
        public let body: String
        public let fire: Date
        public let start: Date
        public let end: Date


        public func named(_ other: String) -> Notice {
            Notice(key: key, title: other, body: body, fire: fire, start: start, end: end)
        }
    }





    public static func notices(_ jobs: [Job], lead: Int, now: Date, quiet: QuietHours?,
                               timeZone: TimeZone) -> [Notice] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func isQuiet(_ date: Date) -> Bool {
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return quiet?.contains(minuteOfDay: (parts.hour ?? 0) * 60 + (parts.minute ?? 0)) ?? false
        }
        return jobs.filter { $0.start > now }.sorted { ($0.start, $0.key) < ($1.start, $1.key) }.map { job in
            let early = job.start.addingTimeInterval(TimeInterval(-lead * 60))
            let goesOn = jobs.contains {
                $0.key != job.key && $0.start < job.start && $0.end > early && name($0.title) == name(job.title)
            }
            let atStart = lead <= 0 || early <= now || goesOn || (isQuiet(early) && !isQuiet(job.start))
            let parts = calendar.dateComponents([.hour, .minute], from: job.start)
            let clock = TodayText.clock((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
            return Notice(key: "\(job.key)-\(Int(job.start.timeIntervalSince1970 / 60))", title: job.title,
                          body: atStart ? "\(clock) · Şimdi" : "\(clock) · \(lead) dk sonra",
                          fire: atStart ? job.start : early, start: job.start, end: job.end)
        }
    }


    public struct Countdown: Equatable, Sendable {
        public let key: String
        public let title: String
        public let fire: Date
        public let end: Date

        public let started: Bool

        public init(key: String, title: String, fire: Date, end: Date, started: Bool) {
            self.key = key
            self.title = title
            self.fire = fire
            self.end = end
            self.started = started
        }
    }




    public static let countdownLimit = 2







    public static func countdowns(_ notices: [Notice], ringing: Set<String>, held: [Countdown],
                                  now: Date) -> (end: Set<String>, update: [Notice], add: [Notice]) {
        let wanted = notices.filter { ringing.contains($0.key) && $0.fire < $0.start && $0.fire > now }.prefix(countdownLimit)
        func says(_ n: Notice, _ h: Countdown) -> Bool { n.key == h.key && n.title == h.title && n.end == h.end }
        var kept = Set<String>()
        var update: [Notice] = []
        for h in held {
            if h.started {
                guard let notice = notices.first(where: { $0.key == h.key }) else { continue }
                kept.insert(h.key)
                if !says(notice, h) { update.append(notice) }
            } else if wanted.contains(where: { says($0, h) && $0.fire == h.fire }) {
                kept.insert(h.key)
            }
        }
        return (Set(held.map(\.key)).subtracting(kept), update, wanted.filter { !kept.contains($0.key) })
    }



    private static func name(_ title: String) -> String {
        let key = TaskShaping.matchKey(title)
        return key.replacingOccurrences(of: #"\s*\(\d+\.?\s*blok\)$"#, with: "", options: .regularExpression)
    }
}

extension CoachPilotState {



    public func noticeJobs(on day: LocalDay, board: TodayBoard?, nowMinute: Int, fixedOff: Set<UUID>,
                           timeZone: TimeZone) -> [PlanStartNotices.Job] {
        var jobs: [PlanStartNotices.Job] = []
        func add(_ key: String, _ title: String, _ start: Int, _ end: Int, _ day: LocalDay) {
            guard let zero = try? day.start(in: timeZone) else { return }
            jobs.append(.init(key: key, title: title, start: zero.addingTimeInterval(TimeInterval(start * 60)),
                              end: zero.addingTimeInterval(TimeInterval(end * 60))))
        }



        for item in board?.items ?? [] where ringsAtStart(item, on: day, nowMinute: nowMinute) || isGoingOn(item, on: day, nowMinute: nowMinute) {
            add("\(day.description)-\(item.taskID.rawValue.uuidString)", title(of: item.taskID, on: day) ?? "İş",
                item.range.start, item.range.end, day)
        }



        if !isAway(day) {
            for block in FixedStartNudges.due(fixedBlocks(on: day), nowMinute: Int.min, off: fixedOff, mark: { fixedMark($0, on: day) })
            where block.end > nowMinute {
                add("\(day.description)-fixed-\(block.id.uuidString)", block.title, block.start, block.end, day)
            }
        }
        if let next = Self.nextDay(after: day), !isAway(next) {
            for t in aheadNotifications(on: next, fixedOff: fixedOff) { add(t.key, t.title, t.minute, t.end, next) }
        }
        return jobs
    }

    private func isGoingOn(_ item: TodayItem, on day: LocalDay, nowMinute: Int) -> Bool {
        planForm(on: day).showsTimes && item.state != .done && item.range.start <= nowMinute && item.range.end > nowMinute
            && !mealIDs(on: day).contains(item.taskID.rawValue) && planItemIsCurrent(item.taskID, range: item.range, on: day)
    }
}
