import Foundation
import SharedKernel






public enum WeekTrend {

    public struct Day: Equatable, Sendable {
        public var studied: Int?
        public var goal: Int?
        public var away: Bool
        public init(studied: Int?, goal: Int?, away: Bool = false) { self.studied = studied; self.goal = goal; self.away = away }

        var counts: Bool { !away && studied != nil && (goal ?? 0) > 0 }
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
        let own = days.filter(\.counts)
        let goal = own.reduce(0) { $0 + ($1.goal ?? 0) }
        guard own.count >= daysNeed, goal > 0 else { return nil }
        let done = own.reduce(0) { $0 + min($1.studied ?? 0, 24 * 60) }
        return Week(start: start, share: Int((Double(done) * 100 / Double(goal)).rounded()), goal: goal, days: own.count)
    }



    public static func read(_ weeks: [(start: LocalDay, days: [Day])]) -> Finding? {
        let last = weeks.sorted { $0.start < $1.start }.suffix(span)
        guard last.count == span else { return nil }
        let read = last.compactMap { week($0.start, $0.days) }
        guard read.count == span else { return nil }
        let shares = read.map(\.share)
        let steps = zip(shares, shares.dropFirst()).map { $1 - $0 }
        if steps.allSatisfy({ $0 < 0 }), shares[0] - shares[span - 1] >= least { return Finding(direction: .falling, weeks: read) }
        if steps.allSatisfy({ $0 > 0 }), shares[span - 1] - shares[0] >= least { return Finding(direction: .rising, weeks: read) }
        return nil
    }

    static func shares(_ f: Finding) -> String { f.weeks.map { "%\($0.share)" }.joined(separator: ", ") }


    public static func line(_ f: Finding) -> String {
        switch f.direction {
        case .falling: return "Son üç haftada ders hedefine ulaşma oranı düştü: \(shares(f)). Program mı ağır geliyor, yoksa başka bir şey mi var?"
        case .rising: return "Son üç haftada ders hedefine ulaşma oranı yükseldi: \(shares(f))."
        }
    }


    public static func answers(_ f: Finding) -> [String] {
        f.direction == .falling ? ["Program ağır geliyor, konuşalım", "Başka bir şey var, konuşalım"] : []
    }


    public static func coachLine(_ f: Finding) -> String {
        let load = f.weeks.map { TodayText.duration($0.goal) }.joined(separator: ", ")
        let days = f.weeks.map { "\($0.days)" }.joined(separator: ", ")
        return "Son üç kapanmış hafta, hedefe ulaşma oranı \(f.direction == .falling ? "düşüyor" : "yükseliyor"): \(shares(f)) "
            + "(sayılan günlerin toplam hedefi \(load); sayılan gün \(days); kaydı ya da hedefi olmayan ve yoldaki günler sayılmadı). "
            + (f.direction == .falling ? "Neden belli değil: önce nedenini sor, yük artmış olabilir; nedeni anlamadan hedef değiştirme. Bunu her mesajda yineleme."
                                       : "İyileşmeyi bir kez, abartmadan söyle.")
    }
}
