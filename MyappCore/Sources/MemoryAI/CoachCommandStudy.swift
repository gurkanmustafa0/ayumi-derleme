import Foundation
import SharedKernel










extension CoachCommand {
    public static let studyKinds: Set<Kind> = [
        .addBook, .addTopic, .setBookPages, .setBookStatus, .setBookOrder, .studyTimer, .logStudy, .editStudyRecord, .attributePastReview,
        .completeReview, .scheduleReview, .addWrongQuestion, .askAgain, .setStudyGoal, .setExamSettings, .setStudyStrategy, .archiveDeck, .deleteDeck,
        .editCard, .archiveCard, .deleteCard, .addStarterDeck, .setBookKind, .addVideo, .setChapterVideos, .setWatched,
        .setRemaining, .setBookVideo, .setFilled, .setFillOrder, .setFillTarget, .setQuestionCounts, .queueBook,
        .reloadStudy,
    ]


    public static let studyDocument = "study"

    public static let studyGoalKey = "tus.dailyGoalMinutes"
    public static let examDayKey = "tus.examDay"
    public static let examExactKey = "tus.examDayIsExact"
    public static let autoReviewKey = "tus.autoReview"

    static let bookKinds = ["konu", "soru"]
    static let courseGroups = ["temel", "klinik"]
    static let bookStatuses = ["ana", "bitti", "bitmedi"]
    static let timerActions = ["baslat", "duraklat", "devam", "bitir", "sil"]

    public static let studyPhases = ["video", "okuma", "ilkogrenme", "aktifhatirlama", "soru", "yanlisanalizi", "tekrar"]
    static let wrongReasons = ["bilgi", "karistirma", "dikkat", "sure", "diger"]
    static let studyNameLimit = 80
    static let maxPages = 20_000

    public static let packageByteLimit = 16 * 1024
    public static let packageLineLimit = 400

    public static let saidStudyMinutes = 1...720

    static let studyPhaseNames = ["video": "Video / Doldurma", "okuma": "Yeni sayfa (okuma)", "ilkogrenme": "İlk öğrenme / okuma",
                                  "aktifhatirlama": "Aktif hatırlama", "soru": "Soru çözme", "yanlisanalizi": "Yanlış analizi",
                                  "tekrar": "Tekrar"]


    public static func onlyChatTimeArgs(_ args: [String: JSONValue]) -> Bool {
        args.allSatisfy { $0.key == "book" || $0.value == .null }
    }

    public static let studyGoalChoices = [0] + Array(stride(from: 60, through: 720, by: 30))


