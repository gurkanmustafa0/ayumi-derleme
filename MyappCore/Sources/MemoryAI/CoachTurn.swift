import Foundation
import SharedKernel


public struct CoachTurn: Sendable {
    private let line: String
    private let raw: String

    public init(_ text: String) {
        raw = text
        line = " " + CoachStance.folded(text) + " "
    }

    private func has(_ phrases: String...) -> Bool {
        phrases.contains { line.contains(" " + $0 + " ") }
    }



    var remainingPages: ClosedRange<Int>? {
        guard !raw.contains("?"), has("tekrara ayirdigim sure", "tekrar yarim kaldi", "tekrar yetismedi"),
              !has("bitirmedim", "degil", "sanirim", "galiba") else { return nil }
        let parts = line.split(separator: " ")
        let numbers = parts.indices.filter { parts[$0].allSatisfy(\.isNumber) }
        guard numbers.count == 3, numbers[1] == numbers[0] + 1, numbers[2] == numbers[1] + 2,
              parts[numbers[1] + 1] == "arasinda",
              let first = Int(parts[numbers[0]]), let last = Int(parts[numbers[1]]),
              let done = Int(parts[numbers[2]]), 0 < first, first <= done, done < last, last <= 9999 else { return nil }
        let suffix = parts.dropFirst(numbers[2] + 1).map(String.init)
        guard suffix == ["bitirdim"] || (suffix.count == 2 && ["yi","yu","i","u"].contains(suffix[0]) && suffix[1] == "bitirdim") else { return nil }
        return (done + 1)...last
    }




    var arithmeticNote: String? {
        var facts: [String] = []
        if let pages = remainingPages {
            facts.append("Son biten sayfa gerçekten belirtilen sayfaysa kalan aralık \(pages.lowerBound)–\(pages.upperBound) (iki uç dahil).")
        }
        if has("her gun", "gunluk") && has("ingilizce", "konusalim") && !raw.contains("?") {
            let words = line.split(separator: " ")
            let durations = words.indices.compactMap { i -> Int? in
                guard i > 0, ["dakika", "dk"].contains(words[i]), let n = Int(words[i - 1]), (1...1440).contains(n),
                      i < 2 || Int(words[i - 2]) == nil else { return nil }
                return n
            }
            if words.filter({ Int($0) != nil }).count == 1, durations.count == 1,
               let minutes = durations.first, !has("saat", "degil", "haric") {
                facts.append("Verilen süre gerçekten günlükse \(minutes) × 7 = haftalık \(7 * minutes) dakika.")
            }
        }
        guard !facts.isEmpty else { return nil }
        return "Aritmetik kontrol (yalnız bağlam doğruluyorsa geçerli; kayıt ya da plan onayı değildir): " + facts.joined(separator: " ")
    }

    private var temporary: Bool {
        has("bugun", "bugunluk", "bu haftalik", "bu hafta", "bu gece", "bu sefer", "bu aksam", "yarin", "sadece bu", "yalniz bu")
            && !has("kalici", "bundan sonra", "her zaman", "tum haftalar", "her hafta olsun", "her gun olsun")
    }

    private var reassignment: Bool {
        has("kaydetmistim", "kaydettigim", "sureye dahil", "o tekrardi", "zaten kayitli", "tekrar sayma", "ikinci kez ekleme")
    }

    private var uncertain: Bool {
        has("belki", "kesin degil", "net degil", "belli degil", "olabilir", "muhtemelen")
    }

    private var clinical: Bool {
        line.split(separator: " ").contains { w in
            ["hastane", "klinikt", "klinige", "poliklinik", "intorn", "staj", "nobet", "vizit", "acilde", "serviste"].contains { w.hasPrefix($0) }
        }
    }

    var reportsPastStop: Bool {
        if has("kapatmayi unuttum", "acik kalmis") { return true }
        guard has("biraktim", "birakmistim") else { return false }

        return line.range(of: #"\b(?:sayaci|sayac|kronometreyi|kronometre|dersi|calismayi|tusu|tus u|[0-9]{1,2}(?: [0-9]{2})?(?: ?(?:de|da|te|ta))?) (?:artik |erken |coktan )?birak(?:tim|mistim)\b"#,
                          options: .regularExpression) != nil
    }



    private var changeRequest: Bool {
        guard !has("sadece soruyorum", "bir sey yapma", "degisiklik yapma", "degistirme", "ekleme", "guncelleme", "koyma",
                   "ornek cumle", "diye sordu", "diye sorarsam", "diyen", "demedim") else { return false }
        return line.range(of: #"\b(?:(?:ekle|guncelle|duzenle)(?:yelim|sene|r misin|yebilir misin)?|koy(?:alim|sana|ar misin|abilir misin)?|planla(?:yalim|sana|r misin)?|(?:plani|plan) (?:yapalim|yap|degistirelim))\b"#,
                          options: .regularExpression) != nil
    }

