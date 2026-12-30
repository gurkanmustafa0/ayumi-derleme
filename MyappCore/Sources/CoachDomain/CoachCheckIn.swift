import Foundation
import SharedKernel





public enum CoachCheckIn {
    public struct Facts: Equatable, Sendable {
        public var nowMinute: Int
        public var goal: Int?

        public var studied: Int?

        public var plannedByNow: Int?
        public var trend: WeekTrend.Finding?
        public init(nowMinute: Int, goal: Int? = nil, studied: Int? = nil, plannedByNow: Int? = nil, trend: WeekTrend.Finding? = nil) {
            self.nowMinute = nowMinute; self.goal = goal; self.studied = studied; self.plannedByNow = plannedByNow; self.trend = trend
        }
    }


    public struct Sent: Codable, Equatable, Sendable {
        public var day: String
        public var minute: Int
        public var id: String
        public init(day: String, minute: Int, id: String) { self.day = day; self.minute = minute; self.id = id }
    }

    public struct Due: Equatable, Sendable {
        public let id: String

        public let noticed: String
    }

    public static let dailyLimit = 2, spacing = 180, behindLeast = 60, kept = 60

    public static let hours = 9 * 60..<21 * 60 + 30

    public static func trendID(_ f: WeekTrend.Finding) -> String {
        "trend." + (f.direction == .falling ? "falling" : "rising") + "." + (f.weeks.last?.start.description ?? "")
    }


    public static func due(_ f: Facts, day: LocalDay, sent: [Sent]) -> Due? {
        guard hours.contains(f.nowMinute) else { return nil }
        let today = sent.filter { $0.day == day.description }
        guard today.count < dailyLimit, today.allSatisfy({ abs(f.nowMinute - $0.minute) >= spacing }) else { return nil }
        func d(_ m: Int) -> String { TodayText.duration(m) }
        if let goal = f.goal, goal > 0, let studied = f.studied, let planned = f.plannedByNow {
            let gap = min(planned, goal) - studied
            if gap >= behindLeast {
                let id = studied == 0 ? "notStarted" : "behind"

                if !today.contains(where: { $0.id == id || $0.id == "behind" }) {
                    let record = studied == 0 ? "Bugün henüz TUS kaydı yok" : "Bugün kayıtlı TUS \(d(studied))"
                    return Due(id: id, noticed: "\(record); zamanlı plana göre şimdiye kadar \(d(min(planned, goal))) olacaktı (fark \(d(gap))). "
                        + "Günün kabul edilen hedefi \(d(goal)).")
                }
            }
        }
        if let trend = f.trend {
            let id = trendID(trend)
            if !sent.contains(where: { $0.id == id }) { return Due(id: id, noticed: WeekTrend.coachLine(trend)) }
        }
        return nil
    }

    public static func adding(_ new: Sent, to sent: [Sent]) -> [Sent] { Array((sent + [new]).suffix(kept)) }
}
