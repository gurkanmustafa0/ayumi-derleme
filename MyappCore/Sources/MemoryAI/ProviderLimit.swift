import Foundation





public enum ProviderLimit {
    static let spent = "usage_limit", empty = "credit_balance"



    static func kind(_ kind: String, message: String) -> String {
        let m = message.lowercased()
        if m.contains("credit balance is too low") { return empty }
        guard m.contains("reached your specified"), m.contains("usage limits") else { return kind }
        guard let r = m.range(of: #"\d{4}-\d{2}-\d{2} at \d{2}:\d{2} utc"#, options: .regularExpression) else { return spent }
        return spent + " " + m[r].replacingOccurrences(of: " at ", with: "T").replacingOccurrences(of: " utc", with: ":00Z").uppercased()
    }


    public static func notice(_ kind: String, timeZone: TimeZone = .current) -> String? {
        if kind == empty { return "Claude hesabındaki bakiye bitmiş; istek kabul edilmedi, ücret yok. console.anthropic.com'dan bakiye ekleyince Koç yeniden çalışır." }
        guard kind.hasPrefix(spent) else { return nil }
        let start = "Claude hesabının harcama sınırına ulaşıldı; istek kabul edilmedi, ücret yok. "
        guard let at = ISO8601DateFormatter().date(from: String(kind.dropFirst(spent.count + 1))) else {
            return start + "Sınırı console.anthropic.com'da görebilirsin."
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR"); f.timeZone = timeZone; f.dateFormat = "d MMMM HH:mm"
        return start + "\(f.string(from: at)) itibarıyla yeniden açılır; beklemek istemezsen sınırı console.anthropic.com'da yükseltebilirsin."
    }
}