    public var asksForPlanAlongsideQuestion: Bool {
        guard has("ne durumdayiz", "ne kadar kaldi", "bugun ne yaptik", "nasil gidiyorum",
                  "kac saat calistim", "kac dakika calistim", "ne kadar calistim", "ne onerirsin",
                  "boslugum var", "ne yapabilirim", "yetisir miyim", "yetisecek mi"),
              has("tus", "plani", "plan", "planimi", "plana", "ders", "calisma", "saat", "dakika", "dk",
                  "bateri", "spor", "antrenman", "aksama", "planlayalim"),
              !has("kaydet", "isle", "hatirla", "unutma", "isaretle", "tamamla") else { return false }
        return changeRequest
    }


    public var refusesChanges: Bool {
        has("sadece soruyorum", "bir sey yapma", "degisiklik yapma")
    }



    public var refusesPlan: Bool {
        has("plan yapma", "plani degistirme", "plana ekleme")
    }



    public var conversationOnly: Bool {
        if asksForPlanAlongsideQuestion { return false }
        return refusesChanges || refusesPlan || readsAsTalk
    }

    private var readsAsTalk: Bool {
        if has("kaydet", "ekle", "unutma", "hatirla", "kaldir", "iptal et", "guncelle", "isaretle", "tamamla", "plan yap", "duzenle", "planla", "degistir", "cikar", "sil", "baslat", "durdur", "yaz", "isle") { return false }
        if has("ne kadar calistim", "kac saat calistim", "kac dakika calistim", "ne kadar su ictim",
               "ne kadar yedim", "bugun ne yaptim", "bugun gitmesem", "bugun atlasam") { return true }
        if has("kaydettim", "calistim", "yedim", "ictim", "yaptim", "uyandim", "bitti", "aldim", "gittim", "tamamladim", "bitirdim") { return false }
        if has("moralim cok bozuk", "dertleselim", "icimi dokmek istiyorum", "gozumde buyuyor") { return true }
        if has("ne durumdayiz", "ne kadar kaldi", "nasil gidiyorum", "bugun ne yaptik", "ne kadar calistim",
               "neden sporu", "yetisecek mi", "yetisir miyim", "gitmesem", "atlasam", "gecelim mi",
               "ne onerirsin", "boslugum var", "tekrar edeyim mi", "ne yapabilirim") { return true }
        return false
    }

    public var transient: Bool {
        temporary && has("daha onemli", "oncelikli", "onceligim", "bu haftalik", "bugunluk", "bu sefer",
                         "erisimim var", "gidebilirim", "daha onem veriyorum")
            && !has("hatirla", "unutma", "aklinda tut")
    }

    public var mealSuggestion: Bool {
        let food = line.split(separator: " ").contains { token in
            ["yemek", "yemeg", "pilav", "tavuk", "makarna", "balik", "et", "omlet", "corba", "salata",
             "kahvalti", "ogun", "smoothie", "yogurt", "yumurta", "sandvic", "tost"].contains(String(token))
        }
        return has("yesem mi", "yiyeyim mi", "yesek mi", "pisireyim mi", "pisirsem mi", "ne yesem")
            || (food && has("yapayim mi", "yapsam mi", "yapsak mi", "yapsam nasil olur", "yapalim mi", "olur mu", "ne yapayim"))
    }

    public var needsReview: Bool {
        asksForPlanAlongsideQuestion || uncertain || has("sayac acmamisim", "sayaci acmamisim", "sayaci unuttum", "sayac acmayi unuttum",
                         "acik kalmis", "hatirlayamadim", "kaydetmis miydim", "yanlis defterime ekle")
    }



    private static let studyTokens = try! NSRegularExpression(
        pattern: #"\p{L}+|[0-9]+(?:[.,:][0-9]+)*|[,.;!?\n]"#
    )

    private struct Duration {
        let span: Range<Int>
        let minutes: Int
    }

