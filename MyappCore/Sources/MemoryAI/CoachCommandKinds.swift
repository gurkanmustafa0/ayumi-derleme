import Foundation
import SharedKernel





extension CoachCommand {
    static let dayTypes = ["normal", "nobet", "yorgun"]
    static let levels = ["a", "b", "c"]
    static let studyDays = ["ders", "serbest", "yok"]
    static let postponeReasons = ["yorgun", "zamanyok", "unuttum", "istemedim", "diger"]
    static let practiceAreas = ["bateri", "ingilizce"]
    static let reminderAreas = ["arac", "ev", "butce", "abonelik", "diger"]
    static let reminderPriorities = ["onemli", "normal", "dusuk"]
    public static let undatedWord = "tarihsiz"

    public static let reviewMeasure = "tekrar"
    static let repeatUnits = ["gun", "hafta", "ay", "yil"]
    static let dayColors = ["iyi", "orta", "kotu", "yok"]
    static let taskTiers = ["minimum", "normal", "ideal"]
    static let models = ["sonnet", "opus"]

    static let fatPercentRange = 3.0...60.0

    public static let screens = ["bugun", "tus", "yasam", "koc", "toplamlar", "bildirimler", "veri", "ayarlar"]


    public static func cleanGoal(_ text: String?) -> String? { cleanText(text, limit: 60) }



    public static let noHourWord = "yok"

    public static let wholeSeriesWord = "seri"


    public static let appOnlyEventArgs = ["every", "unit", "until", "remind", "remindAt"]
    static let eventReminds = ["yok", "saat", "aksam", "sabah", "hafta", "ozel"]



    func eventExtras(editing: Bool) -> [String: JSONValue]? {
        var out: [String: JSONValue] = [:]
        var ends = false
        if args["every"] != nil || args["unit"] != nil {
            if editing, args["every"] == nil, choice("unit", ["yok"]) != nil {
                out["unit"] = .string("yok")
                ends = true
            } else {
                guard let unit = choice("unit", Self.repeatUnits), let every = int("every"), (1...99).contains(every) else { return nil }
                out["unit"] = .string(unit)
                out["every"] = .number(Double(every))
            }
        }
        if args["until"] != nil {
            guard !ends, editing || out["every"] != nil, let until = Self.day(string("until")) else { return nil }
            out["until"] = .string(until.description)
        }
        if args["remind"] != nil || args["remindAt"] != nil {
            guard let remind = choice("remind", Self.eventReminds) else { return nil }
            out["remind"] = .string(remind)
            if remind == "ozel" {
                guard let at = string("remindAt") else { return nil }
                let halves = at.split(separator: "T", omittingEmptySubsequences: false)
                guard halves.count == 2, halves[1].count == 5, Self.day(String(halves[0])) != nil, Self.minute(String(halves[1])) != nil else { return nil }
                out["remindAt"] = .string(at)
            } else if args["remindAt"] != nil { return nil }
        }
        return out
    }

    var eventExtrasLine: [String] {
        var parts: [String] = []
        let units = ["gun": "gün", "hafta": "hafta", "ay": "ay", "yil": "yıl"]
        if string("unit") == "yok" { parts.append("yineleme kalkar") }
        else if let every = int("every"), let unit = string("unit") { parts.append("her \(every) \(units[unit] ?? unit)") }
        if let until = string("until") { parts.append("son gün \(until)") }
        if let remind = string("remind") {
            let says = ["yok": "hatırlatma yok", "saat": "bir saat önce hatırlat", "aksam": "bir gün önce akşam hatırlat", "sabah": "o sabah hatırlat",
                        "hafta": "bir hafta önce hatırlat", "ozel": "hatırlat: " + (string("remindAt")?.replacingOccurrences(of: "T", with: " ") ?? "")]
            parts.append(says[remind] ?? remind)
        }
        return parts
    }

