import Foundation
import SharedKernel


public enum TaskShaping {

    public static let firstBlockMinutes = 150
    public static let laterBlockMinutes = 120


    public static let shortestBlockMinutes = 45





    public static func blocks(for minutes: Int) -> [Int] {
        guard minutes > firstBlockMinutes else { return [max(minutes, 0)] }
        var parts = [firstBlockMinutes]
        var left = minutes - firstBlockMinutes
        while left > 0 {
            let next = min(left, laterBlockMinutes)
            parts.append(next)
            left -= next
        }
        if let last = parts.last, last < shortestBlockMinutes {
            let need = shortestBlockMinutes - last
            parts[parts.count - 2] -= need
            parts[parts.count - 1] += need
        }
        return parts
    }





    static let lifeWords = ["bateri", "davul", "ingilizce", "english", "spor", "antrenman", "salon", "yemek",
                            "alisveris", "ev isi", "yuruyus", "kosu"]
    static let studyWords = ["tus", "ders", "deneme", "soru", "konu", "tekrar", "calis", "kitap",
                             "anatomi", "fizyoloji", "biyokimya", "mikrobiyoloji", "patoloji", "farmakoloji",
                             "dahiliye", "pediatri", "cerrahi", "kadin dogum", "kucuk staj"]

    public static func module(forTitle title: String) -> OwnerModule {
        let t = words(title).joined(separator: " ")
        if lifeWords.contains(where: { t.contains($0) }) { return .life }
        return studyWords.contains(where: { t.contains($0) }) ? .study : .life
    }



    public static func fold(_ text: String) -> String {
        let lower = text.lowercased(with: Locale(identifier: "tr_TR"))
        var out = String.UnicodeScalarView()
        for scalar in lower.decomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark: continue
            default: out.append(scalar == "ı" ? "i" : scalar)
            }
        }
        return String(out)
    }


    public static func words(_ title: String) -> [String] {
        fold(title).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }


    public static func matchKey(_ title: String) -> String {
        fold(title).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
