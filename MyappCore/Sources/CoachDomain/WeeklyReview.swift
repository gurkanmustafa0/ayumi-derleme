import Foundation
import SharedKernel




public enum WeeklyReview {
    public struct Day: Equatable, Sendable {
        public var day: LocalDay
        public var closed: Bool
        public var away: Bool
        public var kind: CoachLearning.DayKind?

        public var studied: Int?
        public var goal: Int?

        public var planned: Int
        public var done: Int

        public var undone: Int
        public var workout: Bool
        public var drums: Int?
        public var sleep: Int?
        public var protein: Int?
        public var water: Int?
        public var habitsDue: Int
        public var habitsDone: Int
        public var reasons: [String: Int]
        public init(day: LocalDay, closed: Bool, away: Bool = false, kind: CoachLearning.DayKind? = nil, studied: Int? = nil, goal: Int? = nil,
                    planned: Int = 0, done: Int = 0, undone: Int = 0, workout: Bool = false, drums: Int? = nil, sleep: Int? = nil, protein: Int? = nil,
                    water: Int? = nil, habitsDue: Int = 0, habitsDone: Int = 0, reasons: [String: Int] = [:]) {
            self.day = day; self.closed = closed; self.away = away; self.kind = kind; self.studied = studied; self.goal = goal; self.planned = planned
            self.done = done; self.undone = undone; self.workout = workout; self.drums = drums; self.sleep = sleep; self.protein = protein; self.water = water
            self.habitsDue = habitsDue; self.habitsDone = habitsDone; self.reasons = reasons
        }
    }

    public struct Section: Equatable, Sendable, Identifiable {
        public let title: String
        public let lines: [String]
        public var id: String { title }
    }

    public static let good = "Neyi iyi yaptın?", slipped = "Nerede aksadın?", why = "Neden aksadın?", change = "Geçen haftaya göre", plan = "Koç'un planı ne kadar tuttu?", next = "Önümüzdeki hafta"


    static let enough = 3




    public static func share(_ days: [Day]) -> Int? {
        let own = days.filter { $0.closed && !$0.away && $0.planned > 0 && $0.done > 0 }
        guard own.count >= enough else { return nil }
        return own.reduce(0) { $0 + min($1.done, $1.planned) } * 100 / own.reduce(0) { $0 + $1.planned }
    }



