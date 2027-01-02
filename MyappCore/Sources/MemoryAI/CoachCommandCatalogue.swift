import Foundation
import SharedKernel






extension CoachCommand {

    public enum Tier: String, Codable, Sendable, CaseIterable {

        case a


        case b


        case bPlus = "b+"

        case c


        var rank: Int { switch self { case .a: 0; case .b: 1; case .bPlus: 2; case .c: 3 } }
    }


    public enum Area: String, Sendable, CaseIterable {
        case today = "Bugün"
        case life = "Yaşam"
        case study = "TUS"
        case coach = "Koç"
        case settings = "Ayarlar"
        case app = "Uygulama"
    }


    public struct Field: Sendable, Equatable {
        public let name: String

        public let hint: String
        public let required: Bool

        public init(_ name: String, _ hint: String, required: Bool = false) {
            self.name = name
            self.hint = hint
            self.required = required
        }
    }

    public struct Spec: Sendable {
        public let kind: Kind
        public let area: Area

        public let summary: String
        public let fields: [Field]

        public let tier: Tier

        public let autoRun: Bool



        public let bridge: Bool

        public let modules: [String]

        public let defaults: [String]

        init(_ kind: Kind, _ area: Area, _ summary: String, _ fields: [Field] = [], tier: Tier = .a,
             autoRun: Bool = false, bridge: Bool = false, modules: [String] = [], defaults: [String] = []) {
            self.kind = kind
            self.area = area
            self.summary = summary
            self.fields = fields
            self.tier = tier
            self.autoRun = autoRun
            self.bridge = bridge
            self.modules = modules
            self.defaults = defaults
        }


        public var promptLine: String {
            let f = fields.map { $0.name + ($0.required ? "*" : "") + ($0.hint.isEmpty ? "" : " (\($0.hint))") }
            return "- \(kind.rawValue) — \(summary)" + (f.isEmpty ? "" : " · " + f.joined(separator: ", "))
                + (tier == .b ? " [büyük değişiklik]" : "") + (tier == .bPlus ? " [ayrı onay kartı]" : "")
        }
    }


    public static let coachDocument = "coach", lifeDocument = "life", memoryDocument = "memory-ai"

    public var spec: Spec { Self.spec(kind) }



    public var tier: Tier { strongTier ?? studyTier ?? placingTier ?? spec.tier }



    var placingTier: Tier? { kind == .editReminder && args["planDate"] != nil ? .b : nil }




    public var manualOnlyReason: String? {
        switch kind {
        case .setAskBeforeSend where bool("on") == false,
             .setAutoRunSmall where bool("on") == true,
             .setBridgeAskEach where bool("on") == false:
            return "onayları gevşeten ayarı yalnız sen elle değiştirirsin (Koç → Ayarlar)"
        default:
            return nil
        }
    }


    public static var catalogueKinds: [Kind] { Kind.coachKinds }


    public static var catalogue: String {
        var lines: [String] = ["İşlem kataloğu (commands: her öğe {kind, args}; args {key, value} çiftleri; * zorunlu; " +
                               "saat SS:DD, tarih YYYY-AA-GG; liste değerini JSON metni olarak yaz):"]
        for area in Area.allCases {
            let specs = catalogueKinds.map(spec).filter { $0.area == area }
            guard !specs.isEmpty else { continue }
            lines.append(area.rawValue + ":")
            lines += specs.map(\.promptLine)
        }
        return lines.joined(separator: "\n")
    }




    public static var bridgeKinds: [Kind] { Kind.allCases.filter { spec($0).bridge } }

