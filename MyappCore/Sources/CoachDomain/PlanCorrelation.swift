import Foundation
import SharedKernel




public enum PlanCorrelation {
    public enum Factor: String, CaseIterable, Sendable {
        case sleep, bedtime, workout, drums, internship, mealTime
        public var title: String {
            switch self {
            case .sleep: return "Uyku süresi"
            case .bedtime: return "Yatış saati"
            case .workout: return "Spor"
            case .drums: return "Bateri"
            case .internship: return "Staj/ders günü"
            case .mealTime: return "Öğün saati"
            }
        }

        public var definition: String {
            switch self {
            case .sleep: return "O sabah biten uykunun kayıtlı süresi (dakika)."
            case .bedtime: return "O sabah biten uykunun kayıtlı yatış saati; geç saat daha büyük sayılır."
            case .workout: return "Planda spor olan günlerde yapıldı (1) ya da yapılmadı (0). Planda spor olmayan ve kaydı olmayan gün sayılmaz."
            case .drums: return "Kayıtlı bateri dakikası. Planda bateri olup yapılmayan gün 0; kaydı ve planı olmayan gün sayılmaz."
            case .internship: return "Senin seçtiğin gün türü: staj/ders (1) ya da boş (0). Seçilmeyen gün sayılmaz."
            case .mealTime: return "O gün saatini kendin yazdığın son öğünün saati; geç saat daha büyük sayılır. Saati uygulamanın kaydettiği andan alınan ya da saati olmayan öğün sayılmaz; öyle bir öğünü olmayan gün de sayılmaz."
            }
        }
    }

    public enum Lag: Int, CaseIterable, Sendable {
        case sameDay = 0, nextDay = 1
        public var title: String { self == .sameDay ? "Aynı gün" : "Ertesi gün" }
    }

    public static let performanceDefinition = "Plan performansı: kabul ettiğin plandaki işlerin, süreye göre tamamlanan payı. Bakılan işin kendisi (ör. spor) bu paydan çıkarılır. Ders süresi ve soru doğruluğu kullanılmaz."
    public static let disclaimer = "Birlikte görülme neden-sonuç değildir."
    public static let windows = [30, 90, 180]

    public static let enough = 14

    public struct Day: Equatable, Sendable {
        public var values: [Factor: Double]


        public var performance: [Factor: Double]
        public init(values: [Factor: Double] = [:], performance: [Factor: Double] = [:]) {
            self.values = values; self.performance = performance
        }
    }

    public enum Outcome: Equatable, Sendable {
        case notEnough(matched: Int)

        case noVariation(matched: Int)
        case measured(r: Double, matched: Int)

        public var matched: Int {
            switch self {
            case .notEnough(let n), .noVariation(let n), .measured(_, let n): return n
            }
        }

        public func text(_ factor: Factor, _ lag: Lag) -> String {
            switch self {
            case .notEnough(let n): return "Yeterli gerçek veri yok: \(n) eşleşen gün var, en az \(PlanCorrelation.enough) gerekiyor."
            case .noVariation(let n): return "\(n) eşleşen günün değerleri hep aynı; karşılaştırılamıyor."
            case let .measured(r, n):
                let size = abs(r) < 0.2 ? "belirgin bir ilişki görünmüyor" : abs(r) < 0.4 ? "zayıf bir ilişki var" : abs(r) < 0.6 ? "orta düzeyde bir ilişki var" : "güçlü bir ilişki var"
                let way = abs(r) < 0.2 ? "" : r > 0 ? " (birlikte artıyor)" : " (biri artarken öteki azalıyor)"
                return "\(factor.title) ile \(lag == .sameDay ? "aynı günün" : "ertesi günün") planı arasında \(size)\(way). r = \(String(format: "%.2f", r).replacingOccurrences(of: ".", with: ",")), \(n) gün."
            }
        }
    }



