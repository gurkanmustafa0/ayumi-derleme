import Foundation
import SharedKernel






public enum WeekTrend {

    public struct Day: Equatable, Sendable {
        public var studied: Int?
        public var goal: Int?
        public var away: Bool
        public init(studied: Int?, goal: Int?, away: Bool = false) { self.studied = studied; self.goal = goal; self.away = away }

        var counts: Bool {
            guard !away, let studied, let goal else { return false }
            return (0...1440).contains(studied) && (1...1440).contains(goal)
        }
    }

    public struct Week: Equatable, Sendable {
        public let start: LocalDay

        public let share: Int
        public let goal: Int
        public let days: Int
    }

    public enum Direction: Equatable, Sendable { case falling, rising }

    public struct Finding: Equatable, Sendable {
        public let direction: Direction

        public let weeks: [Week]
    }


    public static let span = 3, daysNeed = 4, least = 10

    static func week(_ start: LocalDay, _ days: [Day]) -> Week? {


        guard days.count <= 7 else { return nil }
        let own = days.filter(\.counts)
        let goal = own.reduce(0) { $0 + ($1.goal ?? 0) }
        guard own.count >= daysNeed, goal > 0 else { return nil }
        let done = own.reduce(0) { $0 + ($1.studied ?? 0) }
        return Week(start: start, share: Int((Double(done) * 100 / Double(goal)).rounded()), goal: goal, days: own.count)
    }





    public static func closedWeeks(before day: LocalDay, studied: (LocalDay) -> Int?, goal: (LocalDay) -> Int?,
                                   away: (LocalDay) -> Bool) -> [(start: LocalDay, days: [Day])] {
        (1...span).compactMap { back in
            guard let start = try? day.startOfISOWeek.adding(days: -7 * back) else { return nil }
            let days: [Day] = (0..<7).compactMap { offset in
                guard let d = try? start.adding(days: offset) else { return nil }
                return Day(studied: studied(d), goal: goal(d), away: away(d))
            }
            return (start, days)
        }
    }



    public static func read(_ weeks: [(start: LocalDay, days: [Day])]) -> Finding? {
        let last = Array(weeks.sorted { $0.start < $1.start }.suffix(span))
        guard last.count == span, last.allSatisfy({ $0.start.isoWeekday == 1 }),
              zip(last, last.dropFirst()).allSatisfy({ pair in pair.1.start.days(since: pair.0.start) == 7 }) else { return nil }
        let read = last.compactMap { week($0.start, $0.days) }
        guard read.count == span else { return nil }
        let shares = read.map(\.share)
        let steps = zip(shares, shares.dropFirst()).map { $1 - $0 }
        if steps.allSatisfy({ $0 < 0 }), shares[0] - shares[span - 1] >= least { return Finding(direction: .falling, weeks: read) }
        if steps.allSatisfy({ $0 > 0 }), shares[span - 1] - shares[0] >= least { return Finding(direction: .rising, weeks: read) }
        return nil
    }

    static func shares(_ f: Finding) -> String { f.weeks.map { "%\($0.share)" }.joined(separator: ", ") }


    public static func coachLine(_ f: Finding) -> String {
        let load = f.weeks.map { TodayText.duration($0.goal) }.joined(separator: ", ")
        let days = f.weeks.map { "\($0.days)" }.joined(separator: ", ")
        return "Son üç kapanmış hafta, hedefe ulaşma oranı \(f.direction == .falling ? "düşüyor" : "yükseliyor"): \(shares(f)) "
            + "(sayılan günlerin toplam hedefi \(load); sayılan gün \(days); kaydı ya da hedefi olmayan ve yoldaki günler sayılmadı). "
            + (f.direction == .falling ? "Nedeni kayıtlarda yok; yük artmış da olabilir. " : "")
            + "Bu satır sana her mesajda gelir; konu her mesajın konusu değildir."
    }
}
