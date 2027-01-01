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



    static func goalPercent(studied: Int, goal: Int) -> Int? {
        guard goal > 0, studied >= 0 else { return nil }
        return Int(exactly: (Double(studied) * 100 / Double(goal)).rounded())
    }

    private static func goalLine(_ label: String, _ rows: [Day]) -> String? {
        let eligible = rows.filter { $0.closed && !$0.away && ($0.goal ?? 0) > 0 }
        let known = eligible.filter { ($0.studied ?? -1) >= 0 }
        guard known.count >= enough else { return nil }
        let actual = known.reduce(0) { $0 + ($1.studied ?? 0) }
        let target = known.reduce(0) { $0 + ($1.goal ?? 0) }
        guard let pct = goalPercent(studied: actual, goal: target) else { return nil }
        let coverage = known.count == eligible.count ? "\(known.count) gün" : "\(known.count)/\(eligible.count) gün ölçüldü"
        let ward = known.filter { $0.kind == .ward }.count
        let load = ward == 0 ? "" : " · \(ward) staj/ders günü"
        return "\(label) · TUS \(TodayText.duration(actual)) / \(TodayText.duration(target)) · %\(pct) · \(coverage)\(load)"
    }



    public static func coachComparison(_ pairs: [(Day, Day)]) -> [String] {
        func known(_ d: Day) -> Bool {
            d.closed && !d.away && (d.studied ?? -1) >= 0 && (d.goal ?? 0) > 0
        }
        let comparable = pairs.filter { known($0.0) && known($0.1) && $0.0.day.days(since: $0.1.day) == 7 }
        guard !comparable.isEmpty else { return [] }
        let now = comparable.map(\.0), before = comparable.map(\.1)
        let difference = now.compactMap(\.studied).reduce(0, +) - before.compactMap(\.studied).reduce(0, +)
        let direction = difference == 0 ? "süre eşit" : "\(TodayText.duration(abs(difference))) \(difference > 0 ? "fazla" : "az")"
        return [goalLine("Bu hafta", now), goalLine("Önceki hafta", before),
                "Karşılaştırılabilir \(now.count)/\(pairs.count) tamamlanmış günde \(direction)."].compactMap { $0 }
    }


    static let enough = 3


    static let noReason = "Açıklanacak bir aksama görünmüyor."
    static let unknownReason = "Neden belli değil. İşi yarına bırakırken neden seçersen burada görünür."
    static let noCompare = "Karşılaştırmak için iki haftada da en az \(enough) günlük kayıt gerekiyor."
    static let noPlan = "Değerlendirmek için işaretlenmiş en az \(enough) planlı gün gerekiyor."




    public static func share(_ days: [Day]) -> Int? {
        let own = days.filter { $0.closed && !$0.away && $0.planned > 0 && $0.done > 0 }
        guard own.count >= enough else { return nil }
        return own.reduce(0) { $0 + min($1.done, $1.planned) } * 100 / own.reduce(0) { $0 + $1.planned }
    }



    public static func make(this: [Day], last: [Day], base: WeeklyEvaluation.Result, proteinTarget: Int? = nil, waterTarget: Int? = nil,
                            newLessons: Int = 0, syncUnsettled: Bool = false) -> [Section] {
        build(this: this, last: last, base: base, proteinTarget: proteinTarget, waterTarget: waterTarget, newLessons: newLessons, syncUnsettled: syncUnsettled).sections
    }



    struct Parts: Equatable {

        var good: [String] = []
        var slips: [String] = []

        var reasons: [String] = []

        var changes: [String] = []

        var plan: [String] = []

        var sleepAverage: String?
        var shortSleep = false



        var nights: (mean: Int, count: Int, short: Int)?
        var nightsBefore: Int?


        var nightsMatched: (mean: Int, count: Int)?
        var planShare: Int?
        var planBefore: Int?

        var planMatched: Int?

        var drawn: Set<String> = []

        static func == (a: Parts, b: Parts) -> Bool {
            a.good == b.good && a.slips == b.slips && a.reasons == b.reasons && a.changes == b.changes && a.plan == b.plan && a.drawn == b.drawn
        }
    }

    static func build(this: [Day], last: [Day], base: WeeklyEvaluation.Result, proteinTarget: Int? = nil, waterTarget: Int? = nil,
                      newLessons: Int = 0, syncUnsettled: Bool = false) -> (sections: [Section], parts: Parts) {
        var parts = Parts()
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
        parts.good = Array(goodLines.dropFirst(base.achieved.count))
        if nights.count >= enough {
            parts.sleepAverage = parts.good.first
            parts.nights = (mean(nights), nights.count, nights.filter { $0 < 360 }.count)
            if let line = parts.sleepAverage { parts.drawn.insert(line) }
        }

        var slips = base.slipped
        if !syncUnsettled {
            if due > 0, did * 2 < due { slips.append("Alışkanlıklar: \(due) işin \(did) tanesi işaretli. İşaretlemeyi unuttuysan bu aksama değildir.") }
            let short = nights.filter { $0 < 360 }.count
            if short >= 2 { slips.append("Uyku: \(short) gece 6 saatin altında."); parts.shortSleep = true; parts.drawn.insert(slips[slips.count - 1]) }
        }
        parts.slips = Array(slips.dropFirst(base.slipped.count))


        var reasons: [String] = []
        let given = over.reduce(into: [String: Int]()) { $0.merge($1.reasons, uniquingKeysWith: +) }
        for (code, n) in given.sorted(by: { ($1.value, $0.key) < ($0.value, $1.key) }).prefix(3) {
            reasons.append("\(PostponeReason(rawValue: code)?.title ?? code): \(n) iş (senin yazdığın neden).")
        }


        let under = syncUnsettled ? [] : over.filter { ($0.goal ?? 0) > 0 && ($0.studied.map { s in s < 10_000 } ?? false) && $0.studied! < $0.goal! }
        if under.count >= 2 {
            let ward = under.filter { $0.kind == .ward }.count
            if ward * 3 >= under.count * 2 { reasons.append("Hedefin altında kalan \(under.count) günün \(ward) tanesi staj/ders günüydü. Birlikte görüldü; tek neden olduğu kesin değil.") }
            let tired = under.filter { ($0.sleep ?? .max) < 360 }.count
            if tired * 3 >= under.count * 2 { reasons.append("Hedefin altında kalan \(under.count) günün \(tired) tanesinde uyku 6 saatin altındaydı. Birlikte görüldü; tek neden olduğu kesin değil.") }
        }
        parts.reasons = reasons
        if reasons.isEmpty { reasons = [syncUnsettled ? WeeklyEvaluation.syncWait : under.isEmpty && given.isEmpty ? noReason : unknownReason] }



        let pairs: [(Day, Day)] = over.compactMap { current in
            guard let previous = before.first(where: { $0.closed && current.day.days(since: $0.day) == 7 }) else { return nil }
            return (current, previous)
        }
        let matched = pairs.map { $0.0 }, was7 = pairs.map { $0.1 }
        var changes: [String] = []
        if !syncUnsettled {
            if let line = goalLine("Seçili hafta", over) { changes.append(line) }
            if let line = goalLine("Önceki hafta", was7) { changes.append(line) }
            parts.drawn.formUnion(changes)
        }
        func beside(_ name: String, _ value: (Day) -> Int?, _ text: (Int) -> String, step: Int) {
            guard !syncUnsettled else { return }
            let known: [(Int, Int)] = pairs.compactMap { pair in
                guard let a = value(pair.0), let b = value(pair.1) else { return nil }
                return (a, b)
            }
            guard known.count >= enough else { return }
            let a = known.map { $0.0 }, b = known.map { $0.1 }
            let x = mean(a), y = mean(b)
            changes.append("\(name): \(text(x)) " + (abs(x - y) < step ? "(geçen haftayla aynı)." : x > y ? "(geçen hafta \(text(y)), arttı)." : "(geçen hafta \(text(y)), azaldı)."))
            if name == "Uyku" { parts.nightsBefore = y; parts.nightsMatched = (x, known.count); parts.drawn.insert(changes[changes.count - 1]) }
        }
        beside("Çalıştığın günlerde ders", { d in d.studied.flatMap { $0 > 0 ? $0 : nil } }, { TodayText.duration($0) }, step: 15)
        beside("Uyku", \.sleep, { TodayText.duration($0) }, step: 15)
        beside("Protein", \.protein, { "\($0) g" }, step: 5)
        beside("Su", \.water, { "\($0) ml" }, step: 150)
        parts.changes = changes
        let sport = (matched.filter(\.workout).count, was7.filter(\.workout).count), drums = (matched.filter { ($0.drums ?? 0) > 0 }.count, was7.filter { ($0.drums ?? 0) > 0 }.count)
        if sport.0 + sport.1 > 0 { changes.append("Spor: \(sport.0) gün (geçen hafta aynı günlerde \(sport.1)).") }
        if drums.0 + drums.1 > 0 { changes.append("Bateri: \(drums.0) gün (geçen hafta aynı günlerde \(drums.1)).") }
        if syncUnsettled { changes = [WeeklyEvaluation.syncWait] }
        if changes.isEmpty { changes = [noCompare] }


        var own: [String] = []
        let comparable = pairs.filter { $0.0.done > 0 && $0.1.done > 0 && $0.0.planned > 0 && $0.1.planned > 0 }
        let now = syncUnsettled ? nil : share(this)
        let was = comparable.count == over.filter({ $0.done > 0 && $0.planned > 0 }).count
            ? share(comparable.map { $0.1 }) : nil
        let undone = days.reduce(0) { $0 + $1.undone }
        if syncUnsettled { own.append(WeeklyEvaluation.syncWait) }
        else if let now {
            own.append("Kabul ettiğin planların süre olarak %\(now) kadarı yapıldı" + (was.map { " (geçen hafta %\($0))" } ?? "") + ".")
            parts.plan.append(own[0]); parts.drawn.insert(own[0])
            parts.planShare = now; parts.planBefore = was; parts.planMatched = was == nil ? nil : comparable.count
            if now < 70 { own.append(was.map { $0 < 70 } == true ? "İki haftadır planın altında kalıyor; planlarım fazla dolu olabilir." : "Planın altında kaldı; fazla dolu olmuş olabilir.") }
            else if now >= 90 { own.append("Planlar gününe uydu.") }
        } else { own.append(noPlan) }
        let blank = over.filter { $0.planned > 0 && $0.done == 0 }.count
        if !syncUnsettled && blank > 0 { own.append("\(blank) planlı günde hiç işaret yok; hesaba katmadım."); parts.plan.append(own[own.count - 1]) }
        if undone > 0 { own.append("\(undone) planı geri aldın."); parts.plan.append(own[own.count - 1]) }

        var ahead = [base.priority]
        if let now, now < 70 { ahead.append("Planları yaklaşık %\(min(max(100 - now, 10), 40)) hafifletmeyi öneririm; Koç'ta \"daha hafif plan yap\" demen yeterli.") }
        if nights.count >= enough, mean(nights) < 390 { ahead.append("Uykuya öncelik ver: ortalaman \(TodayText.duration(mean(nights))).") }
        if newLessons > 0 { ahead.append("Öğrendiklerim'de cevabını bekleyen \(newLessons) şey var; doğrularsan planlarımda kullanırım.") }
        return ([.init(title: good, lines: goodLines), .init(title: slipped, lines: slips), .init(title: why, lines: reasons),
                 .init(title: change, lines: changes), .init(title: plan, lines: own), .init(title: next, lines: ahead)], parts)
    }

    static func mean(_ v: [Int]) -> Int { v.isEmpty ? 0 : (v.reduce(0, +) + v.count / 2) / v.count }
}