    public static func outcome(_ factor: Factor, lag: Lag, window: Int, through last: LocalDay, days: [LocalDay: Day]) -> Outcome {
        var pairs: [(Double, Double)] = []
        for back in 0..<max(window, 0) {
            guard let d = try? last.adding(days: -back), let result = days[d]?.performance[factor],
                  let from = try? d.adding(days: -lag.rawValue), let value = days[from]?.values[factor],
                  value.isFinite, result.isFinite else { continue }
            pairs.append((value, result))
        }
        guard pairs.count >= enough else { return .notEnough(matched: pairs.count) }
        let n = Double(pairs.count)
        let mx = pairs.reduce(0) { $0 + $1.0 } / n, my = pairs.reduce(0) { $0 + $1.1 } / n
        let sxx = pairs.reduce(0) { $0 + ($1.0 - mx) * ($1.0 - mx) }, syy = pairs.reduce(0) { $0 + ($1.1 - my) * ($1.1 - my) }
        guard sxx > 1e-9, syy > 1e-9 else { return .noVariation(matched: pairs.count) }
        let sxy = pairs.reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
        return .measured(r: min(max(sxy / (sxx * syy).squareRoot(), -1), 1), matched: pairs.count)
    }
}

extension PlanCorrelation {

    public static let coachWindow = 30, coachLeast = 0.3
    public static let noMealTimes = "Öğünlerin saati kayıtlı değil: yemek saati ya da yemek sonrası verim hakkında kayıttan bir şey söylenemez."







    public static func coachLines(through last: LocalDay, days: [LocalDay: Day], timedMeals: Int = 0) -> [String] {


        var seen: [String] = [], thin: [String] = [], flat: [String] = []
        for factor in Factor.allCases {
            for lag in Lag.allCases {
                let outcome = outcome(factor, lag: lag, window: coachWindow, through: last, days: days)
                let name = "\(factor.title), \(lag == .sameDay ? "aynı gün" : "ertesi gün")"

                if factor == .mealTime, timedMeals == 0 { continue }
                switch outcome {
                case .measured(let r, _): if abs(r) >= coachLeast { seen.append(outcome.text(factor, lag)) }
                case .notEnough(let n): thin.append("\(name) (\(n)/\(enough) gün)")
                case .noVariation(let n): flat.append("\(name) (\(n) gün)")
                }
            }
        }
        var lines: [String] = []
        if !seen.isEmpty {
            lines.append("Kayıtlarda birlikte görülenler, son \(coachWindow) kapanmış gün (\(disclaimer) «Plan» burada kabul ettiği plandaki işlerin tamamlanan payıdır; verim, odak ya da gerçek çalışma ölçüsü değil. Sporda planda olup işaretlenmeyen gün 0 sayılır; bu yapılmadığının kanıtı değil. Kesin bilgi gibi sunma; yalnız konu açılırsa ya da plan önerirken gözet ve neye dayandığını söyle. Bunlara dayanarak uykusunu, yemeğini ya da hedefini değiştirmesini isteme): " + seen.joined(separator: " "))
        }
        if !thin.isEmpty {
            lines.append("Şunlar için yeterli eşleşen kayıt yok, bir örüntü söyleme: " + thin.joined(separator: ", ") + ".")
        }
        if !flat.isEmpty {
            lines.append("Şunlarda eşleşen günlerin değeri hep aynı, karşılaştırılamıyor; bir örüntü söyleme: " + flat.joined(separator: ", ") + ".")
        }

        lines.append(timedMeals == 0 ? noMealTimes
            : "Son \(coachWindow) günde \(timedMeals) öğünün yeme saatini kendisi yazdı. «Öğün saati» yalnız bunlara dayanır (günün, saatini yazdığı son öğünü) ve yalnız planın tamamlanan payıyla yan yana konur; "
                + "uygulamanın kaydettiği andan alınan saat yeme saati sayılmaz, saati olmayan öğün ve öyle öğünü olmayan gün hesaba girmez. Yemekten sonraki odak ya da verim ölçülmüyor; bu konuda kayıttan bir şey söylenemez.")
        return lines
    }
}

