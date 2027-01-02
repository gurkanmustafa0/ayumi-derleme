import Foundation
import SharedKernel








extension DayIntent {

    public var isWhole: Bool { whole == true }


    static let startGrace = 10


    public func writtenLines(for day: LocalDay) -> [String] {
        ["Gün \(day.description)"] + fixed.map { "Sabit \($0.start)–\($0.end) \($0.title)" }
            + tasks.map { "\($0.start ?? "saatsiz") \($0.title) · \($0.minutes) dk · \($0.area)" }
            + postpone.map { "Yarına: \($0)" }
    }

    private static let fixOpening = "Bu planı düzeltip yeniden yaz. Uymayan yerler: "
    private static let fixOriginal = "\nİlk isteğim: "



    public static func fixRequest(_ problems: [String], said: String) -> String {
        fixOpening + problems.joined(separator: " ") + fixOriginal + (spoken(said) ?? "")
    }


    static func spoken(_ text: String?) -> String? {
        guard let text, text.hasPrefix(fixOpening), let at = text.range(of: fixOriginal) else { return text }
        return String(text[at.upperBound...])
    }


    private static func clauses(_ text: String) -> [(words: [String], asks: Bool)] {
        var out: [(words: [String], asks: Bool)] = [], line = ""
        func close(_ asks: Bool) {
            for part in (" " + TaskShaping.fold(line) + " ").components(separatedBy: " ama ") {
                let w = TaskShaping.words(part)
                if !w.isEmpty { out.append((w, asks || w.contains { ["mi", "mu"].contains($0) })) }
            }
            line = ""
        }

        let all = Array(text.replacingOccurrences(of: #"(\d)[.,]5(?=\s*sa)"#, with: "$1 buçuk", options: .regularExpression))
        for (i, c) in all.enumerated() {
            if c == ".", i > 0, i + 1 < all.count, all[i - 1].isNumber, all[i + 1].isNumber { line.append(c); continue }
            if ",.;!?\n".contains(c) { close(c == "?") } else { line.append(c) }
        }
        close(false)
        return out
    }

    private static func names(_ what: DayRefusal, in words: [String]) -> Bool {
        func has(_ stems: [String]) -> Bool { words.contains { w in stems.contains { w.hasPrefix($0) } } }
        switch what {
        case .workout: return has(["spor", "antrenman", "idman", "gym", "fitness"])
        case .drums: return has(["bateri", "davul"])
        case .study:
            if words.contains(where: { ["tus", "tusu", "tusa"].contains($0) }) { return true }
            return !has(["bateri", "davul", "ingilizce", "gitar"]) && (has(["ders"]) || has(["calis"]) && !has(["spor", "staj"]))
        }
    }


    private static func saysTomorrow(_ words: [String]) -> Bool? {
        let today = words.contains { $0.hasPrefix("bugun") }, tomorrow = words.contains { $0.hasPrefix("yarin") }
        return today == tomorrow ? nil : tomorrow
    }

    private static func isNo(_ w: String) -> Bool {
        ["yok", "yapma", "istemem", "ekleme", "koyma", "olmasin", "hayir", "degil", "bosver", "kapali"].contains(w)
            || ["cikar", "kaldir", "iptal", "atla"].contains { w.hasPrefix($0) }
            || (w != "tamam" && ["mam", "mem"].contains { w.hasSuffix($0) })
            || ["miyor", "muyor", "mayac", "meyec", "mayal", "meyel", "mayay", "meyey", "micem", "micam"].contains { w.contains($0) }
    }


    private static func forbidsChange(_ words: [String]) -> Bool {
        let stems = ["dokun", "degistir", "degis", "ertele", "ertelen", "otele", "kaydir", "kay", "tasi", "tasin", "cikar", "cikart", "kaldir",
                     "sil", "silin", "boz", "bozul", "oyna", "oynat", "elle", "kisalt", "uzat", "cek", "al", "at", "birak"]
        let unwanted = words.contains { $0.hasPrefix("istem") } || (words.contains("gerek") && words.contains("yok"))
        return (words.contains("iptal") && words.contains { ["etme", "etmeyin", "etmeyelim"].contains($0) }) || words.contains { w in
            stems.contains { stem in
                guard w.hasPrefix(stem) else { return false }
                let rest = String(w.dropFirst(stem.count))
                return ["ma", "me", "mayin", "meyin", "mayalim", "meyelim", "masin", "mesin"].contains(rest)
                    || (unwanted && (rest.hasPrefix("ma") || rest.hasPrefix("me")))
            }
        }
    }

    private static func keeps(_ words: [String]) -> Bool {
        forbidsChange(words) || (words.contains("oldugu") && words.contains("gibi"))
            || words.contains { ["kalsin", "kalabilir", "dursun", "koru", "sabit", "ayni", "aynen", "haric", "disinda", "yerinde", "sorun", "degisiklik"].contains($0) }
    }



    private static let fillers: Set<String> = [
        "ve", "bir", "iki", "dort", "bes", "yarim", "bucuk", "saat", "saatlik", "dakika", "dakikalik", "bugun", "aksam", "sabah", "biraz", "kisa", "hafif",
        "tekrar", "yine", "geri", "lutfen", "programa", "plana", "listeye", "yapmak", "yapmayi", "gitmek", "gitmeyi", "calismak", "calismayi", "calmak", "calmayi",
        "calismasi", "kral", "hadi", "abi", "ben", "bence", "artik", "tamam", "sadece", "bari", "misin", "misiniz", "sen",
    ]

    private static func isPlain(_ w: String) -> Bool { w.count <= 2 || w.allSatisfy(\.isNumber) || fillers.contains(w) }
    private static func isActivity(_ w: String) -> Bool { DayRefusal.allCases.contains { names($0, in: [w]) } }



    private static func says(_ said: (String) -> Bool, of what: DayRefusal, in words: [String]) -> Bool {
        guard names(what, in: words), let i = words.firstIndex(where: { names(what, in: [$0]) }) else { return false }
        return words[i...].contains(where: said) && words[i...].allSatisfy { isPlain($0) || isActivity($0) || $0 == "yarin" || said($0) }
    }






    static func bringsBack(_ what: DayRefusal, _ text: String?, tomorrow: Bool) -> Bool {
        guard let text, !explicitExclusions(text).contains(what) else { return false }
        let whole = saysTomorrow(TaskShaping.words(text))
        let asked: Set<String> = ["ekler", "koyar", "ekleyebilir", "koyabilir"]
        func wish(_ w: String) -> Bool {
            asked.contains(w) || ["olsun", "ekle", "koy", "planla", "sikistir", "istiyorum", "istiyom", "isterim"].contains(w)
                || ["ayim", "eyim", "alim", "elim", "acagim", "ecegim", "acagiz", "ecegiz", "acam", "ecem", "arim", "erim", "icam", "icem", "ucam"].contains { w.hasSuffix($0) }
        }
        return clauses(text).contains { c in
            let w = c.words
            let request = w.contains(where: asked.contains) && w.contains { $0.hasPrefix("misin") }
            return !w.contains(where: isNo) && !forbidsChange(w) && (!c.asks || request) && (request || !w.contains(where: asked.contains))
                && (saysTomorrow(w) ?? whole ?? tomorrow) == tomorrow && says(wish, of: what, in: w)
        }
    }





    private static let rest = "*"
    private static let restWords = ["kalan", "gerisi", "digerleri", "yetismeyen", "sigmayan", "hepsi"]
    private static func parts(_ words: [String], titles: [String]) -> [(titles: Set<String>, words: [String])] {
        groups(words, titles: titles).map { ($0.titles, $0.words) }
    }

    private static func groups(_ words: [String], titles: [String]) -> [(titles: Set<String>, names: [String], words: [String])] {
        var out: [(titles: Set<String>, names: [String], words: [String])] = [], before: [String] = []
        for (i, w) in words.enumerated() {
            let next = i + 1 < words.count ? words[i + 1] : ""
            let time = ["dan", "den", "tan", "ten"].contains { w.hasSuffix($0) } && (next.hasPrefix("sonra") || next.hasPrefix("once"))
            var own = time || isTimeOfDay(words, i) ? [] : Set(titles.filter { speaks(of: $0, in: [w], alone: true) })
            if own.isEmpty, restWords.contains(where: { w.hasPrefix($0) }) { own = [rest] }
            guard !own.isEmpty else {
                if out.isEmpty { before.append(w) } else { out[out.count - 1].words.append(w) }
                continue
            }
            if let last = out.last, last.words.isEmpty, !last.titles.isDisjoint(with: own) {
                out[out.count - 1].titles.formIntersection(own)
                out[out.count - 1].names.append(w)
            } else if let last = out.last, !last.words.isEmpty, last.words.allSatisfy({ ["ve", "ile"].contains($0) }) {
                out[out.count - 1] = (last.titles.union(own), last.names + [w], [])
            } else { out.append((own, [w], [])) }
        }
        if out.count == 1 { out[0].words = before + out[0].words }
        return out
    }

    private static let offStems = ["cikar", "cikart", "kaldir", "sil", "iptal"]
    private static let moveStems = ["cek", "tasi", "kaydir", "ertele", "otele", "degistir", "uzat", "kisalt", "dusur", "indir"]



    private static func isOrder(_ x: String, _ stems: [String], in w: [String]) -> Bool {
        let ends: Set<String> = ["", "alim", "elim", "yalim", "yelim", "ayim", "eyim", "yayim", "yeyim", "sana", "sene", "sin", "in", "iver", "iverelim",
                                 "acagim", "ecegim", "yacagim", "yecegim", "ilsin", "insin", "nsin", "lsin", "ulsun", "unsun", "ip", "up", "yip"]
        let asks: Set<String> = ["ir", "er", "ar", "ur", "r"], infinitives: Set<String> = ["mek", "mak", "meyi", "mayi"]
        return stems.contains { stem in
            guard x.hasPrefix(stem) else { return false }
            let end = String(x.dropFirst(stem.count))
            return ends.contains(end) || (asks.contains(end) && isRequest(w)) || (infinitives.contains(end) && w.contains { ["istiyorum", "istiyom", "isterim"].contains($0) })
        }
    }


    private static func isRequest(_ w: [String]) -> Bool { w.contains { ["misin", "misiniz", "musun", "musunuz"].contains($0) } }



    private static func asksToChange(_ title: String, among titles: [String], from: (start: Int?, minutes: Int),
                                     to: (start: Int?, minutes: Int)?, _ text: String?) -> Bool {
        asksToChange(title, among: titles, from: from, to: to, in: clauses(text ?? ""))
    }

    private static func asksToChange(_ title: String, among titles: [String], from: (start: Int?, minutes: Int),
                                     to: (start: Int?, minutes: Int)?, in said: [(words: [String], asks: Bool)], inBlocks: Bool = false) -> Bool {
        let asked = askedChange(title, among: titles, from: from.start, in: said)
        guard let to else { return asked.removes }
        return !asked.removes && (asked.change?.allows(from: from, to: to, inBlocks: inBlocks) ?? false)
    }


    private static func askedChange(_ title: String, among titles: [String], from: Int?,
                                    in said: [(words: [String], asks: Bool)]) -> (change: AskedChange?, removes: Bool, acts: Bool) {
        let own = TaskShaping.words(title)
        let times: Set<String> = ["yerini", "yerlerini", "saate", "dakikaya", "eski", "saatine", "saatini", "one", "ileri", "ileriye", "erken", "erkene", "gec", "gece", "daha", "sonraya", "aksama", "sabaha", "ogleye", "ogleden", "sonra", "ikindiye"]

        let wishes = said.flatMap { c -> [[String]] in
            guard !c.asks || isRequest(c.words), !keeps(c.words) else { return [] }
            return parts(c.words, titles: titles).filter { $0.titles.contains(title) }.map(\.words)
        }.filter { w in
            w.allSatisfy { x in
                isPlain(x) || times.contains(x) || AskedChange.numberWords.contains(x) || isOrder(x, offStems + moveStems, in: w) || own.contains { x.hasPrefix($0) }
                    || ["yap", "koy", "alalim", "koyalim", "yapalim", "olsun", "edelim", "edilsin", "istiyorum", "istiyom", "isterim"].contains(x)
                    || (isRequest(w) && ["alir", "yapar", "koyar", "eder", "musun", "musunuz"].contains(x))
            }
        }
        func removes(_ w: [String]) -> Bool { w.contains { isOrder($0, offStems, in: w) } }
        if wishes.contains(where: removes) { return (nil, true, true) }

        let verbs: Set<String> = ["al", "yap", "koy", "alalim", "koyalim", "yapalim", "olsun", "edelim", "edilsin", "alir", "yapar", "koyar"]
        let acts = wishes.contains { w in w.contains { verbs.contains($0) || isOrder($0, moveStems, in: w) } }
        return (wishes.isEmpty ? nil : AskedChange(wishes.flatMap { $0 }, from: from), false, acts)
    }



    func unaskedPostponements(among titles: [String], _ text: String?, ahead: Bool, in open: [CoachPilotState.TaskRecord],
                              moves: (String) -> Bool = { _ in true }) -> [String] {



        func key(_ s: String) -> String { TaskShaping.matchKey(s) }
        func names(_ title: String) -> [String] { TaskShaping.words(title).filter { $0.count > 2 } }
        func stem(_ w: String) -> String { w.count > 4 ? String(w.dropLast()) : w }



        func alike(_ a: String, _ b: String) -> Bool {
            if let k = Self.kind(a), Self.kind(b) == k { return true }
            return names(a).contains { x in names(b).contains { $0.hasPrefix(stem(x)) || x.hasPrefix(stem($0)) } }
        }



        let known = Array(Set(open.map(\.title) + titles))
        let said: [(titles: Set<String>, names: [String], sends: Bool)] = text.map { t in
            Self.acknowledges(t) ? [] : Self.clauses(t).flatMap { c in
                var words = c.words
                while let at = Self.leavesRest(words) { words.removeSubrange(at) }
                return Self.groups(words, titles: known).map { ($0.titles, $0.names, !c.asks && Self.sendsToNextDay($0.words, ahead: ahead)) }
            }
        } ?? []









        func asked(_ real: String) -> Bool {
            let mine = said.filter { part in
                guard part.titles.contains(real) else { return false }
                func whole(_ t: String) -> Bool { names(t).allSatisfy { w in part.names.contains { $0.hasPrefix(stem(w)) } } }
                let others = part.titles.filter { $0 != Self.rest && key($0) != key(real) && alike($0, real) }
                return others.isEmpty || (whole(real) && !others.contains { whole($0) && names($0).count >= names(real).count })
            }
            if !mine.isEmpty { return mine.allSatisfy(\.sends) }
            let rest = said.filter { $0.titles == [Self.rest] }
            return !rest.isEmpty && rest.allSatisfy(\.sends) && !said.contains { $0.titles.contains(real) }
        }
        var out: [String] = []
        for entry in postpone where moves(entry) {
            let (stated, code) = WorkCode.split(entry)
            let found = WorkCode.named(entry, in: open)
            let real = found.first?.title ?? stated
            if code != nil, found.contains(where: { key($0.title) != key(stated) }) {
                out.append("\(stated) diye yazılan iş listede \(real); yarına alınmadı.")
            } else if Set(open.filter { key($0.title) == key(real) }.map { LessonChain.key($0.id) }).count > 1 {

                out.append("\"\(real)\" birden fazla; hangisini yarına alacağını Bugün ekranında seç.")
            } else if !asked(real) {
                out.append("\(real) yarına yazılmış; bunu açıkça istemedin.")
            }
        }
        return out
    }




    private static func sendsOn(_ w: String) -> Bool {
        let verbs = ["ertele", "otele", "al", "at", "tasi", "kaydir", "birak", "koy", "aktar"]
        let ends = ["", "yelim", "yalim", "alim", "elim", "yayim", "yeyim", "ayim", "eyim", "sana", "sene", "ir", "r", "acagim", "yacagim", "yecegim"]
        return ["kalsin", "olsun", "gecsin", "sarksin", "yaparim", "yapayim", "yapacagim", "calarim", "calacagim", "calisirim", "calisayim", "calisacagim"].contains(w)
            || verbs.contains { v in ends.contains { v + $0 == w } }
    }
    private static func namesNextDay(_ x: String, ahead: Bool) -> Bool {
        ahead ? ["ertesi", "sonraki", "gune", "gun"].contains(x) : ["yarin", "yarina", "yarinki"].contains(x)
    }



    private static func sendsToNextDay(_ w: [String], ahead: Bool) -> Bool {
        guard !forbidsChange(w), !w.contains(where: isNo) else { return false }
        func isDay(_ x: String) -> Bool { namesNextDay(x, ahead: ahead) }
        return w.contains(where: isDay) && (w.contains(where: sendsOn) || w.last == "yarina" || w.last == "gune")
            && !(ahead && !w.contains { ["ertesi", "sonraki"].contains($0) })
            && !(w.contains("bugun"))
            && w.allSatisfy { isPlain($0) || isDay($0) || sendsOn($0) || ["sabaha", "aksama", "programina", "isleri", "isler"].contains($0) }
    }




    static func asksForPlan(_ text: String?, ahead: Bool) -> Bool {
        let between: Set<String> = ["yeniden", "tekrar", "bastan", "yeni", "bir", "bana", "guzel", "lutfen", "hadi", "simdi", "da", "de", "ve", "sonra", "gore", "ona", "buna"]
        let plans: Set<String> = ["planla", "planlar", "planlasana", "planlayalim", "planlayabilir", "programla", "programlar"]
        let makes: Set<String> = ["yap", "yapar", "yapsana", "yapalim", "yapabilir", "hazirla", "hazirlar", "hazirlasana", "hazirlayalim", "hazirlayabilir",
                                  "olustur", "olusturur", "kur", "yaz", "yazar", "cikar", "cikarir", "duzenle", "duzenler", "istiyorum"]

        let plan: Set<String> = ["plan", "plani", "planimi", "planini", "program", "programi", "programimi", "programini"]
        let days: Set<String> = ["gun", "gunu", "gunumu", "gunun", "gunumun", "bugun", "bugunu", "bugunun", "bugunku", "aksami", "aksamimi", "kalani", "kalanini",
                                 "gerisini", "hepsini"]
        let next: Set<String> = ["yarin", "yarini", "yarinin", "yarinki"]
        return clauses(spoken(text) ?? "").contains { c in
            let w = c.words
            guard !forbidsChange(w), !keeps(w), !w.contains("yok") else { return false }
            return w.indices.contains { i in
                guard plans.contains(w[i]) || makes.contains(w[i]) else { return false }

                var at = i - 1
                while at >= 0, between.contains(w[at]) { at -= 1 }
                let about = at >= 0 ? w[at] : nil
                if i + 1 < w.count, w[i + 1].hasPrefix("de") || w[i + 1].hasPrefix("di") || isNo(w[i + 1]) { return false }
                if plans.contains(w[i]) {
                    guard let about else { return true }
                    return days.contains(about) || (ahead && next.contains(about))
                }
                guard let about else { return false }
                if ["gunumu", "bugunu"].contains(about) { return ["hazirla", "hazirlar", "duzenle", "duzenler"].contains(w[i]) }
                guard plan.contains(about), !w[(at + 1)..<i].contains("gore"),
                      !w[i].hasPrefix("duzenle") || w[..<i].contains(where: { ["bastan", "yeniden"].contains($0) }) else { return false }
                let whose = w[..<at].last { !between.contains($0) }
                return ahead || !(whose.map(next.contains) ?? false)
            }
        }
    }


    private static func saysWhen(_ w: String) -> Bool {
        ["yarin", "aksam", "sabah", "ogle", "ikindi", "gece", "hafta", "sonra", "ertesi"].contains { w.hasPrefix($0) }
    }



    private static func keepWords(_ w: [String]) -> [Int] {
        let stems = ["dokun", "degistir", "degis", "oyna", "oynat", "boz", "bozul", "elle", "kaydir", "kay", "tasi", "cikar", "cikart", "kaldir",
                     "sil", "silin", "ertele", "ertelen", "otele", "atla", "kisalt", "uzat"]
        let ends = ["ma", "me", "mayin", "meyin", "mayalim", "meyelim", "masin", "mesin", "madan", "meden", "mani", "meni", "maz", "mez", "mazsan", "mezsen", "mayacak", "meyecek"]
        return w.indices.filter { i in
            let x = w[i], last = i > 0 ? w[i - 1] : "", next = i + 1 < w.count ? w[i + 1] : ""

            if x == "ayni" { return next.isEmpty || ["kals", "kala", "dur", "olsun", "saat", "sekil", "birak", "tut", "yer"].contains { next.hasPrefix($0) } }
            if x == "yok", last.hasPrefix("degisiklik") { return true }
            return stems.contains { s in ends.contains { s + $0 == x } }
                || ["aynen", "yerinde", "koru", "koruyarak", "korunsun", "sabit"].contains(x)
                || (x == "gibi" && ["oldugu", "su", "bu"].contains(last))
                || (last == "iptal" && ["etme", "etmeyin", "etmeyelim", "edilmesin"].contains(x))
                || (["kalsin", "dursun"].contains(x) && !saysWhen(last))
        }
    }



    private static func leavesRest(_ w: [String]) -> ClosedRange<Int>? {
        func isRest(_ i: Int) -> Bool {
            let x = w[i], next = i + 1 < w.count ? w[i + 1] : ""
            if ["diger", "gerisi", "kalan", "oteki", "obur", "hicbir", "hepsi", "gunum"].contains(where: { x.hasPrefix($0) }) || x == "baska" { return true }
            if x == "her", next.hasPrefix("sey") { return true }

            guard !["da", "de", "dan", "den"].contains(where: { x.hasSuffix($0) }) else { return false }
            return (x.hasPrefix("plan") && !x.hasPrefix("planla")) || (x.hasPrefix("program") && !x.hasPrefix("programla"))
        }
        let keeps = Set(keepWords(w))

        var best: ClosedRange<Int>?
        for rest in w.indices where isRest(rest) {
            let only = w[rest] == "baska" || w[rest] == "hicbir"
            for keep in w.indices where keeps.contains(keep) || (only && keep > rest && isNo(w[keep]) && w[keep] != "yok") {


                if keep < rest, rest - keep > 1 || !["ma", "me"].contains(where: { w[keep].hasSuffix($0) })
                    || ["gunum", "plan", "program"].contains(where: { w[rest].hasPrefix($0) }) || w[rest...].contains(where: { $0.hasPrefix("planla") || $0 == "yap" }) { continue }

                if keep > rest, w[rest..<keep].contains(where: { $0.hasPrefix("planla") || isChange($0) }) { continue }
                let pair = min(rest, keep)...max(rest, keep)
                if best.map({ pair.count < $0.count }) ?? true { best = pair }
            }
        }

        guard var out = best else { return nil }
        while out.upperBound + 1 < w.count, ["kalsin", "dursun", "kalacak", "sekilde", "birak", "tut"].contains(w[out.upperBound + 1]) { out = out.lowerBound...(out.upperBound + 1) }
        while out.lowerBound > 0, ["geri", "planin", "programin", "ve"].contains(w[out.lowerBound - 1]) { out = (out.lowerBound - 1)...out.upperBound }
        return out
    }

    private static func isChange(_ w: String) -> Bool {
        if isNo(w) && !["cikar", "kaldir", "iptal", "atla"].contains(where: { w.hasPrefix($0) }) || forbidsChange([w]) { return false }
        return ["al", "alalim", "alir", "alsana", "at", "atalim", "atar", "cek", "ceker", "cekelim", "koy", "koyar", "koyalim", "yap", "yapalim", "olsun", "yarina", "gune", "haric", "disinda"].contains(w)
            || isStem(w)
    }

    private static let changeStems = ["ertele", "otele", "tasi", "kaydir", "cikar", "kaldir", "sil", "iptal", "ekle", "degistir", "uzat", "kisalt", "dusur", "indir", "birak"]
    private static func isStem(_ w: String) -> Bool { changeStems.contains { w.hasPrefix($0) } }



    struct Limits {
        var limited = false

        var said: [(words: [String], asks: Bool)] = []
        var titles: [String] = []



        private func words(of title: String, orders: Bool = true) -> [[String]] {
            said.filter { !orders || !$0.asks || DayIntent.isRequest($0.words) }.flatMap { c in
                DayIntent.parts(c.words, titles: titles + [title]).filter { $0.titles.contains(title) || $0.titles == [DayIntent.rest] }.map(\.words)
            }
        }

        func wants(_ title: String) -> Bool {
            words(of: title).contains { w in
                DayIntent.keepWords(w).isEmpty && w.contains { DayIntent.isChange($0) && (!DayIntent.isStem($0) || DayIntent.isOrder($0, DayIntent.changeStems, in: w)) }
            }
        }
        func drops(_ title: String) -> Bool {
            words(of: title).contains { w in
                DayIntent.keepWords(w).isEmpty && !DayIntent.forbidsChange(w)
                    && !(w.contains { $0.hasPrefix("iptal") } && w.contains { ["etmek", "etsem", "etsek", "etmeli"].contains($0) } && !w.contains("istiyorum"))
                    && w.contains { x in
                        let stems = DayIntent.offStems + ["atla"]
                        return stems.contains { x.hasPrefix($0) } ? DayIntent.isOrder(x, stems, in: w) : DayIntent.isNo(x)
                    }
            }
        }

        func protects(_ title: String) -> Bool {
            words(of: title, orders: false).contains { !DayIntent.keepWords($0).isEmpty }
        }

        func allows(_ title: String, from: (start: Int?, minutes: Int), to: (start: Int?, minutes: Int), inBlocks: Bool = false) -> Bool {
            DayIntent.asksToChange(title, among: titles, from: from, to: to, in: said, inBlocks: inBlocks)
        }

        func isSpecific(_ title: String, from: Int?) -> Bool {
            let asked = DayIntent.askedChange(title, among: titles, from: from, in: said)
            return asked.acts && (asked.change?.isSpecific ?? false)
        }



        var lessonLength: (minutes: Int, whole: Bool)? {
            func total(_ w: String) -> Bool { w.hasPrefix("toplam") }
            let plain = said.map { (words: $0.words.filter { !total($0) }, asks: $0.asks) }
            for name in ["Ders", "TUS"] {
                let asked = DayIntent.askedChange(name, among: titles, from: nil, in: plain)

                let whole = said.contains { $0.words.contains(where: total) }
                let bare = said.contains { c in
                    !c.asks && c.words.contains(where: total) && c.words.allSatisfy { w in
                        total(w) || w.allSatisfy(\.isNumber) || AskedChange.numberWords.contains(w) || w.hasPrefix("ders") || w == "tus"
                            || ["bugun", "bugunluk", "yarin", "saat", "sa", "dakika", "dk"].contains(w)
                    }
                }
                guard asked.acts || bare, !asked.removes, case .exactly(let n)? = asked.change?.length else { continue }
                return (n, whole)
            }
            return nil
        }

        func contradicts(_ title: String, start: Int?, minutes: Int) -> Bool {
            let w = words(of: title).flatMap { $0 }
            return !w.isEmpty && AskedChange(w, from: start).contradicts(start: start, minutes: minutes)
        }
    }



    static func limits(_ text: String?, among titles: [String], ahead: Bool, lesson: String? = nil) -> Limits {
        let named = lesson.flatMap { TaskShaping.words($0).first { $0.count > 2 } }.flatMap { n in
            titles.contains { Self.kind($0) == .study || TaskShaping.words($0).contains { $0.hasPrefix("ders") } } ? nil : n
        }
        var out = Limits(titles: titles)
        for c in clauses(spoken(text) ?? "") {
            var w = c.words
            if let named {
                w = w.indices.map { i in
                    let own = ["ders", "dersi", "dersin", "derse", "dersim", "dersimi"].contains(w[i])
                    return own && !(i > 0 && titles.contains { speaks(of: $0, in: [w[i - 1]], alone: true) }) ? named : w[i]
                }
            }
            let otherDay = (saysTomorrow(w) ?? ahead) != ahead
            while !c.asks, let at = leavesRest(w) {

                if !w[max(at.lowerBound - 1, 0)...at.upperBound].contains(where: { $0.hasPrefix("yarinki") || $0.hasPrefix("yarinin") }) || ahead { out.limited = true }
                w.removeSubrange(at)
            }
            if otherDay, !w.contains(where: isChange) { continue }
            if w.contains(where: { ["sadece", "yalniz", "yalnizca"].contains($0) }), w.contains(where: isChange), titles.contains(where: { speaks(of: $0, in: w) }) { out.limited = true }


            let units: Set<String> = ["dk", "dakika", "dakikalik", "sa", "saat", "saatlik", "ve", "yap", "yapalim", "olsun", "sursun"]
            if let last = out.said.last, last.asks == c.asks, !w.isEmpty, w.contains(where: { $0.allSatisfy(\.isNumber) || AskedChange.numberWords.contains($0) }),
               w.allSatisfy({ $0.allSatisfy(\.isNumber) || AskedChange.numberWords.contains($0) || units.contains($0) }),
               Set(parts(last.words, titles: titles).flatMap(\.titles)).subtracting([rest]).count == 1, parts(last.words, titles: titles).count == 1 {
                out.said[out.said.count - 1].words += w
                continue
            }
            if !w.isEmpty { out.said.append((w, c.asks)) }
        }
        return out
    }


    static func keepsRest(_ text: String?, among titles: [String], ahead: Bool) -> Bool {
        limits(text, among: titles, ahead: ahead).limited
    }




    private static func keepingRecords(_ draft: DayDraft, _ r: CoachPilotState.DayRecord, of keeps: (String) -> Bool) -> DayDraft {
        var out = draft
        func same(_ old: CoachPilotState.TaskRecord) -> [CoachPilotState.TaskRecord] {
            out.tasks.filter { $0.module == old.module && TaskShaping.matchKey($0.title) == TaskShaping.matchKey(old.title) && ($0.untimed == true) == (old.untimed == true) }
        }
        func at(_ t: CoachPilotState.TaskRecord) -> Int? { out.pins.first { $0.taskID == t.id }?.start }
        func bind(_ old: CoachPilotState.TaskRecord, _ new: CoachPilotState.TaskRecord) {
            out.tasks.removeAll { $0.id == new.id }
            out.replacing.removeAll { $0 == old.id }
            if new.minutes != old.minutes { out.resizing[old.id] = new.minutes }


            if new.tier != old.tier {
                let line = "\(old.title): zorunlu ya da esnek olması değişmedi; kaydı olduğu gibi duruyor."
                if !out.notes.contains(line) { out.notes.append(line) }
            }
            out.pins = out.pins.map { $0.taskID == new.id ? .init(taskID: old.id, start: $0.start, end: $0.end) : $0 }
        }





        func alike(_ a: CoachPilotState.TaskRecord, _ b: CoachPilotState.TaskRecord) -> Bool {
            a.module == b.module && TaskShaping.matchKey(a.title) == TaskShaping.matchKey(b.title) && (a.untimed == true) == (b.untimed == true)
        }
        func start(_ old: CoachPilotState.TaskRecord) -> Int? { r.locks.first { $0.taskID == old.id }?.start }
        var left: [CoachPilotState.TaskRecord] = []




        let asked = r.tasks.filter { out.replacing.contains($0.id) && keeps($0.title) }
        var settled: Set<UUID> = []
        for old in asked where !settled.contains(old.id) {
            let group = asked.filter { alike($0, old) && $0.minutes == old.minutes && start($0) == start(old) }
            let written = same(old).filter { $0.minutes == old.minutes && at($0) == start(old) }
            group.forEach { settled.insert($0.id) }
            if group.count == written.count { for (o, n) in zip(group, written) { bind(o, n) } } else { left.append(contentsOf: group) }
        }
        var rest: [CoachPilotState.TaskRecord] = []
        for old in left {
            let twins = left.filter { $0.id != old.id && alike($0, old) && start($0) == start(old) }
            let new = same(old).filter { at($0) == start(old) }
            if start(old) != nil, twins.isEmpty, new.count == 1 { bind(old, new[0]) } else { rest.append(old) }
        }
        for old in rest {
            let others = rest.filter { $0.id != old.id && alike($0, old) }
            let new = same(old)
            if others.isEmpty, new.count == 1 { bind(old, new[0]) }
        }
        return out
    }





    func withinHisLimits(_ made: CoachedDay, on day: LocalDay, in state: CoachPilotState, nowMinute: Int, ownerText: String?,
                         ahead: Bool, calendar: CalendarBusy, makeID: () -> UUID) throws -> CoachedDay {


        var made = made
        if made.draft.blockingConflict == nil, made.draft.whole {
            let kept = Self.keepingRecords(made.draft, state.record(for: day)) { _ in true }
            made = CoachedDay(draft: kept, goal: made.goal, studied: made.studied, placed: made.placed, unplaced: made.unplaced,
                              earlyPlaced: made.earlyPlaced, question: made.question)
        }
        let held = try heldToHisWords(made, on: day, in: state, nowMinute: nowMinute, ownerText: ownerText, ahead: ahead, calendar: calendar, makeID: makeID)
        guard held.draft.blockingConflict == nil else { return held }


        var draft = held.draft
        draft.differences = Self.recordDifferences(draft, on: day, in: state, nowMinute: nowMinute, calendar: calendar, unread: !draft.unread.isEmpty)
        draft.notes = draft.differences.filter { !draft.notes.contains($0) } + draft.notes
        return CoachedDay(draft: draft, goal: held.goal, studied: held.studied, placed: held.placed, unplaced: held.unplaced,
                          earlyPlaced: held.earlyPlaced, question: held.question)
    }




    static func recordDifferences(_ draft: DayDraft, on day: LocalDay, in state: CoachPilotState, nowMinute: Int, calendar: CalendarBusy, unread: Bool) -> [String] {
        var copy = state
        guard (try? copy.apply(draft, on: day, operationID: OperationID(UUID()))) != nil,
              let shown = try? state.previewing(draft, on: day, nowMinute: nowMinute, calendar: calendar) else { return [] }
        let was = state.record(for: day), now = copy.record(for: day), done = Set(was.completed.map(\.taskID))
        struct Row { let task: CoachPilotState.TaskRecord; let start: Int? }
        func rows(_ r: CoachPilotState.DayRecord, _ plan: DailyPlan?) -> [Row] {
            let slots = Dictionary((plan?.items ?? []).map { ($0.taskID.rawValue, $0.range.start) }, uniquingKeysWith: { a, _ in a })
            return r.tasks.filter { !done.contains($0.id) }.map { t in Row(task: t, start: slots[t.id] ?? r.locks.first { $0.taskID == t.id }?.start) }
        }
        let planned = (try? state.acceptedPlan(for: day)) ?? nil
        let before = rows(was, planned), after = rows(now, shown.plan), ids = Set(before.map(\.task.id))
        let clocks = (now.form.flatMap(PlanForm.init(rawValue:)) ?? .timed).showsTimes
        func at(_ m: Int?) -> String { m.map { TodayText.clock($0 % (24 * 60)) } ?? "saat yok" }
        func span(_ b: CoachPilotState.BlockRecord) -> String { "\(TodayText.clock(b.start % (24 * 60)))–\(TodayText.clock(b.end % (24 * 60)))" }
        var out: [String] = []


        let all = before + after.filter { !ids.contains($0.task.id) }
        func twin(_ x: Row) -> Bool { all.contains { $0.task.id != x.task.id && $0.task.title == x.task.title } }
        func label(_ x: Row) -> String { twin(x) ? "\(x.task.title) \(x.start.map(at) ?? TodayText.duration(x.task.minutes))" : x.task.title }
        func whole(_ x: Row) -> String { twin(x) ? "\(x.task.title) \(at(x.start)), \(TodayText.duration(x.task.minutes))" : x.task.title }


        func job(_ t: CoachPilotState.TaskRecord) -> String {
            var name = UntimedWork.split(t.title).title
            if name.hasSuffix(")"), let open = name.lastIndex(of: "(") { name = String(name[..<open]) }
            return "\(t.module) \(TaskShaping.matchKey(name))"
        }
        var inBlocks: Set<String> = []
        for key in Set(before.map { job($0.task) }).sorted() {
            let b = before.filter { job($0.task) == key }, a = after.filter { job($0.task) == key }
            guard b.count > 1 || a.count > 1, let first = b.first else { continue }
            inBlocks.insert(key)
            let had = b.reduce(0) { $0 + $1.task.minutes }, has = a.reduce(0) { $0 + $1.task.minutes }
            if had != has { out.append("\(first.task.title): \(TodayText.duration(had)) → \(TodayText.duration(has))") }
            if a.count != b.count { out.append("\(first.task.title): \(b.count) parça → \(a.count) parça") }
        }
        for b in before {
            let part = inBlocks.contains(job(b.task))
            guard let a = after.first(where: { $0.task.id == b.task.id }) else {
                out.append(draft.moving.contains(b.task.id) ? "\(label(b)): yarına taşınıyor" : "\(whole(b)): listeden çıkıyor")
                continue
            }
            let count = out.count
            if a.task.title != b.task.title { out.append("\(label(b)): adı \(a.task.title) oluyor") }
            if a.task.minutes != b.task.minutes {

                out.append(part ? "\(label(b)): bu parça \(TodayText.duration(a.task.minutes)) oluyor (önce \(TodayText.duration(b.task.minutes)))"
                                : "\(label(b)): \(TodayText.duration(b.task.minutes)) → \(TodayText.duration(a.task.minutes))")
            }

            if clocks, a.start != b.start, b.start != nil || planned != nil { out.append("\(label(b)): \(at(b.start)) → \(at(a.start))") }
            if (a.task.untimed == true) != (b.task.untimed == true) { out.append("\(label(b)): \(a.task.untimed == true ? "saatsiz iş oluyor" : "saatli iş oluyor")") }
            if a.task.tier != b.task.tier || a.task.module != b.task.module || a.task.priority != b.task.priority { out.append("\(label(b)): türü ya da önceliği değişiyor") }
            var x = a.task, y = b.task
            x.minutes = y.minutes; x.createdAt = y.createdAt; x.title = y.title; x.untimed = y.untimed; x.tier = y.tier; x.module = y.module; x.priority = y.priority
            if out.count == count, x != y { out.append("\(label(b)): kaydında başka bir değişiklik var") }
        }

        if !before.isEmpty { out += after.filter { !ids.contains($0.task.id) }.map { "\(whole($0)): ekleniyor" } }
        if !clocks {
            let kept = after.sorted { ($0.start ?? .max) < ($1.start ?? .max) }.map(\.task.id).filter(ids.contains)
            let order = before.sorted { ($0.start ?? .max) < ($1.start ?? .max) }.map(\.task.id).filter(Set(kept).contains)
            if order != kept { out.append("Sıra: " + after.sorted { ($0.start ?? .max) < ($1.start ?? .max) }.map(\.task.title).joined(separator: ", ")) }
        }

        if let next = try? day.adding(days: 1) {
            let t0 = state.record(for: next), t1 = copy.record(for: next)
            out += t1.tasks.filter { t in !t0.tasks.contains { $0.id == t.id } && !ids.contains(t.id) }.map { "\($0.title): yarına ekleniyor" }
            out += t0.tasks.filter { t in !t1.tasks.contains { $0.id == t.id } }.map { "\($0.title): yarından çıkıyor" }
            if t0.fixed != t1.fixed { out.append("Yarının sabit işleri değişiyor") }
        }

        func fixed(_ s: CoachPilotState) -> [CoachPilotState.BlockRecord] { s.fixedBlocks(on: day).filter { s.fixedMark($0.id, on: day) == nil } }
        let had = fixed(state), has = fixed(copy)
        var new = has.filter { h in !had.contains { $0.id == h.id } }
        for b in had {
            if let a = has.first(where: { $0.id == b.id }) {
                if a.start != b.start || a.end != b.end { out.append("\(b.title): \(span(b)) → \(span(a))") }
                if a.title != b.title { out.append("\(b.title): adı \(a.title) oluyor") }
            } else if new.filter({ TaskShaping.matchKey($0.title) == TaskShaping.matchKey(b.title) }).count == 1,
                      had.filter({ h in TaskShaping.matchKey(h.title) == TaskShaping.matchKey(b.title) && !has.contains { $0.id == h.id } }).count == 1,
                      let i = new.firstIndex(where: { TaskShaping.matchKey($0.title) == TaskShaping.matchKey(b.title) }) {

                let a = new.remove(at: i)
                if a.start != b.start || a.end != b.end { out.append("\(b.title): \(span(b)) → \(span(a))") }
            } else { out.append("\(b.title) \(span(b)): kalkıyor") }
        }
        out += new.map { "\($0.title) \(span($0)): sabit iş ekleniyor" }

        if was.form != now.form, was.form != nil || now.form != PlanForm.timed.rawValue {
            out.append("Gün biçimi: \(was.form ?? PlanForm.timed.rawValue) → \(now.form ?? PlanForm.timed.rawValue)")
        }
        if was.dayType != now.dayType || was.level != now.level || was.studyDay != now.studyDay || was.badDay != now.badDay { out.append("Günün türü değişiyor") }
        if was.woke != now.woke { out.append("Kalkış saati: \(at(was.woke)) → \(at(now.woke))") }
        if was.outing != now.outing {
            if let o = now.outing {
                func c(_ m: Int) -> String { TodayText.clock(m % (24 * 60)) }
                var line = "\(o.kind.title): \(c(o.start))–\(c(o.latest)) arası dışarıda sayılıyor"
                if o.isUncertain { line += "; en erken dönüş \(c(o.earliest))" }
                if let way = o.travel, way > 0 { line += "; yol \(TodayText.duration(way))" }
                if let a = o.breakStart, let b = o.breakEnd { line += "; ara \(c(a))–\(c(b))" }
                if o.studies == true { line += "; orada ders çalışılıyor, yalnız \(o.breakStart != nil && o.breakEnd != nil ? "yol ve ara" : "yol") kapalı" }
                out.append(line)
            } else { out.append("Dışarıda olma kaydı kalkıyor") }
        }
        if (was.refused ?? []) != (now.refused ?? []) { out.append("İstemediklerin listesi değişiyor") }

        if was.studyAsked != now.studyAsked, was.studyAsked != nil || planned != nil {
            func goal(_ m: Int?) -> String { m.map { TodayText.duration($0) } ?? "yok" }
            out.append("Günün TUS hedefi: \(goal(was.studyAsked)) → \(goal(now.studyAsked))")
        }
        if was.until != now.until { out.append("Günün bitişi: \(at(was.until)) → \(at(now.until))".replacingOccurrences(of: "saat yok", with: "her zamanki")) }
        if (was.fixedMarks ?? [:]) != (now.fixedMarks ?? [:]) { out.append("Sabit işlerin yapıldı işaretleri değişiyor") }
        return out.isEmpty && unread ? ["Kayıtta değişen bir şey yok."] : out
    }

    private func heldToHisWords(_ made: CoachedDay, on day: LocalDay, in state: CoachPilotState, nowMinute: Int, ownerText: String?,
                                ahead: Bool, calendar: CalendarBusy, makeID: () -> UUID) throws -> CoachedDay {
        let r = state.record(for: day), done = Set(r.completed.map(\.taskID)), study = Codes.module(.study)
        let open = r.tasks.filter { !done.contains($0.id) }, standing = state.fixedBlocks(on: day)
        let lessons = Set(open.filter { $0.module == study }.map(\.title))
        let limits = Self.limits(ownerText, among: Array(Set((open + made.draft.tasks).map(\.title) + standing.map(\.title))), ahead: ahead,
                                 lesson: lessons.count == 1 && open.filter({ $0.module == study }).count == 1 ? lessons.first : nil)
        func isHeld(_ title: String) -> Bool { limits.limited ? !limits.wants(title) && !limits.drops(title) : limits.protects(title) }



        func once(_ title: String) -> Bool {
            let key = TaskShaping.matchKey(title)
            return (open.map(\.title) + standing.map(\.title)).filter { TaskShaping.matchKey($0) == key }.count == 1
        }
        func isNamed(_ title: String, from: Int?) -> Bool { once(title) && limits.isSpecific(title, from: from) }
        func starts(_ t: CoachPilotState.TaskRecord) -> Int? { r.locks.first { $0.taskID == t.id }?.start }
        let named = open.contains { isNamed($0.title, from: starts($0)) } || standing.contains { isNamed($0.title, from: $0.start) }
        guard made.draft.blockingConflict == nil, limits.limited || named || (open.map(\.title) + standing.map(\.title)).contains(where: isHeld) else { return made }
        let mayAdd = !limits.limited || Self.asksForPlan(ownerText, ahead: ahead)
        var draft = Self.keepingRecords(made.draft, r) { title in
            limits.limited || isHeld(title) || open.contains { $0.title == title && isNamed(title, from: starts($0)) }
        }
        if limits.limited {

            let words = Self.clauses(Self.spoken(ownerText) ?? "").flatMap(\.words)
            func says(_ stems: [String]) -> Bool { words.contains { w in stems.contains { w.hasPrefix($0) } } }
            if !says(["saatsiz", "saatli", "esnek", "hedef", "robot"]) { draft.patch?.form = r.form.flatMap(PlanForm.init(rawValue:)) ?? .timed }
            if !says(["staj", "kutuphane", "disari", "yol", "don", "gid", "gel", "cik", "ev", "mola", "ara"]) { draft.patch?.outing = r.outing }
            if !says(["kalk", "uyan"]) { draft.patch?.woke = r.woke }
            if !says(["yorgun", "hasta", "enerji", "bitkin", "uykusuz", "nobet"]) { draft.dayType = nil }
            if !says(["kadar", "uyu", "yat", "gece", "gec"]) { draft.until = nil }
        }

        struct Row { let task: CoachPilotState.TaskRecord; let start: Int? }
        func rows(_ s: CoachPilotState, _ plan: DailyPlan?) -> [Row] {
            let now = s.record(for: day)
            let slots = Dictionary((plan?.items ?? []).map { ($0.taskID.rawValue, $0.range.start) }, uniquingKeysWith: { a, _ in a })
            return now.tasks.filter { !done.contains($0.id) }.map { t in
                Row(task: t, start: slots[t.id] ?? now.locks.first { $0.taskID == t.id }?.start)
            }
        }
        let accepted = (try? state.acceptedPlan(for: day)) ?? nil, before = rows(state, accepted)
        func problems(_ draft: DayDraft) -> [String]? {
            var copy = state
            guard (try? copy.apply(draft, on: day, operationID: OperationID(UUID()))) != nil,
                  let shown = try? state.previewing(draft, on: day, nowMinute: nowMinute, calendar: calendar) else { return nil }
            var after = rows(copy, shown.plan), out: [String] = []




            let blocks = Dictionary(grouping: after, by: { TaskShaping.matchKey($0.task.title) }).filter { $0.value.count > 1 }
            func together(_ title: String) -> (start: Int?, minutes: Int)? {
                blocks[TaskShaping.matchKey(title)].map { g in (g.compactMap(\.start).min(), g.reduce(0) { $0 + $1.task.minutes }) }
            }
            var weighed = Set<String>()
            let leaving = Set(draft.moving + draft.skipping)
            for b in before {
                let title = b.task.title, held = isHeld(title), named = isNamed(title, from: b.start)
                guard held || limits.limited || named else { continue }
                guard let i = after.firstIndex(where: { $0.task.id == b.task.id }) else {
                    if held { out.append("\(title) plandan çıkıyor; ona dokunma dedin.") }
                    else if !limits.limited {
                        if !leaving.contains(b.task.id), !limits.drops(title) { out.append("\(title) söylediğin saate ya da süreye yazılmamış.") }
                    }
                    else if !leaving.contains(b.task.id), !limits.drops(title) { out.append("\(title) yarına yazılmamış; listeden düşüyor.") }
                    continue
                }
                let a = after.remove(at: i)


                let free = b.start == nil && b.task.untimed != true, still = a.start == b.start || free
                var task = a.task
                if free { task.untimed = b.task.untimed }
                if held, task != b.task || !still { out.append("\(title) değişiyor; ona dokunma dedin.") }
                let changed = a.task.minutes != b.task.minutes || !still

                if !held, named, let all = together(title) {
                    weighed.insert(TaskShaping.matchKey(title))
                    if !limits.allows(title, from: (b.start, b.task.minutes), to: all, inBlocks: true) {
                        out.append("\(title) söylediğinden başka bir saate ya da süreye yazılmış.")
                    }
                } else if !held, (limits.limited && changed) || named,
                   !limits.allows(title, from: (b.start, b.task.minutes), to: (a.start, a.task.minutes)) {
                    out.append("\(title) söylediğinden başka bir saate ya da süreye yazılmış.")
                }
            }
            if !mayAdd { out += after.filter { !limits.wants($0.task.title) }.map { "\($0.task.title) ekleniyor; bunu istemedin." } }
            for a in after where limits.wants(a.task.title) {
                let key = TaskShaping.matchKey(a.task.title), all = together(a.task.title)
                guard weighed.insert(key).inserted || all == nil else { continue }
                if limits.contradicts(a.task.title, start: all?.start ?? a.start, minutes: all?.minutes ?? a.task.minutes) {
                    out.append("\(a.task.title) söylediğinden başka bir saate ya da süreye yazılmış.")
                }
            }


            struct Slot: Hashable { let title: String; let start: Int; let end: Int }
            func slots(_ s: CoachPilotState) -> Set<Slot> {
                Set(s.fixedBlocks(on: day).filter { s.fixedMark($0.id, on: day) == nil }.map { Slot(title: TaskShaping.matchKey($0.title), start: $0.start, end: $0.end) })
            }
            func name(_ b: Slot) -> String { (state.fixedBlocks(on: day) + copy.fixedBlocks(on: day)).first { TaskShaping.matchKey($0.title) == b.title }?.title ?? b.title }
            let had = slots(state), has = slots(copy)
            var new = has.subtracting(had).sorted { ($0.start, $0.title) < ($1.start, $1.title) }
            for b in had.subtracting(has).sorted(by: { ($0.start, $0.title) < ($1.start, $1.title) }) {
                let title = name(b)
                let i = new.firstIndex { $0.title == b.title }
                let to = i.map { new.remove(at: $0) }
                if isHeld(title) { out.append("\(title) değişiyor; ona dokunma dedin."); continue }
                guard limits.limited || isNamed(title, from: b.start) else { continue }
                if let to {
                    if !limits.allows(title, from: (b.start, b.end - b.start), to: (to.start, to.end - to.start)) {
                        out.append("\(title) söylediğinden başka bir saate ya da süreye yazılmış.")
                    }
                } else if !limits.drops(title) { out.append("\(title) kalkıyor; bunu istemedin.") }
            }
            for b in had.intersection(has).sorted(by: { ($0.start, $0.title) < ($1.start, $1.title) }) where !isHeld(name(b)) && isNamed(name(b), from: b.start) {
                let place = (start: Optional(b.start), minutes: b.end - b.start)
                if !limits.allows(name(b), from: place, to: place) { out.append("\(name(b)) söylediğin saate ya da süreye yazılmamış.") }
            }
            if !mayAdd { out += new.filter { !limits.wants(name($0)) }.map { "\(name($0)) ekleniyor; bunu istemedin." } }
            out += new.filter { limits.wants(name($0)) && limits.contradicts(name($0), start: $0.start, minutes: $0.end - $0.start) }
                .map { "\(name($0)) söylediğinden başka bir saate ya da süreye yazılmış." }
            return out
        }

        func keepingGoal(_ draft: DayDraft) -> DayDraft {
            var out = draft, copy = state
            guard limits.limited, out.patch != nil, (try? copy.apply(draft, on: day, operationID: OperationID(UUID()))) != nil else { return out }
            func lessons(_ s: CoachPilotState) -> Set<String> { Set(s.record(for: day).tasks.filter { $0.module == study }.map { "\($0.id) \($0.minutes)" }) }
            if lessons(copy) == lessons(state), !out.patch!.refused.contains(DayRefusal.study.rawValue) {
                out.patch!.studyAsked = r.studyAsked; out.patch!.studyBefore = r.studyBefore; out.patch!.studyNight = r.studyNight
            }
            return out
        }
        func result(_ draft: DayDraft) -> CoachedDay {
            CoachedDay(draft: draft, goal: made.goal, studied: made.studied, placed: made.placed, unplaced: made.unplaced,
                       earlyPlaced: made.earlyPlaced, question: made.question)
        }
        draft = keepingGoal(draft)
        guard let wrong = problems(draft) else {
            return try refused(["Bu değişiklik gerisine dokunmadan yapılamadı."], nil, on: day, in: state, nowMinute: nowMinute, studied: made.studied, makeID: makeID)
        }
        if wrong.isEmpty { return result(draft) }


        var still = draft
        let pinned = Set(still.pins.map(\.taskID) + r.locks.map(\.taskID)), gone = Set(still.moving + still.skipping + still.replacing + still.dropping)
        still.pins += accepted?.items.compactMap { item in
            let id = item.taskID.rawValue
            guard before.contains(where: { $0.task.id == id && isHeld($0.task.title) }), !pinned.contains(id), !gone.contains(id) else { return nil }
            return .init(taskID: id, start: item.range.start, end: item.range.end)
        } ?? []
        if still.pins.count > draft.pins.count, problems(still) == [] { return result(still) }





        draft.unread += wrong


        return result(draft)
    }





    static func isLesson(_ title: String, area: String?) -> Bool {
        let name = (try? cleanTitle(UntimedWork.split(title).title)) ?? title
        let activity = ["spor", "antrenman", "idman", "bateri", "davul", "bateri dersi", "davul dersi"]
            .contains(TaskShaping.words(name).joined(separator: " ")) || activityKind(name) == .shower
        return area == "tus" ? !activity : isTUSBlock(name)
    }

    private static func kind(_ title: String) -> DayRefusal? {
        if isTUSBlock(title) { return .study }
        switch activityKind(title) {
        case .workout?: return .workout
        case .drums?: return .drums
        default: return nil
        }
    }


    private static func isTimeOfDay(_ words: [String], _ i: Int) -> Bool {
        guard ["aksam", "sabah", "ogle", "ikindi", "gece"].contains(where: { words[i].hasPrefix($0) }) else { return false }
        return !(i + 1 < words.count && ["yeme", "kahvalt", "ogun"].contains { words[i + 1].hasPrefix($0) })
    }




    private static func speaks(of title: String, in clause: [String], alone: Bool = false) -> Bool {
        let words = alone ? clause : clause.indices.filter { !isTimeOfDay(clause, $0) }.map { clause[$0] }
        let after = words.contains("sonra") || words.contains("once")
        func about(_ w: String) -> Bool { !(after && ["dan", "den", "tan", "ten"].contains { w.hasSuffix($0) }) }
        if let kind = kind(title), names(kind, in: words.filter(about)) { return true }
        return TaskShaping.words(title).contains { w in
            let stem = w.count > 4 ? String(w.dropLast()) : w
            return w.count > 2 && words.contains { $0.hasPrefix(stem) && about($0) }
        }
    }





    public func keepingSpokenRefusals(_ messages: [String], saidOn day: LocalDay) -> DayIntent {
        guard isWhole, let last = messages.last,
              let target = try? laterDay(saidOn: day, ownerText: last) ?? day else { return self }
        var refused = Set<DayRefusal>()
        for text in messages.map({ Self.spoken($0) ?? $0 }) {
            refused = refused.filter { !Self.bringsBack($0, text, tomorrow: target != day) }
            if let scope = Self.refusalScope(in: text, saidOn: day), scope.forDate == target.description {
                refused.formUnion(Self.explicitExclusions(text))
            }
        }
        var out = self
        out.spokenRefusals = DayRefusal.allCases.filter(refused.contains)
        if refused.contains(.study) { out.studyMinutes = 0; out.studyQuote = nil }
        if refused.contains(.workout) { out.workout = "hayir" }
        if refused.contains(.drums) { out.drums = "hayir" }
        return out
    }



    public static func namedPlanDay(_ text: String, today: LocalDay) -> LocalDay? {
        let months = ["ocak", "subat", "mart", "nisan", "mayis", "haziran", "temmuz", "agustos", "eylul", "ekim", "kasim", "aralik"]
        let weekdays = ["pazartesi", "sali", "carsamba", "persembe", "cuma", "cumartesi", "pazar"]
        let numbers = ["bir": 1, "iki": 2, "uc": 3, "dort": 4, "bes": 5, "alti": 6, "yedi": 7]

        let dated = (spoken(text) ?? text).replacingOccurrences(of: #"\b(\d{1,2})[./](\d{1,2})\b(?!['’]?[dt][ae]\b)"#, with: "$1t$2", options: .regularExpression)
        for c in clauses(dated) where c.words.contains(where: { w in ["plan", "program", "gunum", "hazirla", "duzenle"].contains { w.hasPrefix($0) } }) {
            let pairs = Array(zip(c.words, c.words.dropFirst()))
            func ahead(_ n: Int) -> LocalDay? { try? today.adding(days: n) }
            let weekday = weekdays.indices.last { i in
                c.words.contains { w in w.hasPrefix(weekdays[i]) && !weekdays.contains { $0.count > weekdays[i].count && $0.hasPrefix(weekdays[i]) && w.hasPrefix($0) } }
            }.map { $0 + 1 }
            if c.words.contains(where: { $0.hasPrefix("haftaya") }) || pairs.contains(where: { ["gelecek", "onumuzdeki"].contains($0) && $1.hasPrefix("hafta") }) {
                return ahead(weekday.map { 7 + $0 - today.isoWeekday } ?? 7)
            }

            if let weekday, c.words.contains(where: { ["gelecek", "onumuzdeki"].contains($0) }) { return ahead((weekday - today.isoWeekday + 6) % 7 + 1) }
            if pairs.contains(where: { $0.hasPrefix("yarindan") && $1.hasPrefix("sonra") }) { return ahead(2) }
            if let i = c.words.indices.dropLast(2).first(where: { c.words[$0 + 1] == "gun" && c.words[$0 + 2].hasPrefix("sonra") }),
               let n = Int(c.words[i]) ?? numbers[c.words[i]], (1...60).contains(n) { return ahead(n) }
            if pairs.contains(where: { ["obur", "oburku", "sonraki"].contains($0) && $1.hasPrefix("gun") }) { return ahead(2) }
            if pairs.contains(where: { $0 == "ertesi" && $1.hasPrefix("gun") }) { return ahead(1) }
            if let tomorrow = saysTomorrow(c.words) { return tomorrow ? ahead(1) : today }
            for offset in 0..<366 {
                guard let d = try? today.adding(days: offset) else { break }
                let key = d.description.split(separator: "-").compactMap { Int($0) }
                guard key.count == 3 else { break }
                let written = pairs.contains { Int($0) == key[2] && $1.hasPrefix(months[key[1] - 1]) }
                    || (offset <= 60 && c.words.contains { $0 == "\(key[2])t\(key[1])" || $0 == String(format: "%02dt%02d", key[2], key[1]) })
                let named = offset < 7 && weekday == d.isoWeekday
                if written || named { return d }
            }
        }
        return nil
    }

    func writtenDay(on day: LocalDay, in state: CoachPilotState, nowMinute: Int, ownerText: String?,
                    facts: CoachDayFacts, studyTimerRunning: Bool, calendar: CalendarBusy,
                    planningAhead: Bool = false, writtenByCoach: Bool = false, makeID: () -> UUID) throws -> CoachedDay {
        try validate()
        let ownerText = Self.spoken(ownerText)
        let r = state.record(for: day)
        let said = try whereabouts(r, nowMinute: nowMinute)
        var patch = said.patch


        patch.woke = r.woke
        var notes: [String] = [], changes: [String] = [], problems: [String] = []
        let study = Codes.module(.study), life = Codes.module(.life)





        let exclusions = Self.explicitExclusions(ownerText) + spokenRefusals
        let ahead = tomorrow == true || (forDate != nil && nowMinute == CoachPilotState.aheadNowMinute)





        let hisWords = ownerText ?? ""
        let sick = energy == "hasta" || OwnerCondition.namesIllness(hisWords) || (OwnerCondition.reportsIllness(hisWords) && energy != "yorgun")
        let away = state.isAway(day)
        let approved = approvedActivityDay == day && Self.acknowledges(ownerText ?? "") ? approvedActivities : []
        func wants(_ what: DayRefusal) -> Bool { Self.bringsBack(what, ownerText, tomorrow: ahead) || approved.contains(what) }
        var paused = Set<DayRefusal>()
        let mentioned = Self.clauses(ownerText ?? "").filter { (Self.saysTomorrow($0.words) ?? ahead) == ahead }
        let answers: [(DayRefusal, no: Bool, yes: Bool)] = [(.workout, workout == "hayir", workout == "evet"), (.drums, drums == "hayir", drums == "evet"),
                                                            (.study, studyMinutes == 0, (studyMinutes ?? 0) > 0)]
        for (what, no, yes) in answers {


            let planned = tasks.contains { Self.isLesson($0.title, area: $0.area) ? what == .study : Self.kind($0.title) == what }
                || fixed.contains { Self.kind($0.title) == what }
            let saidNo = mentioned.contains { !$0.asks && !Self.keeps($0.words) && Self.says({ $0 != "degil" && Self.isNo($0) }, of: what, in: $0.words) }
            let agreed = no && !planned && !wants(what) && saidNo
            if exclusions.contains(what) || agreed {
                if !patch.refused.contains(what.rawValue) { patch.refused.append(what.rawValue) }
            } else if yes, wants(what) {
                patch.refused.removeAll { $0 == what.rawValue }
            }
            if sick || (away && what != .study), !wants(what) { paused.insert(what) }
        }







        if writtenByCoach, energy == "hasta", !OwnerCondition.namesIllness(hisWords) {

            func kind(_ title: String, _ area: String?) -> DayRefusal? { Self.isLesson(title, area: area) ? .study : Self.kind(title) }
            let all: [(String, String?)] = tasks.map { ($0.title, $0.area) } + fixed.map { ($0.title, nil) }
            let written = all.filter { t in kind(t.0, t.1).map { paused.contains($0) && !patch.refused.contains($0.rawValue) } ?? false }
            var names: [String] = []
            for t in written where !names.contains(t.0) { names.append(t.0) }
            if !names.isEmpty {
                problems.append("Gün hasta günü diye yazılmış ama planda \(names.joined(separator: ", ")) var; ikisi birlikte olmaz. Hafif bir şikâyetse gün yorgun günüdür; gerçekten hastaysa bu işler yazılmaz.")
            }
        }
        let noStudy = patch.refused.contains(DayRefusal.study.rawValue)

        func refusal(_ title: String, _ module: String) -> DayRefusal? {
            let what: DayRefusal
            if module == study { what = .study } else {
                switch Self.activityKind(title) {
                case .workout?: what = .workout
                case .drums?: what = .drums
                default: return nil
                }
            }
            return patch.refused.contains(what.rawValue) || paused.contains(what) ? what : nil
        }


        let done = Set(r.completed.map(\.taskID))
        let accepted = (try? state.acceptedPlan(for: day))?.items ?? []
        var running = Set<UUID>()
        for item in accepted where item.range.start <= nowMinute && nowMinute < item.range.end {
            let id = item.taskID.rawValue

            let lesson = r.tasks.contains { $0.id == id && $0.module == study }
            if !lesson || studyTimerRunning { running.insert(id) }
        }



        var stays: [String] = []
        let atNow = running
        for name in postpone {
            running.subtract(WorkCode.named(name, in: r.tasks).filter { !Self.hasBegun($0, r, studyTimerRunning: studyTimerRunning) }.map(\.id))
        }
        for t in r.tasks where running.contains(t.id) {
            guard let what = refusal(t.title, t.module) else { continue }
            let refused = patch.refused.contains(what.rawValue)
            let begun = Self.hasBegun(t, r, studyTimerRunning: studyTimerRunning)
            if !begun, !state.changedByHand(t, on: day), refused || Self.isOwnPlanWork(t.id) {
                running.remove(t.id)
            } else if refused {
                stays.append("\(t.title) \(begun ? "başlamış görünüyor" : "saatini kendin ayarladın ve şu an o saatte"); kaldırmadım. Yapmayacaksan Bugün ekranından kaldır.")
            }
        }
        let released = atNow.subtracting(running)
        let free = r.tasks.filter { !done.contains($0.id) && !running.contains($0.id) }




        var rest = self
        rest.tasks = []; rest.resize = []; rest.start = nil
        rest.studyMinutes = nil; rest.studyQuote = nil


        let standing = Set(state.fixedBlocks(on: day).map { TaskShaping.matchKey($0.title) })
        func isLesson(_ f: Fixed) -> Bool { Self.isTUSBlock(f.title) && !standing.contains(TaskShaping.matchKey(f.title)) }
        var tasks = self.tasks
        for f in fixed where isLesson(f) {
            let minutes = try Self.minute(f.end) - Self.minute(f.start)
            guard (5...720).contains(minutes) else { throw Problem.minutes }
            tasks.append(Task(title: f.title, minutes: minutes, area: "tus", start: f.start))
        }


        func isOuting(_ f: Fixed) -> Bool {
            guard let trip = said.patch.outing, trip.names(f.title), let from = try? Self.minute(f.start), let to = try? Self.minute(f.end) else { return false }
            return trip.start <= from && to <= trip.latest
        }
        for f in fixed where isOuting(f) {
            guard let trip = said.patch.outing, let from = try? Self.minute(f.start), let to = try? Self.minute(f.end), (from, to) != (trip.start, trip.latest) else { continue }
            notes.append("\(f.title) \(TodayText.clock(from))–\(TodayText.clock(to)); yolla birlikte \(TodayText.clock(trip.start))–\(TodayText.clock(trip.latest)) dolu.")
        }
        rest.fixed = fixed.filter { !isLesson($0) && !isOuting($0) && refusal($0.title, Self.isTUSBlock($0.title) ? study : life) == nil }

        let titles = Array(Set(free.map(\.title) + tasks.map(\.title)))
        problems += unaskedPostponements(among: titles, ownerText, ahead: ahead, in: r.tasks.filter { !done.contains($0.id) })
        var unlocked = state
        unlocked.days[day.description]?.locks.removeAll { !done.contains($0.taskID) }
        var out = try rest.draft(on: day, in: unlocked, nowMinute: nowMinute, ownerText: ownerText,
                                 studyTimerRunning: studyTimerRunning, calendar: calendar,
                                 study: CoachedStudy(goal: 0, pieces: []), released: released, makeID: makeID)
        out.notes.removeAll { $0.hasPrefix("Listedeki \"\(Self.studyTitle)\"") }



        var leaving = Set(out.moving + out.skipping)
        let night = Set(state.carriedStudy(on: day).map(\.id))
        func isRefused(_ t: CoachPilotState.TaskRecord) -> Bool { refusal(t.title, t.module).map { patch.refused.contains($0.rawValue) } ?? false }
        var keptWritten = false
        var rehoured: [String] = []
        let limits = Self.limits(ownerText, among: titles, ahead: ahead)
        func heldByWords(_ title: String) -> Bool { limits.limited ? !limits.wants(title) && !limits.drops(title) : limits.protects(title) }


        let kept = try free.filter { t in
            guard !leaving.contains(t.id), !night.contains(t.id), !isRefused(t), state.changedByHand(t, on: day) else { return false }
            let written = tasks.first { TaskShaping.matchKey($0.title) == TaskShaping.matchKey(t.title) }
            let to = try written.flatMap { w in try w.start.map { (start: try Self.minute($0), minutes: w.minutes) } }




            if writtenByCoach, let to, !heldByWords(t.title) {
                let lock = r.locks.first { $0.taskID == t.id }
                if lock?.start != to.start || t.minutes != to.minutes { rehoured.append(t.title); return false }
            }
            return !Self.asksToChange(t.title, among: titles, from: (r.locks.first { $0.taskID == t.id }?.start ?? 0, t.minutes), to: to, ownerText)
        }
        func isKept(_ t: CoachPilotState.TaskRecord) -> Bool { kept.contains { $0.id == t.id } }
        let asked = Set(tasks.map { TaskShaping.matchKey(UntimedWork.split($0.title).title) })
        for t in kept {
            let lock = r.locks.first { $0.taskID == t.id }
            let same = try tasks.contains { try TaskShaping.matchKey($0.title) == TaskShaping.matchKey(t.title) && $0.minutes == t.minutes
                && $0.start.map(Self.minute) == lock?.start }
            if !same { notes.append("\(t.title) yerinde kaldı; onu kendin ayarlamıştın. Değiştirmek için adıyla ve saatiyle yaz.") }
        }
        for name in rehoured { notes.append("\(name): yerini kendin ayarlamıştın; bu plan onu değiştiriyor.") }
        let old = free.filter { t in
            Self.isOwnPlanWork(t.id) && !night.contains(t.id) && !leaving.contains(t.id) && !isKept(t)

                && !(state.changedByHand(t, on: day) && !isRefused(t) && asked.contains(TaskShaping.matchKey(t.title)))
        }
        out.replacing = old.map(\.id)


        for t in free where !leaving.contains(t.id) && !Self.isOwnPlanWork(t.id) && !night.contains(t.id) {
            guard let what = refusal(t.title, t.module), isRefused(t) else { continue }
            if t.routine == true {
                switch state.routineCopyReturnsTomorrow(t.id, on: day) {
                case .notTomorrow?, .skippedTomorrow?: out.untiming.append(t.id); changes.append("\(t.title) bugün saatsiz kaldı.")
                case .comesBack?, .alreadyTomorrow?, nil: out.skipping.append(t.id); changes.append("\(t.title) bugün yok.")
                }
            } else if what == .study {
                out.untiming.append(t.id); changes.append("\(t.title) listende saatsiz kaldı.")
            } else {
                out.replacing.append(t.id); changes.append("\(t.title) bugünden çıkacak.")
            }
            leaving.insert(t.id)
        }
        var listed = free.filter { t in !leaving.contains(t.id) && !isKept(t) && !old.contains { $0.id == t.id } }



        struct Job { let id: UUID; let title: String; let minutes: Int; var start: Int; let lesson: Bool; var open = false }
        var jobs: [Job] = []
        var ongoing = r.tasks.filter { running.contains($0.id) }
        let finished = r.tasks.filter { done.contains($0.id) }
        let doneLife = Set(finished.filter { $0.module == life }.map { TaskShaping.matchKey($0.title) })
        let doneStudy = Set(finished.filter { $0.module == study }.map { TaskShaping.matchKey($0.title) })
        func saysDone(_ title: String) -> Bool {
            Self.clauses(ownerText ?? "").contains { c in
                Self.speaks(of: title, in: c.words) && c.words.contains {
                    ["bitti", "bitirdim", "bitirdik", "tamam", "tamamladim", "tamamlandi", "yaptim", "yaptik", "caldim"].contains($0)
                }
            }
        }



        let spoken = Array(Set(r.tasks.map(\.title) + tasks.map(\.title)))
        var again: Set<String> = []
        do {
            var last: Set<String> = []


            let didIt = ["yaptim", "yaptik", "bitti", "bitirdim", "bitirdik", "tamamladim", "caldim", "calistim", "tamam"]
            let pieces = Self.clauses(ownerText ?? "").flatMap { c -> [[String]] in
                var out: [[String]] = [[]]
                for w in c.words {
                    if w == "ve" { out.append([]); continue }
                    out[out.count - 1].append(w)
                    if didIt.contains(w) { out.append([]) }
                }
                return out.filter { !$0.isEmpty }
            }
            for words in pieces {
                let cut = Self.parts(words, titles: spoken)
                for part in cut.isEmpty ? [(titles: last, words: words)] : cut {
                    last = part.titles
                    let w = part.words
                    if w.indices.contains(where: { i in
                        ["tekrar", "yine", "ikinci"].contains(w[i])
                            || w[i] == "daha" && !(i + 1 < w.count && ["sonra", "once", "erken", "gec", "az", "iyi", "kisa"].contains(w[i + 1]))
                    }) { again.formUnion(part.titles) }
                }
            }
        }
        func wantsMore(_ title: String) -> Bool { again.contains { TaskShaping.matchKey($0) == TaskShaping.matchKey(title) } }
        let tired = energy == "yorgun" || energy == "hasta" || (energy == nil && r.dayType == Codes.dayType(.lowEnergy))
        var timed = try tasks.map { ($0, try $0.start.map(Self.minute)) }



        if form == PlanForm.flexible.rawValue || form == PlanForm.goal.rawValue, timed.contains(where: { $0.1 == nil }) {
            let first = try start.map(Self.minute) ?? (planningAhead ? 9 * 60 : (max(nowMinute, 0) + 14) / 15 * 15)
            var next = first
            for i in timed.indices {
                let at = timed[i].1 ?? next
                timed[i].1 = at
                next = max(next, at + timed[i].0.minutes)
            }
        }
        let ordered = timed.enumerated().sorted {
            ($0.element.1 ?? .max, $0.offset) < ($1.element.1 ?? .max, $1.offset)
        }.map(\.element)
        var refusedNow: [DayRefusal] = [], compared: Set<String> = []



        let named = !out.moving.isEmpty || !out.skipping.isEmpty
        let unnamed = old.map(\.title) + listed.filter { t in !night.contains(t.id) && r.locks.contains { $0.taskID == t.id } }.map(\.title)
        if tasks.isEmpty, !named || !unnamed.isEmpty {
            problems.append(named ? "Planda hiç iş yok ama şunların ne olacağı yazılmamış: \(unnamed.joined(separator: ", "))." : "Planda hiç iş yok.")
        }





        var exact: [Int: UUID] = [:]
        do {
            var free = listed
            for (n, (t, _)) in ordered.enumerated() {
                guard let name = try? Self.cleanTitle(UntimedWork.split(t.title).title) else { continue }
                let module = Self.isLesson(t.title, area: t.area) ? study : life, key = TaskShaping.matchKey(name)
                if let i = free.firstIndex(where: { $0.module == module && TaskShaping.matchKey($0.title) == key && $0.minutes == t.minutes }) {
                    exact[n] = free.remove(at: i).id
                }
            }
        }
        let held = Set(exact.values)
        for (n, (t, start)) in ordered.enumerated() {
            var title = try Self.cleanTitle(UntimedWork.split(t.title).title)
            let lesson = Self.isLesson(t.title, area: t.area)
            let module = lesson ? study : life
            let key = TaskShaping.matchKey(title)
            if lesson, key == TaskShaping.matchKey(Self.studyTitle) { title = Self.studyTitle }
            if let what = refusal(title, module) {
                if !refusedNow.contains(what) { refusedNow.append(what) }
                continue
            }
            if kept.contains(where: { $0.module == module && TaskShaping.matchKey($0.title) == key }) { keptWritten = true; continue }
            if let i = ongoing.firstIndex(where: { $0.module == module && TaskShaping.matchKey($0.title) == key }) {
                notes.append("\(title) şu an sürüyor; yerinde kaldı.")
                ongoing.remove(at: i)
                continue
            }
            let isListed = listed.contains { $0.module == module && TaskShaping.matchKey($0.title) == key }
            if !lesson {
                let kind = Self.activityKind(title)
                if doneLife.contains(key) || (kind == .workout && facts.workoutDone) || (kind == .drums && facts.drumsMinutes > 0 && !wants(.drums)) {




                    guard writtenByCoach, (start ?? 0) >= nowMinute, wantsMore(title) || (t.start != nil && !saysDone(title)) else {
                        notes.append("\(title) bugün yapılmış; bir daha eklemedim.")
                        continue
                    }
                    notes.append("\(title) bugün bir kez yapıldı; bu ikincisi.")
                }
            } else if doneStudy.contains(key), !isListed {

                if saysDone(title), !(writtenByCoach && wantsMore(title) && (start ?? 0) >= nowMinute) { notes.append("\(title) tamamlandı; bir daha eklemedim."); continue }
                notes.append("\(title) bugün bir kez tamamlandı; bu ikinci tur.")
            }
            let own = module == study ? DayRefusal.study : Self.activityKind(title) == .workout ? .workout : Self.activityKind(title) == .drums ? .drums : nil
            if let own, answers.contains(where: { $0.0 == own && $0.no }) {
                problems.append("\(title) planda var ama aynı yanıtta bugün için yok denmiş.")
                continue
            }
            guard let start else { problems.append("\(title) için saat yazılmamış."); continue }



            let named = listed.indices.filter { listed[$0].module == module && TaskShaping.matchKey(listed[$0].title) == key }
            if let i = named.first(where: { listed[$0].id == exact[n] }) ?? named.first(where: { !held.contains(listed[$0].id) }) {
                let own = listed.remove(at: i)
                if own.minutes != t.minutes {
                    out.resizing[own.id] = t.minutes
                }

                if compared.insert("\(module) \(key)").inserted {


                    func same(_ title: String) -> Bool {
                        let name = UntimedWork.split(title).title
                        if TaskShaping.matchKey(name) == key { return true }
                        guard name.hasSuffix(")"), let open = name.lastIndex(of: "(") else { return false }
                        return TaskShaping.matchKey(String(name[..<open])) == key
                    }
                    let before = own.minutes + (listed + old).filter { $0.module == module && TaskShaping.matchKey($0.title) == key }.reduce(0) { $0 + $1.minutes }
                    var now = 0
                    for (other, _) in ordered where Self.isLesson(other.title, area: other.area) == lesson && same(other.title) { now += other.minutes }
                    if before != now { changes.append("\(own.title): \(TodayText.duration(before)) → \(TodayText.duration(now))") }
                }

                let chain = LessonChain.key(own.id)
                let parts = listed.filter { LessonChain.key($0.id) == chain }.map(\.id)
                let again = ordered.filter { Self.isLesson($0.0.title, area: $0.0.area) == lesson && TaskShaping.matchKey($0.0.title) == key }.count
                if again == 1 { out.dropping += parts; listed.removeAll { parts.contains($0.id) } }
                jobs.append(Job(id: own.id, title: own.title, minutes: t.minutes, start: start, lesson: lesson, open: t.start == nil))
            } else {
                let id = lesson && title == Self.studyTitle ? Self.coachStudyID(makeID()) : Self.planTaskID(makeID())
                out.tasks.append(.init(id: id, title: title, minutes: t.minutes, priority: lesson ? 8 : 5,
                                       tier: t.must || tired ? .minimum : .normal, module: lesson ? .study : .life,
                                       createdAt: min(max(nowMinute, 0), MinuteRange.maxEnd)))
                jobs.append(Job(id: id, title: title, minutes: t.minutes, start: start, lesson: lesson, open: t.start == nil))
            }
        }
        for what in refusedNow {
            let name = what == .workout ? "Spor" : what == .drums ? "Bateri" : "TUS"
            notes.append(patch.refused.contains(what.rawValue) ? "\(name) bugün için istemediğin iş; koymadım. İstersen eklememi yaz."
                         : sick ? "Hasta olduğun için \(name) koymadım. Yapmak istiyorsan yaz." : "Tatil gününe \(name) koymadım. Yapmak istiyorsan yaz.")
        }

        if jobs.isEmpty, !keptWritten, problems.isEmpty, old.contains(where: { !isRefused($0) }) {
            problems.append("Planda yapılacak iş kalmadı.")
        }


        for t in listed where t.module == study && t.routine != true && !night.contains(t.id) && Self.isPlainStudy(t.title) {
            let named = jobs.filter { j in j.lesson && !Self.isPlainStudy(j.title) && out.tasks.contains { $0.id == j.id } }
            guard named.reduce(0, { $0 + $1.minutes }) >= t.minutes, listed.filter({ Self.isPlainStudy($0.title) }).count == 1 else { continue }
            out.dropping.append(t.id)
            changes.append("\(t.title) yerine: " + named.reduce(into: [String]()) { if !$0.contains($1.title) { $0.append($1.title) } }.joined(separator: ", "))
            listed.removeAll { $0.id == t.id }
        }
        let names = Set(jobs.map { TaskShaping.matchKey($0.title) })
        var gone: [String] = []
        for t in old where !names.contains(TaskShaping.matchKey(t.title)) && !gone.contains(t.title) { gone.append(t.title) }
        if !gone.isEmpty { changes.append("Önceki plandan çıkacak: " + gone.joined(separator: ", ")) }






        for t in listed where !night.contains(t.id) && (t.untimed != true || r.locks.contains { $0.taskID == t.id }) {
            out.untiming.append(t.id)
            changes.append("\(t.title) planda yok; listende saatsiz duruyor.")
        }



        let until = min(out.until ?? 0, MinuteRange.maxEnd)
        let end = max(state.windowEnd(on: day), until), studyEnd = min(end, max(state.studyEnd(on: day), until))


        let from = max(try start.map(Self.minute) ?? 0, r.woke ?? 0)
        let off = Set(out.removingBlocks + out.skippingFixed)
        let back = state.weeklyFixed(on: day) + r.fixed
        typealias Busy = (start: Int, end: Int, title: String)
        let blocks: [CoachPilotState.BlockRecord] = state.fixedBlocks(on: day).filter { !off.contains($0.id) } + out.blocks
            + back.filter { out.unskippingFixed.contains($0.id) } + (patch.outing?.blocks ?? [])
        var taken: [Busy] = blocks.map { ($0.start, $0.end, $0.title) }
        if let whole = try? MinuteRange(start: 0, end: MinuteRange.maxEnd) {
            taken += calendar.ranges(in: whole).map { ($0.start, $0.end, "Takvim") }
        }
        func titled(_ id: UUID) -> String { r.tasks.first { $0.id == id }?.title ?? "başka iş" }
        taken += r.completed.filter { $0.auto == nil }.map { ($0.start, $0.end, titled($0.taskID)) }
        let placedNow = Set(jobs.map(\.id) + out.replacing + out.dropping + out.untiming).union(leaving)
        taken += r.locks.filter { !done.contains($0.taskID) && !placedNow.contains($0.taskID) && !running.contains($0.taskID) }
            .map { ($0.start, $0.end, titled($0.taskID)) }
        for item in accepted where running.contains(item.taskID.rawValue) {
            let id = item.taskID.rawValue
            taken.append((item.range.start, item.range.end, titled(id)))
            if !r.locks.contains(where: { $0.taskID == id }),
               r.tasks.contains(where: { $0.id == id && $0.minutes == item.range.duration }) {
                out.pins.append(.init(taskID: id, start: item.range.start, end: item.range.end))
            }
        }



        if jobs.contains(where: \.open) {
            let hard = taken + jobs.filter { !$0.open }.map { ($0.start, $0.start + $0.minutes, $0.title) }
            var next = max(from, 0)
            for i in jobs.indices {
                let length = jobs[i].minutes
                if jobs[i].open {
                    var inWay = hard
                    if !jobs[i].lesson, let trip = patch.outing, trip.worksThere, let kind = Self.activityKind(jobs[i].title),
                       [.workout, .drums, .shower].contains(kind) { inWay.append((trip.start, trip.latest, "Dışarıda")) }
                    var at = i == 0 ? max(next, jobs[i].start) : next
                    while let hit = inWay.filter({ $0.start < at + length && at < $0.end }).max(by: { $0.end < $1.end }) { at = hit.end }
                    jobs[i].start = at
                }
                next = max(next, jobs[i].start + length)
            }
        }
        var placed = 0
        for job in jobs {
            let stop = job.start + job.minutes, name = "\(job.title) \(TodayText.clock(job.start))"
            let latest = job.lesson ? studyEnd : end
            if job.start < nowMinute - Self.startGrace || stop <= nowMinute {
                problems.append("\(name) saati geçti (şu an \(TodayText.clock(nowMinute))).")
            } else if job.start < from {
                problems.append("\(name), günün başladığı \(TodayText.clock(from)) saatinden önce.")
            } else if stop > latest {
                problems.append("\(name) çok geç bitiyor; en geç \(TodayText.clock(latest)) olmalı.")
            } else if let hit = taken.first(where: { $0.start < stop && job.start < $0.end }) {
                problems.append("\(name) çakışıyor: \(hit.title) \(TodayText.clock(hit.start))–\(TodayText.clock(hit.end)).")
            } else if !job.lesson, let trip = patch.outing, trip.worksThere, trip.start < stop, job.start < trip.latest,
                      let kind = Self.activityKind(job.title), [.workout, .drums, .shower].contains(kind) {
                problems.append("\(name) \(trip.kind == .library ? "kütüphanedeyken" : "dışarıdayken") yapılamaz; dönüş \(TodayText.clock(trip.latest)).")
            }
            if stop <= MinuteRange.maxEnd { out.pins.append(.init(taskID: job.id, start: job.start, end: stop)) }
            taken.append((job.start, stop, job.title))
            if job.lesson { placed += job.minutes }
        }



        if let trip = patch.outing, trip.worksThere {
            for b in out.blocks where trip.start < b.end && b.start < trip.latest {
                guard let kind = Self.activityKind(b.title), [.workout, .drums, .shower].contains(kind) else { continue }
                problems.append("\(b.title) \(TodayText.clock(b.start)) \(trip.kind == .library ? "kütüphanedeyken" : "dışarıdayken") yapılamaz; dönüş \(TodayText.clock(trip.latest)).")
            }
        }


        let own = state.dayStudy(facts, on: day), loose = state.nightStudy(facts, on: day)
        let nightDone = state.carriedStudy(on: day).filter { done.contains($0.id) }
            .reduce(0) { $0 + state.doneStudyMinutes($1, on: day, runs: facts.runs ?? []) } + loose
        let studied = nightDone + own.all

        let restated = studyMinutes.map { StudyQuote.verdict(quote: studyQuote, minutes: $0, ownerText: ownerText) == .accepted } ?? false
        if placed > 0, !restated, let limit = StudyQuote.rejectedStudyMinutes(ownerText) ?? (declinedStudyDay == day ? declinedStudyMinutes : nil),
           own.all + placed >= limit {
            problems.append("Ders toplamı \(TodayText.duration(own.all + placed)) oluyor; \(TodayText.duration(limit)) çok gelmişti.")
        }



        let notLessons = (r.tasks.filter { $0.module != study }.map(\.title) + jobs.filter { !$0.lesson }.map(\.title) + blocks.map(\.title))
            .filter { Self.kind($0) != .study }
        if placed > 0, let asked = Self.limits(ownerText, among: Array(Set(notLessons)) + ["Ders", "TUS"], ahead: ahead).lessonLength {
            let fits = (asked.whole ? own.all : 0) + placed == asked.minutes
            if !fits {
                problems.append("Ders toplamı \(TodayText.duration(asked.whole ? own.all + placed : placed)) oluyor; \(TodayText.duration(asked.minutes)) dedin."
                    + (own.all > 0 ? " Bugün çalışılan \(TodayText.duration(own.all))." : ""))
            }
        }



        var open = said.question
        if open == nil, let place, place != "ev", !said.cameBack, patch.outing == nil {
            let outing = ["staj", "kutuphane", "hastane", "nobet", "mesai"]
            let covers = blocks.contains { b in
                let words = TaskShaping.words(b.title)
                return words.contains { w in outing.contains { w.hasPrefix($0) } }
                    && words.allSatisfy { w in outing.contains { w.hasPrefix($0) } || ["ve", "yol", "yolu", "gidis", "donus"].contains(w) }
            }
            if !covers { open = "Eve yaklaşık kaçta dönersin?" }
        }
        let conflict = said.travelConflict ?? out.blockingConflict ?? (jobs.isEmpty ? nil : open)
        if !problems.isEmpty || conflict != nil {
            return try refused(problems, conflict, on: day, in: state, nowMinute: nowMinute, studied: studied, makeID: makeID)
        }

        let goal: Int? = noStudy ? nightDone : jobs.contains(where: \.lesson) ? studied + placed : nil
        patch.studyAsked = goal.map { max($0 - nightDone, 0) }
        patch.studyBefore = goal == nil ? nil : loose + own.beside
        patch.studyNight = goal != nil && facts.runs != nil ? loose : nil

        out.whole = true
        out.writtenAt = nowMinute
        out.released = released.union(free.filter { isRefused($0) || out.moving.contains($0.id) }.map(\.id))
        out.replacesEarlierPlan = true
        out.patch = patch
        out.studyGoal = goal
        out.startMinute = nil
        out.originalDay = .init(r)
        let touched = Set(out.moving + out.skipping + out.replacing + out.dropping + Array(out.resizing.keys) + out.untiming
                          + out.pins.map(\.taskID))
        out.originalTasks = r.tasks.filter { touched.contains($0.id) }
        out.awayToday = away

        out.changes += changes
        out.notes = out.changes + stays + notes + out.notes
        return CoachedDay(draft: out, goal: goal, studied: studied, placed: placed, unplaced: 0,
                          earlyPlaced: nil, question: nil)
    }



    func refused(_ problems: [String], _ conflict: String?, on day: LocalDay, in state: CoachPilotState, nowMinute: Int,
                         studied: Int, makeID: () -> UUID) throws -> CoachedDay {
        var out = try DayIntent().draft(on: day, in: state, nowMinute: nowMinute, ownerText: nil, makeID: makeID)
        out.problems = problems
        out.isReturned = true
        out.blockingConflict = ([conflict].compactMap { $0 } + problems.prefix(4)).joined(separator: " ")
        return CoachedDay(draft: out, goal: nil, studied: studied, placed: 0, unplaced: 0, earlyPlaced: nil,
                          question: out.blockingConflict)
    }


    static func hasBegun(_ t: CoachPilotState.TaskRecord, _ r: CoachPilotState.DayRecord, studyTimerRunning: Bool) -> Bool {
        t.module == Codes.module(.study) ? studyTimerRunning : r.accepted.contains { $0.started == t.id }
    }


    static func isOwnPlanWork(_ id: UUID) -> Bool { isPlanTaskID(id) || isCoachStudyID(id) }


    func whereabouts(_ r: CoachPilotState.DayRecord, nowMinute: Int) throws
        -> (patch: DayPatch, cameBack: Bool, question: String?, travelConflict: String?) {
        var question: String?
        var travelConflict: String?
        var patch = DayPatch(woke: r.woke, outing: r.outing, refused: r.refused ?? [], form: r.form.flatMap(PlanForm.init(rawValue:)) ?? .timed)
        if let woke { patch.woke = try Self.minute(woke) }
        if let form { patch.form = PlanForm(rawValue: form) ?? .timed }
        let cameBack = back == true || (place == "ev" && (r.outing.map { nowMinute >= $0.start } ?? false))
        if cameBack { patch.outing = nil }


        let prior = r.outing.flatMap { old -> DayOuting? in
            guard place == nil || place == old.kind.rawValue,
                  leave == nil || nowMinute < old.latest else { return nil }
            return old
        }
        let libraryEdit = prior?.worksThere == true && (travel != nil || breakFrom != nil || breakTo != nil)
        let retainReturn = prior != nil && (leave != nil || libraryEdit) && returnFrom == nil && returnBy == nil
        if !cameBack, place != nil && place != "ev" || returnBy != nil || returnFrom != nil || retainReturn {
            let kind: DayOuting.Kind = prior?.kind ?? (place == "staj" ? .internship : place == "kutuphane" ? .library : .other)



            let first = try returnFrom.map(Self.minute) ?? (retainReturn ? prior?.earliest : nil)
            let last = try returnBy.map(Self.minute) ?? (retainReturn ? prior?.latest : nil)






            let from = try leave.map(Self.minute) ?? prior?.start ?? max(nowMinute, 0)
            let lessons: [(Int, Int)] = tasks.filter { Self.isLesson($0.title, area: $0.area) }.compactMap { t in (try? t.start.map(Self.minute)).flatMap { $0 }.map { ($0, $0 + t.minutes) } }
                + fixed.filter { Self.isLesson($0.title, area: nil) }.compactMap { f in
                    guard let a = try? Self.minute(f.start), let b = try? Self.minute(f.end) else { return nil }
                    return (a, b)
                }



            let retold = leave != nil || returnFrom != nil || returnBy != nil



            var standing: [(Int, Int)] = []
            if whole != true {
                for l in r.locks {
                    let isLesson: Bool = r.tasks.contains { (t: CoachPilotState.TaskRecord) -> Bool in t.id == l.taskID && t.module == Codes.module(.study) }
                    let isDone: Bool = r.completed.contains { $0.taskID == l.taskID }
                    if isLesson, !isDone { standing.append((l.start, l.end)) }
                }
            }
            let inside = (last ?? first).map { back in (lessons + (prior?.studies == true ? standing : [])).contains { from < $0.1 && $0.0 < back } } == true
            let studies = kind == .other && ((!retold && prior?.studies == true) || inside)
            let works = kind == .library || studies
            let there = works ? max(nowMinute - max(travel ?? 0, 0), 0) : max(nowMinute, 0)
            let start = try leave.map(Self.minute) ?? prior?.start ?? there
            if let latest = last ?? first {
                let earliest = min(first ?? latest, latest)
                let keepBreak = breakFrom == nil && breakTo == nil &&
                    (prior?.breakStart ?? start) >= start && (prior?.breakEnd ?? 0) <= earliest
                let newBreakStart = try breakFrom.map(Self.minute) ?? (breakTo != nil ? prior?.breakStart : nil)
                let newBreakEnd = try breakTo.map(Self.minute) ?? (breakFrom != nil ? prior?.breakEnd : nil)
                var outing = DayOuting(kind: kind, start: start, earliest: earliest, latest: max(first ?? latest, latest),
                                       breakStart: keepBreak ? prior?.breakStart : newBreakStart,
                                       breakEnd: keepBreak ? prior?.breakEnd : newBreakEnd,
                                       travel: travel ?? prior?.travel)
                if studies { outing.studies = true }
                let place = kind == .library ? "Kütüphane" : "Dışarıdaki çalışma"
                do { try outing.validate() } catch { throw Problem.fixedOrder(kind.title) }


                if works, let from = outing.breakStart, let to = outing.breakEnd {
                    let way = outing.travel ?? 0
                    if from < start + way || to > earliest - way {
                        travelConflict = "\(place) molası (\(TodayText.clock(from))–\(TodayText.clock(to))) yol veya dönüş saatiyle çakışıyor. Hangi saati değiştirelim?"
                        outing.breakStart = nil
                        outing.breakEnd = nil
                    }
                }
                if works, travelConflict == nil {


                    if let way = outing.travel, way > 0, earliest - start <= 2 * way {
                        travelConflict = "\(kind == .library ? "Kütüphaneye" : "Çalışacağın yere") gidiş ve dönüş toplam \(TodayText.duration(2 * way)). Çalışmaya zaman kalmıyor. Çıkışı mı, dönüşü mü değiştirelim?"
                    } else if !keepBreak, breakFrom == nil, breakTo == nil,
                              let from = prior?.breakStart, let to = prior?.breakEnd,
                              from < outing.latest, start < to, to > nowMinute {


                        travelConflict = "Önceki mola (\(TodayText.clock(from))–\(TodayText.clock(to))) yeni \(kind == .library ? "kütüphane" : "dışarı") saatlerine sığmıyor. Molayı ne zamana alalım?"
                    }
                }
                patch.outing = outing
            } else if fixed.isEmpty {
                question = "Eve yaklaşık kaçta dönersin?"
            }
        }
        return (patch, cameBack, question, travelConflict)
    }
}

extension CoachPilotState {




    func changedByHand(_ t: TaskRecord, on day: LocalDay) -> Bool {
        let r = record(for: day)
        guard let lock = r.locks.first(where: { $0.taskID == t.id }) else { return false }
        func place(_ a: AcceptedRecord, _ id: UUID) -> [Int]? {
            guard let task = a.input.tasks.first(where: { $0.id == id }) else { return nil }
            let l = a.input.locks.first { $0.taskID == id }
            return [task.minutes, l?.start ?? -1, l?.end ?? -1]
        }
        guard let at = Self.effectivePosition(in: r.accepted), let current = place(r.accepted[at], t.id) else { return true }
        if current != [t.minutes, lock.start, lock.end] { return true }
        var i = at
        while i > 0, place(r.accepted[i - 1], t.id) == current { i -= 1 }
        guard i > 0 else { return false }
        let made = r.accepted[i], before = r.accepted[i - 1]
        let ids = made.input.tasks.map(\.id)
        return made.replaced == nil && made.restores == nil && Set(ids) == Set(before.input.tasks.map(\.id))
            && ids.filter { place(made, $0) != place(before, $0) }.count == 1
    }
}
