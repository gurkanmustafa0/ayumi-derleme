import Foundation






public enum StudyQuote {
    public enum Verdict: Equatable, Sendable {
        case accepted

        case notSaid

        case unreadable

        case differs(quoted: Int)

        case otherActivity

        case declined
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr"))
            .replacingOccurrences(of: "ı", with: "i")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }





    static func digits(_ text: String) -> String {
        let ones = ["bir": 1, "iki": 2, "uc": 3, "dort": 4, "bes": 5, "alti": 6, "yedi": 7, "sekiz": 8, "dokuz": 9]
        let tens = ["on": 10, "yirmi": 20, "otuz": 30, "kirk": 40, "elli": 50, "altmis": 60, "yetmis": 70, "seksen": 80, "doksan": 90]
        let word = "(?:" + (Array(ones.keys) + Array(tens.keys) + ["yuz"]).sorted { ($0.count, $0) > ($1.count, $1) }.joined(separator: "|") + ")"
        let unit = #"(?:bucuk\h+)?(?:saat|sa\b|dakika|dk\b|dak\b)"#
        guard let regex = try? NSRegularExpression(pattern: #"\b"# + word + #"(?:\h+"# + word + #")*(?=\h+"# + unit + ")") else { return text }
        var out = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: text), let here = Range(match.range, in: out) else { continue }
            var numbers: [Int] = [], open = 0
            for w in text[range].split(whereSeparator: \.isWhitespace).map(String.init) {
                if w == "yuz" {
                    if let last = numbers.last, open == 9, last < 10 { numbers[numbers.count - 1] = last * 100 } else { numbers.append(100) }
                    open = 90
                } else if let n = tens[w] {
                    if open == 90, let last = numbers.last { numbers[numbers.count - 1] = last + n } else { numbers.append(n) }
                    open = 10
                } else if let n = ones[w] {
                    if open >= 10, let last = numbers.last { numbers[numbers.count - 1] = last + n } else { numbers.append(n) }
                    open = open >= 10 ? 0 : 9
                }
            }


            if numbers.count > 1, numbers[1] != 2, text[range].hasPrefix("bir ") { numbers.removeFirst() }
            out.replaceSubrange(here, with: numbers.map(String.init).joined(separator: "-"))
        }
        return out
    }




    public static func minutes(in quote: String) -> Int? {
        let tokens = digits(fold(quote)).split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map(String.init)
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
        return Int(exactly: total)
    }

    private static func number(_ t: String) -> Double? {
        let s = t.replacingOccurrences(of: ",", with: ".")
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), s.filter({ $0 == "." }).count <= 1 else { return nil }
        return Double(s)
    }
    private static func isHour(_ t: String) -> Bool { ["saat", "sa", "s", "saatlik", "saati"].contains(t) || t.hasPrefix("saat") }
    private static func isMinute(_ t: String) -> Bool {

        guard t.first?.isLetter == true else { return false }
        return ["dk", "dak"].contains(t.trimmingCharacters(in: .punctuationCharacters)) || t.hasPrefix("dakika")
    }

    private static let studyWords = ["ders", "calis", "tus", "kitap", "soru", "okuma", "okuyaca", "konu", "tekrar"]
    private static let otherWords = ["spor", "antrenman", "gym", "idman", "bateri", "ingilizce", "yemek", "uyku", "uyu", "yuruyus",
                                     "staj", "nobet", "vizit", "hastane", "klinik", "poliklinik", "intorn", "acil", "ameliyat", "servis", "ulasim", "yolculuk", "kosu", "market", "toplanti", "randevu", "disci", "alisveris", "film", "dizi", "oyun", "dinlen", "mola"]


    private enum Kind { case study, other }
    private static func kind(of token: String) -> Kind? {
        if studyWords.contains(where: { token.hasPrefix($0) }) { return .study }
        if otherWords.contains(where: { token.hasPrefix($0) }) { return .other }
        return nil
    }



    private static func durationRange(_ quote: String, in text: String, from offset: String.Index? = nil) -> Range<String.Index>? {
        var start = offset ?? text.startIndex
        let unit = quote.split(whereSeparator: { $0.isWhitespace }).last.map(String.init) ?? ""
        while start < text.endIndex, let range = text.range(of: quote, range: start..<text.endIndex) {
            start = range.upperBound
            let before = text[..<range.lowerBound]


            if quote.first?.isLetter == true, let prior = before.last, prior.isLetter || prior.isNumber { continue }
            if quote.last?.isNumber == true, text[range.upperBound...].first?.isNumber == true { continue }
            if quote.last?.isLetter == true, let next = text[range.upperBound...].first {
                if next.isNumber || (next.isLetter && unit != "saat" && unit != "dakika") { continue }
            }
            if let first = quote.first, first.isNumber || first == "." || first == "," {
                if let last = before.last, last.isNumber || last == "-" || last == "−" { continue }
                if let last = before.last, ",.:".contains(last) {
                    let prior = before.dropLast().last


                    if prior?.isNumber == true || (last != ":" && prior?.isLetter != true) { continue }
                }
            }


            if unit == "saat" || unit == "dakika" {
                let suffix = text[range.upperBound...].prefix(while: { $0.isLetter })
                if suffix == "lik" { return range.lowerBound..<suffix.endIndex }
            }
            return range
        }
        return nil
    }




    static func rejectsStudyLoad(_ message: String?) -> Bool {
        rejectedStudyMinutes(message) != nil
    }

    static func rejectedStudyMinutes(_ message: String?) -> Int? {
        guard let message else { return nil }
        let clean = message.replacingOccurrences(of: #"(?<=[\p{L}\p{N}])['’](?=\p{L})"#, with: " ", options: .regularExpression)
        guard !clean.contains(where: { "?\"“”‘’'«»\u{60}".contains($0) }) else { return nil }

        var text = fold(clean)
        text = digits(text)
        let duration = #"[0-9]{1,3}(?:[.,][0-9]{1,2})?\h+(?:(?:bucuk\h+)?(?:saat(?:lik)?|sa)(?:\h+[0-9]{1,2}\h+(?:dakika(?:lik)?|dk|dak))?|dakika(?:lik)?|dk|dak)\b"#
        let opening = #"^(?:(?:ama|kral|bugun|yarin|ben|bence|ders|tus(?:\h+a)?|icin)[,\h]+){0,5}"#
        let named = #"(?<![\p{L}\p{N}:.,])"# + duration + #"(?=\h+(?:ders|tus|calisamam|calisabilecek|calisacak)\b)"#
        let preceding = #"\b(?:ders|tus)\h+"# + duration
        guard let regex = try? NSRegularExpression(pattern: opening + duration + "|" + named + "|" + preceding) else { return nil }


        for match in regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) {
            guard let found = Range(match.range, in: text),
                  let number = text[found].firstIndex(where: \.isNumber) else { continue }
            let quote = String(text[number..<found.upperBound])
            guard let amount = minutes(in: quote), amount > 0 else { continue }
            let local = String(text[number...].prefix(180))
            if verdict(quote: quote, minutes: amount, ownerText: local) == .declined { return amount }
        }
        return nil
    }

    public static func verdict(quote: String?, minutes claimed: Int, ownerText: String?) -> Verdict {

        let q = digits(fold(quote ?? ""))
        guard !q.isEmpty, q.contains(where: \.isNumber), let text = ownerText.map({ digits(fold($0)) }),
              let range = durationRange(q, in: text) else { return .notSaid }
        guard let quoted = minutes(in: q) else { return .unreadable }
        guard quoted == claimed else { return .differs(quoted: quoted) }
        let first = classify(q, in: text, at: range, minutes: claimed)
        guard first == .otherActivity else { return first }


        var cursor = range.upperBound
        while let later = durationRange(q, in: text, from: cursor) {
            cursor = later.upperBound
            let following = text[cursor...].drop(while: { $0.isWhitespace && !$0.isNewline }).prefix(while: \.isLetter)
            let prior = text[..<later.lowerBound].reversed().drop(while: { $0.isWhitespace && !$0.isNewline })
                .prefix(while: \.isLetter).reversed()
            let subjects = ["ders", "tus"]
            guard subjects.contains(String(following)) || subjects.contains(String(prior)) else { continue }
            let result = classify(q, in: text, at: later, minutes: claimed)
            if result == .accepted || result == .declined { return result }
        }
        return first
    }

    private static func classify(_ q: String, in text: String, at range: Range<String.Index>, minutes claimed: Int) -> Verdict {


        func words(_ s: Substring) -> [String] {
            s.split(whereSeparator: { " \n\t".contains($0) }).map { String($0).trimmingCharacters(in: .punctuationCharacters) }
        }

        if words(q[...]).contains(where: { kind(of: $0) == .other }) { return .otherActivity }
        let stops: Set<Character> = [",", ";", ".", "!", "?", "\n"]
        func head(_ s: Substring) -> Substring { s.firstIndex(where: { stops.contains($0) }).map { s[..<$0] } ?? s }
        func tail(_ s: Substring) -> Substring { s.lastIndex(where: { stops.contains($0) }).map { s[s.index(after: $0)...] } ?? s }




        let suffix = text[range.upperBound...]
        let unit = q.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
        let inside = unit == "dk." || unit == "dak."
        let outside = (unit == "dk" || unit == "dak") && suffix.first == "."
        if inside || outside {
            let following = outside ? suffix.dropFirst() : suffix
            let nextWords = words(head(following))
            if let next = nextWords.first, kind(of: next) == .other {

                let previous = words(tail(text[..<range.lowerBound])).suffix(2).reversed()
                let studyBefore = previous.compactMap { kind(of: $0) }.first == .study
                    || words(q[...]).contains { kind(of: $0) == .study }


                let segment = following.prefix(while: { !$0.isNewline })
                let local = String(segment.prefix(96))
                let stop = local.range(of: #"(?<![0-9])[,.]|[,.](?![0-9])|[;!?]"#, options: .regularExpression)
                let phrase = local[..<(stop?.lowerBound ?? local.endIndex)]
                let separateDuration = minutes(in: phrase.split(whereSeparator: \.isWhitespace)
                    .dropFirst().prefix(3).joined(separator: " ")) != nil
                if !studyBefore || !separateDuration { return .otherActivity }
            }
        }
        let endsClause = q.last.map { stops.contains($0) } ?? false
        let startsClause = q.first.map { stops.contains($0) } == true && q.dropFirst().first?.isWhitespace == true
        let after = words(head(text[range.upperBound...])).prefix(endsClause ? 0 : 2)
        let before = words(tail(text[..<range.lowerBound])).suffix(startsClause ? 0 : 2).reversed()


        let preceding = Array(before)
        let following = Array(after)
        let quoteWords = words(q[...])


        let reported = ["calistim", "okudum", "cozdum", "doldurdum", "bitirdim", "tamamladim",
                        "yaptim", "izledim", "calismadim", "calisamadim", "yapmadim", "yapamadim",
                        "oturdum", "oturmadim", "oturamadim", "okuyamadim", "bitiremedim", "calistik",
                        "oturduk", "okuduk", "bitirdik"]
        let context = words(head(suffix)).prefix(endsClause ? 0 : 6).prefix { token in
            !["ama", "sonra", "bugun", "yarin", "dun"].contains(token)
                && token.first?.isNumber != true
        }
        if quoteWords.contains(where: { reported.contains($0) })
            || context.contains(where: { reported.contains($0) }) { return .otherActivity }
        let clause = words(tail(text[..<range.lowerBound])) + quoteWords
        let lastDay = clause.last { ["dun", "bugun", "yarin"].contains($0) }
        if lastDay == "dun" { return .otherActivity }
        let nearby = Array(clause.suffix(7)) + Array(context)
        if (quoteWords + Array(context)).contains(where: {
            $0.hasPrefix("saattir") || $0.hasPrefix("dakikadir")
                || $0.range(of: #"(?:mistim|mustum|misim|musum|iyordum|uyordum)$"#, options: .regularExpression) != nil
        }) || (suffix.hasPrefix("tir ") && q.hasSuffix("saat")) { return .otherActivity }
        if !nearby.contains("tus"), clause.suffix(6).contains(where: { $0.hasPrefix("sinav") }) {
            return .otherActivity
        }
        if preceding.contains(where: { ["staj", "staji", "nobet", "vizit"].contains($0) }),
           !quoteWords.contains("tus"), !following.contains("tus"), !preceding.contains("tus") {
            return .otherActivity
        }




        let tokens = q.split(whereSeparator: \.isWhitespace).map(String.init)
        let hours = ["saat", "sa", "s"]
        var extended: String?
        if let unit = tokens.last, hours.contains(unit) {
            let line = text[range.upperBound...].prefix(while: { !$0.isNewline })
            let right = line.split(maxSplits: 2, whereSeparator: \.isWhitespace)
            if right.count >= 2, number(String(right[0])) != nil {
                let minute = String(right[1].prefix(while: \.isLetter))
                if isMinute(minute) { extended = q + " " + String(right[0]) + " " + minute }
            }
        } else if tokens.count >= 2, hours.contains(tokens[tokens.count - 2]),
                  number(tokens[tokens.count - 1]) != nil, let suffix = after.first, isMinute(suffix) {
            extended = q + " " + suffix
        }

        let offset = tokens.count >= 3 && hours.contains(tokens[0]) ? 1 : 0
        if tokens.count >= offset + 2, number(tokens[offset]) != nil, isMinute(tokens[offset + 1]) {
            let minutesOnly = tokens.dropFirst(offset).joined(separator: " ")
            let start = offset == 0 ? range.lowerBound : text.index(range.lowerBound, offsetBy: tokens[0].count)
            let prior = text[..<start]
            let line = prior.lastIndex(where: \.isNewline).map { prior[prior.index(after: $0)...] } ?? prior
            let left = line.split(whereSeparator: \.isWhitespace).suffix(3).map(String.init)
            if left.count >= 2, let unit = left.last, hours.contains(unit) {
                let n = left[left.count - 2]
                if number(n) != nil || n == "yarim" {
                    extended = n + " " + unit + " " + minutesOnly
                } else if n == "bucuk", left.count == 3, number(left[0]) != nil {
                    extended = left.joined(separator: " ") + " " + minutesOnly
                }
            }
        }
        if let extended {
            guard let full = minutes(in: extended) else { return .unreadable }
            if full != claimed { return .differs(quoted: full) }
        }


        let local = String(text[range.lowerBound...].prefix(180))
        let refusal = #"\b(?:saat(?:lik)?|sa|dakika(?:lik)?|dk|dak)\.?(?:\h+(?:bir|ders|tus(?:['’\h]a)?|calisma|calismak|icin|kadar|bugun|bana|ayiracak|calisacak|calisabilecek|yapabilecek|ayirabilecek|yetecek|cok|biraz)){0,5}\h+(?:(?:bana\h+)?cok(?=[.!?,\h]*$)|canim\h+istemiyor|degil|istemiyorum|yapamam|calisamam|ayiramam|olmaz|kaldiramam|calisamayacagim|yapamayacagim|ayiramayacagim|(?:agir|fazla)(?!\h+degil\b)|(?:enerjim|halim|vaktim|gucum)\h+(?:yok|yetmez|kalmadi))\b"#
        if let rejection = local.range(of: refusal, options: .regularExpression),
           local.distance(from: local.startIndex, to: rejection.lowerBound) < text.distance(from: range.lowerBound, to: range.upperBound) {
            return .declined
        }
        for token in after { if let k = kind(of: token) { return k == .study ? .accepted : .otherActivity } }
        for token in before { if let k = kind(of: token) { return k == .study ? .accepted : .otherActivity } }
        return .accepted     // "bugün 4 saat": nothing else named next to it
    }


    public static func note(_ verdict: Verdict, claimed: Int, quote: String?) -> String? {
        let said = TodayText.duration(claimed)
        switch verdict {
        case .accepted: return nil
        case .declined: return "\(said) sana uymadığı için bu süreyi hedef olarak almadım. Ne kadar çalışalım?"
        case .notSaid: return "Koç \(said) ders önerdi ama bunu senin söylediğini bulamadım; kullanmadım."
        case .unreadable: return "Koç \(said) ders önerdi; \"\(quote ?? "")\" ifadesindeki süreyi okuyamadım (sayıyla yaz: \"4 saat\"); kullanmadım."
        case .differs(let quoted): return "Koç \(said) ders yazdı ama \"\(quote ?? "")\" \(TodayText.duration(quoted)) diyor; tutmadı, kullanmadım."
        case .otherActivity: return "Koç \(said) ders yazdı ama \"\(quote ?? "")\" ders için mi başka iş için mi belli değil; kullanmadım."
        }
    }
}