    public static func spec(_ kind: Kind) -> Spec {
        let coach = [coachDocument], life = [lifeDocument], study = [studyDocument]
        let book = Field("book", "kitap adı", required: true), chapter = Field("chapter", "ana bölüm", required: true)
        let books = Field("books", "kitap adları, JSON liste", required: true)
        let deck = Field("deck", "deste adı", required: true), front = Field("front", "kartın ön yüzü", required: true)
        switch kind {
        case .logSchoolStudy:
            return Spec(kind, .today, "Yapılmış okul/staj hazırlığına açıkça söylenen süreyi ayrı kaydet; TUS, ders yoklaması veya plan değil. Aynı kayıt varsa sor; separate yalnız ayrı oturum doğrulanırsa",
                        [.init("title", "çalışma adı", required: true), .init("date", "çalışılan gün", required: true),
                         .init("minutes", "1-720, söylenen gerçek süre", required: true), .init("separate", "true yalnız ayrı oturum")],
                        modules: coach)
        case .editSchoolStudy:
            return Spec(kind, .today, "Tek eşleşen okul çalışma kaydının süresini düzelt; TUS veya planı değiştirme",
                        [.init("title", "kayıttaki ad", required: true), .init("date", "kayıt günü", required: true),
                         .init("originalMinutes", "birden fazla kayıt varsa bilinen eski süre"),
                         .init("minutes", "yeni 1-720", required: true)], tier: .b, modules: coach)
        case .removeSchoolStudy:
            return Spec(kind, .today, "Tek eşleşen okul çalışması kaydını sil; TUS veya planı değiştirme",
                        [.init("title", "kayıttaki ad", required: true), .init("date", "kayıt günü", required: true),
                         .init("originalMinutes", "birden fazla kayıt varsa bilinen eski süre")], tier: .b, modules: coach)
        case .addTask:
            return Spec(kind, .today, "Bugünün listesine iş ekle",
                        [.init("title", "listedeki ad", required: true), .init("minutes", "5-720", required: true),
                         .init("area", "tus|yasam")],
                        bridge: true, modules: coach)
        case .removeTask:
            return Spec(kind, .today, "Bugünün listesinden iş ya da bugünkü bir sabit saati (antrenman, duş…) çıkar",
                        [.init("title", "listedeki adıyla", required: true)], tier: .b, bridge: true, modules: coach)
        case .doneTask:
            return Spec(kind, .today, "Listedeki açık işi ya da bugünkü sabit saati bitti say; duzelt true ile bitmiş işin süresini ya da saatlerini düzelt",
                        [.init("title", "listedeki adıyla", required: true), .init("start", "SS:DD"), .init("end", "SS:DD"),
                         .init("minutes", "1-720, saat bilinmiyorsa yalnız süre"),
                         .init("duzelt", "true: bitmiş işi düzelt (yoksa yalnız açık iş bitti sayılır)")],
                        bridge: true, modules: coach)
        case .addWater:
            return Spec(kind, .life, "Su ekle", [.init("amount", "ml, 50-5000", required: true)],
                        autoRun: true, bridge: true, modules: life)
        case .sleep:
            return Spec(kind, .life, "Uykuyu kaydet (biten gece)",
                        [.init("start", "yatış SS:DD", required: true), .init("end", "kalkış SS:DD", required: true)],
                        autoRun: true, bridge: true, modules: life)
        case .practice:
            return Spec(kind, .life, "Bateri ya da İngilizce süresi ekle",
                        [.init("area", "bateri|ingilizce", required: true), .init("minutes", "5-600", required: true)],
                        autoRun: true, bridge: true, modules: life)
        case .workoutDone:
            return Spec(kind, .life, "Bugün antrenman yapıldı", autoRun: true, bridge: true, modules: life)
        case .addEvent:
            return Spec(kind, .life, "Takvime etkinlik ekle",
                        [.init("title", "", required: true), .init("date", "YYYY-AA-GG", required: true),
                         .init("start", "SS:DD, yalnız söylediyse"), .init("end", "aynı gün SS:DD"),
                         .init("minutes", "gidiş dk, 0 dahil. Bitişle birlikte ver, bilinmiyorsa ikisini de sor"),
                         .init("every", "yineleme sayısı"), .init("unit", "gun|hafta|ay|yil"), .init("until", "son gün"),
                         .init("remind", "yok|saat|aksam|sabah|hafta|ozel"), .init("remindAt", "YYYY-AA-GGTSS:DD, ozel ile")],
                        bridge: true, modules: life + coach)
        case .morningPlan:
            return Spec(kind, .today, "Sabah planını yaz",
                        [.init("title", "engel"), .init("text", "eğer … olursa … yaparım")], bridge: true, modules: coach)
        case .closeDay:
            return Spec(kind, .today, "Günü kapat", [.init("text", "yarın ilk iş")], bridge: true, modules: coach)
        case .dayPlan:
            return Spec(kind, .today, "Bütün gün planı (yalnız Claude köprüsü)", tier: .b, bridge: true, modules: coach)
        case .aheadTask:
            return Spec(kind, .today, "Gelecek bir güne plan ekle (yalnız Claude köprüsü; yapıldı sayılmaz, hedef olmaz)",
                        [.init("date", "YYYY-AA-GG, yarın … 366 gün sonrası", required: true),
                         .init("type", "staj|randevu|spor|tus|bateri|diger", required: true), .init("title", ""),
                         .init("minutes", "5-720, TUS için zorunlu"), .init("start", "SS:DD")],
                        bridge: true, modules: coach)

        case .lockTask:
            return Spec(kind, .today, "İşin saatini kilitle ya da kilidi aç",
                        [.init("title", "listedeki adıyla", required: true), .init("locked", "true|false", required: true)],
                        modules: coach)
        case .setDayType:
            return Spec(kind, .today, "Bugünün türü ve seviyesi",
                        [.init("type", "normal|nobet|yorgun", required: true), .init("level", "a|b|c")], modules: coach)
        case .setStudyDay:
            return Spec(kind, .today, "Bugün ders günü mü serbest gün mü",
                        [.init("kind", "ders|serbest|yok", required: true)], modules: coach)
        case .postponePassed:
            return Spec(kind, .today, "Saati geçen işleri yarına bırak",
                        [.init("reason", "yorgun|zamanyok|unuttum|istemedim|diger")], tier: .b, modules: coach,
                        defaults: ["today.overdue.deferredDay"])
        case .addRoutine:
            return Spec(kind, .today, "Kendiliğinden eklenecek iş (haftanın günleri ya da her ayın bir günü) ya da günü serbest haftalık alışkanlık",
                        [.init("title", "", required: true), .init("minutes", "5-720", required: true),
                         .init("days", "hergun|haftaici|haftasonu ya da [1-7], 1=Pzt (örn. her çarşamba [3]); ya da ayin ya da haftada"),
                         .init("ayin", "1-31: her ayın o günü (kısa ayda ayın son günü); days ile birlikte değil"),
                         .init("haftada", "1-7: haftada o kadar kez, sabit günü yok; günün listesine kendiliğinden girmez, yaptığı dakikalar habitDone minutes ile yazılır; days ve ayin ile birlikte değil"),
                         .init("tier", "minimum|normal|ideal"), .init("area", "tus|yasam")],
                        modules: coach)
        case .removeRoutine:
            return Spec(kind, .today, "Kendiliğinden eklenen işi kaldır (yarından)",
                        [.init("title", "listedeki adıyla", required: true)], tier: .b, modules: coach)
        case .badDay:
            return Spec(kind, .today, "Kötü gün modunu aç ya da kapat", [.init("on", "true|false", required: true)],
                        modules: coach)
        case .reopenDay:
            return Spec(kind, .today, "Kapattığı günü yeniden aç", modules: coach)
        case .reorderTasks:
            return Spec(kind, .today, "Bugünün listesini sırala (en önemli başta)",
                        [.init("titles", "listedeki adlar, JSON liste", required: true)], tier: .b, modules: coach)

        case .undoWorkout:
            return Spec(kind, .life, "Bugünkü antrenman kaydını geri al", modules: life)
        case .setWorkoutTarget:
            return Spec(kind, .life, "Haftalık antrenman hedefi", [.init("count", "1-7", required: true)], modules: life)
        case .addMeal:
            return Spec(kind, .life, "Öğün ekle (tahmini değerlerle)",
                        [.init("title", "", required: true), .init("kcal", "0-5000"), .init("protein", "g"),
                         .init("carbs", "g"), .init("fat", "g"),
                         .init("date", "yalnız geçmiş günse")],
                        bridge: true, modules: life)
        case .removeMeal:
            return Spec(kind, .life, "Bugünkü bir öğünü sil", [.init("title", "kayıttaki adıyla", required: true)],
                        tier: .b, bridge: true, modules: life)
        case .nutritionComplete:
            return Spec(kind, .life, "Bugünün beslenmesi tamam işareti", [.init("done", "true|false", required: true)],
                        modules: life)
        case .setWaterTarget:
            return Spec(kind, .life, "Günlük su hedefi", [.init("amount", "ml, 500-8000", required: true)], modules: life)
        case .setProteinTarget:
            return Spec(kind, .life, "Günlük protein hedefi (boş: kaldır)", [.init("amount", "g, 20-400")], modules: life)
        case .logWeight:
            return Spec(kind, .life, "Tartı kaydı",
                        [.init("amount", "kg, 30-300", required: true), .init("fat", "yağ oranı %, 3-60")],
                        bridge: true, modules: life)
        case .clearSleep:
            return Spec(kind, .life, "Bugünkü uyku kaydını sil", tier: .b, modules: life)
        case .clearPractice:
            return Spec(kind, .life, "Bugünkü bateri/İngilizce kaydını sil",
                        [.init("area", "bateri|ingilizce", required: true)], tier: .b, modules: life)
        case .setPracticeMinutes:
            return Spec(kind, .life, "Bugünkü bateri/İngilizce toplamını düzelt",
                        [.init("area", "bateri|ingilizce", required: true), .init("minutes", "0-600", required: true)],
                        tier: .b, modules: life)
        case .addReminder:
            return Spec(kind, .life, "Hatırlatıcı ekle (muayene, fatura, abonelik…)",
                        [.init("title", "", required: true),
                         .init("date", "YYYY-AA-GG; son günü olmayan iş için: tarihsiz (gün uydurma)", required: true),
                         .init("start", "SS:DD"), .init("every", "sayı"), .init("unit", "gun|hafta|ay|yil"),
                         .init("amount", "TL"), .init("category", "arac|ev|butce|abonelik|diger"),
                         .init("from", "YYYY-AA-GG: iki gün arasında yapılacak işte ilk gün; date son gün, ikisi de dahil"),
                         .init("minutes", "5-720: işin süresi"), .init("priority", "onemli|normal|dusuk"),
                         .init("place", "en çok 80 harf"), .init("note", "en çok 300 harf")],
                        bridge: true, modules: life)
        case .completeReminder:
            return Spec(kind, .life, "Hatırlatıcıyı tamamlandı say", [.init("title", "kayıttaki adıyla", required: true)],
                        bridge: true, modules: life)
        case .removeReminder:
            return Spec(kind, .life, "Hatırlatıcıyı sil", [.init("title", "kayıttaki adıyla", required: true)],
                        tier: .b, bridge: true, modules: life)
        case .setDayColor:
            return Spec(kind, .life, "Takvimde bir günün rengini elle seç",
                        [.init("date", "YYYY-AA-GG, bugün ya da önce", required: true),
                         .init("color", "iyi|orta|kotu|yok", required: true)],
                        modules: life)
        case .removeEvent:
            return Spec(kind, .life, "Takvimden etkinlik sil",
                        [.init("title", "kayıttaki adıyla", required: true), .init("date", "YYYY-AA-GG", required: true)],
                        tier: .b, modules: life)
        case .editEvent:
            return Spec(kind, .life, "Etkinliği düzelt",
                        [.init("title", "", required: true), .init("date", "durduğu gün", required: true), .init("scope", "seri: yinelenenin hepsi, o isterse"),
                         .init("newTitle", ""), .init("newDate", ""), .init("start", "yok: bütün gün"), .init("end", ""), .init("minutes", ""),
                         .init("every", ""), .init("unit", "yok: yineleme kalkar"), .init("until", ""), .init("remind", ""), .init("remindAt", "")],
                        tier: .b, modules: life + coach)

        case .addGoal:
            return Spec(kind, .today, "Uzun dönem ya da günü belli hedef ekle (en çok 3)",
                        [.init("title", "en çok 60 harf", required: true), .init("month", "YYYY-AA"),
                         .init("date", "YYYY-AA-GG, gününü kendisi söylediyse; month yazılmaz"),
                         .init("book", "date varsa: ilerlemesi izlenecek TUS kitabı"),
                         .init("measure", "ilktur|doldurma|tekrar; neyle ölçülecek (book varsa, söylemediyse ilktur). tekrar: tekrar edilen sayfalar; book yazılmazsa bütün TUS kitapları"),
                         .init("wish", "evet|hayir; date varsa: söz değil dilekse evet")], bridge: true,
                        modules: coach)
        case .removeGoal:
            return Spec(kind, .today, "Uzun dönem hedefi kaldır", [.init("title", "kayıttaki adıyla", required: true)],
                        tier: .b, bridge: true, modules: coach)
        case .addPeriodGoal:
            return Spec(kind, .today, "Açık 4 haftalık döneme hedef ekle (en çok 5)",
                        [.init("title", "en çok 60 harf", required: true),
                         .init("measure", periodMeasures.joined(separator: "|") + ", boş: sözle hedef"),
                         .init("target", "measure varsa zorunlu"), .init("book", "kitap yüzdesi hedeflerinde kitap adı")],
                        bridge: true, modules: coach)
        case .removePeriodGoal:
            return Spec(kind, .today, "Açık dönemin bir hedefini kaldır",
                        [.init("title", "kayıttaki adıyla", required: true)], tier: .b, bridge: true, modules: coach)
        case .rememberNote:
            return Spec(kind, .coach, "Tanışma notlarına ekle (remember'dan farklı: o açıkça istediğinde)",
                        [.init("text", "en çok 300 harf", required: true)], modules: [memoryDocument])
        case .forgetNote:
            return Spec(kind, .coach, "Tanışma notunu sil", [.init("text", "nottaki yazısıyla", required: true)],
                        tier: .b, modules: [memoryDocument])

        case .newChat:
            return Spec(kind, .coach, "Yeni sohbet aç (bu cevaptan sonra)")
        case .setDefaultModel:
            return Spec(kind, .coach, "Varsayılan modeli değiştir", [.init("model", "sonnet|opus", required: true)],
                        defaults: ["coach.model"])
        case .setAskBeforeSend:
            return Spec(kind, .coach, "Her mesajdan önce sor (yalnız açılabilir)", [.init("on", "true", required: true)],
                        defaults: ["coach.askBeforeSend"])
        case .setAutoRunSmall:
            return Spec(kind, .coach, "Koçun işlerini sormadan yap (yalnız kapatılabilir)",
                        [.init("on", "false", required: true)], defaults: ["coach.autoRunSmall"])
        case .setBridgeAskEach:
            return Spec(kind, .coach, "Claude köprüsünde her birini ayrıca onayla (yalnız açılabilir)",
                        [.init("on", "true", required: true)], defaults: ["bridge.askEach"])
        case .openScreen:
            return Spec(kind, .app, "Bir ekranı aç",
                        [.init("screen", screens.joined(separator: "|"), required: true)])

        case .undoDone:
            return Spec(kind, .today, "Bitti işaretini geri al", [.init("title", "listedeki adıyla", required: true)],
                        modules: coach)
        case .habitDone:
            return Spec(kind, .today, "Bugünkü alışkanlığı yapıldı say ya da geri al; minutes ile bugün gerçekten yaptığı dakikayı ayrı giriş olarak yaz",
                        [.init("title", "alışkanlığın adı", required: true), .init("done", "true|false"),
                         .init("minutes", "1-720: kendi söylediği dakika (5 dk, sonra 10 dk: iki ayrı giriş); done false ile bugünkü son giriş geri alınır")],
                        bridge: true,
                        modules: coach)
        case .carryOver:
            return Spec(kind, .today, "Önceki günlerden kalan işleri bugüne ekle",
                        [.init("titles", "adlar, JSON liste"), .init("all", "true: hepsi")], modules: coach)
        case .dismissLeftovers:
            return Spec(kind, .today, "Önceki günlerden kalanları bir daha gösterme",
                        [.init("titles", "adlar, JSON liste"), .init("all", "true: hepsi")], tier: .b, modules: coach)
        case .replan:
            return Spec(kind, .today, "Planı yeniden düzenle (önizleme açılır, Kişi kabul eder)", tier: .b,
                        modules: coach)
        case .undoPlan:
            return Spec(kind, .today, "Kabul edilen planı geri al", tier: .b, modules: coach)
        case .editMeal:
            return Spec(kind, .life, "Bugünkü öğünü düzelt",
                        [.init("title", "kayıttaki adıyla", required: true), .init("newTitle", ""), .init("kcal", "0-5000"),
                         .init("protein", "g"), .init("carbs", "g"), .init("fat", "g")], tier: .b, bridge: true,
                        modules: life)
        case .addRecipeMeal:
            return Spec(kind, .life, "Tariflerimden öğün ekle",
                        [.init("title", "tarifin adı", required: true), .init("portions", "0.5|1|1.5|2")], modules: life)
        case .saveRecipe:
            return Spec(kind, .life, "Tarif kaydet (porsiyon başına; aynı ad varsa günceller)",
                        [.init("title", "tarifin adı", required: true), .init("kcal", "0-5000"), .init("protein", "g"),
                         .init("carbs", "g"), .init("fat", "g"), .init("note", "en çok 200 harf")], modules: life)
        case .removeRecipe:
            return Spec(kind, .life, "Tarifi sil", [.init("title", "tarifin adı", required: true)], tier: .b, modules: life)
        case .logMeasure:
            return Spec(kind, .life, "Vücut ölçüsü (cm)",
                        [.init("metric", bodyMetrics.joined(separator: "|"), required: true), .init("amount", "cm", required: true),
                         .init("date", "boş: bugün")], modules: life)
        case .setNutritionTargets:
            return Spec(kind, .life, "Günlük besin hedefi (yok: kaldır)",
                        [.init("kcal", ""), .init("protein", "g"), .init("carbs", "g"), .init("fat", "g")], modules: life)
        case .logExercise:
            return Spec(kind, .life, "Bugünkü antrenmana hareket yaz",
                        [.init("title", "", required: true), .init("sets", "12x40, 10x42.5, 8; yok: çıkar", required: true)],
                        modules: life)
        case .startPeriod:
            return Spec(kind, .today, "Dönem başlat", [.init("date", "boş: bugün"), .init("until", "boş: 4 hafta")], modules: coach)
        case .closePeriod:
            return Spec(kind, .today, "Biten dönemi kapat", [.init("text", "not")], tier: .b, modules: coach)
        case .setHabit:
            return Spec(kind, .today, "Alışkanlık ayrıntısı (yok: kaldır)",
                        [.init("title", "", required: true), .init("identity", "kimlik"), .init("minimum", "en küçük hâli"),
                         .init("minimumMinutes", ""), .init("after", "neyin ardından"), .init("prep", "")], modules: coach)
        case .setTheme:
            return Spec(kind, .settings, "Görünüm",
                        [.init("mode", themeModes.joined(separator: "|")), .init("light", "tema adı"), .init("dark", "tema adı")], modules: coach)
        case .removeMeasurement:
            return Spec(kind, .life, "Bir günün son kilo/bel ölçümünü sil",
                        [.init("metric", "kilo|bel", required: true), .init("date", "YYYY-AA-GG, boş: bugün")],
                        tier: .b, modules: life)
        case .editReminder:
            return Spec(kind, .life, "Hatırlatıcıyı düzelt (ad, tarih, saat, tutar) ya da bekleyen işi günlerinin içinde bir güne koy",
                        [.init("title", "kayıttaki adıyla", required: true), .init("newTitle", ""),
                         .init("date", "YYYY-AA-GG"), .init("start", "SS:DD"), .init("amount", "TL"),
                         .init("planDate", "YYYY-AA-GG: işin konacağı gün, aralığının içinde"),
                         .init("planStart", "SS:DD, planDate ile; uygulama boş olduğunu denetler")], bridge: true,
                        modules: life)
        case .importSchedule:
            return Spec(kind, .life, "Attığı çizelgeyi (fotoğraf, tablo) satır satır taslağa çevir; uygulama onay ekranı açar, sen hiçbir şey yazmazsın",
                        [.init("rows", "JSON liste; her satır {date:YYYY-AA-GG, weekday, start:SS:DD, end:SS:DD, title, kind:teorik|pratik|sinav, code, unclear}. "
                               + "Okuyamadığın alanı BOŞ bırak, tahmin etme; emin olmadığını unclear'a yaz", required: true)],
                        modules: life)

        case .setWakeWindow:
            return Spec(kind, .settings, "Uyanık saatler (planın sınırı; bitiş en geç 01:00)",
                        [.init("start", "SS:DD", required: true), .init("end", "SS:DD", required: true)], tier: .b,
                        modules: coach)
        case .addFixedBlock:
            return Spec(kind, .settings, "Sabit zaman ekle (okul, staj, nöbet; o saate iş planlanmaz)",
                        [.init("title", "", required: true), .init("start", "SS:DD", required: true),
                         .init("end", "SS:DD", required: true), .init("scope", "hergun|bugun, boş: bugun"),
                         .init("days", "haftalık için [1-7], 1=Pzt (örn. her çarşamba [3])")], modules: coach)
        case .removeFixedBlock:
            return Spec(kind, .settings, "Sabit zamanı kaldır; yalnız bir oluşum mu, kalıcı mı açık değilse sor",
                        [.init("title", "listedeki adıyla", required: true),
                         .init("scope", "bugun: yalnız bugün; gun: yalnız date; hergun: kalıcı, açıkça istenmiş", required: true),
                         .init("date", "gun için YYYY-MM-DD; diğerlerinde verme")], tier: .b,
                        modules: coach)
        case .setTimeRules:
            return Spec(kind, .settings, "Saat tercihleri (yeni planlarda)",
                        [.init("on", "true|false"), .init("wakeBuffer", "kalkınca boşluk, dk 0-180")], tier: .b, modules: coach)
        case .setNotifications:
            return Spec(kind, .settings, "Bildirim ayarları",
                        [.init("on", "true|false"), .init("motivation", "true|false"), .init("nightQuiz", "true|false"),
                         .init("eveningDetails", "true|false: akşam rakamları"),
                         .init("limit", "0-12|sinirsiz"), .init("planLead", "işten önce, dk: 0|5|10|15|30"),
                         .init("quietStart", "SS:DD, yarım saat"),
                         .init("quietEnd", "SS:DD, yarım saat")], tier: .b, defaults: notificationKeys)
        case .setLifeCard:
            return Spec(kind, .settings, "Yaşam ekranında bir kart",
                        [.init("card", lifeCards.joined(separator: "|"), required: true), .init("visible", "true|false"),
                         .init("size", "kucuk|orta|buyuk"), .init("position", "1-9")], defaults: [lifeLayoutKey])
        case .deleteChat:
            return Spec(kind, .settings, "Eski bir sohbeti sil (açık sohbet silinmez; geri alınamaz)",
                        [.init("title", "Sohbetler'deki adıyla", required: true)], tier: .b)


        case .setRealDataToClaude:
            return Spec(kind, .coach, "\"Gerçek verilerim Claude'a gitsin\" (açmak ayrı onay)",
                        [.init("on", "true|false", required: true)], tier: .bPlus)
        case .setBridgeWrites:
            return Spec(kind, .coach, "\"Claude iş bırakabilsin\" (açmak ayrı onay)",
                        [.init("on", "true|false", required: true)], tier: .bPlus)
        case .setBridgeShare:
            return Spec(kind, .coach, "Claude'a giden özete bir bölümü ekle ya da çıkar",
                        [.init("part", shareParts.joined(separator: "|"), required: true),
                         .init("on", "true|false", required: true)], tier: .bPlus)
        case .unpairBridge:
            return Spec(kind, .coach, "Claude bağlantısını bu cihazdan kaldır", tier: .bPlus)
        case .wipeServer:
            return Spec(kind, .coach, "Sunucudaki verileri sil (geri alınamaz)", tier: .bPlus)
        case .setDeviceSync:
            return Spec(kind, .coach, "İki cihaz eşitlemesini aç ya da kapat",
                        [.init("on", "true|false", required: true)], tier: .bPlus)
        case .setChatSync:
            return Spec(kind, .coach, "Koç sohbetleri de eşitlensin",
                        [.init("on", "true|false", required: true)], tier: .bPlus)
        case .resetSync:
            return Spec(kind, .coach, "Eşitleme kaydını sıfırla (önce yedek)", tier: .bPlus)
        case .syncRecovery:
            return Spec(kind, .coach, "Sunucu silindikten sonraki seçim",
                        [.init("choice", syncRecoveries.joined(separator: "|"), required: true)], tier: .bPlus)
        case .syncResolve:
            return Spec(kind, .coach, "Eşitleme sorusunu cevapla (hangisi kalsın)",
                        [.init("part", syncParts.joined(separator: "|"), required: true),
                         .init("keep", "bu|oteki", required: true)], tier: .bPlus)
        case .syncFirstStart:
            return Spec(kind, .coach, "İlk eşitlemeyi başlat (iki taraf gösterildikten sonra)",
                        [.init("choice", syncFirstChoices.joined(separator: "|"), required: true)], tier: .bPlus)
        case .restorePreviousCopy:
            return Spec(kind, .settings, "Bir bölümü önceki kopyasına döndür (Veri ve yedek)",
                        [.init("part", recordParts.joined(separator: "|"), required: true)], tier: .bPlus,
                        modules: [coachDocument, lifeDocument, memoryDocument, studyDocument])


        case .addBook:
            return Spec(kind, .study, "TUS kitabı ekle",
                        [.init("title", "kitap adı", required: true), .init("course", "ders", required: true),
                         .init("group", "temel|klinik"), .init("pages", "1-20000"), .init("kind", "konu|soru")], modules: study)
        case .addTopic:
            return Spec(kind, .study, "Kitaba bölüm ya da alt başlık ekle",
                        [book, .init("title", "", required: true), .init("parent", "üst bölüm"), .init("firstPage", ""),
                         .init("lastPage", "")], modules: study)
        case .setBookPages:
            return Spec(kind, .study, "Kitabın sayfa sayısı", [book, .init("pages", "1-20000", required: true)], modules: study)
        case .setBookStatus:
            return Spec(kind, .study, "Ana kitap yap / ilk turu bitti / bitti işaretini kaldır",
                        [book, .init("status", "ana|bitti|bitmedi", required: true)], modules: study)
        case .setBookOrder:
            return Spec(kind, .study, "Kitap (çalışma) sırası", [books], tier: .b, modules: study)
        case .studyTimer:
            return Spec(kind, .study, "TUS sayacı; bitir ölçülen süreyi kaydeder (söylediği sayfa ve D/Y/B ile), sil kaydetmeden kapatır. Sayaç açık kalmışsa bitir + stoppedAt: bıraktığını söylediği saat; bu yazmaz, bitiş sayfasını o saat önerisiyle açar ve saati orada kendisi onaylar",
                        [.init("action", "baslat|duraklat|devam|bitir|sil", required: true), .init("book", "baslat için"),
                         .init("topic", ""), .init("phase", studyPhases.joined(separator: "|")), .init("firstPage", "bitir"),
                         .init("lastPage", ""), .init("correct", ""), .init("incorrect", ""), .init("blank", ""),
                         .init("stoppedAt", "SS:DD, yalnız bitir; öneridir, kayıt onun onayıyla")], modules: study)
        case .logStudy:
            return Spec(kind, .study, "Elle TUS kaydı: sayfa, D/Y/B, not ya da söylediği süre (minutes). Kitap söylemediyse yalnız minutes yaz, kitabı sorma ve uydurma",
                        [.init("book", "yalnız söylediyse"), .init("topic", ""), .init("date", "boş: bugün"), .init("minutes", "1-720, yalnız söylediği"),
                         .init("phase", studyPhases.joined(separator: "|")), .init("firstPage", ""), .init("lastPage", ""),
                         .init("correct", "D"), .init("incorrect", "Y"), .init("blank", "B"), .init("exam", "deneme: true, kitapsız olur"),
                         .init("note", "")], bridge: true, modules: study)
        case .editStudyRecord:
            return Spec(kind, .study, "O günkü tek TUS kaydını düzelt; minutes: sohbetten yazılan sürenin yenisi (0 = süreyi sil; sayfa, soru ya da not varsa kayıt onlarla kalır). Sayacın süresi değişmez",
                        [book, .init("date", "", required: true), .init("minutes", "0-720"), .init("firstPage", ""),
                         .init("lastPage", ""), .init("correct", ""), .init("incorrect", ""), .init("blank", ""),
                         .init("note", "")],
                        tier: .b, bridge: true, modules: study)
        case .attributePastReview:
            return Spec(kind, .study, "Önceden kaydedilmiş, kitap atanmamış elle girilen sürenin bir kısmını veya tamamını günü gelmiş tek geçmiş tekrara bağla; yeni süre ekleme. Kaynak belirsizse sor; puan yoksa tekrar açık kalır",
                        [book, .init("date", "kaynak günü", required: true), .init("minutes", "aktarılacak 1-720", required: true),
                         .init("sourceMinutes", "kaynak süresinin tamamı, yalnız biliniyorsa"), .init("topic", "ya da sayfalar"),
                         .init("firstPage", ""), .init("lastPage", ""), .init("recall", "1-5, yalnız sahibinin söylediği")],
                        tier: .b, modules: study)
        case .completeReview:
            return Spec(kind, .study, "Açık tekrarı tamamla (puanı onun söylediği)",
                        [book, .init("topic", "ya da sayfalar"), .init("firstPage", ""), .init("lastPage", ""),
                         .init("recall", "1-5", required: true)], bridge: true, modules: study)
        case .scheduleReview:
            return Spec(kind, .study, "Tekrar ekle",
                        [book, .init("topic", "ya da sayfalar"), .init("firstPage", ""), .init("lastPage", ""),
                         .init("date", "", required: true)], modules: study)
        case .addWrongQuestion:
            return Spec(kind, .study, "Yanlış defterine ekle",
                        [book, .init("topic", ""), .init("question", ""), .init("answer", ""),
                         .init("reason", wrongReasons.joined(separator: "|")), .init("asCard", "Yanlışlarım kartı")],
                        bridge: true, modules: study)
        case .askAgain:
            return Spec(kind, .study, "\"Bunu bana tekrar sor\": konuşulan konudan soru kartı",
                        [.init("course", "ders", required: true), .init("topic", ""), .init("question", "", required: true),
                         .init("answer", "", required: true), .init("source", "yalnız biliniyorsa")],
                        bridge: true, modules: study)
        case .setStudyGoal:
            return Spec(kind, .study, "Günlük TUS hedefi (0: yok)", [.init("minutes", "60-720, 30'un katı", required: true)],
                        defaults: [studyGoalKey])
        case .setStudyStrategy:
            return Spec(kind, .study, "TUS tur + kısa tekrar stratejisi (yalnız açık istekte; açık tekrar tarihleri değişmez)",
                        [.init("enabled", "true|false"), .init("todayOnly", "yalnız yüzde/booksPerDay"),
                         .init("fillReviewPercent", "0-100"), .init("tourReviewPercent", "0-100"),
                         .init("questionPercent", "0-100; tur tekrar + soru en çok 100"),
                         .init("fillRecallEvery", "1-365 gün"), .init("fillRecallMinutes", "1-120 dk"),
                         .init("gap1", "1-365 gün"), .init("gap2", "1-365 gün"), .init("gap3", "1-365 gün"),
                         .init("gap4", "1-365 gün"), .init("gap5", "1-365 gün"),
                         .init("unratedGap", "1-365 gün"), .init("targetTours", "1-99"), .init("expectedBooks", "0-99; 0: kayıtlılar"), .init("booksPerDay", "1-99"),
                         .init("book", "yalnız gap1-5 ile"), .init("resetBookGaps", "true: book aralığını kaldır")],
                        modules: study)
        case .setExamSettings:
            return Spec(kind, .study, "TUS sınav günü ve otomatik tekrar",
                        [.init("date", "sınav günü"), .init("exact", "kesin tarih"), .init("autoReviews", "true|false")],
                        defaults: [examDayKey, examExactKey, autoReviewKey])
        case .archiveDeck:
            return Spec(kind, .study, "Desteyi arşivle/çıkar", [deck, .init("on", "true|false", required: true)], modules: study)
        case .deleteDeck:
            return Spec(kind, .study, "Desteyi kartlarıyla sil", [deck], tier: .b, modules: study)
        case .editCard:
            return Spec(kind, .study, "Kartı düzelt", [deck, front, .init("newFront", ""), .init("newBack", "")],
                        tier: .b, modules: study)
        case .archiveCard:
            return Spec(kind, .study, "Kartı arşivle/çıkar", [deck, front, .init("on", "true|false", required: true)],
                        modules: study)
        case .deleteCard:
            return Spec(kind, .study, "Kartı sil", [deck, front], tier: .b, modules: study)
        case .addStarterDeck:
            return Spec(kind, .study, "Hazır desteyi ekle", [.init("title", "deste adı", required: true)], modules: study)
        case .setBookKind:
            return Spec(kind, .study, "Kitap türü", [book, .init("kind", "konu|soru", required: true)], modules: study)
        case .addVideo:
            return Spec(kind, .study, "Bölüme video ekle",
                        [book, chapter, .init("minutes", "1-1440", required: true), .init("title", "video adı")],
                        bridge: true, modules: study)
        case .setChapterVideos:
            return Spec(kind, .study, "Bölümün video listesini değiştir",
                        [book, chapter, .init("videos", "[{title?, minutes}], JSON", required: true)], tier: .b,
                        modules: study)
        case .setWatched:
            return Spec(kind, .study, "Uygulamadan önce izlenen (0: sil)",
                        [book, .init("chapter", "boş: kitap"), .init("minutes", "", required: true)], bridge: true,
                        modules: study)
        case .setRemaining:
            return Spec(kind, .study, "Kalan video süresi",
                        [book, .init("chapter", "boş: kitap"), .init("minutes", ""), .init("clear", "true: sil")],
                        bridge: true, modules: study)
        case .setBookVideo:
            return Spec(kind, .study, "Kitabın toplam videosu (0: sil)", [book, .init("minutes", "", required: true)],
                        bridge: true, modules: study)
        case .setFilled:
            return Spec(kind, .study, "Dolduruldu işareti (bölüm ya da kitap; false: kaldır)",
                        [book, .init("chapter", "boş: kitabın tamamı"), .init("done", "true|false", required: true)],
                        bridge: true, modules: study)
        case .setFillOrder:
            return Spec(kind, .study, "Doldurma sırası (soru kitabı girmez)", [books], tier: .b, modules: study)
        case .setFillTarget:
            return Spec(kind, .study, "Kitabın hedef günü", [.init("book", "boş: şimdiki"), .init("date", ""), .init("clear", "true: kaldır")],
                        modules: study)
        case .setQuestionCounts:
            return Spec(kind, .study, "Soru kitabı bölümünün soru sayıları",
                        [book, chapter, .init("mustKnow", "Bilmeden Olmaz"), .init("mustSolve", "Çözmeden Olmaz")],
                        bridge: true, modules: study)
        case .queueBook:
            return Spec(kind, .study, "Kitap paketini TUS gelen kutusuna koy (o önizleyip Ekle der)",
                        [.init("text", "kitap paketi metni", required: true)])
        case .reloadStudy:
            return Spec(kind, .study, "TUS verisini diskten yeniden oku")
        }
    }
}

