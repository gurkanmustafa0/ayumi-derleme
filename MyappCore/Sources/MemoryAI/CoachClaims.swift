import Foundation






public enum CoachClaims {

    private static let record = try! NSRegularExpression(pattern:
        #"(^| )(kaydettim|kaydettik|kaydedildi|kayda gecti|kayda gecirdim|isaretledim|isaretlendi|not ettim|not aldim|not edildi|sildim|silindi|tamamladim|guncelledim|guncellendi|hallettim|uyguladim|uygulandi|onayladim|hafizaya aldim|hatirlayacagim)( |$)"#)

    private static let plan = try! NSRegularExpression(pattern:
        #"(^| )(cikardim|cikarildi|kaldirdim|kaldirildi|ekledim|eklendi|tasidim|tasindi|aldim|cektim|kaydirdim|kaydirildi|erteledim|ertelendi|iptal ettim|iptal edildi|degistirdim|degistirildi|duzelttim|duzeltildi|koydum|yerlestirdim|boldum|kisalttim|uzattim|azalttim|dusurdum|ayarladim|sabitledim)( |$)"#)

    private static let stems = ["kayd", "isaret", "not e", "not a", "sildi", "silin", "tamamla", "guncel", "hallet", "uygula", "onayla",
                                "hafiza", "hatirla", "cikar", "kaldir", "ekle", "tasi", "aldi", "cekti", "kaydir", "ertele", "iptal",
                                "degistir", "duzelt", "koydu", "yerlestir", "boldu", "kisalt", "uzatt", "azalt", "dusur", "ayarla", "sabitle"]

    public static func claims(_ sentence: String, strict: Bool) -> Bool {
        let t = CoachStance.folded(sentence)
        let all = NSRange(t.startIndex..., in: t)
        if record.firstMatch(in: t, range: all) != nil { return true }
        return strict && plan.firstMatch(in: t, range: all) != nil
    }


    static func sentences(_ text: String) -> [String] {
        var out: [String] = [], current = "", ended = false
        for c in text {
            if c.isNewline { current.append(c); out.append(current); current = ""; ended = false; continue }
            if ended, !c.isWhitespace, !".!?…".contains(c) { out.append(current); current = ""; ended = false }
            current.append(c)
            if ".!?…".contains(c) { ended = true } else if !c.isWhitespace { ended = false }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }



    public static func shown(_ reply: String, strict: Bool) -> String {
        let kept = sentences(reply).filter { !claims($0, strict: strict) }
        return kept.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }




    public static func live(_ text: String) -> String {
        var parts = sentences(text)
        guard let last = parts.popLast() else { return "" }
        var out = parts.filter { !claims($0, strict: true) }.joined()
        let closed = last.last.map { $0.isNewline } == true
            || last.trimmingCharacters(in: .whitespaces).last.map { ".!?…".contains($0) } == true
        if closed {
            if !claims(last, strict: true) { out += last }
        } else {
            let t = " " + CoachStance.folded(last)
            if !claims(last, strict: true), !stems.contains(where: { t.contains(" " + $0) }) { out += last }
        }
        return out
    }
}
