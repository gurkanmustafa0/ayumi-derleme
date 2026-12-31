import Foundation
import SharedKernel





extension WeeklyReview {
    public struct Gauge: Equatable, Sendable, Identifiable {
        public enum Kind: String, Equatable, Sendable { case tus, sport, drums }
        public let kind: Kind
        public let value: String
        public let caption: String

        public let fraction: Double?

        public let beside: String?

        public let trend: Int
        public var id: String { kind.rawValue }
    }


    public struct DayBar: Equatable, Sendable, Identifiable {

        public let weekday: Int

        public let minutes: Int?
        public let goal: Int?
        public let away: Bool


        public let open: Bool
        public var id: Int { weekday }
        public var under: Bool { !open && !away && goal.map { g in g > 0 && (minutes ?? g) < g } == true }

        public var zero: Bool { !away && minutes == 0 }
    }


    public struct Meter: Equatable, Sendable, Identifiable {
        public enum Kind: String, Equatable, Sendable { case sleep, plan }
        public let kind: Kind
        public let value: String

        public let fraction: Double
        public let mark: Double?
        public let caption: String?
        public let low: Bool
        public var id: String { kind.rawValue }
    }

    public struct Digest: Equatable, Sendable {
        public let headline: String


        public let notice: String?
        public let gauges: [Gauge]

        public let days: [DayBar]
        public let meters: [Meter]
        public let sections: [Section]

        public let notes: [String]
    }

    public static let digestGood = "İyi gidenler", digestSlipped = "Aksayanlar", digestPlan = "Plan"
    public static let digestEmpty = "Bu haftaya ait kayıt yok."





