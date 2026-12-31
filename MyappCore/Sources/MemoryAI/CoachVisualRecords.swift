import Foundation
import SharedKernel

extension CoachVisual {

    public struct Records: Sendable {

        public var studied: @Sendable (LocalDay) -> Int?

        public var goal: @Sendable (LocalDay) -> Int?

        public var workout: @Sendable (LocalDay) -> Bool

        public var firstWorkout: LocalDay?
        public init(studied: @escaping @Sendable (LocalDay) -> Int?, goal: @escaping @Sendable (LocalDay) -> Int?,
                    workout: @escaping @Sendable (LocalDay) -> Bool, firstWorkout: LocalDay?) {
            self.studied = studied; self.goal = goal; self.workout = workout; self.firstWorkout = firstWorkout
        }
    }

    static let months = ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"]
    static let weekdays = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]
    static func short(_ d: LocalDay) -> String { "\(d.day) \(months[d.month - 1])" }

    static func dated(_ d: LocalDay) -> String { String(format: "%02d.%02d.%04d", d.day, d.month, d.year) }




    static func hours(_ minutes: Int) -> Double { (Double(minutes) / 0.6).rounded() / 100 }
    static func validDayMinutes(_ value: Int?) -> Int? {
        guard let value, (0...24 * 60).contains(value) else { return nil }
        return value
    }
    static let invalidDailyNote = "geçersiz süreler boş"



    static let weeklyNote = "hafta başı; parantezde kayıtlı gün sayısı, hedef yalnız o günlerin; biri eksikse hedef boş"
    static let invalidWeeklyNote = "hafta başı; doğrulanmış gün, hedef yalnız o günlerin; eksik ve geçersiz boş"

    static let weeklyNotes = [weeklyNote, invalidWeeklyNote, "hafta başı, parantezde kayıtlı gün sayısı", "hafta başı, doğrulanmış gün; geçersizler boş"]







    public static func chart(_ request: Request, today: LocalDay, records: Records) -> Chart? {
        let record = request.record
        let count = min(max(request.count, 2), record.span.most)
        switch record {
        case .studyDaily:
            let days = (0..<count).reversed().compactMap { try? today.adding(days: -$0) }
            guard let first = days.first else { return nil }
            let rawDone = days.map(records.studied), rawGoals = days.map(records.goal)
            let knownDone = rawDone.map(validDayMinutes), knownGoals = rawGoals.map(validDayMinutes)
            let invalid = zip(rawDone, knownDone).contains { $0.0 != nil && $0.1 == nil }
                || zip(rawGoals, knownGoals).contains { $0.0 != nil && $0.1 == nil }
            let done = knownDone.map { $0.map(hours) }
            guard done.contains(where: { $0 != nil }) else { return nil }
            let goals = knownGoals.map { $0.flatMap { $0 > 0 ? hours($0) : nil } }
            var series = [Series(name: "Gerçekleşen", values: done)]
            if goals.contains(where: { $0 != nil }) { series.append(Series(name: "Hedef", values: goals)) }
            return Chart(title: "TUS, son \(days.count) gün", unit: "sa",
                         labels: days.map { "\(weekdays[$0.isoWeekday - 1]) \(short($0))" },
                         series: series, source: "kayıt · \(dated(first))–\(dated(today))" + (invalid ? " · " + invalidDailyNote : ""))
        case .studyWeekly, .sportWeekly:
            let starts = (0..<count).reversed().compactMap { try? today.startOfISOWeek.adding(days: -7 * $0) }
            guard let first = starts.first else { return nil }
            let weeks = starts.map { start in (0..<7).compactMap { try? start.adding(days: $0) }.filter { $0 <= today } }
            if record == .sportWeekly {
                guard let began = records.firstWorkout else { return nil }


                let done: [Double?] = weeks.map { w in
                    let n = w.filter(records.workout).count
                    return (w.last ?? first) < began.startOfISOWeek || n == 0 ? nil : Double(n)
                }
                guard done.contains(where: { $0 != nil }) else { return nil }
                return Chart(title: "Kayıtlı antrenman, son \(weeks.count) hafta", unit: "kayıtlı antrenman",
                             labels: starts.map { short($0) + " haftası" }, series: [Series(name: "", values: done)],
                             source: "kayıt · \(dated(first))–\(dated(today))")
            }
            var labels: [String] = [], done: [Double?] = [], goals: [Double?] = []
            var invalid = false
            for (start, week) in zip(starts, weeks) {
                let rawDone = week.map(records.studied), rawGoals = week.map(records.goal)
                let checkedDone = rawDone.map(validDayMinutes), checkedGoals = rawGoals.map(validDayMinutes)
                if zip(rawDone, checkedDone).contains(where: { $0.0 != nil && $0.1 == nil })
                    || zip(rawGoals, checkedGoals).contains(where: { $0.0 != nil && $0.1 == nil }) { invalid = true }
                let known = checkedDone.compactMap { $0 }



                let asked = zip(checkedDone, checkedGoals).filter { $0.0 != nil }.map(\.1)
                let goal = asked.contains(where: { $0 == nil }) ? [] : asked.compactMap { $0 }
                labels.append(short(start) + " (\(known.count) gün)")

                done.append(known.isEmpty ? nil : hours(known.reduce(0, +)))
                goals.append(goal.reduce(0, +) > 0 ? hours(goal.reduce(0, +)) : nil)
            }
            guard done.contains(where: { $0 != nil }) else { return nil }
            var series = [Series(name: "Gerçekleşen", values: done)]
            if goals.contains(where: { $0 != nil }) { series.append(Series(name: "Hedef", values: goals)) }
            return Chart(title: "TUS, son \(weeks.count) hafta", unit: "sa", labels: labels, series: series,
                         source: "kayıt · \(dated(first))–\(dated(today)) · " + (invalid ? invalidWeeklyNote : weeklyNote))
        }
    }
}
