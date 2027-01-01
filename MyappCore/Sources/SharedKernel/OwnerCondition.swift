import Foundation



public enum OwnerCondition {

    private static let illness = ["hastayim", "hastalandim", "hasta oldum", "grip oldum", "atesim var", "atesim cikti",
                                  "kusuyorum", "kustum", "migrenim tuttu"]
    private static let complaints = ["basim agriyor", "kendimi iyi hissetmiyorum",
                                     "nefes alamiyorum", "gogsum agriyor", "panik atak geciriyorum", "depresyondayim",
                                     "tukendim", "cok kotuyum", "dayanamiyorum", "agliyorum", "bayildim ve dustum"]

    public static func reportsIllness(_ text: String) -> Bool { says(illness + complaints, in: text) }


    public static func namesIllness(_ text: String) -> Bool { says(illness, in: text) }

    private static func says(_ phrases: [String], in text: String) -> Bool {
        let clean = text.replacingOccurrences(of: #"(?<=[\p{L}\p{N}])['’](?=\p{L})"#, with: " ", options: .regularExpression)
        guard !clean.contains(where: { "\"“”‘’'«»".contains($0) }) else { return false }
        let folded = clean.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr"))
            .replacingOccurrences(of: "ı", with: "i")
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