    public static let askedQuestionLimit = 500, askedAnswerLimit = 1000, askedSourceLimit = 200
    static func cleanLines(_ raw: String?, limit: Int) -> String? {
        guard let t = raw?.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
              !t.isEmpty, t.count <= limit,
              !t.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) && $0 != "\n" }) else { return nil }
        return t
    }


    var studyTier: Tier? {
        switch kind {
        case .studyTimer where string("action") == "sil": return .b
        case .setFilled where bool("done") == false: return .b
        case .setExamSettings where args["autoReviews"] != nil: return .b

        case .setWatched where minutes == 0, .setBookVideo where minutes == 0: return .b
        case .setRemaining where bool("clear") == true, .setFillTarget where bool("clear") == true: return .b
        case .setBookStatus where string("status") == "bitmedi": return .b
        default: return nil
        }
    }

    private func name(_ key: String, limit: Int = CoachCommand.studyNameLimit) -> String? {
        Self.cleanText(string(key), limit: limit)
    }


    static func cleanPackage(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let t = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.utf8.count <= packageByteLimit,
              t.split(separator: "\n", omittingEmptySubsequences: false).count <= packageLineLimit,
              !t.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) && $0 != "\n" && $0 != "\t" }),
              packageBook(t) != nil else { return nil }
        return t
    }


    public static func packageBook(_ text: String) -> String? {
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("#") else { continue }
            let body = t.dropFirst().trimmingCharacters(in: .whitespaces)
            guard let colon = body.firstIndex(of: ":") else { continue }
            let key = body[..<colon].folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr"))
                .replacingOccurrences(of: "ı", with: "i").trimmingCharacters(in: .whitespaces)
            let value = body[body.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if key == "kitap", !value.isEmpty { return value }
        }
        return nil
    }


    static func duration(_ minutes: Int) -> String {
        let h = max(0, minutes) / 60, m = max(0, minutes) % 60
        if h == 0 { return "\(m) dk" }
        return m == 0 ? "\(h) sa" : "\(h) sa \(m) dk"
    }


    func checkedStudy(today: LocalDay) -> CoachCommand? {
        var a: [String: JSONValue] = [:]
        func put(_ key: String, _ value: String?) { if let value { a[key] = .string(value) } }
        func make(title: String? = nil, minutes: Int? = nil, date: String? = nil, text: String? = nil) -> CoachCommand {
            CoachCommand(kind: kind, title: title, minutes: minutes, date: date, text: text, args: a)
        }

        func count(_ key: String, _ range: ClosedRange<Int>) -> (ok: Bool, value: Int?) {
            guard args[key] != nil else { return (true, nil) }
            guard let n = int(key), range.contains(n) else { return (false, nil) }
            return (true, n)
        }

        func pages() -> Bool {
            let f = count("firstPage", 1...Self.maxPages), l = count("lastPage", 1...Self.maxPages)
            guard f.ok, l.ok, (f.value == nil) == (l.value == nil) else { return false }
            if let first = f.value, let last = l.value {
                guard first <= last else { return false }
                a["firstPage"] = .number(Double(first)); a["lastPage"] = .number(Double(last))
            }
            return true
        }

        func questions() -> Bool {
            let keys = ["correct", "incorrect", "blank"]
            let values = keys.map { count($0, 0...10_000) }
            guard values.allSatisfy(\.ok) else { return false }
            let given = values.compactMap(\.value)
            guard given.isEmpty || given.count == 3 else { return false }
            for (k, v) in zip(keys, values) { if let n = v.value { a[k] = .number(Double(n)) } }
            return true
        }
        func needBook() -> Bool {
            guard let b = name("book") else { return false }
            a["book"] = .string(b)
            return true
        }
        func optional(_ key: String, limit: Int = Self.studyNameLimit) -> Bool {
            guard args[key] != nil else { return true }
            guard let v = name(key, limit: limit) else { return false }
            a[key] = .string(v)
            return true
        }
        func flag(_ key: String, required: Bool = false) -> Bool {
            guard args[key] != nil else { return !required }
            guard let b = bool(key) else { return false }
            a[key] = .bool(b)
            return true
        }
        func day(_ range: ClosedRange<Int>) -> String? {
            guard let d = Self.day(date), let first = try? today.adding(days: range.lowerBound),
                  let last = try? today.adding(days: range.upperBound), d >= first, d <= last else { return nil }
            return d.description
        }
        func list(_ key: String) -> Bool {
            guard let raw = strings(key), !raw.isEmpty, raw.count <= 60 else { return false }
            let clean = raw.compactMap { Self.cleanText($0, limit: Self.studyNameLimit) }
            let keys = Set(clean.map { $0.lowercased(with: Locale(identifier: "tr_TR")) })
            guard clean.count == raw.count, keys.count == clean.count else { return false }
            a[key] = .array(clean.map { .string($0) })
            return true
        }
        func minutesArg(_ range: ClosedRange<Int>) -> Int? {
            guard let m = minutes, range.contains(m) else { return nil }
            return m
        }

        switch kind {
        case .addBook:
            guard let t = Self.cleanText(title, limit: Self.studyNameLimit), let course = name("course", limit: 40) else { return nil }
            a["course"] = .string(course)
            if args["group"] != nil { guard let g = choice("group", Self.courseGroups) else { return nil }; a["group"] = .string(g) }
            if args["kind"] != nil { guard let k = choice("kind", Self.bookKinds) else { return nil }; a["kind"] = .string(k) }
            let p = count("pages", 1...Self.maxPages)
            guard p.ok else { return nil }
            if let n = p.value { a["pages"] = .number(Double(n)) }
            return make(title: t)
        case .addTopic:
            guard needBook(), let t = Self.cleanText(title, limit: Self.studyNameLimit), optional("parent"), pages() else { return nil }
            return make(title: t)
        case .setBookPages:
            guard needBook(), let n = int("pages"), (1...Self.maxPages).contains(n) else { return nil }
            a["pages"] = .number(Double(n))
            return make()
        case .setBookStatus:
            guard needBook(), let s = choice("status", Self.bookStatuses) else { return nil }
            a["status"] = .string(s)
            return make()
        case .setBookOrder, .setFillOrder:
            guard list("books") else { return nil }
            return make()
        case .studyTimer:
            guard let action = choice("action", Self.timerActions) else { return nil }
            a["action"] = .string(action)
            if action == "baslat" {
                guard needBook(), optional("topic") else { return nil }
                if args["phase"] != nil { guard let p = choice("phase", Self.studyPhases) else { return nil }; a["phase"] = .string(p) }
                else { a["phase"] = .string("okuma") }
            }




            if action == "bitir" {
                guard minutes == nil, pages(), questions() else { return nil }
                if args["stoppedAt"] != nil {
                    guard let end = string("stoppedAt"), CoachCommand.minute(end) != nil,
                          a["firstPage"] == nil, a["correct"] == nil else { return nil }
                    a["stoppedAt"] = .string(end)
                }
            }
            return make()
        case .logStudy:



            guard args["seconds"] == nil else { return nil }
            if let m = minutes { guard Self.saidStudyMinutes.contains(m) else { return nil } }


            if args["book"] == nil, minutes != nil, args["topic"] == nil, args["firstPage"] == nil, args["correct"] == nil { }

            else if args["book"] == nil, args["exam"] == .bool(true), args["topic"] == nil, args["firstPage"] == nil { }
            else { guard needBook() else { return nil } }
            guard optional("topic"), pages(), questions(), optional("note", limit: 200), flag("exam") else { return nil }
            if args["phase"] != nil {
                guard minutes != nil, let p = choice("phase", Self.studyPhases) else { return nil }
                a["phase"] = .string(p)
            }
            let d = date == nil ? today.description : day(-60...0)
            guard let d else { return nil }
            guard minutes != nil || a["firstPage"] != nil || a["correct"] != nil || a["note"] != nil else { return nil }
            if a["exam"] == .bool(true), a["correct"] == nil { return nil }
            return make(minutes: minutes, date: d)
        case .editStudyRecord:





            guard args["seconds"] == nil else { return nil }
            if let m = minutes {
                guard m == 0 || Self.saidStudyMinutes.contains(m), Self.onlyChatTimeArgs(args) else { return nil }
            }
            guard needBook(), let d = day(-366...0), pages(), questions(), optional("note", limit: 200) else { return nil }
            guard minutes != nil || a["firstPage"] != nil || a["correct"] != nil || a["note"] != nil else { return nil }
            return make(minutes: minutes, date: d)
        case .attributePastReview:

            let allowed: Set<String> = ["book", "topic", "firstPage", "lastPage", "sourceMinutes", "recall"]
            guard Set(args.keys).isSubset(of: allowed), title == nil, amount == nil, start == nil,
                  end == nil, area == nil, text == nil, self.day == nil,
                  let d = day(-366...0), let m = minutes, Self.saidStudyMinutes.contains(m),
                  needBook(), optional("topic"), pages(), !(a["topic"] != nil && a["firstPage"] != nil) else { return nil }
            let source = count("sourceMinutes", Self.saidStudyMinutes), rating = count("recall", 1...5)
            guard source.ok, rating.ok, source.value.map({ $0 >= m }) ?? true else { return nil }
            if let original = source.value { a["sourceMinutes"] = .number(Double(original)) }
            if let r = rating.value { a["recall"] = .number(Double(r)) }
            return make(minutes: m, date: d)
        case .completeReview, .scheduleReview:
            guard needBook(), optional("topic"), pages(), !(a["topic"] != nil && a["firstPage"] != nil) else { return nil }
            if kind == .completeReview {
                guard let r = int("recall"), (1...5).contains(r) else { return nil }
                a["recall"] = .number(Double(r))
                return make()
            }
            guard let d = day(0...730) else { return nil }
            return make(date: d)
        case .addWrongQuestion:
            guard needBook(), optional("topic"), optional("question", limit: 500), optional("answer", limit: 500),
                  flag("asCard") else { return nil }
            if args["reason"] != nil {
                let r = choice("reason", ["bilgieksigi", "zaman"] + Self.wrongReasons)
                guard let r else { return nil }
                a["reason"] = .string(["bilgieksigi": "bilgi", "zaman": "sure"][r] ?? r)
            }
            if a["asCard"] == .bool(true), a["question"] == nil { return nil }
            return make()
        case .askAgain:
            guard let c = name("course", limit: 60), optional("topic"), let q = name("question", limit: Self.askedQuestionLimit),
                  let ans = Self.cleanLines(string("answer"), limit: Self.askedAnswerLimit),
                  optional("source", limit: Self.askedSourceLimit) else { return nil }
            a["course"] = .string(c); a["question"] = .string(q); a["answer"] = .string(ans)
            return make()
        case .setStudyGoal:
            guard let m = minutes, Self.studyGoalChoices.contains(m) else { return nil }
            return make(minutes: m)
        case .setStudyStrategy:
            let gaps = (1...5).map { "gap\($0)" }
            let dailyKeys = ["fillReviewPercent", "tourReviewPercent", "questionPercent", "booksPerDay"]
            let rangeKeys: [(String, ClosedRange<Int>)] = [
                ("fillReviewPercent", 0...100), ("tourReviewPercent", 0...100), ("questionPercent", 0...100),
                ("fillRecallEvery", 1...365), ("fillRecallMinutes", 1...120), ("unratedGap", 1...365),
                ("targetTours", 1...99), ("expectedBooks", 0...99), ("booksPerDay", 1...99)
            ] + gaps.map { ($0, 1...365) }
            let allowed = Set(rangeKeys.map { $0.0 } + ["enabled", "todayOnly", "book", "resetBookGaps"])
            guard Set(args.keys).isSubset(of: allowed), flag("enabled"), flag("todayOnly"),
                  flag("resetBookGaps"), optional("book") else { return nil }
            for (key, range) in rangeKeys {
                let v = count(key, range)
                guard v.ok else { return nil }
                if let n = v.value { a[key] = .number(Double(n)) }
            }
            if let review = int("tourReviewPercent"), let questions = int("questionPercent"), review + questions > 100 { return nil }
            if a["todayOnly"] == .bool(true) {
                guard Set(a.keys).isSubset(of: Set(dailyKeys + ["todayOnly"])),
                      dailyKeys.contains(where: { a[$0] != nil }) else { return nil }
            } else if a["book"] != nil {
                guard Set(a.keys).isSubset(of: Set(gaps + ["book", "resetBookGaps", "todayOnly"])),
                      (a["resetBookGaps"] == .bool(true)) != gaps.contains(where: { a[$0] != nil }) else { return nil }
            } else {
                guard a["resetBookGaps"] == nil,
                      a.keys.contains(where: { $0 != "todayOnly" }) else { return nil }
            }
            return make()
        case .setExamSettings:
            guard flag("exact"), flag("autoReviews") else { return nil }
            var d: String?
            if date != nil { guard let v = day(0...3650) else { return nil }; d = v }
            guard d != nil || a["exact"] != nil || a["autoReviews"] != nil else { return nil }
            return make(date: d)
        case .archiveDeck:
            guard let d = name("deck", limit: 60), let on = bool("on") else { return nil }
            a["deck"] = .string(d); a["on"] = .bool(on)
            return make()
        case .deleteDeck:
            guard let d = name("deck", limit: 60) else { return nil }
            a["deck"] = .string(d)
            return make()
        case .editCard, .archiveCard, .deleteCard:
            guard let d = name("deck", limit: 60), let f = name("front", limit: 2000) else { return nil }
            a["deck"] = .string(d); a["front"] = .string(f)
            if kind == .archiveCard { guard let on = bool("on") else { return nil }; a["on"] = .bool(on) }
            if kind == .editCard {
                guard optional("newFront", limit: 2000), optional("newBack", limit: 2000),
                      a["newFront"] != nil || a["newBack"] != nil else { return nil }
            }
            return make()
        case .addStarterDeck:
            guard let t = Self.cleanText(title, limit: 60) else { return nil }
            return make(title: t)
        case .setBookKind:
            guard needBook(), let k = choice("kind", Self.bookKinds) else { return nil }
            a["kind"] = .string(k)
            return make()
        case .addVideo:
            guard needBook(), let c = name("chapter"), let m = minutesArg(1...1440) else { return nil }
            a["chapter"] = .string(c)
            if title != nil { guard let t = Self.cleanText(title, limit: 80) else { return nil }; return make(title: t, minutes: m) }
            return make(minutes: m)
        case .setChapterVideos:
            guard needBook(), let c = name("chapter") else { return nil }
            a["chapter"] = .string(c)
            guard case .array(let items)? = json("videos"), items.count <= 60 else { return nil }
            var videos: [JSONValue] = []
            for item in items {
                var minutes: Int?, title: String?
                switch item {
                case .number, .string: minutes = Self.intValue(item)
                case .object(let o):
                    minutes = o["minutes"].flatMap(Self.intValue)
                    if let t = o["title"], t != .null {
                        guard let clean = Self.cleanText(Self.textValue(t), limit: 80) else { return nil }
                        title = clean
                    }
                default: return nil
                }
                guard let m = minutes, (1...1440).contains(m) else { return nil }
                var o: [String: JSONValue] = ["minutes": .number(Double(m))]
                if let title { o["title"] = .string(title) }
                videos.append(.object(o))
            }
            a["videos"] = .array(videos)
            return make()
        case .setWatched, .setBookVideo:
            guard needBook(), optional("chapter"), let m = minutesArg(0...100_000) else { return nil }
            if kind == .setBookVideo, a["chapter"] != nil { return nil }
            return make(minutes: m)
        case .setRemaining:
            guard needBook(), optional("chapter") else { return nil }

            if minutes == nil, bool("clear") == true { a["clear"] = .bool(true); return make() }
            guard let m = minutesArg(0...100_000) else { return nil }
            return make(minutes: m)
        case .setFilled:
            guard needBook(), optional("chapter"), flag("done", required: true) else { return nil }
            return make()
        case .setFillTarget:
            guard optional("book") else { return nil }
            if date == nil, bool("clear") == true { a["clear"] = .bool(true); return make() }
            guard let d = day(0...3650) else { return nil }
            return make(date: d)
        case .setQuestionCounts:
            guard needBook(), let c = name("chapter") else { return nil }
            a["chapter"] = .string(c)
            let k = count("mustKnow", 0...100_000), s = count("mustSolve", 0...100_000)
            guard k.ok, s.ok, k.value != nil || s.value != nil else { return nil }
            if let n = k.value { a["mustKnow"] = .number(Double(n)) }
            if let n = s.value { a["mustSolve"] = .number(Double(n)) }
            return make()
        case .queueBook:
            guard let t = Self.cleanPackage(text ?? string("package")) else { return nil }
            return make(text: t)
        case .reloadStudy:
            return make()
        default:
            return nil
        }
    }


    func lineStudy() -> String {
        let book = string("book") ?? ""
        let chapter = string("chapter")
        let at = book + (chapter.map { " › " + $0 } ?? "")
        let span: String? = int("firstPage").flatMap { f in int("lastPage").map { "s. \(f)–\($0)" } }
        func q() -> String? {
            guard let c = int("correct"), let i = int("incorrect"), let b = int("blank") else { return nil }
            return "\(c + i + b) soru: \(c) D / \(i) Y / \(b) B"
        }
        switch kind {
        case .addBook:
            var parts = [string("course") ?? ""]
            if string("kind") == "soru" { parts.append("soru kitabı") }
            if let p = int("pages") { parts.append("\(p) sayfa") }
            return "TUS kitabı ekle: \(title ?? "") (" + parts.joined(separator: " · ") + ")"
        case .addTopic:
            let parent = string("parent").map { " › " + $0 } ?? ""
            return "Konu ekle: \(book)\(parent) › \(title ?? "")" + (span.map { " (\($0))" } ?? "")
        case .setBookPages:
            return "Sayfa sayısı: \(book) → \(int("pages") ?? 0)"
        case .setBookStatus:
            switch string("status") {
            case "ana": return "\(book): ana kitap yap"
            case "bitti": return "\(book): ilk turu bitti işaretle"
            default: return "\(book): bitti işaretini kaldır"
            }
        case .setBookOrder:
            return "Kitap sırası: " + (strings("books") ?? []).joined(separator: " › ")
        case .studyTimer:
            switch string("action") {
            case "baslat":
                let phase = Self.studyPhaseNames[string("phase") ?? ""] ?? ""
                return "TUS sayacını başlat: \(book)" + (string("topic").map { " · " + $0 } ?? "") + " · \(phase)"
            case "duraklat": return "TUS sayacını duraklat"
            case "devam": return "TUS sayacına devam et"
            case "bitir" where string("stoppedAt") != nil:
                return "TUS sayacının bitişini düzelt: \(string("stoppedAt") ?? "") önerisiyle sayfa açılır, saati orada sen onaylarsın"
            case "bitir":
                let extra = [span, q()].compactMap { $0 }
                return "TUS sayacını bitir ve ölçtüğü süreyi kaydet" + (extra.isEmpty ? " (sayfasız)" : ": " + extra.joined(separator: " · "))
            default: return "Açık TUS oturumunu kaydetmeden sil (süresi hiçbir yere yazılmaz)"
            }
        case .logStudy:
            var parts = [string("book") != nil ? book : bool("exam") == true ? "Deneme" : "kitap atanmadı"]
            if let t = string("topic") { parts.append(t) }
            parts.append(date ?? "")
            if let m = minutes {
                parts.append(Self.duration(m))
                if let p = string("phase").flatMap({ Self.studyPhaseNames[$0] }) { parts.append(p) }
            }
            if let span { parts.append(span) }
            if let q = q() { parts.append(q) }
            if bool("exam") == true, string("book") != nil { parts.append("deneme sınavı") }
            if let n = string("note") { parts.append("not: \(n)") }
            return (minutes == nil ? "TUS kaydı (süresiz): " : "TUS süresi (elle söylendi): ") + parts.joined(separator: " · ")
        case .editStudyRecord:
            var parts: [String] = []
            if let m = minutes { parts.append(m == 0 ? "elle söylenen süreyi sil" : "elle söylenen süre: " + Self.duration(m)) }
            if let span { parts.append(span) }
            if let q = q() { parts.append(q) }
            if let n = string("note") { parts.append("not: \(n)") }
            return "TUS kaydını düzelt: \(book) · \(date ?? "") → " + parts.joined(separator: ", ")
        case .attributePastReview:
            let what = book + (string("topic").map { " · " + $0 } ?? "") + (span.map { " · " + $0 } ?? "")
            let source = int("sourceMinutes").map { " (\(Self.duration($0)) kayıttan)" } ?? ""
            let recall = int("recall").map { "hatırlama: \($0)/5" } ?? "puan yok; tekrar açık kalır"
            return "Geçmiş TUS süresini tekrara bağla: \(date ?? "") · \(Self.duration(minutes ?? 0))\(source) · \(what) · \(recall) · toplam süre değişmez"
        case .completeReview, .scheduleReview:
            let what = book + (string("topic").map { " · " + $0 } ?? "") + (span.map { " · " + $0 } ?? "")
            if kind == .completeReview { return "Tekrarı tamamla: \(what) (nasıldı: \(int("recall") ?? 0)/5)" }
            return "Tekrar ekle: \(what) → \(date ?? "")"
        case .addWrongQuestion:
            var parts = [book]
            if let t = string("topic") { parts.append(t) }
            if let r = string("reason") {
                parts.append("neden: " + (["bilgi": "bilgi eksiği", "karistirma": "karıştırma", "dikkat": "dikkat",
                                           "sure": "süre", "diger": "diğer"][r] ?? r))
            }
            if let qText = string("question") { parts.append("soru: \(qText)") }
            if let ans = string("answer") { parts.append("cevap: \(ans)") }
            return "Yanlış defterine ekle: " + parts.joined(separator: " · ")
                + (bool("asCard") == true ? " (+ Yanlışlarım kartı)" : "")
        case .askAgain:
            return "Tekrar sorulacak: " + [string("course"), string("topic")].compactMap { $0 }.joined(separator: " · ")
                + " · soru: \(string("question") ?? "") · cevap: " + (string("answer") ?? "").replacingOccurrences(of: "\n", with: " / ")
                + (string("source").map { " · kaynak: \($0)" } ?? "")
        case .setStudyGoal:
            let m = minutes ?? 0
            return m == 0 ? "Günlük TUS hedefini kaldır" : "Günlük TUS hedefi: " + Self.duration(m)
        case .setStudyStrategy:
            var parts: [String] = []
            if let book = string("book") { parts.append(book) }
            if let enabled = bool("enabled") { parts.append(enabled ? "tur + kısa tekrar" : "eski düzen") }
            if bool("todayOnly") == true { parts.append("yalnız bugün") }
            if bool("resetBookGaps") == true { parts.append("kitap özel aralığını kaldır") }
            let labels = [("fillReviewPercent", "doldurma tekrar %"), ("tourReviewPercent", "tur tekrar %"),
                          ("questionPercent", "soru %"), ("fillRecallEvery", "bakım gün"),
                          ("fillRecallMinutes", "bakım dk"), ("unratedGap", "puansız gün"),
                          ("targetTours", "tur hedefi"), ("expectedBooks", "konu kitabı sayısı"), ("booksPerDay", "paralel kitap")]
            for (key, label) in labels { if let n = int(key) { parts.append(label + " " + String(n)) } }
            for score in 1...5 { if let n = int("gap\(score)") { parts.append("\(score) puan: \(n) gün") } }
            return "TUS stratejisi: " + parts.joined(separator: " · ") + " (açık tarihler değişmez)"
        case .setExamSettings:
            var parts: [String] = []
            if let d = date { parts.append("sınav günü \(d)") }
            if let e = bool("exact") { parts.append(e ? "kesin tarih" : "tahmini tarih") }
            if let auto = bool("autoReviews") { parts.append("tekrarları otomatik planla: " + (auto ? "açık" : "kapalı")) }
            return "TUS sınavı: " + parts.joined(separator: ", ")
        case .archiveDeck:
            return (bool("on") == true ? "Desteyi arşivle: " : "Desteyi arşivden çıkar: ") + (string("deck") ?? "")
        case .deleteDeck:
            return "Desteyi kartlarıyla sil: " + (string("deck") ?? "")
        case .editCard:
            var parts: [String] = []
            if let f = string("newFront") { parts.append("ön → \(f)") }
            if let b = string("newBack") { parts.append("arka → \(b)") }
            return "Kartı düzelt (\(string("deck") ?? "")): \(string("front") ?? "") — " + parts.joined(separator: "; ")
        case .archiveCard:
            return (bool("on") == true ? "Kartı arşivle" : "Kartı arşivden çıkar") + " (\(string("deck") ?? "")): \(string("front") ?? "")"
        case .deleteCard:
            return "Kartı sil (\(string("deck") ?? "")): \(string("front") ?? "")"
        case .addStarterDeck:
            return "Hazır deste ekle: \(title ?? "")"
        case .setBookKind:
            return "Kitap türü: \(book) → " + (string("kind") == "soru" ? "soru kitabı" : "konu kitabı")
        case .addVideo:
            return "Video ekle: \(at) · " + (title.map { $0 + " " } ?? "") + Self.duration(minutes ?? 0)
        case .setChapterVideos:
            var count = 0, total = 0
            if case .array(let items)? = args["videos"] {
                for case .object(let o) in items { count += 1; total += o["minutes"].flatMap(Self.intValue) ?? 0 }
            }
            return count == 0 ? "Bölümün bütün videolarını sil: \(at)"
                              : "Bölüm videolarını değiştir: \(at) → \(count) video, toplam " + Self.duration(total)
        case .setWatched:
            let m = minutes ?? 0
            return "Uygulamadan önce izlenen: \(at) → " + (m == 0 ? "sil" : Self.duration(m)) + " (çalışma süresine girmez)"
        case .setRemaining:
            return minutes.map { "Kalan video: \(at) → " + Self.duration($0) } ?? "Kalan video süresini sil: \(at)"
        case .setBookVideo:
            let m = minutes ?? 0
            return "Kitabın toplam videosu: \(book) → " + (m == 0 ? "sil" : Self.duration(m))
        case .setFilled:
            let on = bool("done") == true
            if chapter == nil { return on ? "Kitabın tamamı dolduruldu: \(book)" : "Kitabın dolduruldu işaretini kaldır: \(book)" }
            return on ? "Dolduruldu: \(at)" : "Dolduruldu işaretini kaldır: \(at)"
        case .setFillOrder:
            return "Doldurma sırası: " + (strings("books") ?? []).joined(separator: " › ")
        case .setFillTarget:
            let of = string("book").map { "\"\($0)\"" } ?? "Şimdiki kitap"
            return date.map { "\(of) hedef günü: \($0)" } ?? "\(of) hedef gününü kaldır"
        case .setQuestionCounts:
            var parts: [String] = []
            if let k = int("mustKnow") { parts.append("Bilmeden Olmaz \(k)") }
            if let s = int("mustSolve") { parts.append("Çözmeden Olmaz \(s)") }
            return "Soru sayıları: \(at) → " + parts.joined(separator: ", ")
        case .queueBook:
            let lines = (text ?? "").split(separator: "\n").count
            return "Kitap paketini TUS gelen kutusuna koy: \(Self.packageBook(text ?? "") ?? "") (\(lines) satır) — "
                + "önizleyip «Ekle»ye basmadan hiçbir şey yazılmaz"
        case .reloadStudy:
            return "TUS verisini diskteki kopyadan yeniden oku"
        default:
            return spec.summary
        }
    }
}
