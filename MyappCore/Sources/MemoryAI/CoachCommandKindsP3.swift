import Foundation
import SharedKernel






extension CoachCommand {
    static let metrics = ["kilo", "bel"]

    static let portionChoices: [Double] = [0.5, 1, 1.5, 2]


    public static let laterTodayLifeKinds: Set<Kind> = [.undoDone, .habitDone, .carryOver, .dismissLeftovers, .replan,
                                                       .undoPlan, .editMeal, .addRecipeMeal, .saveRecipe, .removeRecipe,
                                                       .removeMeasurement, .editReminder, .importSchedule, .addPeriodGoal,
                                                       .removePeriodGoal]





    public static let periodMeasures = ["tusHours", "workouts", "drumsHours", "weightKg", "fatPercent", "fatKg",
                                        "tusBookPercent", "tusBookFillPercent"]
    static let periodRanges: [String: ClosedRange<Double>] = [
        "tusHours": 1...1000, "workouts": 1...100, "drumsHours": 1...500, "weightKg": 30...300, "fatPercent": 3...60,
        "fatKg": 1...150, "tusBookPercent": 1...100, "tusBookFillPercent": 1...100,
    ]
    static let wholeMeasures: Set<String> = ["workouts", "tusBookPercent", "tusBookFillPercent"]

    public static let bookMeasures: Set<String> = ["tusBookPercent", "tusBookFillPercent"]
    static let measureNames = [
        "tusHours": "TUS saati", "workouts": "antrenman", "drumsHours": "bateri saati", "weightKg": "kilo (kg)",
        "fatPercent": "yağ (%)", "fatKg": "yağ (kg)", "tusBookPercent": "kitap ilk tur (%)",
        "tusBookFillPercent": "kitap doldurma (%)",
    ]


    static func targetText(_ n: Double) -> String {
        n == n.rounded() ? String(Int(n)) : String(format: "%.1f", n)
    }



    func titlesOrAll() -> [String]? {
        if bool("all") == true { return [] }
        guard let list = strings("titles"), !list.isEmpty, list.count <= 30 else { return nil }
        let clean = list.compactMap { Self.cleanText($0, limit: Self.titleLimit) }
        guard clean.count == list.count else { return nil }
        var seen = Set<String>()
        return clean.filter { seen.insert($0).inserted }
    }


