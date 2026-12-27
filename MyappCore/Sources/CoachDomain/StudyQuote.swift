import Foundation






public enum StudyQuote {
    public enum Verdict: Equatable, Sendable {
        case accepted

        case notSaid

        case unreadable

        case differs(quoted: Int)

        case otherActivity
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr"))
            .replacingOccurrences(of: "ı", with: "i")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }




    public static func minutes(in quote: String) -> Int? {
        let tokens = fold(quote).split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map(String.init)
        var total = 0.0
        var found = false
        var i = 0
        while i < tokens.count {
            let t = tokens[i]
            if t == "yarim", i + 1 < tokens.count, isHour(tokens[i + 1]) { total += 30; found = true; i += 2; continue }
            if let n = number(t), i + 1 < tokens.count {
                let unit = tokens[i + 1]
                if unit == "bucuk", i + 2 < tokens.count, isHour(tokens[i + 2]) {
                    total += (n + 0.5) * 60; found = true; i += 3; continue
                }
                if isHour(unit) { total += n * 60; found = true; i += 2; continue }
                if isMinute(unit) { total += n; found = true; i += 2; continue }
            }
            i += 1
        }
        guard found, total >= 0, total == total.rounded() else { return nil }
        return Int(total)
    }

    private static func number(_ t: String) -> Double? {
        let s = t.replacingOccurrences(of: ",", with: ".")
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), s.filter({ $0 == "." }).count <= 1 else { return nil }
        return Double(s)
    }
    private static func isHour(_ t: String) -> Bool { ["saat", "sa", "s", "saatlik", "saati"].contains(t) || t.hasPrefix("saat") }
    private static func isMinute(_ t: String) -> Bool { ["dk", "dak", "dakika", "dakikalik"].contains(t) || t.hasPrefix("dakika") }

    private static let studyWords = ["ders", "calis", "tus", "kitap", "soru", "okuma", "okuyaca", "konu", "tekrar"]
    private static let otherWords = ["spor", "antrenman", "gym", "idman", "bateri", "ingilizce", "yemek", "uyku", "uyu", "yuruyus",
                                     "kosu", "market", "toplanti", "randevu", "disci", "alisveris", "film", "dizi", "oyun", "dinlen", "mola"]


    private enum Kind { case study, other }
    private static func kind(of token: String) -> Kind? {
        if studyWords.contains(where: { token.hasPrefix($0) }) { return .study }
        if otherWords.contains(where: { token.hasPrefix($0) }) { return .other }
        return nil
    }

    public static func verdict(quote: String?, minutes claimed: Int, ownerText: String?) -> Verdict {
        let q = fold(quote ?? "")
        guard !q.isEmpty, q.contains(where: \.isNumber), let text = ownerText.map(fold), let range = text.range(of: q) else { return .notSaid }
        guard let quoted = minutes(in: q) else { return .unreadable }
        guard quoted == claimed else { return .differs(quoted: quoted) }


        func words(_ s: Substring) -> [String] {
            s.split(whereSeparator: { " \n\t".contains($0) }).map { String($0).trimmingCharacters(in: .punctuationCharacters) }
        }
        let stops: Set<Character> = [",", ";", ".", "!", "?", "\n"]
        func head(_ s: Substring) -> Substring { s.firstIndex(where: { stops.contains($0) }).map { s[..<$0] } ?? s }
        func tail(_ s: Substring) -> Substring { s.lastIndex(where: { stops.contains($0) }).map { s[s.index(after: $0)...] } ?? s }
        let after = words(head(text[range.upperBound...])).prefix(2)
        let before = words(tail(text[..<range.lowerBound])).suffix(2).reversed()
        for token in after { if let k = kind(of: token) { return k == .study ? .accepted : .otherActivity } }
        for token in before { if let k = kind(of: token) { return k == .study ? .accepted : .otherActivity } }
        return .accepted     // "bugün 4 saat": nothing else named next to it
    }


    public static func note(_ verdict: Verdict, claimed: Int, quote: String?) -> String? {
        let said = TodayText.duration(claimed)
        switch verdict {
        case .accepted: return nil
        case .notSaid: return "Koç \(said) ders önerdi ama bunu senin söylediğini bulamadım; kullanmadım."
        case .unreadable: return "Koç \(said) ders önerdi; \"\(quote ?? "")\" ifadesindeki süreyi okuyamadım (sayıyla yaz: \"4 saat\"); kullanmadım."
        case .differs(let quoted): return "Koç \(said) ders yazdı ama \"\(quote ?? "")\" \(TodayText.duration(quoted)) diyor; tutmadı, kullanmadım."
        case .otherActivity: return "Koç \(said) ders yazdı ama \"\(quote ?? "")\" ders için mi başka iş için mi belli değil; kullanmadım."
        }
    }
}
