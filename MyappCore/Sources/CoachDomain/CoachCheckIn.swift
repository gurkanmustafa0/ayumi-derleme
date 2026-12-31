import Foundation
import SharedKernel








public enum CoachCheckIn {
    public struct Facts: Equatable, Sendable {
        public var nowMinute: Int
        public var goal: Int?

        public var studied: Int?

        public var plannedByNow: Int?
        public var trend: WeekTrend.Finding?

        public var lastStudyEnd: Int?

        public var plannedLater: Int?



        public var plannedSinceLastStudy: Int?



        public var lateGoal: LateGoal?
        public init(nowMinute: Int, goal: Int? = nil, studied: Int? = nil, plannedByNow: Int? = nil, trend: WeekTrend.Finding? = nil,
                    lastStudyEnd: Int? = nil, plannedLater: Int? = nil, plannedSinceLastStudy: Int? = nil, lateGoal: LateGoal? = nil) {
            self.lateGoal = lateGoal
            self.nowMinute = nowMinute; self.goal = goal; self.studied = studied; self.plannedByNow = plannedByNow; self.trend = trend
            self.lastStudyEnd = lastStudyEnd; self.plannedLater = plannedLater; self.plannedSinceLastStudy = plannedSinceLastStudy
        }
    }

    public struct LateGoal: Equatable, Sendable {

        public var id: String
        public var noticed: String


        public var wish: Bool
        public init(goal: UUID, due: LocalDay, title: String, wish: Bool, standing: String) {
            self.wish = wish
            id = "goal." + goal.uuidString + "." + due.description
            noticed = "Günü belli hedef" + (wish ? " (söz değil, dilek)" : "") + " \"\(title)\", son gün \(due.description): \(standing). "
                + "Hız yalnız kayıtlı sayfalardan."
        }

        public static func isOne(_ id: String) -> Bool { id.hasPrefix("goal.") }
    }


    public struct Sent: Codable, Equatable, Sendable {
        public var day: String
        public var minute: Int
        public var id: String



        public var token: String?
        public init(day: String, minute: Int, id: String, token: String? = nil) {
            self.day = day; self.minute = minute; self.id = id; self.token = token
        }
    }

    public struct Due: Equatable, Sendable {
        public let id: String

        public let noticed: String
    }

    public static let dailyLimit = 2, spacing = 180, behindLeast = 60, kept = 60

    public static let longBreak = 90, breakLeast = 45, riskFrom = 16 * 60, riskLeast = 60, eveningFrom = 20 * 60 + 30

    public static let hours = 9 * 60..<21 * 60 + 30

    public static func trendID(_ f: WeekTrend.Finding) -> String {
        "trend." + (f.direction == .falling ? "falling" : "rising") + "." + (f.weeks.last?.start.description ?? "")
    }





    public static func isFree(_ minute: Int, of busy: [Range<Int>]) -> Bool {
        !busy.contains { $0.contains(minute) }
    }




    public static func calendarRanges(_ fresh: [CalendarBusy.Entry]?) -> [Range<Int>]? {
        fresh.map { $0.filter { $0.start < $0.end }.map { $0.start..<$0.end } }
    }








    public static func keptTimes(calendar: [Range<Int>]?, local: [Range<Int>]?,
                                 fixed: [Range<Int>], work: [Range<Int>]) -> [Range<Int>]? {
        guard let calendar, let local else { return nil }
        return (calendar + local + fixed + work).filter { $0.lowerBound < $0.upperBound }
    }



    public static func justRang(_ minute: Int, followUpOn: Bool) -> Bool {
        followUpOn && [840, 930, 1080].contains { (0..<45).contains(minute - $0) }
    }







    public static func sameOffer(_ offered: Due, on day: LocalDay, as again: (day: LocalDay, due: Due)?) -> Bool {
        guard let again else { return false }
        return again.day == day && again.due == offered
    }


