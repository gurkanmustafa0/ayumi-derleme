import Foundation
import SharedKernel





public struct CoachCommand: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {

        case addTask

        case removeTask


        case doneTask

        case addWater

        case sleep

        case practice

        case workoutDone

        case addEvent

        case morningPlan

        case closeDay



        case dayPlan




        case aheadTask


        case logSchoolStudy, editSchoolStudy, removeSchoolStudy


        case lockTask, setDayType, setStudyDay, postponePassed, addRoutine, removeRoutine, badDay, reopenDay,
             reorderTasks

        case undoWorkout, setWorkoutTarget, addMeal, removeMeal, nutritionComplete, setWaterTarget, setProteinTarget,
             logWeight, clearSleep, clearPractice, setPracticeMinutes, addReminder, completeReminder, removeReminder,
             setDayColor, removeEvent, editEvent

        case addGoal, removeGoal, rememberNote, forgetNote, newChat, setDefaultModel, setAskBeforeSend,
             setAutoRunSmall, setBridgeAskEach, openScreen

        case addPeriodGoal, removePeriodGoal

        case undoDone, habitDone, carryOver, dismissLeftovers, replan, undoPlan, editMeal, addRecipeMeal, saveRecipe,
             removeRecipe, removeMeasurement, editReminder, importSchedule

        case logMeasure, setNutritionTargets, logExercise, startPeriod, closePeriod, setHabit, setTheme

        case setWakeWindow, addFixedBlock, removeFixedBlock, setTimeRules, setNotifications, setLifeCard, deleteChat

        case setRealDataToClaude, setBridgeWrites, setBridgeShare, unpairBridge, wipeServer, setDeviceSync, setChatSync,
             resetSync, syncRecovery, syncResolve, syncFirstStart, restorePreviousCopy

        case addBook, addTopic, setBookPages, setBookStatus, setBookOrder, studyTimer, logStudy, editStudyRecord, attributePastReview,
             completeReview, scheduleReview, addWrongQuestion, askAgain, setStudyGoal, setExamSettings, setStudyStrategy, archiveDeck, deleteDeck,
             editCard, archiveCard, deleteCard, addStarterDeck, setBookKind, addVideo, setChapterVideos, setWatched,
             setRemaining, setBookVideo, setFilled, setFillOrder, setFillTarget, setQuestionCounts, queueBook, reloadStudy


        public static let bridgeOnly: Set<Kind> = [.dayPlan, .aheadTask]


