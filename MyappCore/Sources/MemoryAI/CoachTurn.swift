import Foundation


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


    public var guidance: String? {
        if asksForPlanAlongsideQuestion {
            return "Soruyu mevcut kayıtlarla yanıtla ve ayrıca istediği plan değişikliğini day taslağında göster. Ek süre plan içindir. Yapılmış çalışma olarak kaydetme. Onay bekleyen bir işi yaptım deme."
        }
        if has("moralim cok bozuk", "gozumde buyuyor", "dertleselim") {
            return "Önce dinle. Neyin zor geldiğini tek soruyla aç. Plan ve performans değerlendirmesi yapma."
        }
        if has("yanlis defterime", "yanlis defterine", "yanlis yaptim") {
            return "Fotoğrafta okunabilen soruyu ve konuyu ayır. Hatanın nedenini veya seçtiği şıkkı uydurma. Eksikse nedeni sor."
        }
        if reassignment {
            return "Önceden kaydedilmiş süreyi yeniden yazma. Yalnız ilgili kaydın ilgili kısmını eşleştir. Bağlayamıyorsan bunu söyle, toplamı değiştirme."
        }
        if has("tekrara ayirdigim sure", "tekrar yarim kaldi", "tekrar yetismedi") {
            if let pages = remainingPages {
                return "Kalan tekrar sayfaları \(pages.lowerBound)–\(pages.upperBound) (iki uç dahil). Tamamını kapatma. Sadece kalanı öner, izinsiz taşıma."
            }
            return "Son biten sayfayı geç, kalan aralığı bitiş sayfası dahil söyle. Tüm tekrarı kapatma ve izinsiz taşıma."
        }
        if reportsPastStop {
            return "Geçmişte bıraktığı saati şimdiyle değiştirme. Bıraktığı saati söylediyse sayacı o saatle bitir (stoppedAt); söylemediyse sor. Öteki cihazdaki bildirimi kapattığını söyleme."
        }
        if has("staj sinavi", "staj sinavina", "staj sinavim") {
            return "Staj sınavı ve TUS sürelerini ayrı ver. İkisinin toplamını TUS'a yazma. Staj için ayrı kayıt oluşmadıysa bunu açık söyle."
        }
        if has("tekrar ettim", "tekrarda") && has("hatirlayamadim", "unuttum", "zorlandim") {
            return "Yalnız ilgili konu veya sayfa aralığını öne al. Belirsizse hangi bölüm olduğunu sor. Kitabın tamamının tekrar düzenini değiştirme."
        }
        if has("okulda", "staj arasinda") && has("calistim", "ders yaptim") {
            return "Okul çalışmasını gün toplamında bir kez say. Açık talebi olmadan kütüphane hedefini düşürme."
        }
        if has("hedeften duselim", "hedeften dus", "hedeften cikar") {
            return "Kayıtlı ek çalışmayı seçtiği hedeften yalnız bir kere düş. Kaydedilmiş dakikaları tekrar yazma."
        }
        if has("teoriklere girmiyorum", "derslere girmiyorum", "bu haftalik", "bugun derse girmiyorum") {
            return "Yalnız bugünkü ders için removeFixedBlock scope bugun kullan. Başka tarih için bugünü değiştirme. Haftalık seriyi koru."
        }
        if has("staj simdi bitti", "staj bitti", "stajdan ciktim") {
            return "Kütüphane yoksa eve dönüşte, varsa kütüphane dönüşünde sporun haftalık hedefe göre gerekip gerekmediğine bak. Yorgunlukta ders hedefini koru."
        }
        if has("kutuphaneye", "kutuphanedeyim", "kutuphanede") {
            return "Kütüphanede net çalışma süresi, gidiş ve çıkışı ayır. Araları tek tek dayatma. Tamamlanan sporu veya eve geç dönüşten sonra dersi tekrar ekleme."
        }
        if has("gec donerim", "gec donecegim", "gec gelecegim", "arkadaslarla bulusacagim") || futureMeal {
            return "Çıkışı, bitişi ve yolu hesaba kat. Eksik zamanı tek soruyla netleştir. Dönüş belirsizse sonrasını boş bırak. Dışarıda yemek varsa evde ikinci öğün ekleme."
        }
        if has("baslayacagim", "baslariz", "baslayalim") && !has("kalkip", "kalkacagim", "uyandim", "kalktim") {
            return "En son açık başlangıç saatini day.start ile koru. Aynı kararı tekrarladıysa yeniden pazarlık etme. Saat belirsizse önceki konuşmaya bak."
        }
        if has("yarin okul yok", "yarin ders yok", "yarin staj yok") {
            return "Yarın okul olmaması bu gece otomatik uzatma izni vermez. Uyanıksa en geç 02.00 seçeneğini sun, uykusu gelirse bırak."
        }
        if has("gece", "sabaha kadar") && has("calisacagim", "calisalim", "calisirim") {
            return "Sabah zorunluluğu varsa uykuya ne kalacağını söyle ve bir kez itiraz et. Israr ederse yalnız bu geceyi değiştir, genel saat ayarına dokunma."
        }
        if has("neden sporu", "neden sabah", "niye sabah", "neden hep") {
            return "Tercih ile ölçümü ayır. Geçmiş oturum kanıtı yoksa başarı farkı iddia etme. Kararı hangi kuralın etkilediğini söyle."
        }
        if has("salona erisimim", "salona gidebilirim", "bu haftalik") {
            return "Sadece bu haftanın erişilebilir günlerini say. Genel hedefi değiştirme. Erişilebilir günler net değilse sor, yeni haftaya borç taşıma."
        }
        if has("daha onemli", "onceligim", "oncelikli") && temporary {
            return "Önceliği sadece belirtilen günün işinde koru. Kalıcı tercih oluşturma."
        }
        if has("her gun", "gunluk") && has("ingilizce", "konusalim") {
            let words = line.split(separator: " ")
            let durations = words.indices.compactMap { i -> Int? in
                guard i > 0, ["dakika", "dk"].contains(words[i]), let n = Int(words[i - 1]), (1...1440).contains(n),
                      i < 2 || Int(words[i - 2]) == nil else { return nil }
                return n
            }
            if durations.count == 1, let minutes = durations.first, !has("saat", "degil", "haric") {
                return "Günlük \(minutes) dakika, yedi ile çarpınca haftalık \(7 * minutes) dakika eder. Uygun boşluğu öner. Yapılmış gibi kaydetme."
            }
            return "Verilen günlük süreyi yedi ile çarp. Uygun boşluğu öner. Kurulmamış bir alışkanlığı veya bildirimi hazır ilan etme."
        }
        if has("bakimi", "bakim", "yaptirmam lazim") && has("arasinda", "kadar") {
            return "Yalnız verilen tarih aralığında belgelenmiş bir boşluk öner. Takvimi göremiyorsan boş saat, rezervasyon veya otomatik takip sözü uydurma."
        }
        if has("randevu aldim", "disci", "discim", "randevum var", "dogum gunu") {
            return "Kesinleşeni olası işten ayır. Bitiş ve gidiş bilinmiyorsa sor. Çakışan sabit dersi kaldırmadan önce hangisinin değişeceğini sor."
        }
        if has("bugun ne yaptik", "ne kadar kaldi", "ne durumdayiz", "gunu kapatalim", "nasil gidiyorum") {
            return "Güncel kabul edilmiş hedef ve kayıtları esas al. Taslaktan çıkarım yapma. Eşitleme tamamlandı deme. Kayıt eksikse kesin yüzde veya kalan süre verme."
        }
        if has("bir kac haftadir", "birkac haftadir", "hedefe ulasma", "oran dusuyor") {
            return "Önce ölçümü ve hedef yükünü karşılaştır. Eksik günleri sıfır sayma. Sebebi varsaymadan tek soru sor."
        }
        if has("yeni uyandim", "simdi kalktim", "uyandim", "kalkip", "kalkacagim") {
            return "Gerçek kalkışı hedeften ayır. Geçmişe iş koyma. Okulsuz günde mümkünse spor, duş ve bateriden sonra ders bloklarını topla."
        }
        return nil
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

    private var reportsPastStop: Bool {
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
        has("sadece soruyorum", "bir sey yapma", "degisiklik yapma", "plan yapma", "plani degistirme", "plana ekleme")
    }



    public var conversationOnly: Bool {
        if asksForPlanAlongsideQuestion { return false }
        if refusesChanges { return true }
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

    public var futureMeal: Bool {
        has("yemek yiyecegim", "yemege cikacagim", "yemege gidecegim", "yemek yiyecegiz", "aksam yiyecegim", "disarida yiyecegim")
            && !has("yedim", "ictim", "tukettim")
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

    private func rejection(_ command: CoachCommand) -> String? {
        switch command.kind {
        case .logStudy:
            if reassignment || (has("hedeften duselim", "hedeften dus", "hedeften cikar") && !has("kaydet", "ekle")) {
                return "Mevcut çalışma süresi ikinci kez eklenmedi"
            }
            if clinical {
                guard let confirmed = namedTUS, command.minutes == confirmed else {
                    return "TUS süresi stajdan ayrı doğrulanamadı"
                }
            }
            if has("calismadim", "calisamadim", "calisacagim", "calisirim", "video kaldi", "videom kaldi", "calismayi planliyorum"),
               !has("calistim", "tamamladim", "doldurdum", "cozdum") {
                return "Planlanan çalışma yapılmış sayılmadı"
            }
        case .completeReview:
            if has("yarim kaldi", "tekrara ayirdigim sure bitti", "tekrar yetismedi", "bitiremedim") {
                return "Yarım kalan tekrar tamamlanmadı"
            }
        case .setWorkoutTarget, .setStudyGoal, .setTimeRules, .setWakeWindow, .removeRoutine, .addRoutine:
            if temporary && !(command.kind == .addRoutine && has("her gun", "her hafta") && !has("bu haftalik", "sadece bugun")) {
                return "Geçici istek kalıcı ayarı değiştirmedi"
            }
        case .practice:
            if has("her gun", "konusalim", "yapalim") && !has("yaptim", "calistim", "konustum", "kaydet", "ekle") {
                return "Gelecek pratik henüz yapılmış sayılmadı"
            }
        case .editStudyRecord:
            if reassignment { return "Süre dağılımı mevcut kaydın toplamını değiştirmedi" }
        case .addFixedBlock:
            if temporary && (command.string("scope") == "hergun" || command.args["days"] != nil) {
                return "Tek günlük iş haftalık programa eklenmedi"
            }
        case .removeFixedBlock:
            if temporary && (command.string("scope") != "bugun" || !has("bugun", "bugunluk", "bu aksam") || has("yarin")) { return "Tek günlük değişiklik haftalık programdan silinmedi" }
        case .studyTimer:




            let saidEnd = command.string("action") == "bitir" && command.string("stoppedAt") != nil
            if (reportsPastStop || has("biraktim", "birakmistim")) && !saidEnd {
                return "Geçmiş bitiş saatini sayaçtan düzelt, şu anı bitiş olarak almadım"
            }
        case .addMeal, .addRecipeMeal:
            if futureMeal { return "Henüz yenmemiş öğün kayda eklenmedi" }
        case .addEvent:
            if uncertain, let title = command.cleanTitle {
                let terms = CoachStance.folded(title).split(separator: " ").filter { $0.count >= 4 }
                let clauses = raw.split(whereSeparator: { ",.!?\n;".contains($0) }).map { CoachTurn(String($0)) }
                let matches = clauses.filter { clause in terms.contains { clause.line.contains(" " + $0.prefix(4)) } }
                if matches.count != 1 || matches[0].uncertain { return "Kesinleşmeyen etkinlik eklenmedi" }
            }
        default: break
        }
        return nil
    }

    public func checked(_ review: CoachCommand.Review) -> CoachCommand.Review {
        var dropped = review.dropped
        var loggedClinicalStudy = false
        let scoped = review.kept.map { item -> CoachCommand in
            guard item.kind == .removeFixedBlock, let title = item.cleanTitle, temporary,
                  has("bugun", "bugunluk", "bu aksam"), !has("yarin") else { return item }
            return CoachCommand(kind: .removeFixedBlock, title: title, args: ["scope": .string("bugun")])
        }
        let kept = scoped.filter { item in
            if let why = rejection(item) { dropped.append(why); return false }
            if clinical && item.kind == .logStudy {
                if loggedClinicalStudy { dropped.append("Aynı TUS süresi ikinci kez eklenmedi"); return false }
                loggedClinicalStudy = true
            }
            return true
        }
        return .init(kept: kept, dropped: dropped)
    }
}
