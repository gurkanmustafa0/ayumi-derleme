import Foundation
import SharedKernel



public enum StudyTurkish {
    public static let months: [String] = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos",
                                          "Eylül", "Ekim", "Kasım", "Aralık"]


    public static func date(_ d: LocalDay) -> String {
        String(d.day) + " " + months[d.month - 1] + " " + String(d.year)
    }


    public static func shortDate(_ d: LocalDay, today: LocalDay?) -> String {
        let text = String(d.day) + " " + months[d.month - 1]
        guard let today, today.year != d.year else { return text }
        return text + " " + String(d.year)
    }


    public static func duration(_ minutes: Int) -> String {
        let m = max(0, minutes)
        let h = m / 60, r = m % 60
        if h == 0 { return String(r) + " dakika" }
        return r == 0 ? String(h) + " saat" : String(h) + " saat " + String(r) + " dakika"
    }


    public static func durationAdjective(_ minutes: Int) -> String {
        let m = max(0, minutes)
        return duration(m) + (m % 60 == 0 && m > 0 ? "lik" : "lık")
    }



    public static func ablative(_ n: Int) -> String {
        String(n) + "'" + ablativeSuffix(n)
    }


    public static func ablativeSuffix(_ n: Int) -> String {
        let v = n.magnitude



        let units = ["den", "den", "ten", "ten", "ten", "dan", "den", "den", "dan"]

        let tens = ["dan", "den", "dan", "tan", "den", "tan", "ten", "den", "dan"]
        if v == 0 { return "dan" }
        if v % 10 != 0 { return units[Int(v % 10) - 1] }
        if v % 100 != 0 { return tens[Int((v / 10) % 10) - 1] }
        if v % 1_000 != 0 { return "den" }
        if v % 1_000_000 != 0 { return "den" }
        return "dan"
    }
}
