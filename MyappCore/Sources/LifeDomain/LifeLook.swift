import Foundation
import SharedKernel



extension LifePilotState {
    static func lookNumber(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r).replacingOccurrences(of: ".", with: ",")
    }






    public func lookMeasurements(now: Date, each: Int = 30) -> [(title: String, lines: [String])] {
        var out: [(title: String, lines: [String])] = []
        for metric in Metric.allCases {
            var lines: [String] = []
            var older = 0
            for m in measurements(metric) {
                guard m.takenAt <= now, let zone = TimeZone(identifier: m.timeZone), let day = try? LocalDay(containing: m.takenAt, in: zone) else { continue }
                guard lines.count < each else { older += 1; continue }
                var line = "\(day.description): \(Self.lookNumber(m.value)) \(metric.unitText)"
                if let p = m.fatPercent, let kg = m.fatKg { line += ", yağ %\(Self.lookNumber(p)) (\(Self.lookNumber(kg)) kg)" }
                switch m.condition {
                case .morningFasted?: line += ", sabah aç"
                case .morning?: line += ", sabah"
                case .evening?: line += ", akşam"
                case .afterTraining?: line += ", antrenman sonrası"
                case .other?, nil: break
                }
                lines.append(line)
            }
            if older > 0 { lines.append("Daha eski \(older) kayıt var.") }
            if !lines.isEmpty { out.append((metric.title, lines)) }
        }
        return out
    }






    public func lookMealLines(on day: LocalDay, today: LocalDay) -> [String] {
        var out: [String] = []
        let t = nutritionTargets
        if t.isEmpty {
            out.append("Şu anki günlük beslenme hedefi ayarlanmamış.")
        } else {
            var parts: [String] = []
            if let v = t.kcal { parts.append("\(v) kcal") }
            if let v = t.protein { parts.append("\(v) g protein") }
            if let v = t.carbs { parts.append("\(v) g karbonhidrat") }
            if let v = t.fat { parts.append("\(v) g yağ") }
            out.append("Şu anki günlük hedef: " + parts.joined(separator: ", "))
        }
        if day != today { out.append("Eski günlerin hedefi saklanmıyor: \(day.description) günü hedefin ne olduğu bilinmiyor, o günü bugünkü hedefle ölçme.") }
        let eaten = meals(on: day).sorted { ($0.timeByOwner == true ? $0.eatenMinute ?? Int.max : Int.max, $0.id.uuidString) < ($1.timeByOwner == true ? $1.eatenMinute ?? Int.max : Int.max, $1.id.uuidString) }
        guard !eaten.isEmpty else { out.append("\(day.description): öğün kaydı yok (yemediği anlamına gelmez)."); return out }
        func clock(_ at: Int) -> String { String(format: "%02d:%02d", (at / 60) % 24, at % 60) + (at >= 24 * 60 ? " (gece yarısından sonra, ertesi takvim günü)" : "") }
        func grams(_ v: Double?, _ name: String) -> String { v.map { "\(Self.lookNumber($0)) g \(name)" } ?? "\(name) girilmedi" }
        for m in eaten {
            var line = "Öğün"
            if let at = m.eatenMinute, m.timeByOwner == true {
                line += " \(clock(at)) (saati kendisi yazdı)"
            } else if let at = m.eatenMinute {
                line += " (yeme saati bilinmiyor; \(clock(at)) kaydettiği an, yeme saati olmayabilir)"
            } else {
                line += " (yeme saati bilinmiyor)"
            }
            line += ": \(m.title.isEmpty ? "adsız" : m.title), " + (m.kilocalories.map { "\(Self.lookNumber($0)) kcal" } ?? "kalori girilmedi")
            line += ", " + grams(m.proteinGrams, "protein") + ", " + grams(m.carbsGrams, "karbonhidrat") + ", " + grams(m.fatGrams, "yağ")
            if m.isEstimate { line += " (tahmin)" }
            out.append(line)
        }
        func total(_ name: String, _ unit: String, _ pick: (MealRecord) -> Double?) -> String {
            let known = eaten.compactMap(pick), missing = eaten.count - known.count
            guard !known.isEmpty else { return "\(name): hiçbir öğünde girilmedi, bilinmiyor" }
            return "\(name): \(Self.lookNumber(known.reduce(0, +))) \(unit)" + (missing > 0 ? " (yalnız girilen \(known.count) öğünün toplamı; \(missing) öğünde girilmedi, gerçek toplam daha fazla olabilir)" : "")
        }
        out.append("Girilen \(eaten.count) öğünün toplamı. " + [total("Kalori", "kcal", { $0.kilocalories }), total("Protein", "g", { $0.proteinGrams }),
                                                                total("Karbonhidrat", "g", { $0.carbsGrams }), total("Yağ", "g", { $0.fatGrams })].joined(separator: "; "))


        if let mark = dayMarks.first(where: { $0.day == day.description }) {
            out.append(Set(mark.meals) == Set(eaten) ? "Bu günün kaydını tamam diye işaretledi."
                                                     : "Bu günün kaydını tamam diye işaretlemişti, sonra öğünler değişti: kayıt kısmi sayılır.")
        } else {
            out.append("Bu günün kaydı tamam diye işaretlenmedi: başka öğün olup olmadığı bilinmiyor.")
        }
        return out
    }
}
