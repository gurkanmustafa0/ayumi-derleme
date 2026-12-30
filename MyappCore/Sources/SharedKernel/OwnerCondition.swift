import Foundation



public enum OwnerCondition {
    public static func reportsIllness(_ text: String) -> Bool {
        let clean = text.replacingOccurrences(of: #"(?<=[\p{L}\p{N}])['’](?=\p{L})"#, with: " ", options: .regularExpression)
        guard !clean.contains(where: { "\"“”‘’'«»".contains($0) }) else { return false }
        let folded = clean.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr"))
            .replacingOccurrences(of: "ı", with: "i")
        let phrases = ["hastayim", "hastalandim", "hasta oldum", "grip oldum", "atesim var", "atesim cikti",
                       "basim agriyor", "kendimi iyi hissetmiyorum", "kusuyorum", "kustum", "migrenim tuttu",
                       "nefes alamiyorum", "gogsum agriyor", "panik atak geciriyorum", "depresyondayim",
                       "tukendim", "cok kotuyum", "dayanamiyorum", "agliyorum", "bayildim ve dustum"]
        for clause in folded.split(whereSeparator: { ".,!\n;".contains($0) }) {
            let words = clause.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            guard !clause.contains("?"),
                  !words.contains(where: { ["dun", "demedim", "dedim", "dersem", "diyor", "degil", "ornegin", "ornek"].contains($0) }) else { continue }
            let line = " " + words.joined(separator: " ") + " "
            if phrases.contains(where: { line.contains(" " + $0 + " ") }) { return true }
        }
        return false
    }
}
