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







    public static func studyIsOver(hasPlan: Bool, studyTasks: Int, studyDone: Int, timerOpen: Bool, studiedToday: Bool) -> Bool {
        hasPlan && studyTasks > 0 && studyDone >= studyTasks && !timerOpen && studiedToday
    }

    public static let nightQuizTitle = "Gece soruları 🌙"
    public static let nightQuizBody = "Bugünün konularından soru promptu hazır. Dokun, kopyala; kendi sohbetinde çöz."







    public static func nightQuizOverSince(stored: Date?, over: Bool, now: Date) -> Date? {
        guard let stored else { return over ? now : nil }
        if !over, stored.addingTimeInterval(60) > now { return nil }
        return stored
    }






    public static func nightQuizNote(day: LocalDay, fixed: Date?, overSince: Date?, now: Date) -> Nudge? {
        let fire: Date?
        if let overSince {
            let soon = overSince.addingTimeInterval(60)
            fire = soon > now ? soon : nil
        } else {
            fire = fixed.flatMap { $0 > now ? $0 : nil }
        }
        return fire.map { Nudge(id: nightQuizPrefix + day.description, title: nightQuizTitle, body: nightQuizBody, fire: $0) }
    }














    public static func plan(now: Date, timeZone: TimeZone, name: String?, days: Int = 7,
                            todaySummary: String?, weekSummary: String?,
                            lastStudyDay: LocalDay?, eveningFeedback: String? = nil,
                            eveningPrep: String? = nil, nightQuiz: Bool = false,
                            declinedStudy: (LocalDay) -> Bool = { _ in false },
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
                ? "Bugün: \(todaySummary!). Yarın ilk işin ne olsun?"
                : "Bugün nasıldı? Yarın ilk işin ne olsun?"
            let prep = offset == 0 ? eveningPrep?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            let eveningText = prep.map { $0.isEmpty ? evening : evening + "\n" + $0 } ?? evening
            add("evening-\(day)", "Günü kapatalım 🌙", eveningText, at(day, eveningMinute))
            if day.isoWeekday == 7 {
                add("weekly-\(day)", "Haftalık rapor hazır 📊",
                    weekSummary.map { "Bu hafta: \($0)." } ?? "Haftana bir bak.",
                    at(day, weeklyMinute))
            }
        }
        if nightQuiz {
            add(nightQuizPrefix + today.description, nightQuizTitle, nightQuizBody, at(today, nightQuizMinute))
        }

        if let last = lastStudyDay, let gapDay = gapDay(after: last, isAway: isAway), !declinedStudy(gapDay) {
            add("study-gap-\(gapDay)", "Günün nasıl gidiyor?",
                "Eksik kaydın varsa ekleyebilir veya kısa bir oturumla başlayabilirsin.", at(gapDay, studyGapMinute))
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



    public static func followUps(on day: LocalDay, now: Date, timeZone: TimeZone,
                                firstStart: Int?, hasProgress: Bool, lastResponse: Date?,
                                busy: [Range<Int>]) -> [Nudge] {
        guard !hasProgress, let firstStart, (300..<1440).contains(firstStart),
              let midnight = try? day.start(in: timeZone),
              (try? LocalDay(planningDayContaining: now, in: timeZone)) == day else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func at(_ m: Int) -> Date? {
            calendar.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: midnight)
        }
        let times = [840, 930, 1080].filter { minute in
            minute >= firstStart + 45 && !busy.contains { $0.contains(minute) }
        }
        guard let first = times.first, let initial = at(first) else { return [] }
        if let lastResponse, lastResponse >= initial, lastResponse <= now { return [] }
        let texts = ["Günün nasıl gidiyor? Eksik bir kaydın varsa ekleyebilirsin.",
                     "Birazdan başlayacak mısın, yoksa saatleri değiştirelim mi?",
                     "Günün kalanına ne sığar? İstersen birlikte bakalım."]
        return times.enumerated().compactMap { index, minute in
            guard let fire = at(minute), fire > now else { return nil }
            return Nudge(id: "motivation-check-\(day)-\(minute)", title: "Koç", body: texts[index], fire: fire)
        }
    }



    public static func motivation(now: Date, timeZone: TimeZone, days: Int = 7,
                                  skip: (LocalDay) -> Bool = { _ in false }) -> [Nudge] {
        guard let today = try? LocalDay(containing: now, in: timeZone) else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var result: [Nudge] = []
        for offset in 0..<max(days, 1) {
            guard let day = try? today.adding(days: offset), let start = try? day.start(in: timeZone),
                  let fire = calendar.date(bySettingHour: motivationMinute / 60, minute: motivationMinute % 60,
                                           second: 0, of: start), fire > now else { continue }
            if skip(day) { continue }

            let epoch = (try? LocalDay(year: 2000, month: 1, day: 1)) ?? day

            let line = TodayText.line(step: day.days(since: epoch) + TodayText.dailyLines.count / 2)
            result.append(Nudge(id: "motivation-\(day)", title: "Küçük bir hatırlatma 💪", body: line, fire: fire))
        }
        return result
    }
}
