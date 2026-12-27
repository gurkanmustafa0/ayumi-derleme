import Foundation
import SharedKernel





public enum DailyNudges {
    public struct Nudge: Equatable, Sendable {
        public let id: String
        public let title: String
        public let body: String
        public let fire: Date
    }

    public static let morningMinute = 7 * 60 + 30
    public static let eveningMinute = 23 * 60 + 30
    public static let weeklyMinute = 20 * 60
    public static let studyGapMinute = 19 * 60
    public static let studyGapDays = 2
    public static let motivationMinute = 14 * 60 + 30

    public static let nightQuizMinute = 23 * 60
    public static let nightQuizPrefix = "night-quiz-"













    public static func plan(now: Date, timeZone: TimeZone, name: String?, days: Int = 7,
                            todaySummary: String?, weekSummary: String?,
                            lastStudyDay: LocalDay?, eveningFeedback: String? = nil,
                            eveningPrep: String? = nil, nightQuiz: Bool = false,
                            isAway: (LocalDay) -> Bool = { _ in false }) -> [Nudge] {
        guard let today = try? LocalDay(containing: now, in: timeZone) else { return [] }
        func at(_ day: LocalDay, _ minute: Int) -> Date? {
            guard let start = try? day.start(in: timeZone) else { return nil }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: start)
        }
        var result: [Nudge] = []
        func add(_ id: String, _ title: String, _ body: String, _ fire: Date?) {
            if let fire, fire > now { result.append(Nudge(id: id, title: title, body: body, fire: fire)) }
        }
        for offset in 0..<max(days, 1) {
            guard let day = try? today.adding(days: offset) else { continue }
            let hello = TodayText.greeting(hour: morningMinute / 60, name: name)

            if !isAway(day) { add("morning-\(day)", "\(hello) ☀️", TodayText.dailyLine(for: day) + " Bugünün planına bir bak.",
                at(day, morningMinute)) }
            let evening = offset == 0 && eveningFeedback != nil
                ? "\(todaySummary.map { "Bugün: \($0). " } ?? "")\(eveningFeedback!)"
                : offset == 0 && todaySummary != nil
                ? "Bugün: \(todaySummary!). Nasıldı? Takvimde gününü işaretle."
                : "Bugün nasıldı? Takvimde gününü işaretle, yarının işlerini ekle."
            let prep = offset == 0 ? eveningPrep?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            let eveningText = prep.map { $0.isEmpty ? evening : evening + "\n" + $0 } ?? evening
            add("evening-\(day)", "Günü kapatalım 🌙", eveningText, at(day, eveningMinute))
            if day.isoWeekday == 7 {
                add("weekly-\(day)", "Haftalık rapor hazır 📊",
                    (weekSummary.map { "Bu hafta: \($0)." } ?? "Haftana bir bak.") + " Ayrıntısı Bugün ekranında.",
                    at(day, weeklyMinute))
            }
        }
        if nightQuiz {
            add(nightQuizPrefix + today.description, "Gece soruları 🌙", "Bugünün konularından 5 soru: hazır mısın?",
                at(today, nightQuizMinute))
        }

        if let last = lastStudyDay, let gapDay = gapDay(after: last, isAway: isAway) {
            add("study-gap-\(gapDay)", "\(studyGapDays) gündür TUS yok 📚",
                "Kısa bir oturumla başla; 25 dakika bile yeter.", at(gapDay, studyGapMinute))
        }
        return result.sorted { $0.fire < $1.fire }
    }



    static func gapDay(after last: LocalDay, isAway: (LocalDay) -> Bool) -> LocalDay? {
        var counted = 0, d = last
        for _ in 0..<366 {
            guard let next = try? d.adding(days: 1) else { return nil }
            d = next
            if !isAway(d) { counted += 1 }
            if counted == studyGapDays { return d }
        }
        return nil
    }






    public static func eveningPrepDay(now: Date, timeZone: TimeZone) -> LocalDay? {
        guard now.timeIntervalSinceReferenceDate.isFinite,
              let today = try? LocalDay(containing: now, in: timeZone) else { return nil }
        return try? today.adding(days: 1)
    }



    public static func motivation(now: Date, timeZone: TimeZone, days: Int = 7) -> [Nudge] {
        guard let today = try? LocalDay(containing: now, in: timeZone) else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var result: [Nudge] = []
        for offset in 0..<max(days, 1) {
            guard let day = try? today.adding(days: offset), let start = try? day.start(in: timeZone),
                  let fire = calendar.date(bySettingHour: motivationMinute / 60, minute: motivationMinute % 60,
                                           second: 0, of: start), fire > now else { continue }

            let epoch = (try? LocalDay(year: 2000, month: 1, day: 1)) ?? day

            let line = TodayText.line(step: day.days(since: epoch) + TodayText.dailyLines.count / 2)
            result.append(Nudge(id: "motivation-\(day)", title: "Küçük bir hatırlatma 💪", body: line, fire: fire))
        }
        return result
    }
}