        public static let coachKinds: [Kind] = allCases.filter { !bridgeOnly.contains($0) }
    }

    public let kind: Kind
    public let title: String?
    public let minutes: Int?
    public let amount: Double?
    public let start: String?
    public let end: String?
    public let date: String?
    public let area: String?
    public let text: String?

    public let day: JSONValue?


    public let args: [String: JSONValue]




    public var requestID: UUID?


    public var onlyNew = false


    public func with(requestID id: UUID, onlyNew: Bool = false) -> CoachCommand {
        var c = self
        c.requestID = id
        c.onlyNew = onlyNew
        return c
    }

    public static func == (a: CoachCommand, b: CoachCommand) -> Bool {
        a.kind == b.kind && a.title == b.title && a.minutes == b.minutes && a.amount == b.amount && a.start == b.start
            && a.end == b.end && a.date == b.date && a.area == b.area && a.text == b.text && a.day == b.day && a.args == b.args
    }

    public init(kind: Kind, title: String? = nil, minutes: Int? = nil, amount: Double? = nil, start: String? = nil,
                end: String? = nil, date: String? = nil, area: String? = nil, text: String? = nil, day: JSONValue? = nil,
                args: [String: JSONValue] = [:]) {
        self.kind = kind
        self.title = title
        self.minutes = minutes
        self.amount = amount
        self.start = start
        self.end = end
        self.date = date
        self.area = area
        self.text = text
        self.day = day
        self.args = args.filter { !Self.flatKeys.contains($0.key) && $0.value != .null }
    }



    static let flatKeys: Set<String> = ["title", "minutes", "amount", "start", "end", "date", "area", "text", "day"]

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }



    private struct ArgPair: Decodable { let key: String; let value: JSONValue }




    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)

        let name = try c.decode(String.self, forKey: AnyKey("kind")), folded = CoachPrompt.word(name)
        guard let known = Kind(rawValue: name) ?? Kind.allCases.first(where: { $0.rawValue.lowercased() == folded }) else {
            throw DecodingError.dataCorruptedError(forKey: AnyKey("kind"), in: c, debugDescription: "kind")
        }
        kind = known
        var extra: [String: JSONValue] = [:]
        if c.contains(AnyKey("args")) {
            if let object = try? c.decode([String: JSONValue].self, forKey: AnyKey("args")) {
                extra = object
            } else if let pairs = try? c.decode([ArgPair].self, forKey: AnyKey("args")) {
                for p in pairs where extra[p.key] == nil { extra[p.key] = p.value }
            } else if (try? c.decodeNil(forKey: AnyKey("args"))) != true {
                throw DecodingError.dataCorruptedError(forKey: AnyKey("args"), in: c, debugDescription: "args")
            }
        }
        func flat<T: Decodable>(_ key: String, _ type: T.Type) throws -> T? {
            try c.decodeIfPresent(T.self, forKey: AnyKey(key))
        }
        title = try flat("title", String.self) ?? extra["title"].flatMap(Self.textValue)
        minutes = try flat("minutes", Int.self) ?? extra["minutes"].flatMap(Self.intValue)
        amount = try flat("amount", Double.self).flatMap(Self.bounded) ?? extra["amount"].flatMap(Self.numberValue)
        start = try flat("start", String.self) ?? extra["start"].flatMap(Self.textValue)
        end = try flat("end", String.self) ?? extra["end"].flatMap(Self.textValue)
        date = try flat("date", String.self) ?? extra["date"].flatMap(Self.textValue)
        area = (try flat("area", String.self) ?? extra["area"].flatMap(Self.textValue)).map(CoachPrompt.word)
        text = try flat("text", String.self) ?? extra["text"].flatMap(Self.textValue)
        let d = try flat("day", JSONValue.self) ?? extra["day"]
        day = d == .null ? nil : d
        args = extra.filter { !Self.flatKeys.contains($0.key) && $0.value != .null }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(kind, forKey: AnyKey("kind"))
        try c.encodeIfPresent(title, forKey: AnyKey("title"))
        try c.encodeIfPresent(minutes, forKey: AnyKey("minutes"))
        try c.encodeIfPresent(amount, forKey: AnyKey("amount"))
        try c.encodeIfPresent(start, forKey: AnyKey("start"))
        try c.encodeIfPresent(end, forKey: AnyKey("end"))
        try c.encodeIfPresent(date, forKey: AnyKey("date"))
        try c.encodeIfPresent(area, forKey: AnyKey("area"))
        try c.encodeIfPresent(text, forKey: AnyKey("text"))
        try c.encodeIfPresent(day, forKey: AnyKey("day"))
        if !args.isEmpty { try c.encode(args, forKey: AnyKey("args")) }
    }



    static func textValue(_ v: JSONValue) -> String? {
        switch v {
        case .string(let s): return s
        case .number(let n): return n.rounded() == n && abs(n) < 1e15 ? String(Int64(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    static func numberValue(_ v: JSONValue) -> Double? {
        switch v {
        case .number(let n): return bounded(n)
        case .string(let s):
            let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            guard t.count <= 12, let n = Double(t) else { return nil }
            return bounded(n)
        default: return nil
        }
    }




    static let numberBound = 1_000_000_000.0

    static func bounded(_ n: Double) -> Double? { n.isFinite && abs(n) <= numberBound ? n : nil }

    static func intValue(_ v: JSONValue) -> Int? {
        guard let n = numberValue(v), n.rounded() == n, abs(n) <= 1_000_000_000 else { return nil }
        return Int(n)
    }


    public func string(_ key: String) -> String? { args[key].flatMap(Self.textValue) }
    public func int(_ key: String) -> Int? { args[key].flatMap(Self.intValue) }
    public func number(_ key: String) -> Double? { args[key].flatMap(Self.numberValue) }

    public func bool(_ key: String) -> Bool? {
        switch args[key] {
        case .bool(let b)?: return b
        case .string(let s)?:
            switch s.lowercased(with: Locale(identifier: "tr_TR")) {
            case "true", "evet", "açık", "on", "1": return true
            case "false", "hayır", "kapalı", "off", "0": return false
            default: return nil
            }
        case .number(let n)?: return n == 1 ? true : (n == 0 ? false : nil)
        default: return nil
        }
    }


    public func strings(_ key: String) -> [String]? {
        switch args[key] {
        case .array(let list)?: return list.compactMap(Self.textValue)
        case .string(let s)?:
            if let parsed = json(key), case .array(let list) = parsed { return list.compactMap(Self.textValue) }
            return s.split(whereSeparator: { $0 == ";" || $0 == "\n" }).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        default: return nil
        }
    }

    public func json(_ key: String) -> JSONValue? {
        switch args[key] {
        case .string(let s)?:
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard t.first == "[" || t.first == "{", t.utf8.count <= Self.dayPlanByteLimit,
                  let data = t.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode(JSONValue.self, from: data)
        case let v?: return v
        case nil: return nil
        }
    }


    public static let limit = 20
    public static let titleLimit = 60
    public static let textLimit = 160


    public var isSmall: Bool { spec.autoRun }










    public static func runsWithoutAsking(_ commands: [CoachCommand], ownerText: String) -> Bool {
        guard commands.count == 1, let command = commands.first else { return false }
        return command.isReported(in: ownerText)
    }


    public func isReported(in ownerText: String) -> Bool {
        guard isSmall else { return false }
        let text = ownerText.lowercased(with: Locale(identifier: "tr_TR"))
        guard !text.contains("?"), !text.contains(where: { "\"“”«»".contains($0) }) else { return false }
        let words = text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard !words.isEmpty, !words.contains(where: Self.isNotAReport) else { return false }
        if kind != .sleep, words.contains(where: { Self.earlierDayWords.contains($0) }) { return false }
        func has(_ verbs: Set<String>) -> Bool { words.contains { verbs.contains($0) } }
        switch kind {
        case .addWater:




            let waterAt = words.indices.filter { words[$0] == "su" || words[$0].hasPrefix("suy") }
            guard !waterAt.isEmpty, waterAt.allSatisfy({ $0 == 0 || Self.beforeWater(words[$0 - 1]) }),
                  !words.contains(where: { w in Self.otherDrinks.contains { w.hasPrefix($0) } }) else { return false }
            guard has(["içtim", "içtik", "içmişim", "bitirdim"]), let ml = amount,
                  let written = Self.waterAmounts(text), written.count == 1 else { return false }
            return written[0] == ml
        case .practice:
            let drums = words.contains { $0.hasPrefix("bateri") || $0.hasPrefix("davul") }
            let english = words.contains { $0.hasPrefix("ingilizce") || $0.hasPrefix("english") }
            guard drums != english, area == (drums ? "bateri" : "ingilizce"),
                  has(["çalıştım", "çaldım", "yaptım", "bitirdim", "tamamladım", "çalıştık", "çaldık"]),
                  let m = minutes, let written = Self.writtenMinutes(text) else { return false }
            return written == m
        case .sleep:
            guard has(["yattım", "uyudum", "kalktım", "uyandım"]),
                  let b = Self.minute(start), let w = Self.minute(end) else { return false }
            guard let written = Self.writtenSleep(text) else { return false }
            return written.bed == b && written.wake == w && b != w
        case .workoutDone:
            let named = words.contains { w in ["antrenman", "spor", "salon", "idman", "gym", "fitness"].contains { w.hasPrefix($0) } }
            return named && has(["gittim", "yaptım", "bitirdim", "tamamladım", "çıktım", "döndüm"])
        default:
            return false
        }
    }

    private static let otherDrinks = ["kahve", "çay", "ayran", "süt", "kola", "soda", "maden", "meyve", "portakal",
                                      "enerji", "bira", "şarap", "kefir", "limonata", "gazoz", "smoothie", "protein",
                                      "shake", "boza", "şalgam", "kakao", "salep"]


    private static func beforeWater(_ w: String) -> Bool {
        if w.range(of: #"^[0-9]+(ml|l|lt|cl)?$"#, options: .regularExpression) != nil { return true }
        return ["ml", "l", "lt", "cl", "litre", "litrelik", "mililitre", "bardak", "bardağı", "şişe", "şişesi",
                "bir", "iki", "üç", "dört", "yarım", "daha", "de", "da"].contains(w)
    }

    private static let earlierDayWords: Set<String> = ["dün", "dünkü", "geçen", "önceki", "evvelki", "evvelsi"]

    private static func matches(_ pattern: String, in text: String) -> [[String?]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? nil : ns.substring(with: r)
            }
        }
    }


    private static func located(_ pattern: String, in text: String) -> [(range: NSRange, groups: [String?])] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (m.range, (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? nil : ns.substring(with: r)
            })
        }
    }


    private static func number(_ text: String) -> Double? {
        guard text.count <= 9, let value = Double(text.replacingOccurrences(of: ",", with: ".")),
              value.isFinite, value >= 0, value <= 100_000 else { return nil }
        return value
    }


    static func waterAmounts(_ text: String) -> [Double]? {
        var result: [Double] = []
        for m in matches(#"(\d+(?:[.,]\d+)?)\s*(ml|mililitre|litre|lt|l)(?![a-zçğıöşü])"#, in: text) {
            guard let value = m[1].flatMap(number) else { return nil }
            result.append(m[2] == "ml" || m[2] == "mililitre" ? value : value * 1000)
        }
        result += Array(repeating: 500, count: matches(#"yarım\s*(litre|lt)"#, in: text).count)
        return result.isEmpty ? nil : result
    }





    static func writtenMinutes(_ text: String) -> Int? {
        let ns = text as NSString
        var parts = located(#"(\d+(?:[.,]\d+)?)\s*(saat|dakika|dak|dk|sa(?![a-zçğıöşü]))"#, in: text)
        parts += located(#"yarım\s*(saat)"#, in: text).map { ($0.range, [$0.groups[0], "0.5", "saat"]) }
        parts.sort { $0.range.location < $1.range.location }
        func isHours(_ p: (range: NSRange, groups: [String?])) -> Bool { p.groups[2] == "saat" || p.groups[2] == "sa" }
        switch parts.count {
        case 1: break
        case 2:

            let gapStart = parts[0].range.location + parts[0].range.length
            let gap = ns.substring(with: NSRange(location: gapStart, length: max(0, parts[1].range.location - gapStart)))
            guard isHours(parts[0]), !isHours(parts[1]),
                  ["", "ve"].contains(gap.trimmingCharacters(in: .whitespaces)) else { return nil }
        default: return nil
        }
        var total = 0.0
        for p in parts {
            guard let value = p.groups[1].flatMap(number) else { return nil }
            total += isHours(p) ? value * 60 : value
        }
        guard total.isFinite, total > 0, total <= 1440, let whole = Int(exactly: total) else { return nil }
        return whole
    }

    private static let bedVerbs = ["yattım", "uyudum", "uyumuşum"]
    private static let wakeVerbs = ["kalktım", "uyandım"]





    static func writtenSleep(_ text: String) -> (bed: Int, wake: Int)? {
        let ns = text as NSString
        let times = located(timePattern, in: text)
        var bed: [Int] = [], wake: [Int] = []
        for (i, t) in times.enumerated() {
            guard let h = t.groups[1].flatMap({ Int($0) }), (0..<24).contains(h) else { continue }
            let minute = t.groups[2].flatMap { Int($0) } ?? 0
            guard (0..<60).contains(minute) else { continue }
            let from = t.range.location + t.range.length
            let to = i + 1 < times.count ? times[i + 1].range.location : ns.length
            let words = ns.substring(with: NSRange(location: from, length: to - from))
                .split { !$0.isLetter }.map(String.init)

            guard let verb = words.first(where: { bedVerbs.contains($0) || wakeVerbs.contains($0) }) else { return nil }
            if bedVerbs.contains(verb) { bed.append(h * 60 + minute) } else { wake.append(h * 60 + minute) }
        }
        guard bed.count == 1, wake.count == 1 else { return nil }
        return (bed[0], wake[0])
    }

    private static let timePattern = #"(?<![\d.,:])(\d{1,2})(?:[.:](\d{2}))?(?![\d.,:])(?!\s*(saat|sa(?![a-zçğıöşü])|dakika|dak|dk|ml|litre|lt|l(?![a-zçğıöşü])|bardak|gün|kere|kez))"#



    static func writtenTimes(_ text: String) -> Set<Int> {
        var result = Set<Int>()
        for m in matches(timePattern, in: text) {
            guard let h = m[1].flatMap({ Int($0) }), (0..<24).contains(h) else { continue }
            let minute = m[2].flatMap { Int($0) } ?? 0
            guard (0..<60).contains(minute) else { continue }
            result.insert(h * 60 + minute)
        }
        return result
    }

    private static let questionWords: Set<String> = [
        "mı", "mi", "mu", "mü", "mısın", "misin", "musun", "müsün", "mıyım", "miyim", "muyum", "müyüm",
        "mıydı", "miydi", "muydu", "müydü", "kaç", "nasıl", "neden", "niye", "sence", "eğer", "acaba",
    ]


    private static let notReportEndings = [
        "acağım", "eceğim", "acağız", "eceğiz", "acak", "ecek", "ayım", "eyim", "alım", "elim",
        "malıyım", "meliyim", "malı", "meli", "madım", "medim", "madık", "medik", "mamış", "memiş",
        "sam", "sem", "rsa", "rse",
    ]
    private static let notReportWords: Set<String> = ["değil", "yarın", "sonra"]
    private static let notReportStarts = ["plan", "hatırlat"]

    private static func isNotAReport(_ word: String) -> Bool {
        questionWords.contains(word) || notReportWords.contains(word) || notReportStarts.contains { word.hasPrefix($0) }
            || (word.count > 4 && notReportEndings.contains { word.hasSuffix($0) })
    }




    public static func minute(_ text: String?) -> Int? {
        guard let text, text.count == 5, text.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) || $0 == ":" }) else {
            return nil
        }
        let p = text.split(separator: ":")
        guard p.count == 2, p[0].count == 2, p[1].count == 2, let h = Int(p[0]), let m = Int(p[1]),
              (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return h * 60 + m
    }



    public static func planningMinute(_ minute: Int) -> Int {
        minute < LocalDay.planningRolloverMinutes ? minute + 1440 : minute
    }


    public static func day(_ text: String?) -> LocalDay? {
        guard let text, text.count == 10,
              text.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) || $0 == "-" }) else { return nil }
        let p = text.split(separator: "-")
        guard p.count == 3, let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]),
              let day = try? LocalDay(year: y, month: m, day: d), day.description == text else { return nil }
        return day
    }





    public var correctsDone: Bool { kind == .doneTask && bool("duzelt") == true }




    public func doneTaskTarget<T>(open: [T], done: [T]) -> (task: T?, refusal: String) {
        let title = cleanTitle ?? title ?? ""
        if correctsDone {
            if done.count == 1 { return (done[0], "") }
            return (nil, done.isEmpty ? "Bugün bitmiş \"\(title)\" yok; süresi düzeltilecek iş bitmiş olmalı."
                                      : "Bugün \(done.count) bitmiş \"\(title)\" var; hangisi olduğunu elle seç.")
        }
        if open.count == 1 { return (open[0], "") }
        return (nil, open.isEmpty ? "Bugünkü listede açık \"\(title)\" yok." : "Listede birden çok \"\(title)\" var; elle seç.")
    }



    public static let doneMinutes = 1...720

    static func cleanText(_ text: String?, limit: Int) -> String? {
        guard let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, t.count <= limit,
              !t.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return t
    }

    public var cleanTitle: String? { Self.cleanText(title, limit: Self.titleLimit) }
    public var cleanNote: String? { Self.cleanText(text, limit: Self.textLimit) }



    public func checked(today: LocalDay) -> CoachCommand? {
        switch kind {
        case .addTask:
            guard let t = cleanTitle, let m = minutes, (5...720).contains(m) else { return nil }



            let named = area == "tus" || area == "yasam" ? area : nil
            return CoachCommand(kind: kind, title: t, minutes: m, area: named)
        case .removeTask:
            guard let t = cleanTitle else { return nil }
            return CoachCommand(kind: kind, title: t)
        case .doneTask:
            guard let t = cleanTitle else { return nil }






            var a: [String: JSONValue] = [:]
            if let v = args["duzelt"], v != .null {
                guard let fix = bool("duzelt") else { return nil }
                if fix { a["duzelt"] = .bool(true) }
            }
            if start == nil, end == nil {
                guard let m = minutes, Self.doneMinutes.contains(m) else { return nil }
                return CoachCommand(kind: kind, title: t, minutes: m, args: a)
            }
            guard minutes == nil, let s = Self.minute(start), let e = Self.minute(end),
                  Self.planningMinute(s) < Self.planningMinute(e) else { return nil }
            return CoachCommand(kind: kind, title: t, start: start, end: end, args: a)
        case .addWater:
            guard let ml = amount, ml.isFinite, (50...5000).contains(ml) else { return nil }
            return CoachCommand(kind: kind, amount: ml.rounded())
        case .sleep:
            guard let b = Self.minute(start), let w = Self.minute(end) else { return nil }
            let length = b < w ? w - b : 1440 - b + w
            guard (60...(16 * 60)).contains(length) else { return nil }
            return CoachCommand(kind: kind, start: start, end: end)
        case .practice:
            guard let a = area, ["bateri", "ingilizce"].contains(a), let m = minutes, (5...600).contains(m) else { return nil }
            return CoachCommand(kind: kind, minutes: m, area: a)
        case .workoutDone:
            return CoachCommand(kind: kind)
        case .addEvent:
            guard let t = cleanTitle, let d = Self.day(date), d >= today,
                  let last = try? today.adding(days: 366), d <= last else { return nil }
            if start != nil { guard Self.minute(start) != nil else { return nil } }
            if end != nil || minutes != nil {
                guard let a = Self.minute(start), let b = Self.minute(end), a < b,
                      let minutes, (0...360).contains(minutes) else { return nil }
            }

            guard let extras = eventExtras(editing: false), extras["remind"] != .string("saat") || start != nil,
                  extras["until"].flatMap(Self.textValue).map({ $0 >= d.description }) ?? true else { return nil }
            return CoachCommand(kind: kind, title: t, minutes: minutes, start: start, end: end, date: date, args: extras)
        case .morningPlan:
            let o = Self.cleanText(title, limit: Self.textLimit), p = cleanNote
            guard o != nil || p != nil else { return nil }
            return CoachCommand(kind: kind, title: o, text: p)
        case .closeDay:
            return CoachCommand(kind: kind, text: cleanNote)
        case .dayPlan:
            guard let day, Self.dayPlanShapeOK(day) else { return nil }
            return CoachCommand(kind: kind, day: day)
        case .aheadTask:



            guard let type = string("type"), Self.aheadTypes[type] != nil, Self.day(date) != nil,
                  args.keys.allSatisfy({ $0 == "type" }) else { return nil }
            if title != nil { guard cleanTitle != nil else { return nil } }
            if start != nil { guard Self.minute(start) != nil else { return nil } }
            return CoachCommand(kind: kind, title: cleanTitle, minutes: minutes, start: start, date: date,
                                args: ["type": .string(type)])
        default:
            return checkedMore(today: today)
        }
    }



    public static let aheadTypes: [String: String] = ["staj": "Staj", "randevu": "Randevu", "spor": "Spor", "tus": "TUS",
                                                      "bateri": "Bateri", "diger": "Diğer"]


    public static let dayPlanListLimit = 20
    public static let dayPlanByteLimit = 16 * 1024




    static func dayPlanShapeOK(_ day: JSONValue) -> Bool {
        guard case .object(let o) = day,
              let data = try? JSONEncoder().encode(day), data.count <= dayPlanByteLimit else { return false }
        var items = 0
        for key in ["fixed", "tasks", "postpone", "resize"] {
            switch o[key] {
            case nil, .null?: continue
            case .array(let list)?:
                guard list.count <= dayPlanListLimit else { return false }
                items += list.count
            default: return false
            }
        }
        if case .number? = o["studyMinutes"] { items += 1 }
        return items > 0
    }

    static func count(_ day: JSONValue?, _ key: String) -> Int {
        guard case .object(let o)? = day, case .array(let list)? = o[key] else { return 0 }
        return list.count
    }


    public static func checked(_ raw: [CoachCommand], today: LocalDay) -> [CoachCommand] {
        var kept: [CoachCommand] = []
        for c in raw {
            guard let ok = c.checked(today: today), !kept.contains(ok) else { continue }
            kept.append(ok)
            if kept.count == limit { break }
        }
        return kept
    }





    public func line(dayName: (LocalDay) -> String = { $0.description }) -> String {
        switch kind {
        case .addTask:
            return "Listeye ekle: \(title ?? "") (\(minutes ?? 0) dk\(area == "tus" ? ", TUS" : ""))"
        case .removeTask:
            return "Listeden çıkar: \(title ?? "")"
        case .doneTask:
            if correctsDone {
                if let start, let end { return "Bitmiş işi düzelt: \(title ?? "") (\(start)–\(end))" }
                if let minutes { return "Bitmiş işin süresi: \(title ?? "") (\(Self.duration(minutes)), saatsiz)" }
            }
            if let start, let end { return "Bitti say: \(title ?? "") (\(start)–\(end))" }
            if let minutes { return "Bitti say: \(title ?? "") (\(Self.duration(minutes)) sürdü, saatsiz)" }
            return "Bitti say: \(title ?? "")"
        case .addWater:
            return "Su: +\(Int(amount ?? 0)) ml"
        case .sleep:
            return "Uyku: \(start ?? "")–\(end ?? "")"
        case .practice:
            return "\(area == "bateri" ? "Bateri" : "İngilizce"): +\(minutes ?? 0) dk"
        case .workoutDone:
            return "Antrenman: bugün yapıldı"
        case .addEvent:
            let when = Self.day(date).map(dayName) ?? (date ?? "")
            let timing = end.map { "–\($0) · \(minutes ?? 0) dk yol" } ?? ""
            return "Takvime ekle: \(when)\(start.map { " " + $0 } ?? "")\(timing) · \(title ?? "")" + eventExtrasLine.map { " · " + $0 }.joined()
        case .morningPlan:
            var parts: [String] = []
            if let title { parts.append("engel: \(title)") }
            if let text { parts.append("plan: \(text)") }
            return "Sabah planı — " + parts.joined(separator: " · ")
        case .closeDay:
            return "Günü kapat" + (text.map { " · yarın ilk iş: \($0)" } ?? "")
        case .dayPlan:

            var parts = ["\(Self.count(day, "tasks")) iş"]
            let fixed = Self.count(day, "fixed"), later = Self.count(day, "postpone"), sizes = Self.count(day, "resize")
            if fixed > 0 { parts.append("\(fixed) sabit saat") }
            if later > 0 { parts.append("\(later) yarına") }
            if sizes > 0 { parts.append("\(sizes) süre değişikliği") }
            if case .object(let o)? = day, case .number(let m)? = o["studyMinutes"],
               m.isFinite, (0...10_000).contains(m) { parts.append("ders \(Int(m)) dk") }
            return "Gün planı: " + parts.joined(separator: ", ")
        case .aheadTask:

            let type = string("type") ?? ""
            let name = Self.aheadTypes[type] ?? type
            var parts = [(date ?? "") + (start.map { " " + $0 } ?? "")]
            if let title, title != name { parts.append("\(name): \(title)") } else { parts.append(name) }
            if let minutes { parts.append(Self.duration(minutes) + (type == "tus" ? " (öneri)" : "")) }
            return "İleri gün planı: " + parts.joined(separator: " · ")
        default:
            return lineMore(dayName: dayName)
        }
    }
}
