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


    static func looksLikeDate(_ token: Substring) -> Bool {
        let parts = token.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "." || $0 == "/" || $0 == "-" })
        return parts.count == 3 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
    }

    struct DateRead { var day: LocalDay?; var weekday: Int?; var rest: [Substring]; var found: Bool; var note: String? = nil }








    static func date(_ tokens: [Substring], today: LocalDay) -> DateRead {
        var t = tokens, weekday: Int?
        func takeWeekday() {
            if let first = t.first, let w = weekdays.firstIndex(of: fold(String(first)).filter(\.isLetter)) { weekday = w + 1; t.removeFirst() }
        }
        func names(_ token: Substring) -> [Int] {
            token.split(whereSeparator: { !$0.isLetter }).compactMap { weekdays.firstIndex(of: fold(String($0)).filter(\.isLetter)) }
        }
        takeWeekday()




        if let first = t.first, weekday == nil ? names(first).count > 1 : !names(first).isEmpty {
            let written = (weekday.map { weekdays[$0 - 1] + " " } ?? "") + first
            return .init(day: nil, weekday: nil, rest: Array(t.dropFirst()).filter { names($0).isEmpty && !Self.looksLikeDate($0) }, found: true,
                         note: "birden çok gün yazılmış (\(written))")
        }
        guard let first = t.first else { return .init(day: nil, weekday: weekday, rest: tokens, found: false) }
        var d: Int?, m: Int?, y: Int?, used = 0
        let parts = first.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "." || $0 == "/" || $0 == "-" })
        if parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) {
            if parts[2].count == 4, let dd = Int(parts[0]), let mm = Int(parts[1]), let yy = Int(parts[2]) { (d, m, y, used) = (dd, mm, yy, 1) }
            else if parts[0].count == 4, let yy = Int(parts[0]), let mm = Int(parts[1]), let dd = Int(parts[2]) { (d, m, y, used) = (dd, mm, yy, 1) }
            else {

                return .init(day: nil, weekday: weekday, rest: Array(t.dropFirst()), found: true, note: "tarih \(first) yazılmış")
            }
        } else if let dd = Int(first), (1...31).contains(dd), t.count >= 2, let mm = months.firstIndex(of: fold(String(t[1])).filter(\.isLetter)) {
            (d, m, used) = (dd, mm + 1, 2)
            if t.count >= 3, t[2].count == 4, let yy = Int(t[2]) { y = yy; used = 3 }
        }
        guard let d, let m else { return .init(day: nil, weekday: weekday, rest: t, found: false) }
        let written = t.prefix(used).joined(separator: " ")
        t.removeFirst(used)
        takeWeekday()



        if let next = t.first, !names(next).isEmpty {
            t.removeFirst()
            if weekday == nil || names(next) != [weekday! - 1] {
                return .init(day: nil, weekday: nil, rest: t, found: true, note: "tarihin yanında birden çok gün yazılmış (\(written) \(next))")
            }
        }
        if let y {
            let day = try? LocalDay(year: y, month: m, day: d)
            return .init(day: day, weekday: weekday, rest: t, found: true, note: day == nil ? "tarih \(written) yazılmış" : nil)
        }
        let fits = [today.year - 1, today.year, today.year + 1].compactMap { try? LocalDay(year: $0, month: m, day: d) }
            .filter { $0.isoWeekday == weekday }
        guard fits.count == 1 else { return .init(day: nil, weekday: weekday, rest: t, found: true, note: "yılı yazılmamış (\(written))") }
        return .init(day: fits[0], weekday: weekday, rest: t, found: true)
    }


    public struct PageReport: Equatable, Sendable {
        public let page: Int
        public let hasText: Bool
        public let rows: Int

        public let skipped: Int
    }

    public struct Reading: Equatable, Sendable {
        public let rows: [ScheduleImport.Row]
        public let pages: [PageReport]

        public let cut: Int

        public var notes: [String] {
            var out: [String] = []
            let blank = pages.filter { !$0.hasText }.map { "\($0.page)" }
            if !blank.isEmpty { out.append("Yazısı okunamayan sayfa (taranmış olabilir): \(blank.joined(separator: ", ")). Bu sayfalardaki dersler taslakta YOK.") }
            for p in pages where p.hasText { out.append("\(p.page). sayfa: \(p.rows) satır okundu" + (p.skipped > 0 ? ", \(p.skipped) satır ders satırı sayılmadı" : "")) }
            if cut > 0 { out.append("En çok \(ScheduleImport.rowLimit) satır alınır; sonraki \(cut) satır taslakta YOK.") }
            return out
        }
    }

    public static func rows(pages: [String], today: LocalDay) -> [ScheduleImport.Row] { read(pages: pages, today: today).rows }



    public static func read(pages: [String], today: LocalDay) -> Reading {
        var out: [ScheduleImport.Row] = [], reports: [PageReport] = [], cut = 0
        for (index, page) in pages.enumerated() {

            var heading: (day: LocalDay?, weekday: Int?, note: String?)?
            var taken = 0, skipped = 0
            let lines = page.split(whereSeparator: \.isNewline).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            for raw in lines {
                let line = raw.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-")
                    .replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "|", with: " ")
                var tokens = line.split(separator: " ").map { Substring($0) }
                guard !tokens.isEmpty else { continue }
                let read = date(tokens, today: today)
                var own: (day: LocalDay?, weekday: Int?, note: String?)?
                if read.found { own = (read.day, read.weekday, read.note); tokens = read.rest }

                var start: Int?, end: Int?, unclear: String?, used = 0
                if let first = tokens.first {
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
                }
                guard used > 0 else {




                    if let own { heading = own; if !tokens.isEmpty { skipped += 1 } }
                    else if read.weekday != nil { heading = (nil, read.weekday, "tarih okunamadı (\(line.trimmingCharacters(in: .whitespaces).prefix(40)))") }
                    else { skipped += 1 }
                    continue
                }
                guard out.count < ScheduleImport.rowLimit else { cut += 1; continue }
                var words = Array(tokens.dropFirst(used))

                var code: String?
                if let w = words.first, w.contains(where: \.isNumber), w.contains(where: \.isLetter), w.count <= 12,
                   w.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) { code = String(w); words.removeFirst() }
                let name = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " :-·,;"))
                let at = own ?? heading
                out.append(.init(page: index + 1, day: at?.day, weekday: at?.weekday, start: start, end: end,
                                 title: String(name.prefix(LifePilotState.maximumTextLength)), kind: kind(fold(name)), code: code,
                                 unclear: unclear ?? at?.note))
                taken += 1
            }
            reports.append(.init(page: index + 1, hasText: !lines.isEmpty, rows: taken, skipped: skipped))
        }
        return Reading(rows: out, pages: reports, cut: cut)
    }
}
