import Foundation
import SharedKernel





public extension LifePilotState.EventRecord {
    struct Change: Equatable, Sendable {
        public var title: String?
        public var day: LocalDay?

        public var allDay = false
        public var start: Int?
        public var end: Int?
        public var travel: Int?

        public var unit: String?
        public var every: Int?
        public var until: LocalDay?

        public var remind: String?

        public var remindAt: String?
        public init() {}
    }

    struct Refusal: Error, Equatable, Sendable {
        public let text: String
    }

    static let writtenUnits: [String: LifePilotState.EventRepeat] = ["gun": .day, "hafta": .week, "ay": .month, "yil": .year]
    static let writtenReminders: [String: LifePilotState.EventReminder] = [
        "yok": .none, "saat": .hourBefore, "aksam": .eveningBefore, "sabah": .morning, "hafta": .weekBefore, "ozel": .custom]


    func changed(_ change: Change) throws -> LifePilotState.EventRecord {
        var e = self
        if let t = change.title { e.title = t }
        if let d = change.day, d.description != day {
            guard !isRepeating else { throw Refusal(text: "Yinelenen etkinliğin günü buradan değişmez; takvimden değiştir ya da silip yeniden ekle.") }
            e.day = d.description
        }
        if change.allDay {
            guard change.start == nil, change.end == nil, change.travel == nil,
                  e.applyHours(start: nil, end: nil, overnight: false, travel: 0) else { throw Refusal(text: "Etkinlik saatlerini kontrol et.") }
        } else if change.start != nil || change.end != nil || change.travel != nil {
            guard let start = change.start ?? minute else { throw Refusal(text: "Saatsiz etkinlikte bitiş ya da yol için başlangıç saati de gerek.") }
            if let end = change.end {
                guard e.applyHours(start: start, end: end, overnight: false, travel: change.travel ?? travelMinutes ?? 0) else {
                    throw Refusal(text: "Etkinlik saatlerini kontrol et.")
                }
            } else if durationMinutes != nil {

                guard (0..<1440).contains(start), change.travel.map({ (0...360).contains($0) }) ?? true else { throw Refusal(text: "Etkinlik saatlerini kontrol et.") }
                e.minute = start
                if let t = change.travel { e.travelMinutes = t }
            } else {
                guard change.travel == nil, (0..<1440).contains(start) else { throw Refusal(text: "Yol süresi için bitiş saati de gerek.") }
                e.minute = start
            }
        }
        if change.unit == "yok" {
            guard change.every == nil, change.until == nil else { throw Refusal(text: "Yineleme bilgisi çelişiyor.") }
            e.repeatEvery = nil; e.repeatUnit = nil; e.repeatUntil = nil; e.skippedDays = nil
        } else if change.unit != nil || change.every != nil {
            guard let unit = change.unit.flatMap({ Self.writtenUnits[$0] }), let every = change.every,
                  LifePilotState.repeatEveryRange.contains(every) else { throw Refusal(text: "Yineleme anlaşılamadı.") }
            e.repeatEvery = every
            e.repeatUnit = unit.rawValue
        }
        if let until = change.until {
            guard e.isRepeating, until.description >= e.day else { throw Refusal(text: "Bitiş günü yalnız yinelenen etkinlikte, ilk gününden sonra olur.") }
            e.repeatUntil = until.description
        }
        if let word = change.remind {
            guard let wanted = Self.writtenReminders[word], e.reminderChoices.contains(wanted),
                  (wanted == .custom) == (change.remindAt != nil) else {
                throw Refusal(text: "Bu hatırlatma bu etkinliğe uymuyor: bir saat önce için saat, sabah için 09:00'dan sonraki bir saat, özel için gün ve saat gerekir.")
            }
            if let at = change.remindAt {
                guard LifePilotState.reminderMoment(at) != nil else { throw Refusal(text: "Özel hatırlatmanın günü ve saati anlaşılamadı.") }
                e.remindAt = at
            }
            e.reminder = wanted
        } else if change.remindAt != nil {
            throw Refusal(text: "Özel hatırlatmanın günü ve saati anlaşılamadı.")
        } else if !e.reminderChoices.contains(e.reminder) {

            throw Refusal(text: "Yeni saatle eski hatırlatma olmuyor; hatırlatmayı da söyle.")
        }
        do { try LifePilotState.checkEvent(e) } catch { throw Refusal(text: "Etkinlik bu hâliyle kaydedilemiyor; bilgileri kontrol et.") }
        return e
    }
}

public extension LifePilotState {



    static func exercises(_ list: [ExerciseRecord], setting name: String, sets: [SetRecord]?) throws -> [ExerciseRecord] {
        let tr = Locale(identifier: "tr_TR")
        func key(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: tr) }
        var out = list
        let at = out.firstIndex { key($0.name) == key(name) }
        if let sets {
            let one = ExerciseRecord(name: at.map { out[$0].name } ?? name.trimmingCharacters(in: .whitespacesAndNewlines), sets: sets)
            if let at { out[at] = one } else { out.append(one) }
        } else {
            guard let at else { throw LifePilotError.unknownRecord }
            out.remove(at: at)
        }
        try checkExercises(out)
        return out
    }




    func nutritionTargets(setting values: [String: Int], clearing: Set<String>) -> NutritionTargets? {
        var t = nutritionTargets
        for key in Set(values.keys).union(clearing) {
            let v = clearing.contains(key) ? nil : values[key]
            switch key {
            case "kcal": t.kcal = v
            case "protein": t.protein = v
            case "carbs": t.carbs = v
            case "fat": t.fat = v
            default: return nil
            }
        }
        return Self.checkTargets(t) ? t : nil
    }
}

extension LifePilotState {

    public enum MeasureDay: Equatable, Sendable {

        case now

        case earlier(Date)

        case future
    }





    public static func measureDay(written: LocalDay?, now: Date, zone: TimeZone) -> MeasureDay {
        guard let written else { return .now }
        guard let today = try? LocalDay(containing: now, in: zone) else { return .future }
        if written == today { return .now }
        guard written < today, let start = try? written.start(in: zone) else { return .future }
        return .earlier(start)
    }
}

extension LifePilotState.EventRecord {





    public func scopeRefusal(wholeSeries: Bool) -> String? {
        guard isRepeating, !wholeSeries else { return nil }
        return "\"\(title)\" yinelenen bir etkinlik. Sohbetten yalnız bütün günleri birlikte değişir; tek gününü Takvim'de o güne basarak değiştir. Hepsi değişsin istiyorsan öyle söyle. Hiçbir şey yazılmadı."
    }
}