    func checkedLater(today: LocalDay) -> CoachCommand? {
        func make(title: String? = nil, amount: Double? = nil, start: String? = nil, date: String? = nil,
                  args: [String: JSONValue] = [:]) -> CoachCommand {
            CoachCommand(kind: kind, title: title, amount: amount, start: start, date: date, args: args)
        }
        func nutrients(_ args: inout [String: JSONValue]) -> Bool {
            let ranges: [(String, ClosedRange<Double>)] = [("kcal", 0...5000), ("protein", 0...400), ("carbs", 0...800),
                                                           ("fat", 0...400)]
            for (key, range) in ranges where self.args[key] != nil {
                guard let n = number(key), range.contains(n) else { return false }
                args[key] = .number((n * 10).rounded() / 10)
            }
            return true
        }
        switch kind {
        case .undoDone, .removeRecipe:
            guard let t = cleanTitle else { return nil }
            return make(title: t)
        case .habitDone:
            guard let t = cleanTitle else { return nil }
            let done = bool("done") ?? true
            if self.args["done"] != nil, bool("done") == nil { return nil }

            if let m = minutes {
                guard done, (1...720).contains(m) else { return nil }
                return CoachCommand(kind: kind, title: t, minutes: m, args: ["done": .bool(true)])
            }
            return make(title: t, args: ["done": .bool(done)])
        case .carryOver, .dismissLeftovers:
            guard let titles = titlesOrAll() else { return nil }
            return make(args: titles.isEmpty ? ["all": .bool(true)] : ["titles": .array(titles.map { .string($0) })])
        case .replan, .undoPlan:
            return make()
        case .editMeal:
            guard let t = cleanTitle else { return nil }
            var args: [String: JSONValue] = [:]
            if string("newTitle") != nil {
                guard let n = Self.cleanText(string("newTitle"), limit: Self.titleLimit) else { return nil }
                args["newTitle"] = .string(n)
            }
            guard nutrients(&args), !args.isEmpty else { return nil }
            return make(title: t, args: args)
        case .addRecipeMeal:
            guard let t = cleanTitle else { return nil }
            let portions = number("portions") ?? 1
            guard Self.portionChoices.contains(portions) else { return nil }
            return make(title: t, args: ["portions": .number(portions)])
        case .saveRecipe:
            guard let t = cleanTitle else { return nil }
            var args: [String: JSONValue] = [:]
            guard nutrients(&args), args["kcal"] != nil || args["protein"] != nil else { return nil }
            if let note = string("note") {
                guard let n = Self.cleanText(note, limit: 200) else { return nil }
                args["note"] = .string(n)
            }
            return make(title: t, args: args)
        case .removeMeasurement:
            guard let m = choice("metric", Self.metrics) else { return nil }
            if date != nil {
                guard let d = Self.day(date), d <= today, let first = try? today.adding(days: -366), d >= first else { return nil }
            }
            return make(date: date ?? today.description, args: ["metric": .string(m)])
        case .addPeriodGoal:
            guard let t = Self.cleanText(title, limit: 60) else { return nil }
            guard let raw = string("measure") else {

                guard self.args["target"] == nil, self.args["book"] == nil else { return nil }
                return make(title: t)
            }
            guard let measure = Self.periodMeasures.first(where: { $0.lowercased() == raw.lowercased() }),
                  let range = Self.periodRanges[measure], let n = number("target"), range.contains(n) else { return nil }
            if Self.wholeMeasures.contains(measure) { guard n == n.rounded() else { return nil } }
            var args: [String: JSONValue] = ["measure": .string(measure), "target": .number((n * 10).rounded() / 10)]
            if Self.bookMeasures.contains(measure) {
                guard let book = Self.cleanText(string("book"), limit: Self.studyNameLimit) else { return nil }
                args["book"] = .string(book)
            } else if self.args["book"] != nil {
                return nil
            }
            return make(title: t, args: args)
        case .removePeriodGoal:
            guard let t = Self.cleanText(title, limit: 60) else { return nil }
            return make(title: t)
        case .editReminder:
            guard let t = cleanTitle else { return nil }
            var args: [String: JSONValue] = [:]
            if string("newTitle") != nil {
                guard let n = Self.cleanText(string("newTitle"), limit: Self.titleLimit) else { return nil }
                args["newTitle"] = .string(n)
            }
            if date != nil {
                guard let d = Self.day(date), let first = try? today.adding(days: -31),
                      let last = try? today.adding(days: 3660), d >= first, d <= last else { return nil }
            }
            if start != nil { guard Self.minute(start) != nil else { return nil } }
            if let a = amount { guard (0...10_000_000).contains(a) else { return nil } }



            if self.args["planDate"] != nil {
                guard let p = Self.day(string("planDate")), p >= today else { return nil }
                args["planDate"] = .string(p.description)
            }
            if self.args["planStart"] != nil {
                guard args["planDate"] != nil, let s = string("planStart"), Self.minute(s) != nil else { return nil }
                args["planStart"] = .string(s)
            }
            guard !args.isEmpty || date != nil || start != nil || amount != nil else { return nil }
            return make(title: t, amount: amount.map { $0.rounded() }, start: start, date: date, args: args)
        case .importSchedule:




            guard let raw = string("rows"), raw.utf8.count <= Self.scheduleRowsLimit,
                  let list = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [[String: Any]],
                  !list.isEmpty, list.count <= 200 else { return nil }
            var rows: [[String: String]] = []
            for o in list {
                var row: [String: String] = [:]
                for key in Self.scheduleRowKeys {
                    guard let v = o[key] else { continue }
                    guard let text = v as? String, text.count <= 120, !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
                    let t = text.trimmingCharacters(in: .whitespaces)
                    if !t.isEmpty { row[key] = t }
                }
                rows.append(row)
            }
            guard let data = try? JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys]),
                  let fixed = String(data: data, encoding: .utf8) else { return nil }
            return make(args: ["rows": .string(fixed)])
        default:
            return nil
        }
    }

    static let scheduleRowKeys = ["date", "weekday", "start", "end", "title", "kind", "code", "unclear", "page"]
    static let scheduleRowsLimit = 40_000


    func lineLater(dayName: (LocalDay) -> String) -> String {
        let t = title ?? ""
        func list() -> String { bool("all") == true ? "hepsi" : (strings("titles") ?? []).joined(separator: ", ") }
        func values() -> String {
            var parts: [String] = []
            if let k = number("kcal") { parts.append("\(Int(k)) kcal") }
            if let p = number("protein") { parts.append("\(Int(p)) g protein") }
            if let c = number("carbs") { parts.append("\(Int(c)) g karb.") }
            if let f = number("fat") { parts.append("\(Int(f)) g yağ") }
            return parts.joined(separator: ", ")
        }
        switch kind {
        case .undoDone:
            return "Bitti işaretini geri al: \(t)"
        case .habitDone:
            if let m = minutes { return "Alışkanlığa bugün yapılan süre: \(t) · \(m) dk (ayrı giriş)" }
            return bool("done") == false ? "Alışkanlık işaretini geri al: \(t)" : "Alışkanlık yapıldı: \(t)"
        case .carryOver:
            return "Önceki günlerden kalanları bugüne ekle: \(list())"
        case .dismissLeftovers:
            return "Önceki günlerden kalanları bir daha gösterme: \(list())"
        case .replan:
            return "Planı yeniden düzenle (önizlemede onaylarsın)"
        case .undoPlan:
            return "Kabul edilen planı geri al"
        case .editMeal:
            let rename = string("newTitle").map { " → \($0)" } ?? ""
            let v = values()
            return "Öğünü düzelt: \(t)\(rename)" + (v.isEmpty ? "" : " · " + v)
        case .addRecipeMeal:
            let p = number("portions") ?? 1
            return "Tariften öğün: \(t) · \(p == p.rounded() ? String(Int(p)) : String(p).replacingOccurrences(of: ".", with: ",")) porsiyon"
        case .saveRecipe:
            return "Tarif kaydet: \(t) · \(values())" + (string("note").map { " · \($0)" } ?? "")
        case .removeRecipe:
            return "Tarifi sil: \(t)"
        case .removeMeasurement:
            let when = Self.day(date).map(dayName) ?? (date ?? "")
            return "Ölçümü sil: \(string("metric") == "bel" ? "bel" : "kilo") · \(when) (o günün son ölçümü)"
        case .editReminder:
            var parts: [String] = []
            if let n = string("newTitle") { parts.append("ad: \(n)") }
            if let d = Self.day(date) { parts.append("tarih: \(dayName(d))") }
            if let s = start { parts.append("saat: \(s)") }
            if let a = amount { parts.append("\(Int(a)) TL") }
            if let p = Self.day(string("planDate")) { parts.append("konacağı gün: \(dayName(p))" + (string("planStart").map { " " + $0 } ?? "")) }
            return "Hatırlatıcıyı düzelt: \(t) · " + parts.joined(separator: ", ")
        case .importSchedule:
            let count = (string("rows").flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [Any] })?.count ?? 0
            return "Çizelge taslağını aç: \(count) satır (onaylamadan hiçbir şey yazılmaz)"
        case .addPeriodGoal:
            var line = "Dönem hedefi ekle: \(t)"
            if let m = string("measure"), let n = number("target") {
                line += " · \(Self.measureNames[m] ?? m): \(Self.targetText(n))"
            }
            if let b = string("book") { line += " · \(b)" }
            return line
        case .removePeriodGoal:
            return "Dönem hedefini kaldır: \(t)"
        default:
            return kind.rawValue
        }
    }
}