extension PlanCorrelation {





    public static func isMealWork(_ title: String, module: String) -> Bool {
        guard module != Codes.module(OwnerModule.study) else { return false }
        let w = TaskShaping.words(title)
        let about = ["tarif", "alisveris", "market", "siparis", "liste", "plan", "hazirl", "pisir", "bulasik"]
        if w.contains(where: { word in about.contains { word.hasPrefix($0) } }) { return false }
        if CoachPilotState.isMeal(title, module: module) || DayIntent.isMeal(title) { return true }
        if w.contains(where: { $0.hasPrefix("kahvalti") || $0.hasPrefix("ogun") || $0.hasPrefix("atistirma") || $0 == "smoothie" }) { return true }
        if w.contains("protein") && w.contains(where: { $0.hasPrefix("bar") }) { return true }
        return zip(w, w.dropFirst()).contains { ["ogle", "aksam", "sabah", "ana", "ara"].contains($0) && ($1.hasPrefix("yemeg") || $1.hasPrefix("yemek") || $1.hasPrefix("ogun")) }
    }
}

extension CoachPilotState {


    public func planPerformance(on day: LocalDay, leaving kind: TimedKind? = nil, leavingMeals: Bool = false) -> Double? {
        let r = record(for: day)
        guard let plan = r.accepted.last?.input.tasks else { return nil }
        let done = Set(r.completed.map(\.taskID))
        let counted = plan.filter { t in
            if leavingMeals, PlanCorrelation.isMealWork(t.title, module: t.module) { return false }
            guard let kind, let module = try? Codes.module(t.module) else { return true }
            return TaskShaping.timedKind(forTitle: t.title, module: module) != kind
        }
        let total = counted.reduce(0) { $0 + $1.minutes }
        guard total > 0 else { return nil }
        return Double(counted.filter { done.contains($0.id) }.reduce(0) { $0 + $1.minutes }) / Double(total)
    }



    public func plannedAndDone(_ kind: TimedKind, on day: LocalDay) -> Bool? {
        let r = record(for: day)
        let mine = (r.accepted.last?.input.tasks ?? []).filter { t in
            (try? Codes.module(t.module)).map { TaskShaping.timedKind(forTitle: t.title, module: $0) == kind } ?? false
        }
        guard !mine.isEmpty else { return nil }
        let done = Set(r.completed.map(\.taskID))
        return mine.contains { done.contains($0.id) }
    }


    public func correlationDay(_ day: LocalDay, sleepMinutes: Int?, bedMinute: Int?, workoutRecorded: Bool,
                               drumsMinutes: Int?, mealMinute: Int? = nil) -> PlanCorrelation.Day {
        var out = PlanCorrelation.Day()
        if let sleepMinutes { out.values[.sleep] = Double(sleepMinutes) }

        if let bedMinute { out.values[.bedtime] = Double((bedMinute + 720) % 1440) }
        if workoutRecorded { out.values[.workout] = 1 }
        else if let done = plannedAndDone(.workout, on: day) { out.values[.workout] = done ? 1 : 0 }
        if let drumsMinutes, drumsMinutes > 0 { out.values[.drums] = Double(drumsMinutes) }
        else if plannedAndDone(.drums, on: day) == false { out.values[.drums] = 0 }
        if let kind = studyDayKind(on: day) { out.values[.internship] = kind == .classDay ? 1 : 0 }


        if let mealMinute, (0..<(24 * 60 + LocalDay.planningRolloverMinutes)).contains(mealMinute) { out.values[.mealTime] = Double(mealMinute) }
        for f in PlanCorrelation.Factor.allCases {



            let leaving: TimedKind? = f == .workout ? .workout : f == .drums ? .drums : nil
            if f == .mealTime {
                if let p = planPerformance(on: day, leavingMeals: true) { out.performance[f] = p }
                continue
            }
            if let p = planPerformance(on: day, leaving: leaving) { out.performance[f] = p }
        }
        return out
    }
}
