import Foundation
import SharedKernel






extension CoachCommand {
    static let blockScopes = ["hergun", "bugun"]

    public static let lifeCards = ["takvim", "spor", "bateri", "beslenme", "su", "kilovebel", "hatirlaticilar", "protein",
                                   "kilografigi"]
    static let cardSizes = ["kucuk", "orta", "buyuk"]

    public static let notificationKeys = ["notifications.enabled", "notifications.dailyLimit", "notifications.quietStart",
                                          "notifications.quietEnd", "notify.eveningDetails", "notify.motivation",
                                          "notify.nightQuiz"]
    public static let lifeLayoutKey = "life.layout"

    public static let settingsKinds: Set<Kind> = [.setWakeWindow, .addFixedBlock, .removeFixedBlock, .setTimeRules,
                                                  .setNotifications, .setLifeCard, .deleteChat]



    static func dayMinute(_ text: String?, night: Bool = false) -> Int? {
        guard let m = minute(text) else { return nil }
        return night && m < 5 * 60 ? m + 24 * 60 : m
    }

    func checkedSettings(today: LocalDay) -> CoachCommand? {
        func make(title: String? = nil, start: String? = nil, end: String? = nil,
                  args: [String: JSONValue] = [:]) -> CoachCommand {
            CoachCommand(kind: kind, title: title, start: start, end: end, args: args)
        }
        func clock(_ key: String) -> (ok: Bool, value: String?) {
            guard self.args[key] != nil else { return (true, nil) }
            guard let text = string(key), Self.minute(text) != nil else { return (false, nil) }
            return (true, text)
        }
        func flag(_ key: String, into args: inout [String: JSONValue]) -> Bool {
            guard self.args[key] != nil else { return true }
            guard let b = bool(key) else { return false }
            args[key] = .bool(b)
            return true
        }
        switch kind {
        case .setWakeWindow:

            guard let s = Self.minute(start), let e = Self.dayMinute(end, night: true),
                  s >= 4 * 60, s < e, e <= 25 * 60, e - s >= 6 * 60 else { return nil }
            return make(start: start, end: end)
        case .addFixedBlock:
            guard let t = cleanTitle, let s = Self.minute(start), let e = Self.minute(end), s < e else { return nil }
            if self.args["scope"] != nil, choice("scope", Self.blockScopes) == nil { return nil }
            var args: [String: JSONValue] = ["scope": .string(choice("scope", Self.blockScopes) ?? "bugun")]

            if self.args["days"] != nil {
                guard let days = weekdays("days") else { return nil }
                if days.count < 7 { args["scope"] = .string("hergun"); args["days"] = .array(days.map { .number(Double($0)) }) }
            }
            return make(title: t, start: start, end: end, args: args)
        case .removeFixedBlock:
            guard let t = cleanTitle else { return nil }
            var args: [String: JSONValue] = [:]
            if self.args["scope"] != nil {
                guard let s = choice("scope", Self.blockScopes) else { return nil }
                args["scope"] = .string(s)
            }
            return make(title: t, args: args)
        case .setTimeRules:
            var args: [String: JSONValue] = [:]
            guard flag("on", into: &args) else { return nil }
            for key in ["morningEnd", "drumsStart", "drumsEnd", "dinnerStart"] {
                let c = clock(key)
                guard c.ok else { return nil }
                if let v = c.value { args[key] = .string(v) }
            }
            if self.args["wakeBuffer"] != nil {
                guard let m = int("wakeBuffer"), (0...180).contains(m) else { return nil }
                args["wakeBuffer"] = .number(Double(m))
            }
            if self.args["dinnerMinutes"] != nil {
                guard let m = int("dinnerMinutes"), (15...180).contains(m) else { return nil }
                args["dinnerMinutes"] = .number(Double(m))
            }
            if let s = Self.dayMinute(args["drumsStart"].flatMap(Self.textValue)),
               let e = Self.dayMinute(args["drumsEnd"].flatMap(Self.textValue)), s >= e { return nil }
            guard !args.isEmpty else { return nil }
            return make(args: args)
        case .setNotifications:
            var args: [String: JSONValue] = [:]
            for key in ["on", "motivation", "nightQuiz", "eveningDetails"] {
                guard flag(key, into: &args) else { return nil }
            }
            if self.args["limit"] != nil {
                if choice("limit", ["sinirsiz"]) != nil {
                    args["limit"] = .number(-1)
                } else {
                    guard let n = int("limit"), (0...12).contains(n) else { return nil }
                    args["limit"] = .number(Double(n))
                }
            }

            for key in ["quietStart", "quietEnd"] {
                let c = clock(key)
                guard c.ok else { return nil }
                if let v = c.value {
                    guard let m = Self.minute(v), m % 30 == 0 else { return nil }
                    args[key] = .string(v)
                }
            }
            guard !args.isEmpty else { return nil }
            return make(args: args)
        case .setLifeCard:
            guard let card = choice("card", Self.lifeCards) else { return nil }
            var args: [String: JSONValue] = ["card": .string(card)]
            guard flag("visible", into: &args) else { return nil }
            if self.args["size"] != nil {
                guard let s = choice("size", Self.cardSizes) else { return nil }
                args["size"] = .string(s)
            }
            if self.args["position"] != nil {
                guard let p = int("position"), (1...Self.lifeCards.count).contains(p) else { return nil }
                args["position"] = .number(Double(p))
            }
            guard args.count > 1 else { return nil }
            return make(args: args)
        case .deleteChat:
            guard let t = Self.cleanText(title, limit: CoachChatLog.titleLength + 20) else { return nil }
            return make(title: t)
        default:
            return nil
        }
    }