    func choice(_ key: String, _ allowed: [String]) -> String? {
        guard let raw = string(key) else { return nil }
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "tr_TR"))
            .lowercased().replacingOccurrences(of: "ı", with: "i").filter { $0.isLetter }
        return allowed.contains(folded) ? folded : nil
    }



    public func weekdays(_ key: String) -> [Int]? {
        if let one = choice(key, ["hergun", "haftaici", "haftasonu"]) {
            switch one {
            case "hergun": return Array(1...7)
            case "haftaici": return Array(1...5)
            default: return [6, 7]
            }
        }
        guard let list = strings(key), !list.isEmpty, list.count <= 7 else { return nil }
        let days = list.compactMap { Int($0) }
        guard days.count == list.count, days.allSatisfy({ (1...7).contains($0) }) else { return nil }
        return Array(Set(days)).sorted()
    }

    private static func title(_ list: [String]?) -> [String]? {
        guard let list, !list.isEmpty, list.count <= 30 else { return nil }
        let clean = list.compactMap { cleanText($0, limit: titleLimit) }
        return clean.count == list.count ? clean : nil
    }

    private func with(title: String? = nil, minutes: Int? = nil, amount: Double? = nil, start: String? = nil,
                      date: String? = nil, area: String? = nil, args: [String: JSONValue] = [:]) -> CoachCommand {
        CoachCommand(kind: kind, title: title, minutes: minutes, amount: amount, start: start, date: date, area: area,
                     args: args)
    }


    func checkedMore(today: LocalDay) -> CoachCommand? {
        func number(_ key: String, _ range: ClosedRange<Double>) -> Double? {
            guard let n = self.number(key), range.contains(n) else { return nil }
            return (n * 10).rounded() / 10
        }
        switch kind {
        case .lockTask:
            guard let t = cleanTitle, let locked = bool("locked") else { return nil }
            return with(title: t, args: ["locked": .bool(locked)])
        case .setDayType:
            guard let type = choice("type", Self.dayTypes) else { return nil }
            var args: [String: JSONValue] = ["type": .string(type)]
            if let level = choice("level", Self.levels) { args["level"] = .string(level) }
            else if string("level") != nil { return nil }
            return with(args: args)
        case .setStudyDay:
            guard let k = choice("kind", Self.studyDays) else { return nil }
            return with(args: ["kind": .string(k)])
        case .postponePassed:
            let reason = choice("reason", Self.postponeReasons)
            if string("reason") != nil, reason == nil { return nil }
            return with(args: reason.map { ["reason": .string($0)] } ?? [:])
        case .addRoutine:
            guard let t = cleanTitle, let m = minutes, (5...720).contains(m) else { return nil }
            var out: [String: JSONValue]

            if self.args["haftada"] != nil {
                guard self.args["days"] == nil, self.args["ayin"] == nil, let n = int("haftada"), (1...7).contains(n) else { return nil }
                out = ["haftada": .number(Double(n))]
            } else if self.args["ayin"] != nil {
                guard self.args["days"] == nil, let d = int("ayin"), (1...31).contains(d) else { return nil }
                out = ["ayin": .number(Double(d))]
            } else {
                guard let days = weekdays("days") else { return nil }
                out = ["days": .array(days.map { .number(Double($0)) })]
            }
            if let tier = choice("tier", Self.taskTiers) { out["tier"] = .string(tier) }
            let named = area == "tus" || area == "yasam" ? area : nil
            return with(title: t, minutes: m, area: named, args: out)
        case .removeRoutine, .removeMeal, .completeReminder, .removeReminder:
            guard let t = cleanTitle else { return nil }
            return with(title: t)
        case .badDay:
            guard let on = bool("on") else { return nil }
            return with(args: ["on": .bool(on)])
        case .reopenDay, .undoWorkout, .clearSleep:
            return with()
        case .reorderTasks:
            guard let titles = Self.title(strings("titles")), Set(titles).count == titles.count, titles.count >= 2 else {
                return nil
            }
            return with(args: ["titles": .array(titles.map { .string($0) })])
        case .setWorkoutTarget:
            guard let n = int("count"), (1...7).contains(n) else { return nil }
            return with(args: ["count": .number(Double(n))])
        case .addMeal:
            guard let t = cleanTitle else { return nil }
            var args: [String: JSONValue] = [:]
            let ranges: [(String, ClosedRange<Double>)] = [("kcal", 0...5000), ("protein", 0...400), ("carbs", 0...800),
                                                           ("fat", 0...400)]
            for (key, range) in ranges {
                guard args.count < 4, self.args[key] != nil else { continue }
                guard let n = number(key, range) else { return nil }
                args[key] = .number(n)
            }
            guard args["kcal"] != nil || args["protein"] != nil else { return nil }

            var on: String?
            if date != nil {
                guard let d = Self.day(date), d <= today, let first = try? today.adding(days: -60), d >= first else { return nil }
                if d != today { on = d.description }
            }
            return with(title: t, date: on, args: args)
        case .nutritionComplete:
            guard let done = bool("done") else { return nil }
            return with(args: ["done": .bool(done)])
        case .setWaterTarget:
            guard let ml = amount, (500...8000).contains(ml) else { return nil }
            return with(amount: (ml / 50).rounded() * 50)
        case .setProteinTarget:
            if amount == nil { return with() }
            guard let g = amount, (20...400).contains(g) else { return nil }
            return with(amount: g.rounded())
        case .logWeight:
            guard let kg = amount, (30...300).contains(kg) else { return nil }

            if self.args["fat"] != nil {
                guard let fat = number("fat", Self.fatPercentRange) else { return nil }
                return with(amount: (kg * 10).rounded() / 10, args: ["fat": .number(fat)])
            }
            return with(amount: (kg * 10).rounded() / 10)
        case .clearPractice:
            guard let a = area, Self.practiceAreas.contains(a) else { return nil }
            return with(area: a)
        case .setPracticeMinutes:
            guard let a = area, Self.practiceAreas.contains(a), let m = minutes, (0...600).contains(m) else { return nil }
            return with(minutes: m, area: a)
        case .addReminder:


            let undated = date == Self.undatedWord
            guard let t = cleanTitle, let last = try? today.adding(days: 3660), let first = try? today.adding(days: -31) else { return nil }
            let d = undated ? last : Self.day(date) ?? first
            guard undated || Self.day(date) != nil, d >= first, d <= last else { return nil }
            if undated { guard start == nil, self.args["every"] == nil, self.args["unit"] == nil else { return nil } }
            if start != nil { guard Self.minute(start) != nil else { return nil } }
            var args: [String: JSONValue] = [:]
            if let cat = choice("category", Self.reminderAreas) { args["category"] = .string(cat) }
            if self.args["every"] != nil || self.args["unit"] != nil {
                guard let unit = choice("unit", Self.repeatUnits), let every = int("every"),
                      every >= 1, every <= [365, 104, 60, 10][Self.repeatUnits.firstIndex(of: unit)!] else { return nil }
                args["unit"] = .string(unit)
                args["every"] = .number(Double(every))
            }


            if self.args["from"] != nil {
                guard let from = Self.day(string("from")), from <= d, d >= today, args["every"] == nil else { return nil }
                args["from"] = .string(from.description)
            }
            if minutes != nil { guard let m = minutes, (5...720).contains(m) else { return nil } }
            if self.args["priority"] != nil {
                guard let p = choice("priority", Self.reminderPriorities) else { return nil }
                args["priority"] = .string(p)
            }
            for (key, limit) in [("place", 80), ("note", 300)] where self.args[key] != nil {
                guard let text = Self.cleanText(string(key), limit: limit) else { return nil }
                args[key] = .string(text)
            }
            if let a = amount { guard (0...10_000_000).contains(a) else { return nil } }
            return CoachCommand(kind: kind, title: t, minutes: minutes, amount: amount.map { $0.rounded() }, start: start, date: date, args: args)
        case .setDayColor:
            guard let d = Self.day(date), d <= today, let first = try? today.adding(days: -366), d >= first,
                  let color = choice("color", Self.dayColors) else { return nil }
            return with(date: date, args: ["color": .string(color)])
        case .removeEvent:
            guard let t = cleanTitle, let d = Self.day(date), let first = try? today.adding(days: -366), d >= first,
                  let last = try? today.adding(days: 366), d <= last else { return nil }
            return with(title: t, date: date)
        case .editEvent:



            guard let t = cleanTitle, let d = Self.day(date), let first = try? today.adding(days: -366), d >= first,
                  let last = try? today.adding(days: 366), d <= last, var a = eventExtras(editing: true) else { return nil }
            if self.args["newTitle"] != nil {
                guard let n = Self.cleanText(string("newTitle"), limit: Self.titleLimit) else { return nil }
                a["newTitle"] = .string(n)
            }
            if self.args["newDate"] != nil {
                guard let n = Self.day(string("newDate")), n >= today, n <= last else { return nil }
                a["newDate"] = .string(n.description)
            }


            if self.args["scope"] != nil {
                guard choice("scope", [Self.wholeSeriesWord]) != nil else { return nil }
            }
            let whole = self.args["scope"] != nil
            let allDay = start == Self.noHourWord
            if start != nil { guard allDay || Self.minute(start) != nil else { return nil } }
            if end != nil { guard !allDay, Self.minute(end) != nil else { return nil } }
            if let m = minutes { guard !allDay, (0...360).contains(m) else { return nil } }
            guard !a.isEmpty || start != nil || end != nil || minutes != nil else { return nil }
            if whole { a["scope"] = .string(Self.wholeSeriesWord) }
            return CoachCommand(kind: kind, title: t, minutes: minutes, start: start, end: end, date: date, args: a)
        case .addGoal:
            guard let t = Self.cleanText(title, limit: 60) else { return nil }



            if date != nil {
                guard let d = Self.day(date), d >= today, let last = try? today.adding(days: 1100), d <= last,
                      self.args["month"] == nil else { return nil }
                var args: [String: JSONValue] = [:]
                if self.args["book"] != nil {
                    guard let book = Self.cleanText(string("book"), limit: Self.studyNameLimit) else { return nil }
                    args["book"] = .string(book)
                }
                if self.args["wish"] != nil {
                    guard let w = choice("wish", ["evet", "hayir"]) else { return nil }
                    if w == "evet" { args["wish"] = .string(w) }
                }




                if self.args["measure"] != nil {
                    guard let m = choice("measure", ["ilktur", "doldurma", Self.reviewMeasure]) else { return nil }
                    guard args["book"] != nil || m == Self.reviewMeasure else { return nil }
                    if m != "ilktur" { args["measure"] = .string(m) }
                }
                return with(title: t, date: d.description, args: args)
            }
            guard self.args["book"] == nil, self.args["wish"] == nil, self.args["measure"] == nil else { return nil }
            if let m = string("month") {
                guard Self.day(m + "-01") != nil, m.count == 7 else { return nil }
                return with(title: t, args: ["month": .string(m)])
            }
            return with(title: t)
        case .removeGoal:
            guard let t = Self.cleanText(title, limit: 60) else { return nil }
            return with(title: t)
        case .rememberNote, .forgetNote:
            guard let n = Self.cleanText(text, limit: 300) else { return nil }
            return CoachCommand(kind: kind, text: n)
        case .newChat:
            return with()
        case .setDefaultModel:
            guard let m = choice("model", Self.models) else { return nil }
            return with(args: ["model": .string(m)])
        case .setAskBeforeSend, .setAutoRunSmall, .setBridgeAskEach:
            guard let on = bool("on") else { return nil }
            return with(args: ["on": .bool(on)])
        case .openScreen:
            guard let s = choice("screen", Self.screens) else { return nil }
            return with(args: ["screen": .string(s)])
        default:
            if Self.schoolStudyKinds.contains(kind) { return checkedSchoolStudy(today: today) }
            if Self.studyKinds.contains(kind) { return checkedStudy(today: today) }
            if Self.settingsKinds.contains(kind) { return checkedSettings(today: today) }
            return Self.strongKinds.contains(kind) ? checkedStrong() : checkedLater(today: today)
        }
    }


    func lineMore(dayName: (LocalDay) -> String) -> String {
        let t = title ?? ""
        let when = Self.day(date).map(dayName) ?? (date ?? "")
        let practice = area == "bateri" ? "Bateri" : "İngilizce"
        switch kind {
        case .lockTask:
            return bool("locked") == false ? "Saat kilidini aç: \(t)" : "Saati kilitle: \(t)"
        case .setDayType:
            let type = ["normal": "Normal gün", "nobet": "Nöbet günü", "yorgun": "Düşük enerji"][string("type") ?? ""] ?? ""
            return "Gün türü: \(type)" + (string("level").map { " · seviye \($0.uppercased())" } ?? "")
        case .setStudyDay:
            let k = ["ders": "Ders günü", "serbest": "Serbest gün", "yok": "seçim yok"][string("kind") ?? ""] ?? ""
            return "Çalışma günü: \(k)"
        case .postponePassed:
            let r = ["yorgun": "yorgunluk", "zamanyok": "zaman yetmedi", "unuttum": "unuttum",
                     "istemedim": "istemedim", "diger": "diğer"][string("reason") ?? ""]
            return "Saati geçenleri yarına bırak" + (r.map { " (neden: \($0))" } ?? "")
        case .addRoutine:
            let names = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]
            let full = ["pazartesi", "salı", "çarşamba", "perşembe", "cuma", "cumartesi", "pazar"]
            let days = (strings("days") ?? []).compactMap { Int($0) }.filter { (1...7).contains($0) }
            let dayText: String
            if let n = int("haftada") {
                return "Günü serbest haftalık alışkanlık: \(t) (haftada \(n) kez, \(minutes ?? 0) dk; günün listesine kendiliğinden girmez)"
            } else if let d = int("ayin") {

                let suffix: String
                switch d % 10 {
                case 0: suffix = d == 20 ? "'si" : "'u"
                case 1, 5, 8: suffix = "'i"
                case 2, 7: suffix = "'si"
                case 3, 4: suffix = "'ü"
                case 6: suffix = "'sı"
                default: suffix = "'u"
                }
                dayText = "her ayın \(d)\(suffix)"
            } else if days.count == 7 {
                dayText = "her gün"
            } else if days.count == 1 {
                dayText = "her " + full[days[0] - 1]
            } else {
                dayText = days.map { names[$0 - 1] }.joined(separator: ", ")
            }
            return "Kendiliğinden eklenecek iş: \(t) (\(minutes ?? 0) dk, \(dayText))"
        case .removeRoutine:
            return "Kendiliğinden eklenen işi kaldır: \(t) (yarından itibaren)"
        case .badDay:
            return bool("on") == true ? "Kötü gün modu: aç" : "Kötü gün modu: kapat"
        case .reopenDay:
            return "Kapanan günü yeniden aç"
        case .reorderTasks:
            return "Listeyi sırala: " + (strings("titles") ?? []).joined(separator: " › ")
        case .undoWorkout:
            return "Antrenman: bugünkü kaydı geri al"
        case .setWorkoutTarget:
            return "Haftalık antrenman hedefi: \(int("count") ?? 0)"
        case .addMeal:
            var parts: [String] = []
            if let k = number("kcal") { parts.append("\(Int(k)) kcal") }
            if let p = number("protein") { parts.append("\(Int(p)) g protein") }
            if let c = number("carbs") { parts.append("\(Int(c)) g karb.") }
            if let f = number("fat") { parts.append("\(Int(f)) g yağ") }
            return "Öğün ekle (tahmini): \(t) · " + parts.joined(separator: ", ") + (Self.day(date).map { " · gün: " + dayName($0) } ?? "")
        case .removeMeal:
            return "Bugünkü öğünü sil: \(t)"
        case .nutritionComplete:
            return bool("done") == true ? "Bugünün beslenmesi tamam" : "Beslenme 'tamam' işaretini kaldır"
        case .setWaterTarget:
            return "Günlük su hedefi: \(Int(amount ?? 0)) ml"
        case .setProteinTarget:
            return amount.map { "Günlük protein hedefi: \(Int($0)) g" } ?? "Protein hedefini kaldır"
        case .logWeight:
            return "Tartı: \(amount.map { String(format: "%.1f", $0) } ?? "") kg"
                + (number("fat").map { " · yağ %" + String(format: "%.1f", $0) } ?? "")
        case .clearSleep:
            return "Bugünkü uyku kaydını sil"
        case .clearPractice:
            return "\(practice): bugünkü kaydı sil"
        case .setPracticeMinutes:
            return "\(practice): bugün toplam \(minutes ?? 0) dk olarak düzelt"
        case .addReminder:
            var line = "Hatırlatıcı: \(t) · \(when)\(start.map { " " + $0 } ?? "")"
            if let every = int("every"), let unit = string("unit") {
                line += " · her \(every) " + (["gun": "gün", "hafta": "hafta", "ay": "ay", "yil": "yıl"][unit] ?? unit)
            }
            if let a = amount { line += " · \(Int(a)) TL" }
            if let from = Self.day(string("from")) { line = "Bekleyen iş: \(t) · \(dayName(from)) – \(when) arası" }
            if date == Self.undatedWord {
                line = "Bekleyen iş: \(t) · son günü yok" + (Self.day(string("from")).map { ", en erken \(dayName($0))" } ?? "")
            }
            if let m = minutes { line += " · \(m) dk" }
            if let p = string("priority"), p != "normal" { line += p == "onemli" ? " · önemli" : " · düşük öncelik" }
            if let p = string("place") { line += " · \(p)" }
            return line
        case .completeReminder:
            return "Hatırlatıcı tamam: \(t)"
        case .removeReminder:
            return "Hatırlatıcıyı sil: \(t)"
        case .setDayColor:
            let c = ["iyi": "iyi (yeşil)", "orta": "orta (sarı)", "kotu": "kötü (kırmızı)", "yok": "otomatik"][string("color") ?? ""] ?? ""
            return "Takvimde gün rengi: \(when) → \(c)"
        case .removeEvent:
            return "Takvimden sil: \(when) · \(t)"
        case .editEvent:
            var parts: [String] = []
            if let n = string("newTitle") { parts.append("ad: \(n)") }
            if let n = Self.day(string("newDate")) { parts.append("gün: \(dayName(n))") }
            if start == Self.noHourWord { parts.append("bütün gün") } else if let s = start { parts.append("saat: \(s)") }
            if let e = end { parts.append("bitiş: \(e)") }
            if let m = minutes { parts.append("yol: \(m) dk") }
            let scope = string("scope") == Self.wholeSeriesWord ? " (yinelenen bütün günleri)" : ""
            return "Etkinliği düzelt\(scope): \(when) · \(t) · " + (parts + eventExtrasLine).joined(separator: ", ")
        case .addGoal:
            if let d = Self.day(date) {
                return "Tarihli hedef ekle: \(t) · \(dayName(d))" + (string("book").map { " · \($0)" + (string("measure") == "doldurma" ? " (doldurma)" : string("measure") == Self.reviewMeasure ? " (tekrar)" : " (ilk tur)") }
                                                                    ?? (string("measure") == Self.reviewMeasure ? " · bütün kitapların tekrarı" : ""))
                    + (string("wish") == "evet" ? " · dilek" : "")
            }
            return "Uzun dönem hedef ekle: \(t)" + (string("month").map { " (\($0))" } ?? "")
        case .removeGoal:
            return "Uzun dönem hedefi kaldır: \(t)"
        case .rememberNote:
            return "Tanışma notu ekle: \(text ?? "")"
        case .forgetNote:
            return "Tanışma notunu sil: \(text ?? "")"
        case .newChat:
            return "Yeni sohbet aç"
        case .setDefaultModel:
            return "Varsayılan model: " + (string("model") == "opus" ? "Opus" : "Sonnet")
        case .setAskBeforeSend:
            return "Her mesajdan önce sor: " + (bool("on") == true ? "açık" : "kapalı")
        case .setAutoRunSmall:
            return "Koçun işlerini sormadan yap: " + (bool("on") == true ? "açık" : "kapalı")
        case .setBridgeAskEach:
            return "Claude köprüsü, her birini ayrıca onaylayayım: " + (bool("on") == true ? "açık" : "kapalı")
        case .openScreen:
            let names = ["bugun": "Bugün", "tus": "TUS", "yasam": "Yaşam", "koc": "Koç", "toplamlar": "İlerleme",
                         "bildirimler": "Bildirimler", "veri": "Veri ve yedek", "ayarlar": "Koç ayarları"]
            return "Ekranı aç: " + (names[string("screen") ?? ""] ?? "")
        default:
            if Self.schoolStudyKinds.contains(kind) { return lineSchoolStudy() }
            if Self.studyKinds.contains(kind) { return lineStudy() }
            if Self.settingsKinds.contains(kind) { return lineSettings() }
            return Self.strongKinds.contains(kind) ? lineStrong() : lineLater(dayName: dayName)
        }
    }
}