    private static func durations(_ words: [String]) -> [Duration] {
        let names = ["bir": 1, "iki": 2, "uc": 3, "dort": 4, "bes": 5, "alti": 6,
                     "yedi": 7, "sekiz": 8, "dokuz": 9, "on": 10]
        let pieces: [Duration] = words.indices.compactMap { unit in
            let hours = ["saat", "sa"].contains(words[unit])
            guard unit > 0, hours || ["dakika", "dk"].contains(words[unit]) else { return nil }
            let half = words[unit - 1] == "bucuk"
            let start = unit - (half ? 2 : 1)
            guard start >= 0, !half || hours else { return nil }


            if start > 0 {
                let prior = words[start - 1]
                if prior.first?.isNumber == true || names[prior] != nil { return nil }
            }
            let amount = words[start]
            let minutes: Int
            if let n = names[amount] ?? Int(amount), (1...720).contains(n) {
                minutes = hours ? n * 60 + (half ? 30 : 0) : n
            } else {


                let parts = amount.split(whereSeparator: { $0 == "," || $0 == "." })
                guard hours, !half, parts.count == 2, parts[1].count <= 2,
                      amount.contains(",") || parts[1].count == 1,
                      let h = Int(parts[0]), (0...12).contains(h), let f = Int(parts[1]) else { return nil }
                let divisor = parts[1].count == 1 ? 10 : 100
                guard f * 60 % divisor == 0 else { return nil }
                minutes = h * 60 + f * 60 / divisor
            }
            guard (1...720).contains(minutes) else { return nil }
            return Duration(span: start..<(unit + 1), minutes: minutes)
        }


        var combined: [Duration] = []
        for part in pieces {
            if let prev = combined.last, prev.span.upperBound == part.span.lowerBound {
                guard ["saat", "sa"].contains(words[prev.span.upperBound - 1]),
                      ["dakika", "dk"].contains(words[part.span.upperBound - 1]),
                      prev.minutes % 60 == 0, part.minutes < 60, prev.minutes + part.minutes <= 720 else { return [] }
                combined.removeLast()
                combined.append(Duration(span: prev.span.lowerBound..<part.span.upperBound, minutes: prev.minutes + part.minutes))
            } else { combined.append(part) }
        }
        return combined
    }