extension CoachCommand {


    public struct Review: Equatable, Sendable {
        public let kept: [CoachCommand]
        public let dropped: [String]


        public let doubts: [Int: String]

        public init(kept: [CoachCommand], dropped: [String], doubts: [Int: String] = [:]) {
            self.kept = kept
            self.dropped = dropped
            self.doubts = doubts
        }
    }



    private static let recordKinds: Set<Kind> = [
        .addWater, .sleep, .practice, .workoutDone, .doneTask, .habitDone, .logSchoolStudy, .logStudy, .addMeal, .addRecipeMeal,
        .logWeight, .logMeasure, .logExercise, .completeReview, .completeReminder, .addWrongQuestion, .rememberNote,
    ]



    public var standsBesideAnotherDaysPlan: Bool { Self.recordKinds.contains(kind) || date != nil }


    private static let planKinds: Set<Kind> = [
        .addTask, .removeTask, .morningPlan, .dayPlan, .aheadTask, .lockTask, .setDayType, .setStudyDay, .postponePassed,
        .addRoutine, .removeRoutine, .badDay, .reorderTasks, .carryOver, .dismissLeftovers, .replan, .undoPlan,
        .addFixedBlock, .removeFixedBlock
    ]
    var changesPlan: Bool { Self.planKinds.contains(kind) || (kind == .editReminder && args["planDate"] != nil) }
    var isRecord: Bool { Self.recordKinds.contains(kind) }