    public static func digest(this: [Day], last: [Day], base: WeeklyEvaluation.Result, workoutTarget: Int? = nil, proteinTarget: Int? = nil,
                              syncUnsettled: Bool = false) -> Digest {
        func sign(_ a: Int, _ b: Int) -> Int { a > b ? 1 : a < b ? -1 : 0 }
        func measured(_ d: Day) -> Int? { d.studied.flatMap { $0 >= 0 && $0 < 10_000 ? $0 : nil } }
        let days = this.filter { !$0.away }, over = days.filter(\.closed)
        let pairs: [(Day, Day)] = syncUnsettled ? [] : over.compactMap { now in
            last.first { $0.closed && !$0.away && now.day.days(since: $0.day) == 7 }.map { (now, $0) }
        }

        func beside(_ whole: Bool, _ n: Int, _ now: String, _ before: String) -> String {
            whole ? "geçen hafta \(before)" : "biten \(n) günde \(now), geçen hafta \(before)"
        }
        var gauges: [Gauge] = [], parts: [String] = []

        let known = days.filter { measured($0) != nil }
        if !known.isEmpty {
            let total = known.reduce(0) { $0 + (measured($1) ?? 0) }, studyDays = known.filter { (measured($0) ?? 0) > 0 }.count


            let judged = syncUnsettled ? [] : over.filter { measured($0) != nil && ($0.goal ?? 0) > 0 }
            let done = judged.reduce(0) { $0 + (measured($1) ?? 0) }, goal = judged.reduce(0) { $0 + ($1.goal ?? 0) }
            let percent = judged.isEmpty ? nil : goalPercent(studied: done, goal: goal)
            let both = pairs.filter { measured($0.0) != nil && measured($0.1) != nil }
            let a = both.reduce(0) { $0 + (measured($1.0) ?? 0) }, b = both.reduce(0) { $0 + (measured($1.1) ?? 0) }
            let caption = "\(studyDays) gün" + (percent.map { p in judged.count == known.count ? " · hedefin %\(p) kadarı" : " · biten \(judged.count) günde hedefin %\(p) kadarı" } ?? "")
            if total > 0 || !judged.isEmpty || a + b > 0 {
                gauges.append(.init(kind: .tus, value: TodayText.duration(total), caption: caption,
                                    fraction: percent == nil ? nil : min(Double(done) / Double(goal), 1),
                                    beside: a + b > 0 ? beside(both.count == known.count, both.count, TodayText.duration(a), TodayText.duration(b)) : nil,
                                    trend: a + b > 0 ? sign(a, b) : 0))
            }
            if total > 0 { parts.append("\(studyDays) günde \(TodayText.duration(total)) TUS") }
        }

        let sport = days.filter(\.workout).count
        let sportPair = (pairs.filter { $0.0.workout }.count, pairs.filter { $0.1.workout }.count)
        if sport > 0 || sportPair.0 + sportPair.1 > 0 {
            let target = workoutTarget.flatMap { $0 > 0 ? $0 : nil }
            gauges.append(.init(kind: .sport, value: target.map { "\(sport)/\($0)" } ?? "\(sport)", caption: "antrenman",
                                fraction: target.map { min(Double(sport) / Double($0), 1) },
                                beside: pairs.isEmpty ? nil : beside(sportPair.0 == sport, pairs.count, "\(sportPair.0)", "\(sportPair.1)"),
                                trend: sign(sportPair.0, sportPair.1)))
            if sport > 0 { parts.append("\(sport) antrenman") }
        }

        func played(_ d: Day) -> Bool { (d.drums ?? 0) > 0 }
        let drums = days.filter(played)
        let drumsPair = (pairs.filter { played($0.0) }.count, pairs.filter { played($0.1) }.count)
        if !drums.isEmpty || drumsPair.0 + drumsPair.1 > 0 {
            gauges.append(.init(kind: .drums, value: "\(drums.count) gün", caption: drums.isEmpty ? "bateri" : TodayText.duration(drums.reduce(0) { $0 + ($1.drums ?? 0) }) + " bateri",
                                fraction: nil, beside: pairs.isEmpty ? nil : beside(drumsPair.0 == drums.count, pairs.count, "\(drumsPair.0) gün", "\(drumsPair.1) gün"),
                                trend: sign(drumsPair.0, drumsPair.1)))
            if !drums.isEmpty { parts.append("\(drums.count) gün bateri") }
        }


        let p = build(this: this, last: last, base: base, proteinTarget: proteinTarget, syncUnsettled: syncUnsettled).parts

        let bars: [DayBar] = known.isEmpty ? [] : this.map {
            .init(weekday: $0.day.isoWeekday, minutes: $0.away ? nil : measured($0), goal: syncUnsettled ? nil : $0.goal.flatMap { $0 > 0 ? $0 : nil },
                  away: $0.away, open: !$0.closed || syncUnsettled)
        }
        var meters: [Meter] = []
        if let n = p.nights {



            var before = ""
            if let was = p.nightsBefore, let same = p.nightsMatched {
                before = " · " + beside(same.count == n.count && same.mean == n.mean, same.count, TodayText.duration(same.mean), TodayText.duration(was)).replacingOccurrences(of: "günde", with: "gecede")
            }
            meters.append(.init(kind: .sleep, value: TodayText.duration(n.mean) + before, fraction: min(Double(n.mean) / 540, 1), mark: 360.0 / 540,
                                caption: n.short > 0 ? "\(n.count) gecenin \(n.short) tanesi 6 saatin altında" : "\(n.count) gece", low: n.mean < 360 || n.short >= 2))
        }
        if let share = p.planShare {
            meters.append(.init(kind: .plan, value: "%\(share) yapıldı" + (p.planBefore.map { " · geçen hafta %\($0)" } ?? ""), fraction: min(Double(share) / 100, 1),
                                mark: p.planBefore.map { min(Double($0) / 100, 1) }, caption: nil, low: false))
        }

        func said(_ lines: [String]) -> [String] { lines.filter { !p.drawn.contains($0) } }
        let good = (base.goalMet.map { [$0] } ?? []) + said(p.good)
        let sections = [Section(title: digestGood, lines: good), Section(title: digestSlipped, lines: (bars.isEmpty ? base.slips : []) + said(p.slips) + p.reasons),
                        Section(title: change, lines: said(p.changes)), Section(title: digestPlan, lines: said(p.plan))].filter { !$0.lines.isEmpty }
        let nothing = parts.isEmpty && sections.isEmpty && meters.isEmpty
        return Digest(headline: parts.isEmpty ? (nothing ? digestEmpty : "") : parts.joined(separator: " · "), notice: syncUnsettled ? WeeklyEvaluation.syncWait : nil,
                      gauges: gauges, days: bars, meters: meters, sections: sections, notes: base.notes)
    }
}
