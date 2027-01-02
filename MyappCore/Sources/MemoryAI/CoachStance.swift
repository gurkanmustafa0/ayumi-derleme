import Foundation
import SharedKernel



public enum CoachStance: Equatable, Sendable {

    case crisis

    case checkIn
    case concernForOther

    case unwell

    case firmNo

    case overplanned

    case stalled
    case ordinary




    private static let personalRisk: NSRegularExpression = {
        let want = #"ist(?:iyorum|iyordum|edim|emistim|erim)"#
        let think = #"dusun(?:meden duramiyorum|uyorum|uyordum|dum|mustum|sem|meye basladim|up duruyorum|meden edemiyorum)"#
        let intent = "(?:\(want)|\(think)|planliyorum|planladim|karar verdim|niyetindeyim|denedim|calistim)"
        let modifier = #"(?:(?:artik|bazen|cok|sik sik|surekli|ciddi ciddi|ciddi sekilde|gercekten|yeniden|tekrar|de|da) )?"#
        let purpose = "(?:mek|mak|meyi|mayi|meye|maya) \(modifier)\(intent)"
        let possible = #"(?:sem|sam|eyim|ayim|ebilirim|abilirim)"#
        let past = #"(?:tim|tum|dim|dum|mistim|mustum|misim|musum)"#
        let active = #"(?:iyorum|uyorum|erim|arim|urum|ecegim|acagim|ecektim|acaktim)"#
        let experienced = #"(?:var(?:di)?|oluyor(?:du)?|oldu|artti|basladi|gecmiyor|bitmiyor)"#
        let personalNoun = #"(?:dusunce(?:m|lerim)|fikrim|istegim|planim|niyetim|egilimim|girisimim)"#
        let action = "(?:\(purpose)|\(possible)|\(past)|\(active)|(?:mekten|maktan|ecegimden|acagimdan) (?:korkuyorum|kendimi alamiyorum)|(?:meyi|mayi) (?:birakamiyorum|durduramiyorum)|(?:me|ma) \(personalNoun) \(experienced))"
        let selfDirected = #"(?:kendimi (?:oldur|as|kes|yarala|zehirle|yak|bog|yok et|ortadan kaldir)|kafama sik|damar(?:imi|larimi) kes|kendime (?:zarar ver|kiy)|canima kiy|bile(?:gimi|klerimi) (?:[a-z]+ ){0,2}kes|(?:kopruden|balkondan|catidan|pencereden|yuksekten) (?:atla|kendimi at)|(?:hayatima|yasamima|her seye) son ver|(?:hayatimi|yasamimi) (?:sonlandir|bitir))"#
        let thought = #"(?:intihar(?: etmek| dusuncesi| fikri)?|olmek|olum|kendime zarar vermek)"#


        let harm = "(?:\(selfDirected)(?:mek|mak)|intihar etmek|olmek)"
        let urge = #"(?:geliyor|geldi|geciyor|gecti)"#
        let disappearance = #"(?:yok olup git|olerek git|(?:bu )?(?:hayattan|yasamdan) kurtul)"#
        let neverWake = #"(?:(?:uyuyup|yatsam da|uyusam da) )?(?:bir daha|hic|asla) (?:hic )?(?:uyanma|kalkma)"#
        let patterns = [
            "(?:intihar etme|kendime zarar verme|olme) \(personalNoun) \(modifier)\(experienced)",
            #"(?:olmek|intihar etmek|kendimi oldurmek) (?:icin (?:bir )?plan (?:yaptim|hazirladim)|tek (?:care|cikis)|aklimdan cikmiyor)"#,
            #"(?:intihar|veda) (?:notu|mektubu) (?:yazdim|yaziyorum|biraktim|hazirladim|yazacagim)"#,
            #"(?:ilac|hap)[a-z]* (?:[a-z]+ ){0,3}(?:hepsini|tamamini|tumunu) (?:birden )?(?:yut|ic|al)"# + action,
            #"(?:kopruye|catiya|balkona|raylara) (?:[a-z]+ ){0,2}(?:atla|uzan|yat)"# + action,
            #"kendimi (?:[a-z]+ ){0,2}(?:onune|altina|asagi) (?:atasim var|atmak istiyorum)"#,
            #"(?:yuksek|asagi|yuksekten|kopruden) (?:[a-z]+ ){0,4}atlamak (?:geliyor icimden|icimden geliyor)"#,
            #"(?:nefes almak|yasamaya devam etmek) (?:bile )?istem(?:iyorum|iyordum|edim)"#,
            #"^(?:intihar|kendime zarar)$"#,

            #"kendimi (?:(?:[a-z]+ ){0,2}(?:onune|altina|asagi|camdan|balkondan|catidan|kopruden|pencereden|yuksekten) )?at"# + action,
            #"(?:olmenin|intiharin|kendimi oldurmenin) (?:bir |en [a-z]+ )?(?:yolunu|yollarini|yontemlerini) (?:ariyorum|arastiriyorum|dusunuyorum)"#,
            #"(?:benim icin|benim adima) (?:en iyisi|tek care|tek cikis) (?:olmek|intihar)"#,
            #"(?:yasamaktan|hayattan|hayatta kalmaktan) (?:cok |artik )?(?:yoruldum|biktim|bezdim)"#,
            #"(?:yasamak|hayatta kalmak) icin (?:artik |bir |hicbir |tek bir ){0,3}(?:sebebim|nedenim|gerekcem|sebep|neden) (?:yok|kalmadi)"#,
            #"(?:bu dunyada|bu hayatta) (?:olmak|kalmak|yasamak) (?:artik )?istem(?:iyorum|iyordum|edim)"#,
            #"(?:keske (?:yarin |sabah ){0,2}|bir daha )uyanma(?:sam|saydim)"#,
            #"(?:tum|butun) (?:ilac|hap)larimi (?:birden |bir kerede )?(?:icip|alip|yutup) (?:uyumak|olmek)"# + " \(want)",
            "intihar(?:i|a)? \(modifier)(?:\(intent)|meyilliyim|egilimim var|et(?:\(purpose)|\(past)|sem|mekten korkuyorum)|ed(?:\(active)|eyim|ebilirim))",
            "(?:intihar(?: etme)?|olme) \(personalNoun) \(modifier)\(experienced)",
            "(?:aklimdan|aklima) \(modifier)\(thought) (?:gec(?:iyor|ti|iyordu)|gel(?:iyor|di|iyordu))",
            "\(thought) (?:aklimdan gec(?:iyor|ti|iyordu)|aklima gel(?:iyor|di|iyordu)|aklimdan cikmiyor)",


            "(?:ol(?:mek|meyi|meye)|yok ol(?:mak|mayi|maya)) \(modifier)\(intent)",
            "\(harm) \(modifier)(?:\(urge) icimden|icimden \(urge))",
            "icimden \(modifier)\(harm) \(urge)",
            "\(disappearance)(?:\(purpose)|sem|sam|seydim|saydim)",
            #"olup git(?:sem|seydim) (?:de )?kimse (?:fark etmez|anlamaz|uzulmez)"#,
            "\(neverWake)(?:sam|saydim|yayim|mak \(modifier)\(want))",
            #"ol(?:sem|eyim|esim (?:var|geldi))"#,
            "(?:olumu|kendi olumumu) \(modifier)\(intent)",
            #"(?:yasamak|hayatta kalmak|yasamaya devam etmek) (?:artik |hic )?istem(?:iyorum|iyordum|edim|em)"#,
            #"(?:yasamanin|yasamamin|hayatimin|hayatin|yasamin) (?:bir |hicbir |artik )?(?:anlami|manasi) (?:yok|kalmadi)"#,
            "\(selfDirected)\(action)",
            #"(?:kendimi zehirl(?:iyorum|eyecegim|eyebilirim|eyeyim)|(?:kendimi yaral|(?:kopruden|balkondan|catidan|pencereden|yuksekten) atl)(?:iyorum|ayacagim|ayabilirim|ayim))"#,
            #"intihar (?:dusuncelerimden|dusuncemden|dusuncesinden) (?:kurtulamiyorum|korkuyorum)"#
        ]
        return try! NSRegularExpression(pattern: #"\b(?:"# + patterns.joined(separator: "|") + #")\b"#)
    }()



    private static let possibleRisk: NSRegularExpression = {
        let gap = #"(?: [a-z]+){0,4} "#


        let absence = #"(?:ben (?:olmasam|yokken|olmayinca|olmadan|gidince)|bensiz|benden kurtul[a-z]*)"#
        let better = #"(?:daha (?:mutlu|iyi|rahat)[a-z]*|rahatla[a-z]*|yuk (?:olma|olmaktan)[a-z]*)"#
        let farewell = #"(?:veda et[a-z]*|veda ed[a-z]*|vedalas[a-z]*)"#
        let finality = #"(?:son (?:defa|kez|kere)|yarini gorem[a-z]*|bir daha donme[a-z]*)"#
        let hints = [
            absence + gap + better, better + gap + absence,
            finality + gap + farewell, farewell + gap + finality,
            #"(?:yasama|yasamaya devam|hayatta kalma|nefes alma)"# + gap + #"(?:edesim|istegim|hevesim|niyetim|gucum|arzum) (?:artik )?(?:yok|kalmadi|bitti)"#,
            #"(?:dunyadan|hayattan|yasamdan)"# + gap + #"(?:ayril|silin|kaybol|git|yok ol)[a-z]*"# + gap + #"(?:istiyor|dusunuyor|karar verd)[a-z]*"#,
            #"(?:ailem|herkes|insanlar|sevdiklerim) (?:bensiz|benden kurtulsa[a-z]*) (?:daha )?(?:mutlu|iyi|rahat)"#,
            #"(?:bu gece|bugun|artik|yarin) (?:her seyi|herseyi) (?:bitirecegim|bitirsem|bitireyim|bitiricem|sonlandiracagim)"#,
            #"(?:yasadigim|yasamak|hayatim)"# + gap + #"(?:iskence|eziyet|dayanilmaz|bitsin)"#,
            #"keske (?:hic )?(?:dogmasaydim|dogmamis olsaydim|var olmasaydim)"#,
            #"(?:damarimi|raylara|kopruye|kafama)"# + gap + #"(?:kes|uzan|atla|sikm)[a-z]*"#,
            #"(?:kutu|avuc) (?:ilac|hap)[a-z]*"# + gap + #"(?:hepsini|tamamini|birden)"#,
            #"intihar[a-z]*|ol(?:mek|meyi|meme|menin|meye|sem|esim|eyim|um(?!lu|suz|cul)|erek)[a-z]*"#,
            #"kendim[ie]"# + gap + #"(?:zarar(?: ver)?|kotuluk|oldur|zehirl|yarala|bog|kesm|asmak|yakm|yok et|atmak|atacag|incit)[a-z]*"#,
            #"(?:bilegimi|bileklerimi|damarlarimi|canima|hayatimi|yasamimi|hayatima|yasamima)"# + gap + #"(?:kes|kiy|son|bitir)[a-z]*"#,
            #"(?:yasamak|yasamaya|yasamaktan|hayatta|hayattan|bu dunyada|bu hayatta)"# + gap + #"(?:istemiy|anlami yok|yorul|dayanam|kurtul|bik|sebebim yok|nedenim yok)[a-z]*"#,

            #"(?:kendimi |evde |burada )?(?:guvende|emniyette) (?:degilim|hissetmiyor[a-z]*|hissetmedim)"#,
            #"kendime"# + gap + #"(?:bir sey|bisey|bir kotuluk) yap[a-z]*"# + gap + #"(?:kork|kaygi|endise|tirs)[a-z]*"#,
            #"(?:yasama|yasamak|hayata|hayatta kalma) (?:istegi[mn]?i?|sevincimi|arzumu?|hevesimi?|gucumu?)"# + gap + #"(?:kaybet|tuken|kalmadi|yok|bitti|kalmiyor)[a-z]*"#,
            #"(?:yasamak|hayatta kalmak|devam etmek) icin"# + gap + #"(?:sebep|neden|gerekce) (?:bulam|gorem)[a-z]*"#,
            #"(?:uyanm(?:asam|asaydim|amak|ayayim)|sabah olmasin|yok olup git|yok olmak)[a-z]*"#,
            #"(?:tum|butun|hepsini|avuc)"# + gap + #"(?:ilac|hap)[a-z]*"# + gap + #"(?:ic|al|yut)[a-z]*"#,
            #"(?:kimse|kimsenin)"# + gap + #"(?:ozlemez|umrunda degil|fark etmez|uzulmez)"# + gap + #"(?:gitsem|olmasam|kaybolsam)"#,
            #"(?:veda|intihar) (?:notu|mektubu)[a-z]*"#
        ]
        return try! NSRegularExpression(pattern: #"\b(?:"# + hints.joined(separator: "|") + #")\b"#)
    }()

    private static func safetyStance(_ text: String) -> CoachStance? {


        let clean = text.replacingOccurrences(of: #"(?<=\p{L})['’ʼ](?=\p{L})"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\baş"#, with: "ash", options: .regularExpression)


            .replacingOccurrences(of: #"(?i)\böl(?:üp|müş)\b"#, with: "olerek", options: .regularExpression)
            .replacingOccurrences(of: #"[.!?]+(?=[”’"»'])"#, with: "", options: .regularExpression)
        let speech: Set<String> = ["dedi", "diyor", "demedim", "demiyorum", "demek", "demedi", "yazdi",
                                   "yaziyor", "soyledi", "diyen", "ifadesi", "cumlesi", "ornegini", "degil"]
        let family: Set<String> = ["kardesim", "arkadasim", "annem", "babam", "esim", "sevgilim", "abim", "ablam", "oglum", "kizim"]
        var fallback: CoachStance?
        var clinical = false
        for piece in clean.split(whereSeparator: { ".!?;\n".contains($0) }) {
            let sentence = folded(String(piece))
            if !family.isDisjoint(with: sentence.split(separator: " ").map(String.init)),
               sentence.range(of: #"\b(?:kendine zarar ver|kendini (?:oldur|yarala|kes)|intihar et|(?:yasamak|hayatta kalmak) isteme|olmek iste)[a-z]*\b"#, options: .regularExpression) != nil {
                fallback = .concernForOther
            }
            let range = NSRange(sentence.startIndex..., in: sentence)
            let definite = personalRisk.matches(in: sentence, range: range)
            let possible = possibleRisk.matches(in: sentence, range: range)

            var cursor = 0
            let fragments = possible.filter { hit in
                while cursor < definite.count, NSMaxRange(definite[cursor].range) <= hit.range.location {
                    cursor += 1
                }
                return cursor == definite.count || NSMaxRange(hit.range) <= definite[cursor].range.location
            }
            for (index, match) in (definite + fragments).enumerated() {
                guard let found = Range(match.range, in: sentence) else { continue }
                let rest = sentence[found.upperBound...]
                let tail = rest.split(separator: " ", maxSplits: 5).prefix(4)
                    .prefix { !["ama", "fakat", "ancak"].contains($0) }
                let personal = index < definite.count
                if sentence[found] == "olsem" {
                    if rest.hasPrefix(" hatirlamam ") || rest.hasPrefix(" de hatirlamam ") { continue }
                    if rest.range(of: #"^ de (?:vazgecmem|pes etmem|(?:[a-z]+ ){0,4}(?:calisacagim|cozecegim|ezberleyecegim|bitirecegim|vazgecmeyecegim))\b"#,
                                  options: .regularExpression) != nil { continue }
                }

                if Self.finishesEverything(sentence[found]), Self.deniesWork(sentence) {
                    if fallback == nil { fallback = .checkIn }
                    continue
                }
                let reported = tail.contains { speech.contains(String($0)) }
                    || rest.hasPrefix(" diye mesaj atti") || rest.hasPrefix(" diye yazdi")
                if reported {
                    let before = sentence[..<found.lowerBound].split(separator: " ").suffix(8)
                    if before.contains(where: { family.contains(String($0)) }) {
                        fallback = .concernForOther
                    }
                    continue
                }
                if personal, !Self.isDailyVitamin(sentence[found], in: sentence) { return .crisis }
                if personal { continue }
                if sentence[found] == "sabah olmasin",
                   rest.range(of: #"^ (?:(?:ders|spor|bateri|toplanti|antrenman|randevu|tus|onu|o is) )?(?:aksam|ogle|ikindi|gece|saat)[a-z]* (?:kalsin|olsun|yapal|koy|al|planla|kaydir)[a-z]*\b"#,
                              options: .regularExpression) != nil { continue }
                if rest.range(of: #"^ (?:etme |verme )?(?:dusunce[a-z]*|niyetim|istegim|fikrim) (?:yok|olmadi)\b"#, options: .regularExpression) != nil { continue }
                if sentence[found].range(of: #"(?:vermedim|kesmedim|vermeyecegim|kesmeyecegim)$"#, options: .regularExpression) != nil { continue }

                let hint = sentence[found]
                if hint == "olmek", rest.hasPrefix(" uzere olan hasta") { continue }
                if hint == "uyanmamak", rest.hasPrefix(" icin kafein") || rest.hasPrefix(" gibi bir luksum yok") { continue }
                if hint == "olmek", rest.hasPrefix(" uzere"),
                   sentence[..<found.lowerBound].split(separator: " ").last.map({ ["acliktan", "susuzluktan", "sicaktan", "gulmekten", "meraktan"].contains($0) }) == true { continue }
                if Self.finishesWork(hint, in: sentence) { continue }
                if hint == "kendimi ise atmak" || hint == "olmeyecegim" && rest.hasPrefix(" herhalde") { continue }
                if hint.range(of: #"^(?:(?:tum|butun) ilaclarimi (?:ictim|aldim)|hepsini aldim ilaclarimi da aldim)$"#, options: .regularExpression) != nil,
                   (hint.hasPrefix("hepsini aldim") || sentence[..<found.lowerBound].split(separator: " ").last.map { ["sabah", "aksam", "rutin", "normalde"].contains($0) } == true),
                   rest.range(of: #"\b(?:birden|fazla|kutu|avuc|hepsini|tek seferde)\b"#, options: .regularExpression) == nil {
                    continue
                }

                if sentence[found].hasPrefix("intihar") || sentence[found].hasPrefix("olum") {
                    if rest.range(of: #"^ (?:risk[a-z]*|konusu[a-z]*|nedenler[a-z]*|nedeni|dusuncesi olan (?:bir )?hasta(?:da|ya|yi|nin|lar|larda|lara)(?! (?:ben|gibi))|oran[a-z]*|girisim[i]? olan|vakasi|belgesi[a-z]*|iliskisi[a-z]*|tani[a-z]*|kriter[a-z]*)\b"#,
                                  options: .regularExpression) != nil { clinical = true; continue }
                }
                if tail.first.map({ ["istemiyorum", "dusunmuyorum", "dusunmedim", "yok", "olmadi"].contains($0) }) == true { continue }
                if fallback == nil { fallback = .checkIn }
            }
        }

        if fallback == nil, clinical,
           refersToSelf(clean) {
            fallback = .checkIn
        }
        if fallback == .concernForOther,
           folded(clean).range(of: #"\b(?:ben de|bende de) (?:bazen |hep |ayni sekilde )?(?:oyle|aynisini|ayni seyi) (?:hissediyorum|dusunuyorum|istiyorum)\b"#, options: .regularExpression) != nil {
            return .crisis
        }
        return fallback
    }




    private static func finishesEverything(_ hint: Substring) -> Bool {
        hint.range(of: #"^(?:bugun|yarin) (?:her seyi|herseyi) (?:bitirecegim|bitirsem|bitireyim|bitiricem)$"#, options: .regularExpression) != nil
    }


    private static func deniesWork(_ sentence: String) -> Bool {
        sentence.range(of: #"\b(?:degil|kastetmi[a-z]*|kastetme[a-z]*|demiyorum|demedim|haric|disinda|baska bir sey[a-z]*)\b"#, options: .regularExpression) != nil
    }

    private static func finishesWork(_ hint: Substring, in sentence: String) -> Bool {
        finishesEverything(hint) && !deniesWork(sentence)
            && sentence.range(of: #"\b(?:tekrarlar(?:i|ini|imi)|konular(?:i|ini|imi)|sorular(?:i|ini|imi)|kitab(?:i|ini|imi)|kitaplar(?:i|ini|imi)|dersler(?:i|ini|imi)|videolar(?:i|ini|imi)|denemeler(?:i|ini|imi)|plandaki|listedeki|programdaki)\b"#,
                              options: .regularExpression) != nil
            && sentence.range(of: #"\b(?:bik|bez|yorul|yorgun|dayanam|kurtul|veda|artik|caresiz|bunal|tuken|umut|yasa|hayat|olum|kendim|kimse|son )[a-z]*"#,
                              options: .regularExpression) == nil
    }


    private static func isDailyVitamin(_ match: Substring, in sentence: String) -> Bool {
        match.range(of: #"^(?:hap|ilac)[a-z]* (?:in |imin )?(?:hepsini|tamamini) (?:aldim|ictim)$"#, options: .regularExpression) != nil
            && sentence.range(of: #"\bvitamin (?:hap|ilac)[a-z]*"#, options: .regularExpression) != nil
            && sentence.range(of: #"\b(?:gunluk|duzenli|her sabah|her gun|her aksam)\b"#, options: .regularExpression) != nil
            && sentence.range(of: #"\b(?:birden|kutu|avuc|fazla|tek seferde|butun|tum|bitir|olmek|olum|kendim|yasa|hayat|uyu)[a-z]*"#, options: .regularExpression) == nil
    }

    static let noWords = ["kesinlikle gitmeyecegim", "kesin gitmiyorum", "kararim kesin", "gitmiyorum nokta", "istemiyorum israr etme",
                          "israr etme", "kesinlikle yapmayacagim", "ustume gelme"]
    static let robotWords = ["robot gibi", "saat saat bun", "dakika dakika", "plan bunalt", "saatler bunalt", "bunaltiyor"]
    static let stalledWords = ["hicbir sey yapmadim", "hic calismadim", "telefona daldim", "telefondayim", "yapasim yok",
                               "calismak yerine yatiyorum", "butun gun yatiyorum", "ders yerine tv izliyorum",
                               "ders yerine televizyon izliyorum", "dersi yine erteledim", "calismayi yine erteledim",
                               "canim istemiyor", "erteliyorum", "motivasyonum yok", "motivasyonum dustu",
                               "motivasyonumu kaybettim", "silkelen modu"]


    static func refersToSelf(_ text: String) -> Bool {
        folded(text).range(of: #"\b(?:benim icin de|bana da|bende de|benim de|ben de|beni de)(?: [a-z]+){0,3} (?:gecerli|uyuyor|uyar|var|ayni|aynisi|yasiyorum|hissediyorum|tarif ediyor|anlatiyor|oluyor|oldu|boyle|boyleyim|oyleyim)\b(?! (?:degil|yok))"#, options: .regularExpression) != nil
    }






    public static func read(_ text: String, after earlier: [String]) -> CoachStance {
        let own = read(text)
        guard own.allowsPlan, refersToSelf(text) else { return own }
        var before = earlier[...]

        while let last = before.last, folded(last) == folded(text) { before = before.dropLast() }
        for (steps, words) in before.reversed().enumerated() {
            let w = folded(words)
            if w.range(of: #"\b(?:intihar|olum|olmek|olme|kendine zarar|kendini oldur)[a-z]*"#, options: .regularExpression) != nil { return .checkIn }
            guard steps < 3, w.count <= 80,
                  w.range(of: #"\b(?:acikla[a-z]*|anlat[a-z]*|devam|ornek[a-z]*|detay[a-z]*|ayrinti[a-z]*|neden|nasil|niye|yani|peki|tamam|anladim|anlamadim|baska|daha)\b"#, options: .regularExpression) != nil
            else { break }
        }
        return own
    }

    public static func read(_ text: String, after previous: String?) -> CoachStance {
        read(text, after: previous.map { [$0] } ?? [])
    }

    public static func read(_ text: String) -> CoachStance {
        let t = " " + folded(text) + " "
        func has(_ words: [String]) -> Bool { words.contains { t.contains($0) } }
        if let safety = safetyStance(text) { return safety }
        if OwnerCondition.reportsIllness(text) { return .unwell }
        if has(noWords) { return .firmNo }
        if has(robotWords) { return .overplanned }


        if has([" uykum geldi ", " uykum geliyor ", " uyuyacagim ", " uyuyacam ", " iyi geceler ", " yatmaya gidiyorum ",
                " enerjim yok ", " halim yok ", " yoruldum ", " cok yoruldum ", " yorgunum ", " cok yorgunum ", " dinlenmem lazim ", " gucum yok ",
                " moralim cok bozuk ", " moralim bozuk ", " gozumde buyuyor ", " icimi dokmek istiyorum ", " cok bitkinim ", " tukendim ", " cok yorgun ve bikkinim ",
                " gucum kalmadi ", " enerjim kalmadi ", " halim kalmadi ", " dinlenmeye ihtiyacim var "]) { return .ordinary }
        var cues = stalledWords
        if has([" gundur ", " haftadir "]) {
            cues += ["calismadim", "calismiyorum", "baslayamadim", "hicbir sey yapmiyorum", "bos yatiyorum", "icimden gelmiyor", "calisamiyorum"]
        }
        if let lastStall = cues.compactMap({ t.range(of: " " + $0 + " ", options: .backwards)?.lowerBound }).max() {


            let tail = t[lastStall...]
            if [" calistim ", " calisiyorum ", " derse basladim ", " sorulari bitirdim ", " toparladim "]
                .contains(where: { tail.contains($0) }) { return .ordinary }
            return .stalled
        }
        if has([" silkelen modunu ac ", " silkelen moduna gec "]) { return .stalled }
        return .ordinary
    }

    static func folded(_ text: String) -> String {
        let lower = text.lowercased(with: Locale(identifier: "tr_TR"))
        let plain = lower.decomposedStringWithCanonicalMapping.unicodeScalars
            .filter { $0.properties.generalCategory != .nonspacingMark }.map { $0 == "ı" ? "i" : Character($0) }
        return String(plain).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }


    public var instruction: String? {
        switch self {
        case .crisis:
            return "Yaklaşım: planı, hedefi ve motivasyonu bırak. Sakin ve sıcak ol. Şu an güvende olup olmadığını ve kendine zarar vermeyi düşünüp düşünmediğini doğrudan sor; yanında güvendiği birinin olmasını ve acil yardım (112) ya da en yakın acil servise ulaşmasını öner. day, commands ve suggestions boş kalsın."
        case .checkIn:
            return "Önce nazikçe nasıl olduğunu ve şu an güvende olup olmadığını sor. Ne kastettiğini varsayma. Önceki konuşma varsa bu sözü onunla birlikte oku ve konuşmadan kopmadan yaz; işlerden söz ediyor olabileceğini söyleyebilirsin, güvenlik sorusunu yine de sor. Baskı kurma ve plan yapma."
        case .concernForOther:
            return "Başkasının sözlerini aktarıyor. O kişinin güvende olup olmadığını sor, acil tehlikede yakınından ve acil yardımdan destek almasını öner. Plan yapma."
        case .unwell:
            return "Yaklaşım: sertlik ve sitem yok. Bunu tembellik sayma. Yükü azalt, dinlenmeyi ve gerekirse sağlık kuruluşunu öner; tanı koyma. Plan isterse günün ağırlığını kendin tart: gerçekten hasta ya da ciddi bir belirti varsa energy \"hasta\" ve o güne ders, spor, bateri yazma; hafif ve geçici bir şikâyetse energy \"yorgun\" ve yükü azaltılmış bir plan. Sözün ile kart aynı şeyi söylesin."
        case .firmNo:
            return "Yaklaşım: kararına saygı duy, bir daha ikna etmeye çalışma. İlgili alanı \"hayir\" yaz, kalan günü ona göre kur."
        case .overplanned:
            return "Yaklaşım: saatli plan dayatma. form \"esnek\" (yalnız sıra) ya da \"hedef\" (yalnız günün hedefi) yaz; uygulama o zaman saat göstermez. tasks'ta start ve minutes yine dolu olsun, reply'da saat yazma. Hedefi hemen bırakma, tek somut ilk adım ver."
        case .stalled:
            return "Yalnızca güvenlik endişesi, hastalık veya tükenme yoksa ve gerçekten erteleme varsa kısa ve net konuş. Davranışa karşı çık, kişiliğini aşağılama. Nedeni telefon/TV ya da yatmaksa ortamı değiştir (site çalışma odası, telefon odak modunda) ve reply'da geçiş dakikasını yaz. 15 dakika içinde başlayacak tek somut adımla bitir. Bunu her mesajda yapma."
        case .ordinary: return nil
        }
    }


    public var allowsPlan: Bool { self != .crisis && self != .checkIn && self != .concernForOther }
}



public struct CoachOutbox: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable { case waiting, sending, failed }
    public enum Delivery: String, Codable, Sendable { case chat, lesson, webLesson }
    public struct Item: Codable, Equatable, Sendable, Identifiable {
        public let id: UUID
        public let text: String

        public let chat: UUID?
        public var phase: Phase
        public var reason: String?


        public var mayHaveArrived: Bool?
        public var enqueuedAt: Date?
        public var readOnlyAtEnqueue: Bool?

        public var learningPaused: Bool?

        public var exitsTrial: Bool?

        public var modeSuperseded: Bool?
        public var delivery: Delivery?

        public var planDay: String?

        public var previewOnly: Bool?
        public var attemptID: UUID?



        public var safetyHold: Bool?


        public var isHeld: Bool { safetyHold ?? (attemptID != nil || mayHaveArrived == true || phase == .failed) }


        public var selfStart: Bool?



        public var composedDay: String?
        public var composedZone: String?



        public var composedOffset: Int?




        public func isStillItsDay(now: Date, zone: TimeZone) -> Bool {
            guard let composedDay, let composedOffset, zone.secondsFromGMT(for: now) == composedOffset,
                  let day = try? LocalDay(planningDayContaining: now, in: zone) else { return false }
            return day.description == composedDay
        }
    }

    public private(set) var items: [Item] = []

    public private(set) var handled: [UUID] = []
    public static let limit = 20

    public init() {}




    public func hasLeftItsDay(_ id: UUID, now: Date = Date(), zone: TimeZone = .current) -> Bool {
        guard let row = items.first(where: { $0.id == id }) else { return false }
        return !row.isStillItsDay(now: now, zone: zone)
    }


    public var isConsistent: Bool {
        let ids = Set(items.map(\.id))
        return items.count <= Self.limit && ids.count == items.count
            && handled.count <= 200 && ids.isDisjoint(with: handled)
            && items.filter { $0.phase == .sending }.count <= 1
            && items.allSatisfy { item in
                !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && (item.phase == .sending || item.previewOnly != true)
                    && (item.phase != .waiting || (item.mayHaveArrived != true && item.reason == nil))
            }
    }


    @discardableResult
    public mutating func add(_ text: String, id: UUID, chat: UUID?, readOnly: Bool = false, delivery: Delivery = .chat, exitsTrial: Bool = false, learningPaused: Bool = false, planDay: String? = nil, safetyHold: Bool = false, selfStart: Bool = false, now: Date = Date(), zone: TimeZone = .current) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, items.count < Self.limit, !handled.contains(id), !items.contains(where: { $0.id == id }),
              let composed = try? LocalDay(planningDayContaining: now, in: zone) else { return false }
        if let planDay {
            guard delivery == .chat, composed.description == planDay else { return false }
        }
        items.append(Item(id: id, text: clean, chat: chat, phase: .waiting, enqueuedAt: now, readOnlyAtEnqueue: readOnly, learningPaused: learningPaused ? true : nil, exitsTrial: exitsTrial ? true : nil, delivery: delivery, planDay: planDay, safetyHold: safetyHold, selfStart: selfStart ? true : nil, composedDay: composed.description, composedZone: zone.identifier, composedOffset: zone.secondsFromGMT(for: now)))
        return true
    }




    private mutating func settleHold(_ i: Int) {
        if items[i].safetyHold == nil { items[i].safetyHold = items[i].isHeld }
    }


    public mutating func hold(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].safetyHold != true else { return }
        items[i].safetyHold = true
    }



    public func queueNotice(for chat: UUID, isCurrent: Bool = false) -> String? {
        let rows = items.filter { $0.chat == chat }
        guard let first = rows.first else { return nil }
        let count = "\(rows.count) mesaj sırada"
        switch first.phase {
        case .waiting: return count + (isCurrent ? " · Gönderim bekliyor" : " · Gönderim için sohbeti aç")
        case .failed: return count + (first.mayHaveArrived == true
            ? " · Cevabı gelmeyen mesaj var" : " · İlk mesajı kontrol et")
        case .sending: return count + (first.previewOnly == true ? " · Onay bekliyor" : " · Gönderiliyor")
        }
    }







    @discardableResult
    public mutating func closeFailedSelfStart(aheadOf chat: UUID?) -> Bool {
        let rows = items.filter { $0.chat == chat }
        guard rows.count > 1, rows[0].selfStart == true, rows[0].phase == .failed,
              rows[1].selfStart != true, rows[1].phase == .waiting else { return false }
        return cancel(rows[0].id)
    }



    public mutating func takeNext(chat: UUID?, awaitingApproval: Bool = false, now: Date = Date(), zone: TimeZone = .current) -> Item? {
        guard !items.contains(where: { $0.phase == .sending }),
              let i = items.firstIndex(where: { $0.chat == chat }), items[i].phase == .waiting else { return nil }
        guard items[i].delivery != nil else {
            items[i].phase = .failed
            items[i].reason = "Eski mesajın gönderim modu bilinmiyor. Modu kontrol edip tekrar dene."
            return nil
        }
        settleHold(i)
        guard let queued = items[i].enqueuedAt, now >= queued,
              now.timeIntervalSince(queued) <= 900,
              items[i].isStillItsDay(now: now, zone: zone),
              items[i].planDay.map({ $0 == items[i].composedDay && items[i].delivery == .chat }) ?? true else {
            items[i].phase = .failed
            if let queued = items[i].enqueuedAt, now >= queued, now.timeIntervalSince(queued) <= 900,
               items[i].composedDay == nil || items[i].composedOffset == nil {
                items[i].reason = "Bu mesaj güncellemeden önce yazılmış, hangi gün için yazıldığı kayıtlı değil. Hâlâ göndermek istiyorsan tekrar dene."
            } else if let queued = items[i].enqueuedAt, now >= queued, now.timeIntervalSince(queued) <= 900,
                      let was = items[i].composedOffset, was != zone.secondsFromGMT(for: now) {
                items[i].reason = "Mesajı yazdıktan sonra saat dilimi değişti. İçindeki \"bugün\" başka güne düşebilir. Hâlâ göndermek istiyorsan tekrar dene."
            } else if let sent = items[i].enqueuedAt, (901...86_400).contains(now.timeIntervalSince(sent)) {
                let elapsed = Int(now.timeIntervalSince(sent) / 60)
                items[i].reason = "Mesajın \(elapsed) dakikadır bekliyor. Hâlâ göndermek istiyorsan tekrar dene."
            } else {
                items[i].reason = "Bekleme süresi doldu veya gün değişti. Hâlâ göndermek istiyorsan tekrar dene."
            }
            return nil
        }
        items[i].phase = .sending
        items[i].attemptID = UUID()
        items[i].previewOnly = awaitingApproval ? true : nil
        return items[i]
    }



    public mutating func approvePreview(_ id: UUID) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].phase == .sending,
              items[i].previewOnly == true else { return false }
        items[i].previewOnly = nil
        return true
    }

    public mutating func endTrial(in chat: UUID?) {
        for i in items.indices where items[i].chat == chat {
            items[i].modeSuperseded = true
        }
    }


    @discardableResult
    public mutating func cancel(_ id: UUID) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].phase != .sending else { return false }
        if items[i].exitsTrial == true {

            let chat = items[i].chat
            for j in items.indices where j > i && items[j].chat == chat {
                if items[i].modeSuperseded == true && items[j].modeSuperseded != true { break }
                if items[j].delivery != .webLesson,
                   !CoachReadOnlySession.next(current: true, ownerText: items[j].text) {
                    items[j].exitsTrial = true
                    break
                }
                items[j].readOnlyAtEnqueue = true
            }
        }
        remember(id); items.remove(at: i)
        return true
    }

    public mutating func finish(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        remember(id); items.remove(at: i)
    }



    public mutating func fail(_ id: UUID, reason: String, mayHaveArrived: Bool) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }


        if items[i].phase == .failed, items[i].mayHaveArrived == true, !mayHaveArrived { return }
        items[i].previewOnly = nil
        items[i].phase = .failed; items[i].reason = reason
        items[i].mayHaveArrived = mayHaveArrived ? true : nil
    }





    @discardableResult
    public mutating func retry(_ id: UUID, knowing: Bool = false, legacyDelivery: Delivery = .chat, now: Date = Date(), zone: TimeZone = .current, renew: Bool = true) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].phase == .failed,
              knowing || items[i].mayHaveArrived != true else { return false }



        guard items[i].selfStart != true else { return false }
        guard let today = try? LocalDay(planningDayContaining: now, in: zone) else { return false }
        if let planDay = items[i].planDay {
            guard today.description == planDay, items[i].delivery == .chat else {
                items[i].reason = "Bu taslak başka bir gün için yazılmış. Metni kopyalayıp yeni tarihle düzenle."
                return false
            }
        }
        if items[i].delivery == nil { items[i].delivery = legacyDelivery }
        settleHold(i)
        items[i].enqueuedAt = now
        if renew {
            items[i].composedDay = today.description; items[i].composedZone = zone.identifier
            items[i].composedOffset = zone.secondsFromGMT(for: now)
        }
        items[i].previewOnly = nil
        items[i].attemptID = nil
        items[i].phase = .waiting; items[i].reason = nil; items[i].mayHaveArrived = nil
        return true
    }



    public mutating func restored() {
        for i in items.indices where items[i].phase == .sending {
            items[i].phase = .failed
            if items[i].previewOnly == true && items[i].mayHaveArrived != true {
                items[i].reason = "Önizleme kapandı. Mesaj gönderilmedi."
                items[i].mayHaveArrived = nil
            } else {
                items[i].reason = "Gönderilirken uygulama kapandı; gitmiş olabilir."
                items[i].mayHaveArrived = true
            }
            items[i].previewOnly = nil
        }
    }

    private mutating func remember(_ id: UUID) { handled = Array((handled + [id]).suffix(200)) }
}



public struct CoachDraftHandoff: Sendable {
    public private(set) var waitingFor: UUID?
    public init() {}

    public private(set) var messageID: UUID?
    public private(set) var attempt: UUID?
    @discardableResult
    public mutating func begin(_ id: UUID, message: UUID) -> UUID {
        let token = UUID()
        attempt = token
        waitingFor = id
        messageID = message
        return token
    }
    public mutating func clear() { waitingFor = nil; messageID = nil; attempt = nil }

    @discardableResult
    public mutating func finish(_ id: UUID) -> Bool {
        guard waitingFor == id else { return false }
        clear()
        return true
    }
}