    private var namedTUS: Int? {
        guard !has("calismadim", "calisamadim", "calismayacagim", "calisacagim", "calisacagiz", "yarin", "saatim var"),
              !raw.contains("?") else { return nil }
        let tokens = Self.studyTokens.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)).compactMap { m -> String? in
            guard let range = Range(m.range, in: raw) else { return nil }
            let word = String(raw[range])
            return word.first?.isLetter == true ? CoachStance.folded(word) : word
        }
        let explicit = tokens.contains("tus")
        let label = explicit ? "tus" : "ders"
        guard tokens.filter({ $0 == label }).count == 1 else { return nil }
        let clauses = tokens.split { [",", ".", ";", "!", "\n"].contains($0) }
        guard let clause = clauses.first(where: { $0.contains(label) }) else { return nil }
        let words = Array(clause)
        guard let i = words.firstIndex(of: label),
              !words.contains(where: { ["demedim", "degil", "planliyorum", "planladim", "calismamistim",
                                        "calismadim", "calismayi", "calissam", "calismak"].contains($0) }) else { return nil }
        let durations = Self.durations(words)
        if !explicit {
            guard durations.count == 1, words.dropFirst(i + 1).first == "calistim",
                  !words.contains(where: { $0.hasPrefix("sinav") || $0.hasPrefix("teorik") || $0.hasPrefix("vizit") }) else { return nil }


            if CoachTurn(words.joined(separator: " ")).clinical {
                let before = words.prefix(min(i, durations[0].span.lowerBound))
                guard before.contains(where: { ["sonra", "sonrasi", "sonrasinda", "ardindan", "arasinda", "molasinda", "bitince", "cikinca"].contains($0) }) else { return nil }
            }
        }
        let suffix = words.dropFirst(i + 1).first.map { ["a", "u", "ta", "icin"].contains($0) } ?? false
        let matches = durations.filter { $0.span.upperBound == i || $0.span.lowerBound == i + (suffix ? 2 : 1) }
        guard let match = matches.first, matches.count == 1 else { return nil }
        if match.span.upperBound == i {

            let before = words.prefix(match.span.lowerBound).last
            if before?.hasPrefix("sinav") == true || before == "staja" || before == "nobete" { return nil }
            if suffix && words.dropFirst(i + 2).first == "da" { return nil }
        }


        let after = words.dropFirst(max(i + 1, match.span.upperBound))
        let completion = after.prefix { !["sonra", "ardindan", "ama", "fakat"].contains($0) }
        let finished = completion.contains { ["calistim", "bitirdim", "tamamladim", "cozdum", "doldurdum"].contains($0) }
        guard finished || words.contains("kaydet") || words.contains("ekle") else { return nil }
        return match.minutes
    }



    private var pieces: [(line: String, asks: Bool, did: Bool)] {

        raw.replacingOccurrences(of: #"([0-9])[.,]([0-9])"#, with: "$1ondalik$2", options: .regularExpression)
            .replacingOccurrences(of: "?", with: "?\n").replacingOccurrences(of: #"(?i)\s+(?:ve|ama|sonra|fakat)\s+"#, with: ",", options: .regularExpression)
            .split(whereSeparator: { ",.!;\n".contains($0) }).map { part -> (line: String, asks: Bool, did: Bool) in
                let words = CoachStance.folded(String(part)).split(separator: " ").map(String.init)
                let asks = part.contains("?") || words.contains { $0.hasPrefix("kac") && $0.count < 7 || ["ne", "nasil", "neden", "hangi", "mi", "mu", "miyim", "muyum"].contains($0) }
                let did = words.contains { w in
                    w.count > 4 && !w.hasSuffix("medim") && !w.hasSuffix("madim")
                        && w.range(of: #"(?:[dt][iu][mk])$"#, options: .regularExpression) != nil
                        || ["bitti", "tamam", "kaydet", "isle"].contains(w)
                }
                return (" " + words.joined(separator: " ") + " ", asks, did && !asks)
            }
    }


    private static func topic(_ c: CoachCommand) -> [String] {
        switch c.kind {
        case .logStudy, .logSchoolStudy, .completeReview: return ["calis", "ders", "tus", "coz", "oku", "doldur", "tekrar"]
        case .practice: return c.string("area") == "ingilizce" ? ["ingilizce"] : ["bateri", "davul", "cald"]
        case .workoutDone, .logExercise: return ["spor", "antrenman", "idman", "kost", "yuru", "set "]
        case .addWater: return ["su ", "ict", "icm"]
        case .sleep: return ["uyu", "yat", "kalk", "uyan", "uyku"]
        case .addMeal, .addRecipeMeal: return ["yed", "ict", "ogun", "yemek", "kalori"]
        case .logWeight: return ["tart", "kilo", "yag"]
        case .logMeasure: return ["olc", "olct", "bel", "kilo"]
        case .addWrongQuestion: return ["yanlis"]
        default: return []
        }
    }




    private static func deeds(_ c: CoachCommand) -> [String]? {
        let write = ["kaydet", "isle", "ekle", "yaz", "isaretle"]
        let done = write + ["yapt", "ettim", "ettik", "bitti", "bitir", "tamam", "hallet", "cikard", "girdim", "koydum", "surdu"]
        switch c.kind {
        case .logStudy, .logSchoolStudy, .completeReview: return done + ["calist", "cozd", "okud", "doldurd", "izled", "gectim", "dinled"]
        case .practice: return done + ["cald", "calist", "konust", "okud", "izled", "yazd", "dinled"]
        case .workoutDone, .logExercise: return done + ["kost", "yurud", "gitt", "calist", "kaldird", "bastim", "cekt"]
        case .addWater: return write + ["ict", "bitird", "tukett"]
        case .sleep: return write + ["uyud", "uyand", "yatt", "yattim", "kalkt", "dald"]
        case .logWeight, .logMeasure: return write + ["tartild", "geldi", "cikti", "indi", "dustu", "oldu", "olct", "kaldi", "verdi", "aldi", "gordu"]
        case .addWrongQuestion: return done + ["cozd", "isaretled"]
        default: return nil
        }
    }




    private static func tells(_ p: (line: String, asks: Bool, did: Bool), _ c: CoachCommand, topic: [String]) -> Bool {
        let words = p.line.split(separator: " ").map(String.init)
        let named = words.indices.filter { i in
            topic.contains { (" " + words[i] + " ").hasPrefix(" " + $0) }
                && !(words.indices.contains(i + 1) && ["icin", "hakkinda", "konusunda", "yuzunden", "diye", "ile"].contains(words[i + 1]))
        }
        guard !p.asks, !named.isEmpty else { return false }
        guard let deeds = Self.deeds(c) else {
            return p.did && !words.contains { w in ["unutt", "ertele", "iptal", "vazgec", "atlad", "kacird", "planlad", "dusund", "basla"].contains { w.hasPrefix($0) } }
        }
        let said = words.contains { w in w.count > 2 && deeds.contains { w.hasPrefix($0) } }
        return p.did && said
    }









    private func measured(_ field: String, _ c: CoachCommand) -> [Double]? {
        let others = ["lira", "tl", "ml", "dk", "dakika", "saat", "gram", "gr", "sayfa", "soru", "tane", "adet", "yas", "puan", "yil", "ay", "gun", "hafta", "kcal", "kalori"]
        let elsewhere = (c.string("date") == nil ? ["dun", "onceki", "once", "gecen"] : []) + ["eskiden", "hedef", "istiyorum", "olmak", "olsam", "olmali", "degil", "degildi", "sanirim", "belki"]
        let deeds = Self.deeds(c) ?? [], weight = c.kind == .logWeight
        func thing(_ w: String) -> String? {
            if let side = ["sagkol", "solkol"].first(where: w.hasPrefix) { return side }
            if ["bel", "beli", "belim", "belimi"].contains(w) { return "bel" }
            return [("yag", "yag"), ("kilo", "kilo"), ("kg", "kilo"), ("tart", "kilo"), ("boyn", "boyun"), ("boyun", "boyun"), ("kalc", "kalca"),
                    ("gogs", "gogus"), ("gogus", "gogus"), ("kolum", "kol"), ("bacak", "bacak"), ("bacag", "bacak")].first { w.hasPrefix($0.0) }?.1
        }
        func number(_ w: String) -> (value: Double, unit: String)? {
            let digits = w.prefix { $0.isNumber }, rest = w.dropFirst(digits.count)
            guard !digits.isEmpty else { return nil }
            guard rest.hasPrefix("ondalik") else { return Double(digits).map { ($0, String(rest)) } }
            return Double(digits + "." + rest.dropFirst(7).prefix { $0.isNumber }).map { ($0, "") }
        }
        var beside: [Double] = [], after: [Double] = [], loose: [Double] = []
        var named = false, numbers = false
        for p in pieces {
            let words = p.line.replacingOccurrences(of: " sag kol", with: " sagkol").replacingOccurrences(of: " sol kol", with: " solkol")
                .split(separator: " ").map(String.init)
            let things = words.map(thing)
            named = named || things.contains { $0 != nil && (weight ? $0 == field : true) }
            let said = words.contains { w in deeds.contains { w.hasPrefix($0) } }
            let counts = !p.asks && !(p.did && !said) && !words.contains { w in elsewhere.contains { w.hasPrefix($0) } }
            let bare = words.allSatisfy { $0.first?.isNumber == true || ["kg", "kilo", "cm"].contains($0) || Self.ones[$0] != nil || Self.isSpelled($0) }
            var taken: String?, i = 0
            while i < words.count {
                defer { i += 1 }
                var value: Double, unit = ""
                if let n = number(words[i]) { (value, unit) = n }
                else if let n = Self.spelled.first(where: { $0.key == words[i] })?.value {

                    value = n
                    if words.indices.contains(i + 1), let one = Self.ones[words[i + 1]] { value += one; i += 1 }
                } else { continue }
                numbers = true
                let next = words.indices.contains(i + 1) ? words[i + 1] : ""
                guard counts, !others.contains(where: { u in [next, unit].contains { u.count < 3 || $0.count < 3 ? $0 == u : $0.hasPrefix(u) } }) else { continue }

                let before = things[..<i].last { $0 != nil }.flatMap { $0 }
                let of = ["kg", "kilo"].contains(next) || ["kg", "kilo"].contains(unit) ? "kilo" : before != nil && before != taken ? before : thing(next)
                if let of { taken = of; if of == field { beside.append(value) } }
                else if said || bare { after.append(value) } else { loose.append(value) }
            }
        }
        if !beside.isEmpty { return beside }

        if field == "yag" { return named || numbers ? [] : nil }
        if named { return after }
        return numbers ? after + loose : nil
    }


    private func doubtsMeasure(_ c: CoachCommand, asks: Bool) -> String? {
        let asked = "Bunu yaptığını yazmadın, bir şey sordun; gerçekten yaptıysan işaretle."
        let field = c.kind == .logWeight ? "kilo" : CoachStance.folded(c.string("metric") ?? "").replacingOccurrences(of: " ", with: "")
        let wanted = [(field, c.amount ?? c.number("kg")), ("yag", c.kind == .logWeight ? c.number("fat") : nil)]
        var none = false
        for (field, value) in wanted where value != nil || field != "yag" {
            guard let his = measured(field, c) else { none = true; continue }
            if let value, his.contains(where: { abs($0 - value) < 0.05 }) { continue }
            if value == nil, !his.isEmpty { continue }
            return asks && his.isEmpty ? asked : "Bu değeri bu ölçüm için yazmadın; doğruysa işaretle."
        }
        return none && asks ? asked : nil
    }
    private static let spelled: KeyValuePairs<String, Double> = ["otuz": 30, "kirk": 40, "elli": 50, "altmis": 60, "yetmis": 70, "seksen": 80, "doksan": 90, "yuz": 100]
    private static func isSpelled(_ w: String) -> Bool { spelled.contains { $0.key == w } }
    private static let ones: [String: Double] = ["bir": 1, "iki": 2, "uc": 3, "dort": 4, "bes": 5, "alti": 6, "yedi": 7, "sekiz": 8, "dokuz": 9]

    private static let notTold = "Sözünde geçiyor ama yaptığını yazmadın; gerçekten yaptıysan işaretle."





    private func lacksHisWord(_ c: CoachCommand) -> String? {

        let all = pieces, topic = Self.topic(c) + CoachStance.folded(c.cleanTitle ?? "").split(separator: " ")
            .filter { $0.count > 2 }.map { String($0.prefix(4)) }
        let study = [.logStudy, .logSchoolStudy, .completeReview].contains(c.kind)
        func about(_ line: String) -> Bool {

            topic.contains { line.contains(" " + $0) } && !(study && (line.contains(" ingilizce") || line.contains(" bateri")))
        }
        let asks = all.contains { $0.asks && $0.line.range(of: #"(?:[dt][iu][mk]|mis[iu]m) "#, options: .regularExpression) != nil } || readsAsTalk
        let asked = "Bunu yaptığını yazmadın, bir şey sordun; gerçekten yaptıysan işaretle."
        if [.logWeight, .logMeasure].contains(c.kind) { return doubtsMeasure(c, asks: asks) }
        let told = all.contains { about($0.line) && Self.tells($0, c, topic: topic) }
        if asks { return told ? nil : asked }
        let named = all.contains { !$0.asks && $0.did && about($0.line) }


        guard !told, named, !raw.contains(where: \.isNumber) else { return nil }
        return Self.notTold
    }










    private func meals(_ titles: [String]) -> [(line: String, eaten: Bool, ahead: Bool, other: Bool)] {
        var out: [(line: String, eaten: Bool, ahead: Bool, other: Bool)] = [], open = 0
        let foods = titles.reduce(into: Set<String>()) { $0.formUnion(Self.mealNames($1)) }
        func food(_ w: String) -> Bool { foods.contains { w.hasPrefix($0) } }
        let named = Set(titles.flatMap { CoachStance.folded($0).split(separator: " ").map(String.init) })



        func apart(_ w: String) -> Bool {
            ["yerine", "haric", "haricinde", "disinda", "degil", "degildi", "olmadan", "olmaksizin"].contains(w)
                || w.range(of: #".m[ae](?:d[ae]n|d[iu]g.*|m[ae]k.*)$"#, options: .regularExpression) != nil && !food(w)
                || food(w) && !named.contains(w) && w.range(of: #"s[iu]z$"#, options: .regularExpression) != nil
        }
        func verb(_ w: String) -> Bool {
            ["var", "yok"].contains(w) || apart(w) || !food(w) && !["simdi", "hadi", "haydi", "kendi", "kendim", "yedi", "yardim", "adim", "tamam"].contains(w)
                && w.range(of: #".(?:d[iu](?:[mnk]|n[iu]z|l[ae]r)?|[pcskft]t[iu]|t[iu](?:[mk]|n[iu]z|l[ae]r)|[iu]yor.*|m[ae]m|m[ae]z.*|m[ae]y[iu]z|[aeiu]r[iu][mz]|m[iu]s(?:[iu][mz]|t[iu].*|l[ae]r)?|m[ae]l[iu]y.*|[iu]p|ken|[iu]nca|ince)$"#, options: .regularExpression) != nil
        }
        func plain(_ w: String) -> Bool {
            food(w) || w.first?.isNumber == true || w.count < 3 || Self.ones[w] != nil || Self.timeWords.contains { w.hasPrefix($0) }
                || ["yarim", "kalori", "kcal", "bardak", "dilim", "kasik", "avuc", "bugun", "iste"].contains(w)
        }
        let parts = pieces.flatMap { p -> [(line: String, asks: Bool, did: Bool)] in
            var out: [(line: String, asks: Bool, did: Bool)] = [], words: [String] = []
            func close() {
                guard let last = words.last else { return }
                out.append((" " + words.joined(separator: " ") + " ", p.asks, words.contains(where: verb) || words.contains(where: food) && !plain(last)))
                words = []
            }
            let all = p.line.split(separator: " ").map(String.init)
            for (i, w) in all.enumerated() {

                let count = w == "yedi" && all.indices.contains(i + 1) && (Self.timeWords.contains { all[i + 1].hasPrefix($0) } || food(all[i + 1]))
                words.append(w == "yedi" && !count && i > 0 ? "yedirdi" : w)
                if verb(words[words.count - 1]) { close() }
            }
            close()
            return out
        }
        for p in parts {
            let words = p.line.split(separator: " ").map(String.init)
            let ahead = p.asks || words.contains { w in
                w != "aksam" && w.range(of: #"[ae]ca[gk]|ece[gk]|(?:[ae]y[iu]m|s[ae]m)$"#, options: .regularExpression) != nil
                    || ["planla", "koy", "ekle", "yaz", "oner", "hazirla", "hatirlat", "ayarla", "yerim", "icerim", "istiyorum", "lazim"].contains(w)
            }
            let eaten = !ahead && (words.contains { ["yedim", "ictim", "tukettim", "yedik", "ictik", "yiyip", "icip", "yerken", "icerken", "yemistim", "icmistim"].contains($0) }
                || words.contains { $0.hasPrefix("kahvalti") } && words.contains { ["yaptim", "ettim", "yaptik", "ettik"].contains($0) })

            if eaten, let last = out.indices.last, words.allSatisfy({ $0.count < 3 || ["yedim", "yedik", "sonra", "onu", "hepsini", "bunu"].contains($0) }) {
                out[last].eaten = true; out[last].other = false
            }
            out.append((p.line, eaten, ahead, p.did && !eaten))
            guard eaten || ahead || p.did else { continue }
            if eaten { for i in open..<out.count { out[i].eaten = true } }
            open = out.count
        }
        return out
    }

    private static func mealNames(_ title: String) -> Set<String> {
        Set(CoachStance.folded(title).split(separator: " ").filter { $0.count > 2 }.map { String($0.prefix(4)) }).subtracting(timeWords)
    }
    private static let timeWords: Set<String> = ["saba", "ogle", "aksa", "gece", "kahv", "yeme", "ogun", "porsi", "pors", "bugu", "taba", "adet", "gram", "dili", "tane", "kase", "bard"]




    private func tellings(_ names: Set<String>, of titles: [String]) -> Int {
        func slots(_ line: String) -> Set<Int> {
            Set([(" sabah", 1), (" kahvalti", 1), (" ogle", 2), (" ikindi", 3), (" aksam", 4), (" gece", 5)].filter { line.contains($0.0) }.map(\.1))
        }


        let said = meals(titles), ate = said.contains(where: \.eaten), all = said.map { (line: $0.line, counts: ate ? $0.eaten : !$0.ahead) }
        func times(_ i: Int) -> Int {
            var at = slots(all[i].line), j = i - 1

            while j >= 0, !slots(all[j].line).isEmpty, all[j].line.split(separator: " ").count == 1 { at.formUnion(slots(all[j].line)); j -= 1 }
            let often = [(" iki ", 2), (" 2 ", 2), (" uc ", 3), (" 3 ", 3)].first { n in
                ["kere", "kez", "defa", "sefer", "ogun"].contains { all[i].line.contains(n.0 + $0) }
            }?.1 ?? 1
            return max(1, at.count, often)
        }
        if names.isEmpty { return all.reduce(into: Set<Int>()) { if $1.counts { $0.formUnion(slots($1.line)) } }.count }
        return all.indices.filter { i in all[i].counts && names.contains { all[i].line.contains(" " + $0) } }.reduce(0) { $0 + times($1) }
    }





    private func outnumbers(_ title: String, of titles: [String]) -> Bool {
        let names = Self.mealNames(title)
        if names.isEmpty { return titles.count > max(1, tellings([], of: titles)) }
        return names.contains { food in titles.filter { Self.mealNames($0).contains(food) }.count > max(1, tellings([food], of: titles)) }
    }





    public func saysEaten(_ title: String, of titles: [String]) -> Bool {
        guard CoachPrompt.reportsIntake(raw) else { return false }
        let names = Self.mealNames(title)
        let named = meals(titles).filter { p in names.contains { p.line.contains(" " + $0) } }
        return !named.isEmpty && named.allSatisfy(\.eaten) && !outnumbers(title, of: titles) && wrote(names)
    }

    private func wrote(_ names: Set<String>) -> Bool { names.allSatisfy { line.contains(" " + $0) } }





    private func doubtsMeal(_ c: CoachCommand, among all: [CoachCommand]) -> String? {
        let title = c.cleanTitle ?? "", names = Self.mealNames(title)
        let titles = all.filter { $0.kind == .addMeal || $0.kind == .addRecipeMeal }.map { $0.cleanTitle ?? "" }
        let no = "Bu öğünü yediğini sözünden çıkaramadım."
        if saysEaten(title, of: titles) { return nil }
        let named = names.filter { line.contains(" " + $0) }
        let known = c.kind == .addRecipeMeal ? names.isEmpty || !named.isEmpty : named.count == names.count
        guard known else { return no }




        let said = meals(titles), short = !said.contains(where: \.other)
        let foods = named.isEmpty ? [""] : Array(named)
        guard foods.allSatisfy({ food in short || said.contains { $0.eaten && (food.isEmpty || $0.line.contains(" " + food)) } }) else { return no }
        if !said.contains(where: \.ahead) {
            return outnumbers(title, of: titles) ? "Bir öğün yazdın ama burada birden çok kayıt var; doğru olanı işaretle." : nil
        }
        let of = said.filter { p in named.contains { p.line.contains(" " + $0) } }
        return c.kind == .addRecipeMeal && !of.isEmpty && of.allSatisfy(\.eaten) && !outnumbers(title, of: titles) ? nil : no
    }






    private func doubt(_ command: CoachCommand, beside all: [CoachCommand], today: LocalDay? = nil) -> String? {
        switch command.kind {
        case .logStudy:
            if reassignment || (has("hedeften duselim", "hedeften dus", "hedeften cikar") && !has("kaydet", "ekle")) {
                return "Bu süre zaten kayıtlı olabilir; yaparsan toplama bir daha eklenir."
            }
            if clinical {
                guard let confirmed = namedTUS, command.minutes == confirmed else {
                    return "Bu sürenin ne kadarı TUS, ne kadarı staj, sözünden kesin değil."
                }
            }
            if has("calismadim", "calisamadim", "calisacagim", "calisirim", "video kaldi", "videom kaldi", "calismayi planliyorum"),
               !has("calistim", "tamamladim", "doldurdum", "cozdum") {
                return "Bu çalışmayı henüz yapmamış olabilirsin."
            }
        case .completeReview:
            if has("yarim kaldi", "tekrara ayirdigim sure bitti", "tekrar yetismedi", "bitiremedim") {
                return "Tekrar yarım kalmış olabilir; yaparsan tamamlandı sayılır."
            }
        case .setWorkoutTarget, .setStudyGoal, .setTimeRules, .setWakeWindow, .removeRoutine, .addRoutine:
            if temporary && !(command.kind == .addRoutine && has("her gun", "her hafta") && !has("bu haftalik", "sadece bugun")) {
                return "Sözün geçici gibi; bu ise kalıcı ayarı değiştirir."
            }
        case .practice:
            if has("her gun", "konusalim", "yapalim") && !has("yaptim", "calistim", "konustum", "kaydet", "ekle") {
                return "Bu pratiği henüz yapmamış olabilirsin."
            }
        case .editStudyRecord:
            if reassignment { return "Yalnız dağılımı anlatmış olabilirsin; bu, kaydın toplam süresini değiştirir." }
        case .addFixedBlock:
            if temporary && (command.string("scope") == "hergun" || command.args["days"] != nil) {
                return "Sözün tek günlük gibi; bu ise her haftaya eklenir."
            }
        case .removeFixedBlock:



            if temporary {
                let no = "Sözün tek günlük gibi; bu, söylediğinden fazlasını kaldırabilir."
                let todays = has("bugun", "bugunluk", "bu aksam")
                switch command.string("scope") {
                case "bugun":
                    if !todays || has("yarin") { return no }
                case "gun":
                    guard let today, let target = CoachCommand.day(command.date) else { return no }
                    let ahead = target.days(since: today)
                    let reach: ClosedRange<Int> = has("yarin") ? (todays ? 0...1 : 1...1) : todays || has("bu gece") ? 0...0 : 0...6
                    if !reach.contains(ahead) { return no }
                default:
                    return no
                }
            }
        case .studyTimer:






            if command.string("action") == "bitir", command.string("stoppedAt") != nil { return nil }
            if reportsPastStop || has("biraktim", "birakmistim") {
                return "Daha önce bıraktığını yazdın; bu, sayacı şu anki saatle kapatır."
            }
        case .addMeal, .addRecipeMeal:
            return doubtsMeal(command, among: all)
        case .addEvent:
            if uncertain, let title = command.cleanTitle {
                let terms = CoachStance.folded(title).split(separator: " ").filter { $0.count >= 4 }
                let clauses = raw.split(whereSeparator: { ",.!?\n;".contains($0) }).map { CoachTurn(String($0)) }
                let matches = clauses.filter { clause in terms.contains { clause.line.contains(" " + $0.prefix(4)) } }
                if matches.count != 1 || matches[0].uncertain { return "Bu etkinlik kesin olmayabilir." }
            }
        default: break
        }
        return nil
    }





    public func checked(_ review: CoachCommand.Review, today: LocalDay? = nil) -> CoachCommand.Review {
        var dropped = review.dropped
        var kept: [CoachCommand] = []
        var doubts: [Int: String] = [:]
        for original in review.kept {
            var item = original
            if item.kind == .removeFixedBlock, let title = item.cleanTitle, temporary,
               has("bugun", "bugunluk", "bu aksam"), !has("yarin") {
                item = CoachCommand(kind: .removeFixedBlock, title: title, args: ["scope": .string("bugun")])
            }
            if item.kind == .removeFixedBlock, let today, let target = CoachCommand.day(item.date), target < today {
                dropped.append("Günü geçmiş sabit zaman kaldırılmadı")
                continue
            }
            if clinical, item.kind == .logStudy, kept.contains(item) {
                dropped.append("Aynı TUS süresi ikinci kez eklenmedi")
                continue
            }



            if refusesPlan, item.changesPlan {
                dropped.append("Planı değiştirmememi istedin; yapılmadı: \(item.line())")
                continue
            }
            if let why = doubt(item, beside: review.kept, today: today) { doubts[kept.count] = why }


            else if item.isRecord, item.kind != .rememberNote, let why = lacksHisWord(item) { doubts[kept.count] = why }
            kept.append(item)
        }
        return .init(kept: kept, dropped: dropped, doubts: doubts)
    }
}