    public static func make(this: [Day], last: [Day], base: WeeklyEvaluation.Result, proteinTarget: Int? = nil, waterTarget: Int? = nil,
                            newLessons: Int = 0, syncUnsettled: Bool = false) -> [Section] {
        let days = this.filter { !$0.away }, before = last.filter { !$0.away }, over = days.filter(\.closed)
        var goodLines = base.achieved
        let nights = days.compactMap(\.sleep)
        if nights.count >= enough { goodLines.append("Uyku: kayıtlı \(nights.count) gecede ortalama \(TodayText.duration(mean(nights))).") }
        if let t = proteinTarget, t > 0 {
            let met = days.compactMap(\.protein).filter { $0 >= t }.count
            if met > 0 { goodLines.append("Protein hedefini \(met) gün tutturdun.") }
        }
        let due = over.reduce(0) { $0 + $1.habitsDue }, did = over.reduce(0) { $0 + $1.habitsDone }
        if due > 0, did * 4 >= due * 3 { goodLines.append("Alışkanlıklar: \(due) işin \(did) tanesi yapıldı.") }

        var slips = base.slipped
        if !syncUnsettled {
            if due > 0, did * 2 < due { slips.append("Alışkanlıklar: \(due) işin \(did) tanesi işaretli. İşaretlemeyi unuttuysan bu aksama değildir.") }
            let short = nights.filter { $0 < 360 }.count
            if short >= 2 { slips.append("Uyku: \(short) gece 6 saatin altında.") }
        }


        var reasons: [String] = []
        let given = over.reduce(into: [String: Int]()) { $0.merge($1.reasons, uniquingKeysWith: +) }
        for (code, n) in given.sorted(by: { ($1.value, $0.key) < ($0.value, $1.key) }).prefix(3) {
            reasons.append("\(PostponeReason(rawValue: code)?.title ?? code): \(n) iş (senin yazdığın neden).")
        }
        let under = over.filter { ($0.goal ?? 0) > 0 && ($0.studied.map { s in s < 10_000 } ?? false) && $0.studied! < $0.goal! }
        if under.count >= 2 {
            let ward = under.filter { $0.kind == .ward }.count
            if ward * 3 >= under.count * 2 { reasons.append("Hedefin altında kalan \(under.count) günün \(ward) tanesi staj/ders günüydü. Birlikte görüldü; tek neden olduğu kesin değil.") }
            let tired = under.filter { ($0.sleep ?? .max) < 360 }.count
            if tired * 3 >= under.count * 2 { reasons.append("Hedefin altında kalan \(under.count) günün \(tired) tanesinde uyku 6 saatin altındaydı. Birlikte görüldü; tek neden olduğu kesin değil.") }
        }
        if reasons.isEmpty { reasons = [under.isEmpty && given.isEmpty ? "Açıklanacak bir aksama görünmüyor." : "Neden belli değil. İşi yarına bırakırken neden seçersen burada görünür."] }



        let weekdays = Set(over.map(\.day.isoWeekday)), was7 = before.filter { weekdays.contains($0.day.isoWeekday) }
        var changes: [String] = []
        func beside(_ name: String, _ value: (Day) -> Int?, _ text: (Int) -> String, step: Int) {
            let a = over.compactMap(value), b = was7.compactMap(value)
            guard a.count >= enough, b.count >= enough else { return }
            let x = mean(a), y = mean(b)
            changes.append("\(name): \(text(x)) " + (abs(x - y) < step ? "(geçen haftayla aynı)." : x > y ? "(geçen hafta \(text(y)), arttı)." : "(geçen hafta \(text(y)), azaldı)."))
        }
        beside("Çalıştığın günlerde ders", { d in d.studied.flatMap { $0 > 0 ? $0 : nil } }, { TodayText.duration($0) }, step: 15)
        beside("Uyku", \.sleep, { TodayText.duration($0) }, step: 15)
        beside("Protein", \.protein, { "\($0) g" }, step: 5)
        beside("Su", \.water, { "\($0) ml" }, step: 150)
        let sport = (over.filter(\.workout).count, was7.filter(\.workout).count), drums = (over.filter { ($0.drums ?? 0) > 0 }.count, was7.filter { ($0.drums ?? 0) > 0 }.count)
        if sport.0 + sport.1 > 0 { changes.append("Spor: \(sport.0) gün (geçen hafta aynı günlerde \(sport.1)).") }
        if drums.0 + drums.1 > 0 { changes.append("Bateri: \(drums.0) gün (geçen hafta aynı günlerde \(drums.1)).") }
        if changes.isEmpty { changes = ["Karşılaştırmak için iki haftada da en az \(enough) günlük kayıt gerekiyor."] }


        var own: [String] = []
        let now = share(this), was = share(last), undone = days.reduce(0) { $0 + $1.undone }
        if let now {
            own.append("Kabul ettiğin planların süre olarak %\(now) kadarı yapıldı" + (was.map { " (geçen hafta %\($0))" } ?? "") + ".")
            if now < 70 { own.append(was.map { $0 < 70 } == true ? "İki haftadır planın altında kalıyor; planlarım fazla dolu olabilir." : "Planın altında kaldı; fazla dolu olmuş olabilir.") }
            else if now >= 90 { own.append("Planlar gününe uydu.") }
        } else { own.append("Değerlendirmek için işaretlenmiş en az \(enough) planlı gün gerekiyor.") }
        let blank = over.filter { $0.planned > 0 && $0.done == 0 }.count
        if blank > 0 { own.append("\(blank) planlı günde hiç işaret yok; hesaba katmadım.") }
        if undone > 0 { own.append("\(undone) planı geri aldın.") }

        var ahead = [base.priority]
        if let now, now < 70 { ahead.append("Planları yaklaşık %\(min(max(100 - now, 10), 40)) hafifletmeyi öneririm; Koç'ta \"daha hafif plan yap\" demen yeterli.") }
        if nights.count >= enough, mean(nights) < 390 { ahead.append("Uykuya öncelik ver: ortalaman \(TodayText.duration(mean(nights))).") }
        if newLessons > 0 { ahead.append("Öğrendiklerim'de cevabını bekleyen \(newLessons) şey var; doğrularsan planlarımda kullanırım.") }
        return [.init(title: good, lines: goodLines), .init(title: slipped, lines: slips), .init(title: why, lines: reasons),
                .init(title: change, lines: changes), .init(title: plan, lines: own), .init(title: next, lines: ahead)]
    }

    static func mean(_ v: [Int]) -> Int { v.isEmpty ? 0 : (v.reduce(0, +) + v.count / 2) / v.count }
}
