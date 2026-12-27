import SharedKernel





public enum NeglectedGoals {
    public struct Area: Equatable, Sendable {
        public let name: String

        public let lastDone: LocalDay?

        public let afterDays: Int

        public init(name: String, lastDone: LocalDay?, afterDays: Int) {
            self.name = name
            self.lastDone = lastDone
            self.afterDays = afterDays
        }
    }

    public struct Finding: Equatable, Sendable {
        public let name: String

        public let days: Int
    }




    public static func find(_ areas: [Area], today: LocalDay,
                            isAway: (LocalDay) -> Bool = { _ in false }) -> [Finding] {
        if isAway(today) { return [] }
        return areas.compactMap { area -> Finding? in
            guard let last = area.lastDone, last <= today, area.afterDays > 0 else { return nil }
            var days = 0, d = last
            for _ in 0..<min(today.days(since: last), 3660) {
                guard let next = try? d.adding(days: 1) else { break }
                d = next
                if !isAway(d) { days += 1 }
            }
            return days >= area.afterDays ? Finding(name: area.name, days: days) : nil
        }
        .sorted { ($1.days, $0.name) < ($0.days, $1.name) }
    }


    public static func line(_ findings: [Finding]) -> String {
        findings.map { "\($0.name) \($0.days) gün" }.joined(separator: " · ")
    }
}
