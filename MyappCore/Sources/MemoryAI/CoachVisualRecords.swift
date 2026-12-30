import Foundation
import SharedKernel

extension CoachVisual {

    public struct Records: Sendable {

        public var studied: @Sendable (LocalDay) -> Int?

        public var goal: @Sendable (LocalDay) -> Int?

        public var workout: @Sendable (LocalDay) -> Bool

        public var firstWorkout: LocalDay?
        public var weeklyWorkoutTarget: Int?
        public init(studied: @escaping @Sendable (LocalDay) -> Int?, goal: @escaping @Sendable (LocalDay) -> Int?,
                    workout: @escaping @Sendable (LocalDay) -> Bool, firstWorkout: LocalDay?, weeklyWorkoutTarget: Int?) {
            self.studied = studied; self.goal = goal; self.workout = workout; self.firstWorkout = firstWorkout; self.weeklyWorkoutTarget = weeklyWorkoutTarget
        }
    }

    static let months = ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"]
    static let weekdays = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]
    static func short(_ d: LocalDay) -> String { "\(d.day) \(months[d.month - 1])" }
    static func hours(_ minutes: Int) -> Double { (Double(minutes) / 6).rounded() / 10 }




    public static func chart(_ record: Record, count: Int, today: LocalDay, records: Records) -> Chart? {
        let count = min(max(count, 2), record.span.most)
        switch record {
        case .studyDaily:
            let days = (0..<count).reversed().compactMap { try? today.adding(days: -$0) }
            guard let first = days.first else { return nil }
            let done = days.map { records.studied($0).map(hours) }
            guard done.contains(where: { $0 != nil }) else { return nil }
            let goals = days.map { records.goal($0).flatMap { $0 > 0 ? hours($0) : nil } }
            var series = [Series(name: "Gerçekleşen", values: done)]
            if goals.contains(where: { $0 != nil }) { series.append(Series(name: "Hedef", values: goals)) }
            return Chart(title: "TUS, son \(days.count) gün", unit: "sa",
                         labels: days.map { $0 == today ? "Bugün" : "\(weekdays[$0.isoWeekday - 1]) \($0.day)" },
                         series: series, source: "kayıt · \(short(first))–\(short(today))")
        case .studyWeekly, .sportWeekly:
            let starts = (0..<count).reversed().compactMap { try? today.startOfISOWeek.adding(days: -7 * $0) }
            guard let first = starts.first else { return nil }
            let weeks = starts.map { start in (0..<7).compactMap { try? start.adding(days: $0) }.filter { $0 <= today } }
            if record == .sportWeekly {
                guard let began = records.firstWorkout else { return nil }
                let done: [Double?] = weeks.map { w in (w.last ?? first) < began.startOfISOWeek ? nil : Double(w.filter(records.workout).count) }
                guard done.contains(where: { $0 != nil }) else { return nil }
                var series = [Series(name: "Yapılan", values: done)]
                if let target = records.weeklyWorkoutTarget, target > 0 { series.append(Series(name: "Hedef", values: weeks.map { _ in Double(target) })) }
                return Chart(title: "Spor, son \(weeks.count) hafta", unit: "antrenman",
                             labels: starts.map { $0 == today.startOfISOWeek ? "Bu hafta" : short($0) }, series: series,
                             source: "kayıt · \(short(first))–\(short(today))")
            }
            var labels: [String] = [], done: [Double?] = [], goals: [Double?] = []
            for (start, week) in zip(starts, weeks) {
                let known = week.compactMap(records.studied)
                let goal = week.compactMap(records.goal).filter { $0 > 0 }
                labels.append((start == today.startOfISOWeek ? "Bu hafta" : short(start)) + " (\(known.count) gün)")
                done.append(known.isEmpty ? nil : hours(known.reduce(0, +)))
                goals.append(goal.isEmpty ? nil : hours(goal.reduce(0, +)))
            }
            guard done.contains(where: { $0 != nil }) else { return nil }
            var series = [Series(name: "Gerçekleşen", values: done)]
            if goals.contains(where: { $0 != nil }) { series.append(Series(name: "Hedef", values: goals)) }
            return Chart(title: "TUS, son \(weeks.count) hafta", unit: "sa", labels: labels, series: series,
                         source: "kayıt · \(short(first))–\(short(today)) · parantezde kayıtlı gün sayısı")
        }
    }
}
