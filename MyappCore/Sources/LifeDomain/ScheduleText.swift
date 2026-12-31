import Foundation
import SharedKernel







public enum ScheduleText {
    static let months = ["ocak", "subat", "mart", "nisan", "mayis", "haziran", "temmuz", "agustos", "eylul", "ekim", "kasim", "aralik"]
    static let weekdays = ["pazartesi", "sali", "carsamba", "persembe", "cuma", "cumartesi", "pazar"]

    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "tr_TR")).lowercased()
            .replacingOccurrences(of: "ı", with: "i")
    }


    static func time(_ token: Substring) -> Int? {
        let parts = token.split(omittingEmptySubsequences: false, whereSeparator: { $0 == ":" || $0 == "." })
        guard parts.count == 2, (1...2).contains(parts[0].count), parts[1].count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 60 + m
    }


    static func kind(_ folded: String) -> ScheduleImport.Kind? {
        let words = Set(folded.split(whereSeparator: { !$0.isLetter }).map(String.init))
        var found: Set<ScheduleImport.Kind> = []
        if !words.isDisjoint(with: ["teorik", "teori", "ders", "seminer"]) { found.insert(.theory) }
        if !words.isDisjoint(with: ["pratik", "uygulama", "uygulamali", "laboratuvar", "lab", "vizit", "poliklinik", "klinik", "nobet"]) { found.insert(.practical) }
        if !words.isDisjoint(with: ["sinav", "sinavi", "vize", "final", "butunleme", "sozlu"]) { found.insert(.exam) }
        return found.count == 1 ? found.first : nil
    }

    struct DateRead { var day: LocalDay?; var weekday: Int?; var rest: [Substring]; var found: Bool }





    static func date(_ tokens: [Substring], today: LocalDay) -> DateRead {
        var t = tokens, weekday: Int?
        func takeWeekday() {
            if let first = t.first, let w = weekdays.firstIndex(of: fold(String(first)).filter(\.isLetter)) { weekday = w + 1; t.removeFirst() }
        }
        takeWeekday()
        guard let first = t.first else { return .init(day: nil, weekday: weekday, rest: tokens, found: false) }
        var d: Int?, m: Int?, y: Int?, used = 0
        let dotted = first.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "." || $0 == "/" })
        if dotted.count == 3, let dd = Int(dotted[0]), let mm = Int(dotted[1]), let yy = Int(dotted[2]), dotted[2].count == 4 {
            (d, m, y, used) = (dd, mm, yy, 1)
        } else if let dd = Int(first), (1...31).contains(dd), t.count >= 2, let mm = months.firstIndex(of: fold(String(t[1])).filter(\.isLetter)) {
            (d, m, used) = (dd, mm + 1, 2)
            if t.count >= 3, t[2].count == 4, let yy = Int(t[2]) { y = yy; used = 3 }
        }
        guard let d, let m else { return .init(day: nil, weekday: nil, rest: tokens, found: false) }
        t.removeFirst(used)
        takeWeekday()
        var day: LocalDay?
        if let y { day = try? LocalDay(year: y, month: m, day: d) } else {

            day = [today.year - 1, today.year, today.year + 1].compactMap { try? LocalDay(year: $0, month: m, day: d) }
                .min { abs($0.days(since: today)) < abs($1.days(since: today)) }
        }
        return .init(day: day, weekday: weekday, rest: t, found: true)
    }



    public static func rows(pages: [String], today: LocalDay) -> [ScheduleImport.Row] {
        var out: [ScheduleImport.Row] = []
        for (index, page) in pages.enumerated() {

            var heading: (day: LocalDay?, weekday: Int?)?
            for raw in page.split(whereSeparator: \.isNewline) {
                let line = raw.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-")
                    .replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "|", with: " ")
                var tokens = line.split(separator: " ").map { Substring($0) }
                guard !tokens.isEmpty, out.count < ScheduleImport.rowLimit else { continue }
                let read = date(tokens, today: today)
                var own: (day: LocalDay?, weekday: Int?)?
                if read.found { own = (read.day, read.weekday); tokens = read.rest }

                guard let first = tokens.first else {
                    if let own { heading = own }
                    continue
                }
                var start: Int?, end: Int?, unclear: String?, used = 0
                let slashed = first.split(separator: "/")
                if slashed.count == 2, time(slashed[0]) != nil, time(slashed[1]) != nil {
                    unclear = "saat \(first) yazılmış"; used = 1
                } else {
                    let span = first.split(separator: "-", omittingEmptySubsequences: false)
                    if span.count == 2, let s = time(span[0]) {
                        start = s; used = 1
                        if let e = time(span[1]) { end = e }
                        else if span[1].isEmpty, tokens.count > 1, let e = time(tokens[1]) { end = e; used = 2 }
                    } else if let s = time(first) {
                        start = s; used = 1
                        if tokens.count > 2, tokens[1] == "-", let e = time(tokens[2]) { end = e; used = 3 }
                        else if tokens.count > 1, tokens[1].hasPrefix("-"), let e = time(tokens[1].dropFirst()) { end = e; used = 2 }
                    }
                }
                guard used > 0 else {

                    if let own, tokens.isEmpty || kind(fold(tokens.joined(separator: " "))) == nil { heading = own }
                    continue
                }
                var words = Array(tokens.dropFirst(used))

                var code: String?
                if let w = words.first, w.contains(where: \.isNumber), w.contains(where: \.isLetter), w.count <= 12,
                   w.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) { code = String(w); words.removeFirst() }
                let name = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " :-·,;()"))
                let at = own ?? heading
                out.append(.init(page: index + 1, day: at?.day, weekday: at?.weekday, start: start, end: end,
                                 title: String(name.prefix(LifePilotState.maximumTextLength)), kind: kind(fold(name)), code: code, unclear: unclear))
            }
        }
        return out
    }
}
