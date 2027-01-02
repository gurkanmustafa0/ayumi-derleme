import Foundation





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


    private static func name(_ title: String) -> String {
        var name = title
        if name.hasSuffix(")"), let open = name.lastIndex(of: "(") { name = String(name[..<open]) }
        return TaskShaping.matchKey(name)
    }
}