    public static let strongFromWebOrPhoto =
        "Bu işlem fotoğraflı/web'li bir cevaptan geldiği için gösterilmedi; isteğini ayrıca yaz."


    static let wholeList = "*"

    static let refusedMark = "!"





    public static func review(_ raw: [CoachCommand], unreadable: [String] = [], today: LocalDay,
                              fromWebOrPhoto: Bool = false) -> Review {
        var kept: [CoachCommand] = []
        var dropped: [String] = unreadable.map { name in
            if name == wholeList { return "Koç'un yazdığı işlemler okunamadı; hiçbiri yapılmadı" }
            if name.hasPrefix(refusedMark), let kind = Kind(rawValue: String(name.dropFirst())) {
                return "\(spec(kind).summary): Koç bunu böyle yapamaz; yapılmadı. Günü yazıp “… için plan yaz” de"
            }
            return Kind(rawValue: name).map { "\(spec($0).summary): okunamadı" } ?? "Bilinmeyen işlem (\(String(name.prefix(30))))"
        }
        for c in raw {
            if let why = c.manualOnlyReason {
                dropped.append("\(c.spec.summary): \(why)")
                continue
            }
            if fromWebOrPhoto, c.tier == .bPlus {
                dropped.append("\(c.spec.summary) — \(strongFromWebOrPhoto)")
                continue
            }
            guard let ok = c.checked(today: today) else {
                dropped.append("\(c.spec.summary): eksik ya da sınır dışı bilgi")
                continue
            }
            guard !kept.contains(ok) else { continue }
            guard kept.count < limit else {
                dropped.append("\(c.spec.summary): bir cevapta en fazla \(limit) işlem")
                continue
            }
            kept.append(ok)
        }
        return Review(kept: kept, dropped: dropped)
    }


