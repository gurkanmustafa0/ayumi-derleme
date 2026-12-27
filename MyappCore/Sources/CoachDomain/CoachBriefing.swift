import Foundation
import SharedKernel





public enum CoachBriefing {
    public struct Facts: Equatable, Sendable {
        public var nowMinute: Int

        public var goal: Int?
        public var studied: Int?

        public var plannedByNow: Int?
        public var workoutDone: Bool
        public var weekWorkouts: Int?
        public var weekTarget: Int
        public var drumsMinutes: Int?
        public var openTitles: [String]
        public var fixedLines: [String]
        public var next: String?
        public var isoWeekday: Int
        public var refusedSport: Bool

        public init(nowMinute: Int, goal: Int? = nil, studied: Int? = nil, plannedByNow: Int? = nil, workoutDone: Bool = false,
                    weekWorkouts: Int? = nil, weekTarget: Int = 4, drumsMinutes: Int? = nil, openTitles: [String] = [],
                    fixedLines: [String] = [], next: String? = nil, isoWeekday: Int = 1, refusedSport: Bool = false) {
            self.nowMinute = nowMinute; self.goal = goal; self.studied = studied; self.plannedByNow = plannedByNow
            self.workoutDone = workoutDone; self.weekWorkouts = weekWorkouts; self.weekTarget = weekTarget
            self.drumsMinutes = drumsMinutes; self.openTitles = openTitles; self.fixedLines = fixedLines
            self.next = next; self.isoWeekday = isoWeekday; self.refusedSport = refusedSport
        }
    }

    public enum Moment: String, Sendable { case morning, midday, evening }

    public struct Brief: Equatable, Sendable {
        public let moment: Moment
        public let title: String
        public let lines: [String]
    }

    public static func moment(_ minute: Int) -> Moment { minute < 12 * 60 ? .morning : minute < 21 * 60 ? .midday : .evening }

    public static func make(_ f: Facts) -> Brief {
        let moment = moment(f.nowMinute)
        func d(_ m: Int) -> String { TodayText.duration(m) }
        var lines: [String] = []
        switch moment {
        case .morning:
            if !f.fixedLines.isEmpty { lines.append("Sabit: " + f.fixedLines.prefix(3).joined(separator: ", ")) }
            lines.append(f.goal.map { "Ders hedefi \(d($0))." } ?? "Bugün için ders süresi belirlenmedi.")
            if let next = f.next { lines.append("İlk iş: \(next)") }
        case .midday:
            if let goal = f.goal, let studied = f.studied {
                lines.append("Ders \(d(studied)) / \(d(goal)).")
                if let planned = f.plannedByNow, planned - studied >= 45 {
                    lines.append("Bu saate kadar planda \(d(planned)) vardı; \(d(planned - studied)) geridesin. İstersen günü şimdiden kuralım.")
                }
            } else if f.goal == nil {
                lines.append("Bugün için ders süresi belirlenmedi.")
            } else { lines.append("Bugünkü ders süresinin tamamı bilinmiyor.") }
            if let next = f.next { lines.append("Sıradaki: \(next)") }
        case .evening:
            var parts: [String] = []
            if let studied = f.studied { parts.append(studied > 0 ? "ders \(d(studied))" + (f.goal.map { " / \(d($0))" } ?? "") : "ders kaydı yok") }
            else { parts.append("ders süresi tam bilinmiyor") }
            parts.append(f.workoutDone ? "spor yapıldı" : "spor kaydı yok")
            parts.append((f.drumsMinutes ?? 0) > 0 ? "bateri \(d(f.drumsMinutes ?? 0))" : "bateri kaydı yok")
            lines.append("Bugün: " + parts.joined(separator: ", ") + ".")
            if !f.openTitles.isEmpty {
                lines.append("İşaretlenmeyen: " + f.openTitles.prefix(4).joined(separator: ", ") + ". Yaptıysan işaretle; yarına borç yazılmaz.")
            }
        }
        if let week = weekLine(f) { lines.append(week) }
        let title: String
        switch moment {
        case .morning: title = "Sabah brifingi"
        case .midday: title = "Günün gidişatı"
        case .evening: title = "Akşam özeti"
        }
        return Brief(moment: moment, title: title, lines: lines)
    }



    static func weekLine(_ f: Facts) -> String? {
        guard let done = f.weekWorkouts, !f.workoutDone, !f.refusedSport else { return nil }
        let need = f.weekTarget - done, left = 8 - f.isoWeekday
        guard need > 0, need >= left - 1 else { return nil }
        if need > left { return "Spor \(done)/\(f.weekTarget); kalan \(left) günün hepsine gitsen \(done + left)/\(f.weekTarget) olur." }
        return need == left ? "Spor \(done)/\(f.weekTarget); hedef için kalan \(left) günün hepsi gerekli."
                            : "Spor \(done)/\(f.weekTarget); bugünü geçersen kalan günlerin hepsi gerekli."
    }
}
