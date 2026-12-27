import Foundation









public enum DayFeedback {
    public struct Facts: Equatable, Sendable {
        public var workoutsThisWeek: Int
        public var weeklyTarget: Int
        public var workedOutToday: Bool

        public var daysLeftAfterToday: Int
        public var mealsLogged: Int
        public var proteinGrams: Double?
        public var proteinTarget: Int?
        public var kilocalories: Double?
        public var waterMl: Int
        public var waterTarget: Int

        public var sleepMinutes: Int?


        public var sleepWarning: String? = nil


        public var health: HealthToday? = nil

        public init(workoutsThisWeek: Int, weeklyTarget: Int, workedOutToday: Bool, daysLeftAfterToday: Int,
                    mealsLogged: Int = 0, proteinGrams: Double? = nil, proteinTarget: Int? = nil,
                    kilocalories: Double? = nil, waterMl: Int = 0, waterTarget: Int = 0, sleepMinutes: Int? = nil) {
            self.workoutsThisWeek = workoutsThisWeek
            self.weeklyTarget = weeklyTarget
            self.workedOutToday = workedOutToday
            self.daysLeftAfterToday = daysLeftAfterToday
            self.mealsLogged = mealsLogged
            self.proteinGrams = proteinGrams
            self.proteinTarget = proteinTarget
            self.kilocalories = kilocalories
            self.waterMl = waterMl
            self.waterTarget = waterTarget
            self.sleepMinutes = sleepMinutes
        }
    }



    public static func sport(_ f: Facts, todayStillOpen: Bool) -> String {
        let done = f.workoutsThisWeek, target = f.weeklyTarget
        let remaining = max(0, target - done)
        if remaining == 0 { return "Spor \(done)/\(target): haftalık hedef tamam." }
        let available = f.daysLeftAfterToday + (todayStillOpen && !f.workedOutToday ? 1 : 0)
        if available < remaining {
            return "Spor \(done)/\(target) (kayıtlara göre): kalan günler yetmiyor, bu hafta hedef tutmaz görünüyor. "
                + "Kayda geçmemiş bir antrenman varsa ekle."
        }
        if available == remaining {
            let must = todayStillOpen && !f.workedOutToday ? " Bugün gitmezsen hedef tutmaz." : ""
            return "Spor \(done)/\(target): kalan her gün antrenman yaparsan hedef tutar, boşluk yok." + must
        }
        let tight = todayStillOpen && !f.workedOutToday && available == remaining + 1
            ? " Bugün gitmezsen kalan her gün gitmek zorundasın." : ""
        return "Spor \(done)/\(target): \(remaining) antrenman kaldı, \(available) gün var." + tight
    }


    public static func evening(_ f: Facts) -> String {
        var parts: [String] = []



        parts.append(f.workedOutToday ? "Spor bugün ✓ (\(f.workoutsThisWeek)/\(f.weeklyTarget))."
                                      : "Bugün spor kaydı yok (05:00'e kadar eklenebilir). Bugünü saymazsak: "
                                        + sport(f, todayStillOpen: false))
        if f.mealsLogged == 0 {
            parts.append("Yemek kaydı yok; yazmadıysan bugünü değerlendiremem.")
        } else {
            var food = "Yemek:"
            if let p = f.proteinGrams {
                food += " protein \(Int(p.rounded())) g"
                if let t = f.proteinTarget {
                    food += p >= Double(t) ? " (hedef \(t) tamam)"
                                           : " (hedef \(t); kayıtlı yemeklere göre \(Int((Double(t) - p).rounded())) g eksik)"
                }
            }
            if let k = f.kilocalories { food += (f.proteinGrams == nil ? " " : ",") + " \(Int(k.rounded())) kcal" }
            parts.append(food + ".")
        }
        if f.waterTarget > 0 {

            parts.append(f.waterMl > 0 ? "Su \(f.waterMl)/\(f.waterTarget) ml." : "Su kaydı yok.")
        }
        if let s = f.sleepMinutes {
            parts.append("Dün gece \(s / 60) sa \(s % 60) dk uyudun" + (s < 6 * 60 ? " (az)." : "."))
        }
        if let w = f.sleepWarning?.trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty { parts.append(w) }
        if let h = healthLine(f.health) { parts.append(h) }
        return parts.joined(separator: " ")
    }
}