    public static func droppedNotice(_ dropped: [String]) -> String? {
        guard !dropped.isEmpty else { return nil }
        let shown = dropped.prefix(5).joined(separator: "; ")
        let more = dropped.count > 5 ? " (ve \(dropped.count - 5) tane daha)" : ""
        return "\(dropped.count) işlem gösterilmedi: \(shown)\(more). İstersen daha açık yaz ya da elle yap."
    }
}

extension CoachCommand {

    public static let appNoteLimit = 800




    public static func appNote(commands: [CoachCommand], results: [String?]?, dismissed: Bool,
                               dropped: [String]) -> String? {
        var parts: [String] = []
        if !commands.isEmpty {
            if let results {
                let done = results.filter { $0 == nil }.count
                let uncertain = zip(commands, results).compactMap { c, r in
                    CoachActionCard.isUncertainReason(r) ? c.line() : nil
                }
                if uncertain.isEmpty {
                    parts.append("önceki cevabındaki \(commands.count) işlemden \(done) tanesi yapıldı")
                } else {
                    parts.append("sonucu belirsiz, kontrol etmeden tekrarlama: " + uncertain.joined(separator: "; "))
                    parts.append("\(done) işlemin yapıldığı doğrulandı")
                }
                let failed = zip(commands, results).compactMap { pair -> String? in
                    let (c, r) = pair
                    guard let r, !CoachActionCard.isUncertainReason(r) else { return nil }
                    return "\(c.line()) — \(r)"
                }
                if !failed.isEmpty { parts.append("yapılmayan: " + failed.joined(separator: "; ")) }
            } else if dismissed {
                parts.append("önceki cevabındaki işlemleri onaylamadı; hiçbiri yapılmadı")
            } else {
                parts.append("önceki cevabındaki işlemler onay bekliyor; henüz yapılmadı")
            }
        }
        if !dropped.isEmpty { parts.append("\(dropped.count) işlem gösterilmedi: " + dropped.joined(separator: "; ")) }
        guard !parts.isEmpty else { return nil }
        var body = parts.joined(separator: ". ")
        if body.count > appNoteLimit { body = String(body.prefix(appNoteLimit - 1)) + "…" }
        return "[Uygulama: " + CoachContext.dataLine(body) + ".]"
    }
}
