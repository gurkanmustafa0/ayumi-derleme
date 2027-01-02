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

    private static func lookClock(_ m: Int) -> String { String(format: "%02d:%02d", (m / 60) % 24, m % 60) }

    private static func lookExercise(_ e: ExerciseRecord) -> String {
        e.name + ": " + (e.sets.isEmpty ? "set girilmedi"
            : e.sets.map { "\($0.reps) tekrar" + ($0.kg.map { " \(lookNumber($0)) kg" } ?? "") }.joined(separator: ", "))
    }



    public func lookDayLines(on day: LocalDay) -> [String] {
        var out: [String] = []
        for e in events(inPlanningDay: day) {
            out.append("Etkinlik " + (e.minute.map { Self.lookClock($0) + (e.isNextDate ? " (gece yarısından sonra)" : "") } ?? "(bütün gün)") + " \(e.title)"
                       + (e.event.durationMinutes.map { ", \($0) dk" } ?? ""))
        }
        if let w = workout(on: day) { out.append("Antrenman kaydı: " + (w.exercises.isEmpty ? "yapıldı, hareket girilmedi" : w.exercises.map(Self.lookExercise).joined(separator: "; "))) }
        if let s = sleep(on: day) { out.append("Uyku: \(Self.lookClock(s.bed))–\(Self.lookClock(s.wake)) (\(s.minutes) dk), bu sabah biten gece") }
        if water(on: day) > 0 { out.append("Su: \(water(on: day)) ml") }
        for p in practices where p.day == day.description && (p.done || p.minutes > 0) {
            out.append("\(p.activity.lookName): " + (p.minutes > 0 ? "\(p.minutes) dk" : "yapıldı, süresi girilmedi"))
        }
        return out
    }



    public func lookWorkouts(days limit: Int = 30, each: Int = 12) -> [(title: String, lines: [String])] {
        let all = workouts.sorted { ($0.day, $0.id.uuidString) > ($1.day, $1.id.uuidString) }
        guard !all.isEmpty else { return [] }
        var recent = all.prefix(limit).map { w in
            "\(w.day): " + (w.exercises.isEmpty ? "yapıldı, hareket girilmedi" : w.exercises.map(\.name).joined(separator: ", "))
        }
        if all.count > limit { recent.append("Daha eski \(all.count - limit) antrenman var.") }
        var order: [String] = [], lines: [String: [String]] = [:]
        for w in all {
            for e in w.exercises {
                if lines[e.name] == nil { order.append(e.name) }
                lines[e.name, default: []].append("\(w.day) · " + Self.lookExercise(e))
            }
        }
        return [("Antrenman günleri", recent)] + order.map { name in
            let l = lines[name] ?? []
            return (name, Array(l.prefix(each)) + (l.count > each ? ["Daha eski \(l.count - each) kayıt var."] : []))
        }
    }



    public func lookEvents(today: LocalDay, past limit: Int = 30) -> [(title: String, lines: [String])] {
        func lines(_ e: EventRecord, _ when: String) -> (title: String, lines: [String]) {
            var out = [when + (e.minute.map { " " + Self.lookClock($0) } ?? " (bütün gün)")]
            if let d = e.durationMinutes { out.append("Süre \(d) dk" + ((e.travelMinutes ?? 0) > 0 ? ", tek yön yol \(e.travelMinutes ?? 0) dk" : "")) }
            else if e.minute != nil { out.append("Bitişi girilmedi") }
            if let n = e.repeatEvery, let unit = e.repeatUnit.flatMap(RepeatUnit.init(rawValue:)) {
                out.append("Yinelenir: " + unit.lookEvery(n) + (e.repeatUntil.map { ", son \($0)" } ?? ", bitişi yok"))
            }
            switch e.reminder {
            case .none: out.append("Hatırlatma yok")
            case .hourBefore: out.append("Hatırlatma: bir saat önce")
            case .eveningBefore: out.append("Hatırlatma: bir gün önce akşam")
            case .morning: out.append("Hatırlatma: o sabah")
            case .weekBefore: out.append("Hatırlatma: bir hafta önce")
            case .custom: out.append("Hatırlatma: " + (e.remindAt ?? "").replacingOccurrences(of: "T", with: " "))
            }
            return (e.title, out)
        }
        let coming = upcomingEvents(from: today).map { lines($0, "Sıradaki günü \($0.day)") }
        let over = events.filter { $0.nextOccurrence(from: today) == nil }.sorted { ($0.day, $0.id.uuidString) > ($1.day, $1.id.uuidString) }
        return coming + over.prefix(limit).map { lines($0, "Geçmiş: \($0.day)") }
            + (over.count > limit ? [("Not", ["Daha eski \(over.count - limit) etkinlik gösterilmedi."])] : [])
    }


    public func lookReminders(today: LocalDay, done limit: Int = 15) -> [(title: String, lines: [String])] {
        func lines(_ r: ReminderRecord) -> (title: String, lines: [String]) {
            var out: [String] = []
            if let d = r.completedDay { out.append("Yapıldı: \(d)") }
            else if let due = r.dueDay { out.append((r.fromDay.map { "\($0) – " } ?? "") + due + (r.dueTime.map { " " + $0 } ?? "") + (due < today.description ? " (günü geçti, açık)" : "")) }
            else { out.append("Son günü yok, bekliyor" + (r.fromDay.map { ", en erken \($0)" } ?? "")) }
            if let p = r.plannedDay, r.completedDay == nil { out.append("Konduğu gün \(p)" + (r.plannedStart.map { " " + $0 } ?? "")) }
            if let n = r.repeatEvery, let unit = r.repeatUnit { out.append("Yinelenir: " + unit.lookEvery(n) + (r.endDay.map { ", son \($0)" } ?? "")) }
            else if let m = r.repeatMonths { out.append("Yinelenir: " + RepeatUnit.month.lookEvery(m)) }
            if let m = r.minutes { out.append("Süre \(m) dk") }
            if let a = r.amount { out.append("Tutar \(Self.lookNumber(a)) TL") }
            if let p = r.place { out.append("Yer: " + p) }
            if let n = r.note { out.append("Not: " + n) }
            return (r.title, out)
        }
        let open = reminders.filter { $0.completedDay == nil }.sorted { ($0.dueDay ?? "9999", $0.title, $0.id.uuidString) < ($1.dueDay ?? "9999", $1.title, $1.id.uuidString) }
        let over = reminders.filter { $0.completedDay != nil }.sorted { ($0.completedDay ?? "", $0.id.uuidString) > ($1.completedDay ?? "", $1.id.uuidString) }
        return open.map(lines) + over.prefix(limit).map(lines)
            + (over.count > limit ? [("Diğer", ["Daha önce yapılmış \(over.count - limit) hatırlatıcı gösterilmedi."])] : [])
    }
}

extension LifePilotState.RepeatUnit {
    func lookEvery(_ n: Int) -> String {
        let name = switch self { case .day: "gün"; case .week: "hafta"; case .month: "ay"; case .year: "yıl" }
        return n == 1 ? "her \(name)" : "\(n) \(name)da bir".replacingOccurrences(of: "günda", with: "günde")
    }
}

extension LifePilotState.Activity {
    var lookName: String { switch self { case .drums: "Bateri"; case .english: "İngilizce" } }
}
