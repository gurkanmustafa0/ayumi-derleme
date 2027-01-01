import Foundation
import SharedKernel



extension LifePilotState {
    static func lookNumber(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r).replacingOccurrences(of: ".", with: ",")
    }




    public func lookMeasurements(today: LocalDay, each: Int = 30) -> [(title: String, lines: [String])] {
        var out: [(title: String, lines: [String])] = []
        for metric in Metric.allCases {
            var lines: [String] = []
            var older = 0
            for m in measurements(metric) {
                guard let zone = TimeZone(identifier: m.timeZone), let day = try? LocalDay(containing: m.takenAt, in: zone), day <= today else { continue }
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




    public func lookMealLines(on day: LocalDay) -> [String] {
        var out: [String] = []
        let t = nutritionTargets
        if t.isEmpty {
            out.append("Günlük beslenme hedefi ayarlanmamış.")
        } else {
            var parts: [String] = []
            if let v = t.kcal { parts.append("\(v) kcal") }
            if let v = t.protein { parts.append("\(v) g protein") }
            if let v = t.carbs { parts.append("\(v) g karbonhidrat") }
            if let v = t.fat { parts.append("\(v) g yağ") }
            out.append("Günlük hedef: " + parts.joined(separator: ", "))
        }
        let eaten = meals(on: day).sorted { ($0.eatenMinute ?? Int.max, $0.loggedMinute ?? Int.max, $0.id.uuidString) < ($1.eatenMinute ?? Int.max, $1.loggedMinute ?? Int.max, $1.id.uuidString) }
        guard !eaten.isEmpty else { out.append("\(day.description): öğün kaydı yok."); return out }
        func grams(_ v: Double?, _ name: String) -> String { v.map { "\(Self.lookNumber($0)) g \(name)" } ?? "\(name) girilmedi" }
        for m in eaten {
            var line = "Öğün"
            if let at = m.eatenMinute { line += String(format: " %02d:%02d", (at / 60) % 24, at % 60) } else { line += " (saati bilinmiyor)" }
            line += ": \(m.title), " + (m.kilocalories.map { "\(Self.lookNumber($0)) kcal" } ?? "kalori girilmedi")
            line += ", " + grams(m.proteinGrams, "protein") + ", " + grams(m.carbsGrams, "karbonhidrat") + ", " + grams(m.fatGrams, "yağ")
            if m.isEstimate { line += " (tahmin)" }
            out.append(line)
        }
        func total(_ name: String, _ unit: String, _ pick: (MealRecord) -> Double?) -> String {
            let known = eaten.compactMap(pick), missing = eaten.count - known.count
            return "\(Self.lookNumber(known.reduce(0, +))) \(unit)\(name)" + (missing > 0 ? " (\(missing) öğünde girilmedi)" : "")
        }
        out.append("Girilenlerin toplamı (\(eaten.count) öğün): " + [total("", "kcal", { $0.kilocalories }), total(" protein", "g", { $0.proteinGrams }),
                                                                    total(" karbonhidrat", "g", { $0.carbsGrams }), total(" yağ", "g", { $0.fatGrams })].joined(separator: ", "))
        return out
    }
}