    func lineSettings() -> String {
        let t = title ?? ""
        func onOff(_ key: String, _ name: String) -> String? { bool(key).map { "\(name) \($0 ? "açık" : "kapalı")" } }
        switch kind {
        case .setWakeWindow:
            return "Uyanık saatler: \(start ?? "")–\(end ?? "")"
        case .addFixedBlock:
            let names = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]
            let days = args["days"] == nil ? [] : (weekdays("days") ?? []).map { names[$0 - 1] }
            let when = !days.isEmpty ? "her " + days.joined(separator: ", ") : string("scope") == "hergun" ? "her gün" : "yalnız bugün"
            return "Sabit zaman ekle: \(t) \(start ?? "")–\(end ?? "") · \(when)"
        case .removeFixedBlock:
            let scope = string("scope").map { $0 == "hergun" ? " · her gün" : " · yalnız bugün" } ?? ""
            return "Sabit zamanı kaldır: \(t)\(scope)"
        case .setTimeRules:
            var parts: [String] = []
            if let on = bool("on") { parts.append(on ? "açık" : "kapalı") }
            if let m = int("wakeBuffer") { parts.append("uyandıktan sonra \(m) dk boşluk") }
            if let v = string("morningEnd") { parts.append("spor en geç \(v)") }
            if let s = string("drumsStart") { parts.append("bateri başlangıç \(s)") }
            if let e = string("drumsEnd") { parts.append("bateri bitiş \(e)") }
            if let d = string("dinnerStart") { parts.append("akşam yemeği \(d)") }
            if let m = int("dinnerMinutes") { parts.append("yemek \(m) dk") }
            return "Saat tercihleri: " + parts.joined(separator: ", ")
        case .setNotifications:
            var parts = [onOff("on", "bildirimler"), onOff("motivation", "motivasyon sözü"), onOff("nightQuiz", "gece soruları"),
                         onOff("eveningDetails", "akşam rakamları")].compactMap { $0 }
            if let n = int("limit") { parts.append(n < 0 ? "günde sınırsız" : "günde en fazla \(n)") }
            if let s = string("quietStart") { parts.append("sessiz saat başlangıcı \(s)") }
            if let e = string("quietEnd") { parts.append("sessiz saat bitişi \(e)") }
            return "Bildirimler: " + parts.joined(separator: ", ")
        case .setLifeCard:
            let names = ["takvim": "Takvim", "spor": "Spor", "bateri": "Bateri", "beslenme": "Beslenme", "su": "Su",
                         "kilovebel": "Kilo ve bel", "hatirlaticilar": "Hatırlatıcılar", "protein": "Protein hedefi",
                         "kilografigi": "Kilo grafiği"]
            let sizes = ["kucuk": "küçük", "orta": "orta", "buyuk": "büyük"]
            var parts: [String] = []
            if let v = bool("visible") { parts.append(v ? "göster" : "gizle") }
            if let s = string("size") { parts.append(sizes[s] ?? s) }
            if let p = int("position") { parts.append("\(p). sıra") }
            return "Yaşam kartı \(names[string("card") ?? ""] ?? ""): " + parts.joined(separator: ", ")
        case .deleteChat:
            return "Sohbeti sil (geri alınamaz): \(t)"
        default:
            return kind.rawValue
        }
    }
}