    public static func due(_ f: Facts, day: LocalDay, sent: [Sent]) -> Due? {
        guard hours.contains(f.nowMinute) else { return nil }



        let durations = [f.goal, f.studied, f.plannedByNow, f.plannedLater, f.plannedSinceLastStudy]
        guard durations.allSatisfy({ $0.map { (0...24 * 60).contains($0) } ?? true }),
              f.lastStudyEnd.map({ (0...f.nowMinute).contains($0) }) ?? true else { return nil }
        guard roomLeft(day: day, minute: f.nowMinute, sent: sent) else { return nil }
        let today = sent.filter { $0.day == day.description }
        func d(_ m: Int) -> String { TodayText.duration(m) }
        func clock(_ m: Int) -> String { String(format: "%02d:%02d", (m / 60) % 24, m % 60) }
        func said(_ id: String) -> Bool { today.contains { $0.id == id } }

        if let goal = f.goal, goal > 0, let studied = f.studied, studied >= goal, !said("done") {
            return Due(id: "done", noticed: "Bugünkü kabul edilen TUS hedefi tamam: kayıtlı \(d(studied)), hedef \(d(goal)).")
        }
        if let goal = f.goal, goal > 0, let studied = f.studied, let planned = f.plannedByNow {
            let gap = min(planned, goal) - studied

            if studied > 0, let end = f.lastStudyEnd, f.nowMinute - end >= longBreak, gap >= breakLeast,
               let since = f.plannedSinceLastStudy, since >= breakLeast, !said("break"), !said("behind") {
                return Due(id: "break", noticed: "Son kayıtlı çalışma \(clock(end)) civarı bitti, \(d(f.nowMinute - end)) önce; zamanlı planda bu arada \(d(since)) ders vardı "
                    + "(bugün kayıtlı \(d(studied)), plana göre şimdiye kadar \(d(min(planned, goal)))). Bu yalnız plandan sapma: dinlendiğinin ya da çalışmadığının kanıtı değil, sayaç açmadan çalışmış olabilir.")
            }
            if gap >= behindLeast {
                let id = studied == 0 ? "notStarted" : "behind"

                if !today.contains(where: { $0.id == id || $0.id == "behind" }) {
                    let record = studied == 0 ? "Bugün henüz TUS kaydı yok" : "Bugün kayıtlı TUS \(d(studied))"
                    return Due(id: id, noticed: "\(record); zamanlı plana göre şimdiye kadar \(d(min(planned, goal))) olacaktı (fark \(d(gap))). "
                        + "Günün kabul edilen hedefi \(d(goal)).")
                }
            }
        }
        if let goal = f.goal, goal > 0, let studied = f.studied, studied < goal {
            let left = goal - studied

            if f.nowMinute >= riskFrom, f.nowMinute < eveningFrom, let later = f.plannedLater, left - later >= riskLeast, !said("risk") {
                return Due(id: "risk", noticed: "Günün hedefinden \(d(left)) kaldı (kayıtlı \(d(studied)) / \(d(goal))); zamanlı planda bugün için kalan ders \(d(later)). "
                    + "Plan böyle kalırsa hedeften \(d(left - later)) eksik kalır.")
            }

            if f.nowMinute >= eveningFrom, !said("evening"), !said("risk") {
                return Due(id: "evening", noticed: "Gün kapanıyor: kayıtlı TUS \(d(studied)), hedef \(d(goal)), kalan \(d(left)). "
                    + "Kayıt olmayan çalışma bu sayılarda yok.")
            }
        }
        if let goal = f.lateGoal, !goal.wish, !sent.contains(where: { $0.id == goal.id }) { return Due(id: goal.id, noticed: goal.noticed) }
        if let trend = f.trend {
            let id = trendID(trend)
            if !sent.contains(where: { $0.id == id }) { return Due(id: id, noticed: WeekTrend.coachLine(trend)) }
        }
        return nil
    }





    public static func moment(_ date: Date, in zone: TimeZone) -> (day: LocalDay, minute: Int)? {
        guard let day = try? LocalDay(planningDayContaining: date, in: zone) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.hour, .minute], from: date)
        guard let hour = c.hour, let minute = c.minute else { return nil }
        let m = hour * 60 + minute
        return (day, m < LocalDay.planningRolloverMinutes ? m + 24 * 60 : m)
    }







    public static func roomLeft(day: LocalDay, minute: Int, sent: [Sent]) -> Bool {
        guard hours.contains(minute) else { return false }
        for row in sent {
            let parts = row.day.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
            guard parts.count == 3, let y = parts[0], let m = parts[1], let d = parts[2],
                  let its = try? LocalDay(year: y, month: m, day: d), its.description == row.day, its <= day,
                  hours.contains(row.minute) else { return false }
        }
        let today = sent.filter { $0.day == day.description }
        return today.count < dailyLimit && today.allSatisfy { minute - $0.minute >= spacing }
    }




    public static func mayReserve(_ id: String, day: LocalDay, minute: Int, sent: [Sent]) -> Bool {
        guard roomLeft(day: day, minute: minute, sent: sent) else { return false }
        return !sent.contains { $0.id == id && (id.hasPrefix("trend.") || LateGoal.isOne(id) || $0.day == day.description) }
    }



    public static func removing(token: String, from sent: [Sent]) -> [Sent]? {
        guard let i = sent.lastIndex(where: { $0.token == token }) else { return nil }
        var rest = sent
        rest.remove(at: i)
        return rest
    }

    public static func adding(_ new: Sent, to sent: [Sent]) -> [Sent] { Array((sent + [new]).suffix(kept)) }
}

extension CoachCheckIn.LateGoal {



    public static func first(_ behind: [CoachCheckIn.LateGoal]) -> CoachCheckIn.LateGoal? { behind.first { !$0.wish } }
}
