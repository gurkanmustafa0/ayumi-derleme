import Foundation
import SharedKernel



public struct CoachDayFacts: Equatable, Sendable {

    public var studiedMinutes: Int?


    public var runs: [StudyRun]?
    public var workoutDone: Bool
    public var drumsMinutes: Int

    public var weekWorkouts: Int?
    public var weekTarget: Int

    public var smoothie: String?
    public var snack: String?

    public var mainMealDone: Bool

    private(set) var recordedMealKeys: Set<String> = []

    public mutating func includeRecordedMeals(_ titles: [String]) {
        for title in titles where DayIntent.isMeal(title) {
            recordedMealKeys.insert(TaskShaping.matchKey(title))
        }
        if !recordedMealKeys.isEmpty { mainMealDone = true }
    }

    public init(studiedMinutes: Int? = nil, workoutDone: Bool = false, drumsMinutes: Int = 0, weekWorkouts: Int? = nil,
                weekTarget: Int = 4, smoothie: String? = nil, snack: String? = nil, mainMealDone: Bool = false) {
        self.studiedMinutes = studiedMinutes; self.workoutDone = workoutDone; self.drumsMinutes = drumsMinutes
        self.weekWorkouts = weekWorkouts; self.weekTarget = weekTarget; self.smoothie = smoothie; self.snack = snack
        self.mainMealDone = mainMealDone
    }
}



public enum WeekSport: Equatable, Sendable {
    case notNeeded, refused, unknown

    case write(forced: Bool)

    case ask(behind: Bool)

    public static func decide(done: Int?, target: Int, day: LocalDay, doneToday: Bool, refused: Bool,
                              placeKnown: Bool, asked: Bool, unavailableLater: Int = 0) -> WeekSport {
        if doneToday { return .notNeeded }
        if refused { return .refused }
        if asked { return .write(forced: false) }
        guard let done else { return .unknown }
        let need = target - done
        guard need > 0 else { return .notNeeded }
        let remaining = 8 - day.isoWeekday
        let daysLeft = remaining - min(max(0, unavailableLater), remaining - 1)
        if need >= daysLeft || (placeKnown && need == daysLeft - 1) { return .write(forced: true) }
        return placeKnown ? .write(forced: false) : .ask(behind: need >= daysLeft - 1)
    }
}


public struct CoachedStudy: Equatable, Sendable {
    public let goal: Int
    public let pieces: [Int]


    public var resplit: Set<UUID> = []
}


public enum StudyFit {



    public static func pieces(_ total: Int, in segments: [(start: Int, end: Int)], gap: Int) -> [Int] {
        pieces(total, rooms: segments.map { $0.end - $0.start }, gap: gap)
    }




    static func pieces(_ total: Int, rooms: [Int], gap: Int) -> [Int] {
        guard total > 0 else { return [] }
        if total % OrderedPlacement.step != 0 || rooms.contains(where: { $0 % OrderedPlacement.step != 0 }) {
            let whole = cut(total, rooms: rooms.map { max($0, 0) }, gap: gap, onlyAll: true)
            if !whole.isEmpty { return whole }
        }
        return cut(total, rooms: rooms.map { max($0, 0) / OrderedPlacement.step * OrderedPlacement.step }, gap: gap, onlyAll: false)
    }

    private static func cut(_ total: Int, rooms: [Int], gap: Int, onlyAll: Bool) -> [Int] {
        let step = OrderedPlacement.step, shortest = min(TaskShaping.shortestBlockMinutes, total)
        let later = TaskShaping.laterBlockMinutes

        func sums(_ room: Int) -> [ClosedRange<Int>] {
            var out: [ClosedRange<Int>] = [], k = 1
            while shortest * k + gap * (k - 1) <= room, shortest * k <= total {
                out.append(shortest * k ... min(later * k, room - gap * (k - 1)))
                k += 1
            }
            return out
        }

        var counts = [[Int]](repeating: [], count: rooms.count + 1)

        counts[rooms.count] = [Int](repeating: 1, count: total + 2)
        counts[rooms.count][0] = 0
        func can(_ n: Int, _ ranges: [ClosedRange<Int>], suffix: [Int]) -> Bool {
            guard n >= 0 else { return false }
            if suffix[n + 1] > suffix[n] { return true }
            for r in ranges {
                if r.lowerBound > n { break }
                if suffix[n - r.lowerBound + 1] > suffix[max(n - r.upperBound, 0)] { return true }
            }
            return false
        }
        for i in rooms.indices.reversed() {

            let ranges = sums(rooms[i]), suffix = counts[i + 1]
            if ranges.isEmpty {
                counts[i] = suffix
                continue
            }
            var row = [Int](repeating: 0, count: total + 2)
            for n in 0...total {
                row[n + 1] = row[n] + (can(n, ranges, suffix: suffix) ? 1 : 0)
            }
            counts[i] = row
        }

        func next(_ n: Int, _ first: Int, _ room: Int, _ limit: Int) -> (at: Int, size: Int)? {
            for i in first..<rooms.count {
                let free = i == first ? room : rooms[i], top = min(limit, free, n)
                guard top >= shortest else { continue }
                let sizes = (shortest...top).reversed()
                for size in sizes.filter({ $0 % step == 0 }) + sizes.filter({ $0 % step != 0 })
                where can(n - size, sums(free - size - gap), suffix: counts[i + 1]) { return (i, size) }
            }
            return nil
        }
        guard let widest = rooms.first else { return [] }
        let most = min(total, rooms.reduce(0, +))
        guard !onlyAll || most == total else { return [] }
        let less = onlyAll || most < step ? [] : Array(stride(from: (most - 1) / step * step, through: shortest, by: -step))
        for goal in [most] + less {
            var out: [Int] = [], left = goal, at = 0, room = widest
            while left > 0, let n = next(left, at, room, out.isEmpty ? TaskShaping.firstBlockMinutes : later) {
                out.append(n.size)
                room = (n.at == at ? room : rooms[n.at]) - n.size - gap
                left -= n.size; at = n.at
            }
            if left == 0 { return out }
        }
        return []
    }



    struct Cut: Equatable {
        var pieces: [Int] = []
        var exact = true
        var total: Int { pieces.reduce(0, +) }
    }



    static let arrangementLimit = 20_000
    static let cutLimit = 60









    static func pieces(_ total: Int, beside lessons: [Int], rooms: [Int], gap: Int) -> Cut {
        let lessons = lessons.sorted(by: >)
        let after = lessons.indices.map { lessons[$0...].reduce(0, +) } + [0]
        var best = Cut(), bestKept = -1, seen = Set<[Int]>(), cuts = 0


        func usable(_ room: Int) -> Int {
            guard room >= min(TaskShaping.shortestBlockMinutes, total) else { return 0 }
            return room - max((room - TaskShaping.firstBlockMinutes + TaskShaping.laterBlockMinutes - 1) / (TaskShaping.laterBlockMinutes + gap), 0) * gap
        }

        func bound(_ rooms: [Int]) -> Int { min(total, rooms.reduce(0) { $0 + usable($1) }) }
        func go(_ n: Int, _ rooms: [Int], kept: Int) {
            let most = kept + after[n]
            guard most > bestKept || (most == bestKept && best.total < total && bound(rooms) > best.total) else { return }
            guard seen.count < arrangementLimit, cuts < cutLimit else { best.exact = false; return }

            let least = min(lessons.last.map { n < lessons.count ? $0 : .max } ?? .max, TaskShaping.shortestBlockMinutes, total)
            guard seen.insert([n, kept] + rooms.map { $0 < least ? 0 : $0 }).inserted else { return }
            guard n < lessons.count else {
                cuts += 1
                let p = pieces(total, rooms: rooms, gap: gap)
                if kept > bestKept || p.reduce(0, +) > best.total { best.pieces = p; bestKept = kept }
                return
            }
            let fitting = rooms.indices.filter { rooms[$0] >= lessons[n] }.sorted { (rooms[$0], $0) < (rooms[$1], $1) }

            if fitting.isEmpty { go(n + 1, rooms, kept: kept); return }
            for i in fitting {
                var next = rooms
                next[i] -= lessons[n] + gap
                go(n + 1, next, kept: kept + lessons[n])
            }
        }
        go(0, rooms, kept: 0)
        if best.total == total, bestKept == after[0] { best.exact = true }
        return best
    }
}



public struct CoachedDay: Equatable, Sendable {
    public let draft: DayDraft

    public let goal: Int?

    public let studied: Int

    public let placed: Int
    public let unplaced: Int

    public let earlyPlaced: Int?

    public let question: String?
}

extension DayIntent {



    static let freeDayStudy = 420
    static let hardDayStudy = 240
    static let workoutTitle = "Antrenman"
    static let mealMinutes = 90
    static let showerMinutes = 30



    static func explicitExclusions(_ text: String?) -> [DayRefusal] {

        guard let text else { return [] }
        let correction = text.replacingOccurrences(of: "TUS'u", with: "tusu", options: .caseInsensitive)
            .replacingOccurrences(of: "TUS’u", with: "tusu", options: .caseInsensitive)
        guard !correction.contains(where: { "?\"“”‘’'`«»‹›".contains($0) }) else { return [] }
        var words = TaskShaping.words(correction)
        if words.first == "kral" { words.removeFirst() }
        let dates = ["bugun", "yarin"]
        if let first = words.first, dates.contains(first) {
            words.removeFirst()
            if words.first == "icin" { words.removeFirst() }
        } else if let last = words.last, dates.contains(last) { words.removeLast() }


        let sentence = words.joined(separator: " ")
        switch sentence {
        case "tus calismayacagim", "tus calismayacam", "tus calismicam",
             "tus yapmayacagim", "tus yapmayacam", "tus yapmicam",
             "ders calismayacagim", "ders calismayacam", "ders calismicam",
             "tus calismak istemiyorum", "ders calismak istemiyorum",
             "tus calismasi yok", "tus calismasi ekleme", "ders ekleme":
            return [.study]
        case "spora gitmeyecegim", "spora gitmeyecem", "spora gitmicem",
             "spor yapmayacagim", "antrenman yapmayacagim":
            return [.workout]
        case "bateri calmayacagim", "davul calmayacagim", "bateri calismayacagim":
            return [.drums]
        default: break
        }
        guard let last = words.popLast() else { return [] }
        let removing = ["cikar", "cikart", "kaldir", "ekleme", "koyma"].contains(last)
        guard removing || last == "yok" || last == "yoktur" else { return [] }
        if removing, words.last == "plandan" { words.removeLast() }
        if let particle = words.last, ["da", "de", "ta", "te"].contains(particle) { words.removeLast() }
        var exclusions: [DayRefusal] = []
        var afterAnd = false
        for word in words {
            if word == "ve" {
                guard !afterAnd, !exclusions.isEmpty else { return [] }
                afterAnd = true
                continue
            }
            let refusal: DayRefusal
            switch word {
            case "tusu" where removing: refusal = .study
            case "sporu" where removing, "antrenmani" where removing: refusal = .workout
            case "bateriyi" where removing, "davulu" where removing: refusal = .drums
            case "tus", "tusta": refusal = .study
            case "spor", "antrenman": refusal = .workout
            case "bateri", "davul": refusal = .drums
            default: return []
            }
            guard !exclusions.contains(refusal) else { return [] }
            exclusions.append(refusal)
            afterAnd = false
        }
        return afterAnd ? [] : exclusions
    }



    private static func restoredActivities(_ text: String?) -> [DayRefusal] {
        guard let text, text.allSatisfy({ $0.isLetter || $0.isNumber || $0.isWhitespace || ".!,".contains($0) }) else { return [] }
        var words = TaskShaping.words(text)
        if words.first == "kral" { words.removeFirst() }
        let dates = ["bugun", "yarin"]
        if let date = words.first, dates.contains(date) {
            words.removeFirst()
            if words.first == "icin" { words.removeFirst() }
        } else if let date = words.last, dates.contains(date) { words.removeLast() }
        guard let verb = words.popLast(),
              ["ekle", "koy", "planla", "yapacagim", "gidecegim", "calisacagim", "var"].contains(verb) else { return [] }
        if let adverb = words.last, ["geri", "tekrar", "yeniden"].contains(adverb) { words.removeLast() }
        if words.last == "plana" { words.removeLast() }
        if let particle = words.last, ["da", "de"].contains(particle) { words.removeLast() }
        if words.count == 3, words[1] == "ve" { words.remove(at: 1) }
        guard (1...2).contains(words.count) else { return [] }
        var result: [DayRefusal] = []
        for word in words {
            let activity: DayRefusal
            switch word {
            case "spor", "sporu", "spora", "antrenman", "antrenmani", "antrenmana": activity = .workout
            case "bateri", "bateriyi", "bateriye", "davul", "davulu": activity = .drums
            default: return []
            }
            guard !result.contains(activity) else { return [] }
            result.append(activity)
        }
        return result
    }

    static func explicitStudyRefusal(_ text: String?) -> Bool {
        explicitExclusions(text).contains(.study)
    }



    private static func datedRequest(_ text: String) -> Bool {


        let normalized = StudyQuote.fold(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let pattern = #"^(kral )?(bugun|yarin)( icin)? (plan yap|planla|(([0-9]+|[0-9]*[.,][0-9]+|bir|iki|uc|dort|bes|alti|yedi|sekiz|dokuz|on) (saat|sa|dakika|dak|dk) )?(ders|tus) planla)[.!]*$"#
        return normalized.range(of: pattern, options: .regularExpression) != nil
    }




    public func overnightPlanTarget(ownerText: String, sent: Date, now: Date, zone: TimeZone) -> LocalDay? {
        guard now >= sent, now.timeIntervalSince(sent) <= 900,
              Self.datedRequest(ownerText), TaskShaping.words(ownerText).contains("yarin"),
              let source = try? LocalDay(planningDayContaining: sent, in: zone),
              let target = try? LocalDay(containing: sent, in: zone),
              target != source, (try? source.adding(days: 1)) == target,
              (try? LocalDay(planningDayContaining: now, in: zone)) == source,
              (try? laterDay(saidOn: source, ownerText: ownerText)) == target else { return nil }



        var allowed = DayIntent(studyMinutes: studyMinutes, studyQuote: studyQuote)
        allowed.tomorrow = tomorrow
        allowed.forDate = forDate
        guard self == allowed else { return nil }
        let words = TaskShaping.words(ownerText)
        if words.contains("ders") || words.contains("tus") || studyMinutes != nil {
            guard let minutes = studyMinutes, minutes > 0, StudyQuote.minutes(in: ownerText) == minutes,
                  StudyQuote.verdict(quote: studyQuote, minutes: minutes, ownerText: ownerText) == .accepted else { return nil }
        }
        return target
    }




    private static func movesPlanToTomorrow(_ text: String) -> Bool {
        let normalized = StudyQuote.fold(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard normalized.contains("yarina") else { return false }
        let pattern = #"^(?:kral )?(?:(?:ne kadar kaldi|ne durumdayiz|nasil gidiyorum)[,?.!]? )?(?:bugunku )?(?:plani|programi|planimi|programimi) yarina (?:kaydir(?:alim|sana)?|al(?:alim|sana)?|tasi(?:yalim|sana)?|ertele(?:yelim|sene)?)[.!]*$"#
        return normalized.range(of: pattern, options: .regularExpression) != nil
    }



    public static func hasExplicitPlanDay(_ text: String) -> Bool {
        if movesPlanToTomorrow(text) { return true }
        let words = TaskShaping.words(text)
        guard words.contains("bugun") || words.contains("yarin") else { return false }
        if !text.contains(where: { "?“”\"".contains($0) }) {
            let main = words.first == "kral" ? Array(words.dropFirst()) : words
            if main.first == "yarin", !words.contains("bugun"),
               !words.contains(where: { ["dun", "demedim", "dedim", "ornek", "dersem", "belki", "diyelim"].contains($0) }),
               words.contains(where: { ["kalkip", "kalkacagim", "gidecegim", "gidip", "calisalim", "bulusacagim", "yapacagim", "calisacagim"].contains($0) }) {
                return true
            }
        }
        return !explicitExclusions(text).isEmpty || !restoredActivities(text).isEmpty || datedRequest(text)
    }



    public func laterDay(saidOn today: LocalDay, ownerText: String) throws -> LocalDay? {
        let supplied = try laterDay(saidOn: today)
        guard Self.hasExplicitPlanDay(ownerText) else { return supplied }
        let words = TaskShaping.words(ownerText)
        let target = try today.adding(days: words.contains("yarin") || Self.movesPlanToTomorrow(ownerText) ? 1 : 0)
        if (forDate != nil || tomorrow != nil) && (supplied ?? today) != target {
            throw Problem.time(target.description)
        }
        return target == today ? nil : target
    }

    public static func acknowledges(_ reply: String) -> Bool {
        let acknowledgement = reply.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(with: Locale(identifier: "tr_TR"))
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!"))


        guard acknowledgement.allSatisfy({ $0.isLetter || $0.isWhitespace || $0 == "," }) else { return false }
        let words = TaskShaping.words(acknowledgement).filter { $0 != "kral" }
        let approvals = ["tamam", "tamamdir", "aynen", "evet", "ok", "peki", "olur"]
        if words.count == 1, let word = words.first, approvals.contains(word) { return true }
        if words == ["aynen", "oyle"] { return true }
        let confirmed = words.first.map { approvals.contains($0) } ?? false
        let action = words.dropFirst(confirmed ? 1 : 0).joined(separator: " ")
        return ["uygula", "plani uygula", "boyle yap"].contains(action) || (confirmed && action == "yap")
    }



    public func conflictsWithAcknowledgedDay(_ previous: DayIntent, previousWords: String,
                                             reply: String, saidOn day: LocalDay) -> Bool {
        guard Self.acknowledges(reply), forDate != nil || tomorrow != nil,
              previous != DayIntent() || !Self.explicitExclusions(previousWords).isEmpty || !Self.restoredActivities(previousWords).isEmpty || Self.datedRequest(previousWords) else { return false }
        do {
            let expected = try previous.laterDay(saidOn: day, ownerText: previousWords) ?? day
            let proposed = try laterDay(saidOn: day) ?? day
            return expected != proposed
        } catch { return true }
    }



    public func keepingRefusals(from previous: DayIntent, previousWords: String,
                                reply: String, saidOn day: LocalDay) -> DayIntent {
        guard Self.acknowledges(reply) else { return self }
        var updated = self
        do {
            let oldDay = try previous.laterDay(saidOn: day, ownerText: previousWords) ?? day
            if forDate == nil, tomorrow == nil, oldDay != day { updated.forDate = oldDay.description }
            let newDay = try updated.laterDay(saidOn: day) ?? day
            guard oldDay == newDay else { return self }
            updated.approvedActivityDay = nil
            updated.approvedActivities = Self.restoredActivities(previousWords)
            if !updated.approvedActivities.isEmpty { updated.approvedActivityDay = newDay }
        } catch { return self }



        let priorLife = previous.tasks.filter { $0.area == "yasam" }
        let slots = updated.tasks.indices.filter { updated.tasks[$0].area == "yasam" }
        func sameRows(_ before: [String], _ after: [String]) -> Bool {
            before.count == after.count && Set(before).count == before.count && Set(before) == Set(after)
        }

        if !updated.isWhole, previous.resize.isEmpty, previous.postpone.isEmpty, updated.resize.isEmpty, updated.postpone.isEmpty,
           sameRows(previous.fixed.map(\.title), updated.fixed.map(\.title)),
           sameRows(priorLife.map(\.title), slots.map { updated.tasks[$0].title }) {
            updated.fixed = previous.fixed
            for (index, original) in zip(slots, priorLife) { updated.tasks[index] = original }
        }
        let exclusions = Self.explicitExclusions(previousWords)
        let restored = Self.restoredActivities(previousWords)
        if restored.contains(.workout) { updated.workout = "evet" }
        else if previous.workout == "hayir" || exclusions.contains(.workout) { updated.workout = "hayir" }
        if restored.contains(.drums) { updated.drums = "evet" }
        else if previous.drums == "hayir" || exclusions.contains(.drums) { updated.drums = "hayir" }
        if previous.studyMinutes == 0 || exclusions.contains(.study) {
            updated.studyMinutes = 0
            updated.studyQuote = nil
        }
        return updated
    }



    public func followingStudyLimit(_ words: String, offer: String?, reply: String, on day: LocalDay) -> DayIntent {
        var copy = self
        guard let amount = StudyQuote.rejectedStudyMinutes(words), amount > 0 else { return copy }
        copy.declinedStudyDay = day
        copy.declinedStudyMinutes = amount
        let response = TaskShaping.words(reply).joined(separator: " ")
        let question = TaskShaping.words(offer ?? "").joined(separator: " ")
        let clearOffer = question.range(of: #"\b5 saat(?:e)? (?:olsun mu|yapalim mi|indirelim mi|uygun mu|ders olsun mu)$"#,
                                         options: .regularExpression) != nil
        copy.acceptedFiveHours = amount == 420 && clearOffer && offer?.filter({ $0 == "?" }).count == 1
            && (Self.acknowledges(reply) || ["evet evdeyim", "tamam evdeyim"].contains(response))
        return copy
    }

    public func withoutActivityEvidence() -> DayIntent {
        var copy = self
        copy.approvedActivityDay = nil
        copy.approvedActivities = []
        return copy
    }



    public func withActivityEvidence(_ words: String, for target: LocalDay) -> DayIntent {
        var copy = withoutActivityEvidence()
        let direct = Self.restoredActivities(words)
        guard !direct.isEmpty else { return copy }
        copy.approvedActivityDay = target
        copy.approvedActivities = direct
        return copy
    }



    public func respectingPriorWords(_ words: String, reply: String, saidOn day: LocalDay) -> DayIntent {
        guard let prior = Self.refusalScope(in: words, saidOn: day) else { return self }
        return keepingRefusals(from: prior, previousWords: "", reply: reply, saidOn: day)
    }

    public static func refusalScope(in words: String, saidOn day: LocalDay) -> DayIntent? {
        let exclusions = explicitExclusions(words)
        guard !exclusions.isEmpty,
              let target = try? day.adding(days: TaskShaping.words(words).contains("yarin") ? 1 : 0) else { return nil }
        var scope = DayIntent()
        scope.forDate = target.description
        if exclusions.contains(.study) { scope.studyMinutes = 0 }
        if exclusions.contains(.workout) { scope.workout = "hayir" }
        if exclusions.contains(.drums) { scope.drums = "hayir" }
        return scope
    }




    public func addingRefusal(_ words: String, saidOn day: LocalDay) -> DayIntent? {
        let tokens = TaskShaping.words(words)
        guard tokens.contains(where: { ["da", "de", "ta", "te", "tusta"].contains($0) }),
              var result = Self.refusalScope(in: words, saidOn: day),
              let date = forDate, date == day.description || date == (try? day.adding(days: 1))?.description,
              studyMinutes == 0 || workout == "hayir" || drums == "hayir" else { return nil }
        if tokens.contains("bugun") || tokens.contains("yarin") {
            guard date == result.forDate else { return nil }
        }
        result.forDate = date
        if studyMinutes == 0 { result.studyMinutes = 0 }
        if workout == "hayir" { result.workout = "hayir" }
        if drums == "hayir" { result.drums = "hayir" }
        return result
    }



    public func applyingRefusalScope(_ scope: DayIntent, saidOn day: LocalDay) throws -> DayIntent {
        guard let date = scope.forDate, date == day.description || date == (try? day.adding(days: 1))?.description
        else { throw Problem.time(day.description) }
        var result = self
        if forDate != nil || tomorrow != nil {
            let target = try laterDay(saidOn: day) ?? day
            guard target.description == date else { throw Problem.time(date) }
        } else if date != day.description { result.forDate = date }
        if scope.studyMinutes == 0 {
            result.studyMinutes = 0
            result.studyQuote = nil
        }
        if scope.workout == "hayir" { result.workout = "hayir" }
        if scope.drums == "hayir" { result.drums = "hayir" }
        return result
    }

    public static func excludedStudyDate(in words: String, saidOn day: LocalDay) -> String? {
        guard explicitStudyRefusal(words) else { return nil }
        if TaskShaping.words(words).contains("yarin") { return (try? day.adding(days: 1))?.description }
        return day.description
    }

    public func respectingExclusion(_ date: String, reply: String, saidOn day: LocalDay) -> DayIntent {
        guard date == day.description || date == (try? day.adding(days: 1))?.description else { return self }
        var prior = DayIntent(studyMinutes: 0)
        prior.forDate = date
        return keepingRefusals(from: prior, previousWords: "", reply: reply, saidOn: day)
    }

    static func activityKind(_ title: String) -> TimedKind? {
        let kind = TaskShaping.timedKind(forTitle: title, module: .life)


        if kind == .workout {
            let words = TaskShaping.words(title)
            if zip(words, words.dropFirst()).contains(where: { $0 == "spor" && $1.hasPrefix("hekim") }) { return nil }
        }
        return kind
    }



    static func isTUSBlock(_ title: String) -> Bool {
        let words = TaskShaping.words(title)
        guard words.contains("tus") else { return false }
        if isPlainStudy(title) { return true }
        guard words.first == "tus" else { return false }


        let tail = words.suffix(2).joined(separator: " ")
        return ["dersi", "ders", "tekrar", "tekrari", "calisma", "calismasi"].contains(words.last ?? "")
            || ["soru cozumu", "soru cozme"].contains(tail)
    }





    public func coachedDay(on day: LocalDay, in state: CoachPilotState, nowMinute: Int, ownerText: String?,
                           facts: CoachDayFacts, studyTimerRunning: Bool = false, calendar: CalendarBusy = .none,
                           nextCalendar: CalendarBusy = .none, planningAhead: Bool = false,
                           writtenByCoach: Bool = false,
                           makeID: () -> UUID = { UUID() }) throws -> CoachedDay {


        let made: CoachedDay
        if writtenByCoach, !isWhole {
            try validate()
            made = hasPlanContent
                ? try refused([Self.partialPlanProblem], nil, on: day, in: state, nowMinute: nowMinute,
                              studied: facts.studiedMinutes ?? 0, makeID: makeID)
                : try coachNews(on: day, in: state, nowMinute: nowMinute, ownerText: ownerText, facts: facts,
                                studyTimerRunning: studyTimerRunning, calendar: calendar, planningAhead: planningAhead,
                                makeID: makeID)
        } else {
            made = try builtDay(on: day, in: state, nowMinute: nowMinute, ownerText: ownerText, facts: facts,
                                studyTimerRunning: studyTimerRunning, calendar: calendar, nextCalendar: nextCalendar,
                                planningAhead: planningAhead, makeID: makeID)
        }

        let ahead = planningAhead || tomorrow == true || (forDate != nil && nowMinute == CoachPilotState.aheadNowMinute)
        return try withinHisLimits(made, on: day, in: state, nowMinute: nowMinute, ownerText: ownerText, ahead: ahead,
                                   calendar: calendar, makeID: makeID)
    }





    private func coachNews(on day: LocalDay, in state: CoachPilotState, nowMinute: Int, ownerText: String?,
                           facts: CoachDayFacts, studyTimerRunning: Bool, calendar: CalendarBusy,
                           planningAhead: Bool, makeID: () -> UUID) throws -> CoachedDay {
        var r = state.record(for: day)
        let asIs = r, base = state
        let studied = facts.studiedMinutes ?? 0
        func back(_ why: [String]) throws -> CoachedDay {
            try refused(why, nil, on: day, in: base, nowMinute: nowMinute, studied: studied, makeID: makeID)
        }
        guard !postpone.isEmpty else { return try back([Self.newsOnlyProblem]) }
        let ahead = planningAhead || tomorrow == true || (forDate != nil && nowMinute == CoachPilotState.aheadNowMinute)
        let finished = Set(r.completed.map(\.taskID))
        let unasked = unaskedPostponements(among: r.tasks.map(\.title), Self.spoken(ownerText), ahead: ahead) { name in
            WorkCode.named(name, in: r.tasks).contains { !finished.contains($0.id) }
        }
        if !unasked.isEmpty { return try back(unasked) }

        let atNow = Set((try? state.acceptedPlan(for: day))?.items.filter { $0.range.start <= nowMinute && nowMinute < $0.range.end }.map(\.taskID.rawValue) ?? [])
        let released = Set(postpone.flatMap { WorkCode.named($0, in: r.tasks) }.filter {
            !finished.contains($0.id) && !(atNow.contains($0.id) && Self.hasBegun($0, r, studyTimerRunning: studyTimerRunning))
        }.map(\.id)).intersection(Set(r.locks.map(\.taskID)).union(atNow))
        r.locks.removeAll { released.contains($0.taskID) }
        var state = state
        if !released.isEmpty { state.days[day.description] = r }
        var only = DayIntent(postpone: postpone)
        only.tomorrow = tomorrow; only.forDate = forDate
        var draft = try only.draft(on: day, in: state, nowMinute: nowMinute, ownerText: ownerText,
                                   studyTimerRunning: studyTimerRunning, calendar: calendar, released: released, makeID: makeID)
        if !released.isEmpty {


            draft.whole = true
            draft.writtenAt = nowMinute
            draft.released = released
            draft.originalDay = .init(asIs)
        }



        let going = Set(draft.moving)
        guard !going.isEmpty, draft.tasks.isEmpty, draft.blocks.isEmpty, draft.skipping.isEmpty, draft.replacing.isEmpty,
              draft.resizing.isEmpty, draft.removingBlocks.isEmpty, draft.nextPins.isEmpty, draft.dayType == nil, draft.until == nil else {
            return try back([Self.postponeMovesPlanProblem])
        }
        func rows(_ plan: DailyPlan?) -> [String] {
            (plan?.items ?? []).filter { !going.contains($0.taskID.rawValue) }.map { "\($0.taskID.rawValue) \($0.range.start) \($0.range.end)" }.sorted()
        }
        let shown = try base.previewing(draft, on: day, nowMinute: nowMinute, calendar: calendar).plan
        guard rows(shown) == rows(try? base.acceptedPlan(for: day)), !shown.items.contains(where: { going.contains($0.taskID.rawValue) }) else {
            return try back([Self.postponeMovesPlanProblem])
        }
        return CoachedDay(draft: draft, goal: nil, studied: studied, placed: 0, unplaced: 0, earlyPlaced: nil, question: nil)
    }

    static let newsOnlyProblem = "Bu bir plan değil, yalnız bilgi; uygulanacak bir şey yok."
    static let postponeMovesPlanProblem = "Bu erteleme kabul edilmiş planın gerisini de değiştiriyor; günün kalanı whole true ile yeniden yazılır."
    static let partialPlanProblem = "Plan günün tamamı olarak yazılmadı; iş ya da süre içeren plan whole true ve bütün işler saatleriyle yazılır."



    var hasPlanContent: Bool {
        !tasks.isEmpty || !fixed.isEmpty || !resize.isEmpty || studyMinutes != nil
    }

    private func builtDay(on day: LocalDay, in state: CoachPilotState, nowMinute: Int, ownerText: String?,
                          facts: CoachDayFacts, studyTimerRunning: Bool, calendar: CalendarBusy,
                          nextCalendar: CalendarBusy, planningAhead: Bool, makeID: () -> UUID) throws -> CoachedDay {

        if isWhole {
            return try writtenDay(on: day, in: state, nowMinute: nowMinute, ownerText: ownerText, facts: facts,
                                  studyTimerRunning: studyTimerRunning, calendar: calendar, planningAhead: planningAhead,
                                  makeID: makeID)
        }
        try validate()
        var r = state.record(for: day)


        let ahead = planningAhead || tomorrow == true || (forDate != nil && nowMinute == CoachPilotState.aheadNowMinute)
        let finished = Set(r.completed.map(\.taskID))
        let unasked = unaskedPostponements(among: r.tasks.map(\.title), Self.spoken(ownerText), ahead: ahead) { name in
            WorkCode.named(name, in: r.tasks).contains { !finished.contains($0.id) }
        }
        if !unasked.isEmpty {
            return try refused(unasked, nil, on: day, in: state, nowMinute: nowMinute, studied: facts.studiedMinutes ?? 0, makeID: makeID)
        }



        let asksPlan = Self.asksForPlan(ownerText, ahead: ahead)
        let quiet = !asksPlan && Self.keepsRest(ownerText, among: r.tasks.map(\.title), ahead: ahead)
        let onlyMoves = quiet || (!postpone.isEmpty && tasks.isEmpty && fixed.isEmpty && resize.isEmpty && studyMinutes == nil && !asksPlan)


        let asIs = r
        let atNow = Set((try? state.acceptedPlan(for: day))?.items.filter { $0.range.start <= nowMinute && nowMinute < $0.range.end }.map(\.taskID.rawValue) ?? [])
        let released = Set(postpone.flatMap { WorkCode.named($0, in: r.tasks) }.filter {
            !finished.contains($0.id) && !(atNow.contains($0.id) && Self.hasBegun($0, r, studyTimerRunning: studyTimerRunning))
        }.map(\.id)).intersection(Set(r.locks.map(\.taskID)).union(atNow))
        r.locks.removeAll { released.contains($0.taskID) }
        var state = state
        if !released.isEmpty { state.days[day.description] = r }
        let sick = energy == "hasta" || OwnerCondition.reportsIllness(ownerText ?? "")
        var notes: [String] = [], assumptions: [String] = []
        var question: String?


        let whereabouts = try whereabouts(r, nowMinute: nowMinute)
        var patch = whereabouts.patch


        patch.woke = r.woke
        let cameBack = whereabouts.cameBack
        if let asked = whereabouts.question { question = asked }
        let travelConflict = whereabouts.travelConflict
        let exclusions = Self.explicitExclusions(ownerText)
        let approved = approvedActivityDay == day && Self.acknowledges(ownerText ?? "")
        let restored = approved ? approvedActivities : Self.restoredActivities(ownerText)
        let awayToday = state.isAway(day)
        let pauseWorkout = awayToday && !restored.contains(.workout)
        let pauseDrums = awayToday && !restored.contains(.drums)
        for (proposed, what) in [(workout, DayRefusal.workout), (drums, DayRefusal.drums)] {
            if restored.contains(what) {
                patch.refused.removeAll { $0 == what.rawValue }
                continue
            }
            let answer = exclusions.contains(what) ? "hayir" : proposed
            if answer == "hayir", !patch.refused.contains(what.rawValue) { patch.refused.append(what.rawValue) }
            if answer == "evet", patch.refused.contains(what.rawValue) {
                notes.append(what == .workout ? "Bu gün için önceki spor iptalini korudum." : "Bu gün için önceki bateri iptalini korudum.")
            }
        }


        let statedVerdict = studyMinutes.map { StudyQuote.verdict(quote: studyQuote, minutes: $0, ownerText: ownerText) }
        let verifiedMinutes = studyMinutes.flatMap { minutes -> Int? in
            guard minutes > 0, statedVerdict == .accepted else { return nil }
            return minutes
        }


        let restDay = sick && verifiedMinutes == nil
        let askStudyDuration = restDay && Self.wantsStudyWhileSick(ownerText) && !exclusions.contains(.study)
        let skipStudy = (studyMinutes == 0 && !askStudyDuration) || exclusions.contains(.study)
            || (patch.refused.contains(DayRefusal.study.rawValue) && verifiedMinutes == nil)
        if skipStudy || (restDay && !askStudyDuration) { if !patch.refused.contains(DayRefusal.study.rawValue) { patch.refused.append(DayRefusal.study.rawValue) } }
        else if verifiedMinutes != nil { patch.refused.removeAll { $0 == DayRefusal.study.rawValue } }


        let doneIDs = Set(r.completed.map(\.taskID))
        let openTasks = r.tasks.filter { !doneIDs.contains($0.id) && !postpone.map(TaskShaping.matchKey).contains(TaskShaping.matchKey($0.title)) }
        let life = Codes.module(.life)
        func kind(_ title: String) -> TimedKind? { Self.activityKind(title) }
        func openHas(_ k: TimedKind) -> Bool { openTasks.contains { $0.module == life && kind($0.title) == k } }
        func tusBlock(_ title: String) -> Bool { Self.isTUSBlock(title) }
        let existingFixed = state.fixedBlocks(on: day)
        func refuses(_ what: DayRefusal) -> Bool { patch.refused.contains(what.rawValue) }


        func excludedActivity(_ title: String) -> Bool {
            ((sick || pauseWorkout || refuses(.workout)) && kind(title) == .workout)
                || ((sick || pauseDrums || refuses(.drums)) && kind(title) == .drums)
        }
        let requestedFixed = fixed.filter { !((skipStudy || restDay) && tusBlock($0.title)) && !excludedActivity($0.title) }
        let fixedTitles = existingFixed.map(\.title) + requestedFixed.map(\.title)



        let reservedLesson = calendar.entries.contains { entry in
            let w = TaskShaping.words(entry.title)
            if w == ["bateri"] || w == ["davul"] { return true }
            return zip(w, w.dropFirst()).contains {
                ["bateri", "davul", "drum"].contains($0) && ["ders", "dersi", "dersim", "kursu", "kurs"].contains($1)
            }
        }
        func fixedHas(_ k: TimedKind) -> Bool {
            (k == .drums && reservedLesson) || fixedTitles.contains { kind($0) == k }
        }
        let workoutDone = facts.workoutDone || r.tasks.contains { $0.module == life && doneIDs.contains($0.id) && kind($0.title) == .workout }
        let drumsDone = facts.drumsMinutes > 0 || r.tasks.contains { $0.module == life && doneIDs.contains($0.id) && kind($0.title) == .drums }


        let said = TaskShaping.words(ownerText ?? "")
        var wanted: [Task] = []
        let listedMeals = (openTasks + r.tasks.filter { doneIDs.contains($0.id) }).filter {
            $0.module == life && (Self.isMeal($0.title) || kind($0.title) == .dinner)
        }
        let reservedMeals = calendar.entries.map(\.title).filter(Self.isMeal)
        let mealTitles = listedMeals.map(\.title) + fixedTitles.filter(Self.isMeal) + reservedMeals
        var mealKeys = Set(mealTitles.map(TaskShaping.matchKey)).union(facts.recordedMealKeys)
        let eatingOut = Self.plansMealOut(ownerText)
        var haveMeal = facts.mainMealDone || !mealTitles.isEmpty || patch.outing?.breakStart != nil || eatingOut


        func namedMeal(_ title: String) -> Bool {
            let words = TaskShaping.words(title)
            let details = words.filter { !["ogle", "aksam", "ana", "yemek", "ve", "ile"].contains($0)
                && !$0.hasPrefix("yemeg") && !$0.hasPrefix("ogun") }
            return !details.isEmpty && details.allSatisfy { said.contains($0) }
                && said.contains { $0.hasPrefix("yemek") || $0.hasPrefix("yemeg") || $0.hasPrefix("ogun") }
        }


        func routineLabel(_ title: String) -> TimedKind? {
            switch TaskShaping.words(title).joined(separator: " ") {
            case "spor", "antrenman", "idman", "gym", "fitness", "spor yap", "spor salonu": return .workout
            case "bateri", "davul", "drum", "drums", "drum practice",
                 "bateri calis", "davul calis", "bateri calismasi", "davul calismasi": return .drums
            default: return nil
            }
        }
        var flexibleRoutines: [TimedKind: [Int: Int]] = [:]
        let correction = Self.mealCorrection(ownerText)
        for var t in tasks {
            if t.area == "yasam", Self.isMeal(t.title) {
                if eatingOut && !Self.isSocialMeal(t.title) && !namedMeal(t.title) { continue }
                if let correction, !namedMeal(t.title) { t.minutes = correction }
            }
            if (skipStudy || restDay) && (t.area == "tus" || tusBlock(t.title)) { continue }


            if t.area == "tus", excludedActivity(t.title),
               routineLabel(t.title) != nil || ["bateri dersi", "davul dersi"]
                .contains(TaskShaping.words(t.title).joined(separator: " ")) { continue }
            if t.area == "yasam" {
                if excludedActivity(t.title) { continue }
                if Self.isWalk(t.title), !said.contains(where: { Self.walkWords.contains(where: $0.hasPrefix) }) { continue }
                switch kind(t.title) {
                case .workout?:
                    if workoutDone || openHas(.workout) || fixedHas(.workout) { continue }
                case .drums?:
                    if drumsDone { notes.append("Bateri çalışması tamamlanmış. Yeniden eklemedim."); continue }
                    if fixedHas(.drums) { notes.append("Bateri dersi var. İkinci çalışma eklemedim."); continue }
                    if openHas(.drums) { continue }
                default: break
                }
                if t.start == nil, let label = routineLabel(t.title) {
                    if let index = flexibleRoutines[label]?[t.minutes] {
                        if t.must { wanted[index].must = true }
                        continue
                    }
                    flexibleRoutines[label, default: [:]][t.minutes] = wanted.count
                }
                if Self.isMeal(t.title) {
                    guard !haveMeal || namedMeal(t.title) || (eatingOut && Self.isSocialMeal(t.title) && mealTitles.isEmpty),
                          mealKeys.insert(TaskShaping.matchKey(t.title)).inserted else { continue }
                    haveMeal = true
                }
            }
            wanted.append(t)
        }
        func wants(_ k: TimedKind) -> Bool { wanted.contains { $0.area == "yasam" && kind($0.title) == k } }


        let requestedWorkout = restored.contains(.workout) || workout == "evet"
        let requestedDrums = restored.contains(.drums) || drums == "evet"


        let sportSpecified = requestedWorkout || wants(.workout) || openHas(.workout) || fixedHas(.workout)
        let weekTarget = state.workoutDayTarget(facts.weekTarget, weekOf: day)
        let unavailableLater = DayDraft.unavailableWorkoutDays(after: day, in: state)
        let sport = WeekSport.decide(done: facts.weekWorkouts, target: weekTarget, day: day, doneToday: workoutDone,
                                     refused: refuses(.workout) || pauseWorkout, placeKnown: place != nil || cameBack || patch.outing != nil,
                                     asked: sportSpecified,
                                     unavailableLater: unavailableLater)
        let tired = energy == "yorgun" || (energy == nil && r.dayType == Codes.dayType(.lowEnergy))
        var addedSport = false


        let needsDecision = sport == .write(forced: true) || sport == .ask(behind: true)
        let lightFatigueAtHome = place == "ev" && energy == "yorgun"
            && TaskShaping.words(ownerText ?? "").joined(separator: " ").contains("biraz yorgunum")
        if !onlyMoves || (quiet && requestedWorkout), !sick, !tired || lightFatigueAtHome || requestedWorkout || needsDecision, !wants(.workout), !openHas(.workout), !fixedHas(.workout) {
            switch sport {
            case .write:
                wanted.append(Task(title: Self.workoutTitle, minutes: 60, area: "yasam"))
                addedSport = true
            case .ask(let behind):
                if question == nil {
                    question = "Spora bugün gidiyor musun?"
                    if behind, let done = facts.weekWorkouts {
                        notes.append("Spor \(done)/\(weekTarget). Bu antrenmanı atlarsan kalan uygun günlerin hepsine gitmen gerekir. Bence git.")
                    }
                }
            case .notNeeded, .refused, .unknown: break
            }
        }
        let hasSport = wants(.workout) || openHas(.workout)
        let addedShower = !onlyMoves && hasSport && !tasks.contains(where: { kind($0.title) == .shower }) && !openHas(.shower)
        if addedShower {
            wanted.append(Task(title: facts.smoothie.map { "Duş ve " + $0 } ?? "Duş", minutes: Self.showerMinutes, area: "yasam", must: false))
        }
        let atHome = place == "ev" || cameBack || (place == nil && patch.outing == nil)
        let addedDrums = (!onlyMoves || (quiet && requestedDrums)) && !sick && !pauseDrums && (place == "ev" || (atHome && requestedDrums)) && !drumsDone && !refuses(.drums) && !wants(.drums) && !openHas(.drums) && !fixedHas(.drums)
        if addedDrums {
            wanted.append(Task(title: CoachPilotState.drumsTitle, minutes: 45, area: "yasam"))
        }


        if tired && !sick {
            for index in wanted.indices where wanted[index].area == "yasam" {
                switch kind(wanted[index].title) {
                case .drums?: wanted[index].must = true
                case .workout?, .shower?:
                    if hasSport && !refuses(.workout) { wanted[index].must = true }
                default: break
                }
            }
        }

        let homeFrom = max(patch.outing.map { $0.kind == .library ? $0.latest : $0.latest } ?? nowMinute, nowMinute)
        if !onlyMoves, !haveMeal, atHome || patch.outing?.kind != .library, homeFrom <= 21 * 60 + 30, homeFrom < 23 * 60 {
            wanted.append(Task(title: "Akşam yemeği", minutes: Self.mealMinutes, area: "yasam", must: true))
        }
        if !onlyMoves, let snack = facts.snack, atHome, !openHas(.snack), !wants(.snack), kind(snack) == .snack, nowMinute < 18 * 60 {
            wanted.append(Task(title: snack, minutes: 10, area: "yasam", must: true))
        }



        let study = Codes.module(.study)
        let ownLessons = wanted.contains { $0.area == "tus" }
        var goal: Int?


        let nightLoose = state.nightStudy(facts, on: day)
        let openNight = Set(state.carriedStudy(on: day).map(\.id)).subtracting(doneIDs)
        let nightMinutes = state.carriedStudy(on: day).filter { doneIDs.contains($0.id) }
            .reduce(0) { $0 + state.doneStudyMinutes($1, on: day, runs: facts.runs ?? []) } + nightLoose
        if nightLoose > 0 { notes.append("05:00'ten sonra süren \(TodayText.duration(nightLoose)) gece çalışması bunun dışında; geceden sayıldı.") }
        var explicitStudyTarget = false
        if skipStudy {
            goal = nightMinutes
            if !onlyMoves { notes.append("Bu gün için yeni TUS çalışması eklemedim.") }
        } else if let s = studyMinutes, let verdict = statedVerdict {
            if verdict == .accepted {
                goal = s + nightMinutes
                explicitStudyTarget = true
            } else if verdict != .declined, let note = StudyQuote.note(verdict, claimed: s, quote: studyQuote) {
                notes.append(note)
            }
        }
        let priorLimit = declinedStudyDay == day ? declinedStudyMinutes : nil
        let ownLimit = StudyQuote.rejectedStudyMinutes(ownerText)
        let pendingLimit = priorLimit != nil && goal == nil && !refuses(.study) && !sick && !ownLessons
            && ownLimit == nil && statedVerdict != .declined
        if !onlyMoves, pendingLimit && acceptedFiveHours && priorLimit == 420 {
            goal = 300 + nightMinutes
            explicitStudyTarget = true
        }
        if !onlyMoves, goal == nil, statedVerdict != .declined, !refuses(.study), !sick, !ownLessons,
           ownLimit == nil, priorLimit == nil {
            if let kept = state.morningStudyPrefill(on: day) {
                goal = kept + nightMinutes
            } else if place != nil || back == true {
                let free = place == "ev" || back == true
                let learned = state.learnedStudy(free: free, library: place == "kutuphane")
                let g = learned ?? state.fittedGuess(free ? Self.freeDayStudy : Self.hardDayStudy)
                goal = g + nightMinutes
                if learned != nil { assumptions.append("Ders süresi söylemedin; böyle günlerde gerçekten çalıştığın süreyi, \(TodayText.duration(g)), aldım. Kabul etmeden hedef olmaz, istersen değiştir.") }
                else { assumptions.append("Ders süresi söylemedin; \(TodayText.duration(g)) varsaydım. Kabul etmeden hedef olmaz, istersen değiştir.") }
            }
        }
        if sick {
            wanted.removeAll { $0.area == "yasam" && [.workout, .drums, .shower].contains(kind($0.title)) }
            notes.append("Hastaysan önce dinlen. Spor ve bateri eklemedim. Şiddetli, ani ya da olağan dışı bir belirti varsa planı bırak, sağlık kuruluşuna başvur.")
        }
        let own = state.dayStudy(facts, on: day)
        let studied = nightMinutes + own.all
        if facts.studiedMinutes == nil, !onlyMoves { notes.append("Ders süresi eksik görünüyor. Kalan süreyi kayıtlı çalışmalara göre hesapladım.") }


        patch.studyAsked = goal.map { max($0 - nightMinutes, 0) }

        patch.studyBefore = goal != nil ? nightLoose + own.beside : ownLessons && nightLoose > 0 ? nightLoose : nil
        patch.studyNight = (goal != nil || ownLessons) && facts.runs != nil ? nightLoose : nil
        if onlyMoves, !skipStudy, goal == nil { patch.studyAsked = r.studyAsked; patch.studyBefore = r.studyBefore; patch.studyNight = r.studyNight }


        var out = self
        if skipStudy { out.studyMinutes = 0; out.studyQuote = nil }
        out.fixed = requestedFixed
        out.tasks = wanted
        if let correction {
            let meals = openTasks.filter { $0.module == life && Self.isMeal($0.title) && !Self.isSocialMeal($0.title) }
            if meals.count == 1, let meal = meals.first {
                out.resize.removeAll { Self.isMeal($0.title) }
                if meal.minutes != correction { out.resize.append(.init(title: meal.title, minutes: correction)) }
            } else if meals.count > 1 {
                out.resize.removeAll { Self.isMeal($0.title) }
                question = "Hangi öğüne 90 dakika ayıralım?"
            }
        }
        out.start = nil
        let requestedStart = try Self.explicitStart(ownerText, now: nowMinute) ?? start.map(Self.minute) ?? 0
        let from = max(nowMinute + (transfer ?? 0), requestedStart)


        let placedByHim = Set(r.locks.map(\.taskID))
        let running = Set((try? state.acceptedPlan(for: day))?.items.filter { $0.range.start <= nowMinute && nowMinute < $0.range.end }
            .map(\.taskID.rawValue) ?? [])


        let underway: [CoachPilotState.TimedRecord] = !studyTimerRunning ? [] : ((try? state.acceptedPlan(for: day))?.items ?? []).compactMap { item in
            let id = item.taskID.rawValue
            guard item.range.start <= nowMinute, nowMinute < item.range.end, !placedByHim.contains(id), !doneIDs.contains(id),
                  let t = r.tasks.first(where: { $0.id == id }), t.module == study, t.minutes == item.range.duration else { return nil }
            return .init(taskID: id, start: item.range.start, end: item.range.end)
        }
        if let first = underway.first, let t = r.tasks.first(where: { $0.id == first.taskID }) {
            notes.append("Süren ders yerinde kaldı: \(t.title) \(TodayText.clock(first.start))–\(TodayText.clock(first.end)).")
        }
        let named = Set((resize.map(\.title) + postpone).map(TaskShaping.matchKey))
        let loose = Set(openTasks.filter { t in
            t.module == study && t.routine != true && Self.isPlainStudy(t.title) && !Self.isCoachStudyID(t.id)
                && !placedByHim.contains(t.id) && !running.contains(t.id) && !named.contains(TaskShaping.matchKey(t.title))
        }.map(\.id))
        let offerShorterDay = goal == nil && !sick && !ownLessons && studied < 300
            && StudyQuote.rejectedStudyMinutes(ownerText) == Self.freeDayStudy
        func attempt(_ intent: DayIntent, _ patch: DayPatch) throws -> (draft: DayDraft, placed: Int, short: Int, exact: Bool) {
            let asListed = try attempt(intent, patch, resplit: [])
            guard asListed.short > 0, !loose.isEmpty else { return asListed }
            let cutAgain = try attempt(intent, patch, resplit: loose)
            return cutAgain.short < asListed.short ? cutAgain : asListed
        }
        func attempt(_ intent: DayIntent, _ patch: DayPatch, resplit: Set<UUID>) throws -> (draft: DayDraft, placed: Int, short: Int, exact: Bool) {
            func make(_ pieces: [Int]) throws -> (DayDraft, DailyPlan) {
                let coached = goal.map { CoachedStudy(goal: $0, pieces: pieces, resplit: resplit) }
                var draft = try intent.draft(on: day, in: state, nowMinute: nowMinute, ownerText: ownerText,
                                             studyTimerRunning: studyTimerRunning, calendar: calendar, study: coached,
                                             offerShorterDay: offerShorterDay, released: released, makeID: makeID)
                draft.patch = patch
                draft.startMinute = from
                let leaving = Set(draft.moving + draft.skipping + draft.replacing + Array(draft.resizing.keys) + draft.pins.map(\.taskID))
                draft.pins += underway.filter { !leaving.contains($0.taskID) }
                let plan = try state.previewing(draft, on: day, nowMinute: nowMinute, calendar: calendar).plan


                if addedSport, let done = facts.weekWorkouts,
                   let task = draft.tasks.first(where: { $0.module == life && $0.title == Self.workoutTitle }) {
                    let week = weekTarget > 0 ? "Haftalık spor \(done)/\(weekTarget). " : "Bu hafta spor hedefi yok. "
                    if task.untimed == true {
                        draft.notes.append(week + "Antrenman taslakta, saati açık.")
                    } else if plan.items.contains(where: { $0.taskID.rawValue == task.id }) {
                        let buffer = sport == .write(forced: true) ? " Bu antrenmanı atlarsan esnek gün kalmıyor." : ""
                        draft.notes.append(week + "Antrenman taslağa sığdı." + buffer)
                    } else {
                        draft.notes.append(week + "Antrenman kalan süreye sığmadı.")
                    }
                }
                return (draft, plan)
            }


            func studyIDs(_ draft: DayDraft) -> Set<UUID> {
                var ids = Set(r.tasks.lazy.filter { $0.module == study }.map(\.id))
                ids.formUnion(draft.tasks.lazy.filter { $0.module == study }.map(\.id))
                ids.subtract(openNight)
                return ids
            }
            let (bare, skeleton) = try make([])
            guard let goal else { return (bare, 0, 0, true) }
            let bareStudy = studyIDs(bare)
            let lessons = skeleton.items.filter { bareStudy.contains($0.taskID.rawValue) }
            let kept = lessons.reduce(0) { $0 + $1.range.duration }
            let missing = max(goal - studied - kept, 0)
            guard missing > 0 else { return (bare, kept, 0, true) }
            let free = Self.freeStudyTime(skeleton, from: from, woke: patch.woke, until: bare.until, state: state, tasks: r.tasks + bare.tasks)
            let cut = StudyFit.pieces(missing, beside: lessons.filter { $0.origin == .scheduled }.map(\.range.duration),
                                         rooms: free.map { $0.end - $0.start }, gap: CoachPilotState.planBreakMinutes)
            var pieces = cut.pieces, exact = cut.exact
            while true {
                let (draft, plan) = try make(pieces)


                let candidateStudy = studyIDs(draft)
                let placed = plan.items.lazy.filter { candidateStudy.contains($0.taskID.rawValue) }.reduce(0) { $0 + $1.range.duration }
                if placed == kept + pieces.reduce(0, +) || pieces.isEmpty { return (draft, placed, goal - studied - placed, exact) }
                pieces.removeLast()
                exact = false
            }
        }
        var best = try attempt(out, patch)

        if best.short > 0, addedDrums, !requestedDrums, explicitStudyTarget {
            var next = out
            next.tasks.removeAll { $0.area == "yasam" && kind($0.title) == .drums }
            let tried = try attempt(next, patch)
            if tried.short < best.short {
                out = next
                best = tried
                notes.append("Ders sığsın diye otomatik eklediğim bateri çalışmasını çıkardım.")
            }
        }
        if best.short > 0, addedSport, !requestedWorkout, explicitStudyTarget, case .write(forced: false) = sport {
            var next = out
            next.tasks.removeAll { $0.area == "yasam" && (kind($0.title) == .workout || (addedShower && kind($0.title) == .shower)) }
            let tried = try attempt(next, patch)
            if tried.short < best.short {
                out = next; best = tried
                notes.append("Derse yer açmak için antrenmanı eklemedim. Haftanın kalan uygun günleri yetiyor.")
            }
        }


        if best.short > 0, let until = best.draft.until ?? r.until, until > MinuteRange.maxEnd {
            let extra = min(best.short, until - MinuteRange.maxEnd)
            if extra >= TaskShaping.shortestBlockMinutes {
                let ids = WorkCode.partIDs(TaskShaping.blocks(for: extra).count, origin: Self.coachStudyID(makeID()))
                var longer = best.draft
                for (id, m) in zip(ids, TaskShaping.blocks(for: extra)) {
                    longer.tasks.append(.init(id: id, title: Self.studyTitle, minutes: m, priority: 9, tier: .normal, module: .study,
                                              createdAt: min(max(nowMinute, 0), MinuteRange.maxEnd)))
                }
                longer = try state.stretched(longer, on: day, nowMinute: nowMinute, calendar: calendar, nextCalendar: nextCalendar)
                let placed = longer.nextPins.filter { ids.contains($0.taskID) }
                longer.tasks.removeAll { t in ids.contains(t.id) && !placed.contains { $0.taskID == t.id } }
                best.draft = longer
                best.short -= placed.reduce(0) { $0 + $1.end - $1.start }
            }
        }


        var early: Int?
        if let goal {
            let total = studied + best.placed
            if best.short > 0 {
                let targetDay = planningAhead ? "o güne" : "bugüne"
                let following = planningAhead ? "ertesi güne" : "yarına"
                notes.append("\(TodayText.duration(goal)) \(targetDay) sığmıyor: \(studied > 0 ? "yapılanla birlikte " : "")\(TodayText.duration(total)) olur. Kalan \(TodayText.duration(best.short)) \(following) aday; borç olarak eklenmez.")
                if !best.exact { notes.append("Gün çok parçalı; bütün yerleşimleri deneyemedim, biraz daha ders sığabilir.") }
            }
            if travelConflict == nil, let outing = patch.outing, outing.isUncertain {
                var soon = patch
                soon.outing?.latest = outing.earliest
                early = try attempt(out, soon).placed
                if patch.form.showsTimes {
                    notes.append("Plan \(TodayText.clock(outing.latest)) dönüşe göre: ek \(TodayText.duration(best.placed)), toplam \(TodayText.duration(total)). \(TodayText.clock(outing.earliest)) dönersen ek \(TodayText.duration(early ?? 0)), toplam \(TodayText.duration(studied + (early ?? 0))). Dönünce yaz, gerçek saate göre kurarım.")
                }
            }
        }
        var draft = best.draft
        if !onlyMoves, pendingLimit, goal == nil, draft.blockingConflict == nil {
            draft.blockingConflict = priorLimit == 420 && studied < 300
                ? "Bugünkü net ders hedefini 5 saate indirelim mi?" : "Bugünkü ders hedefin ne kadar olsun?"
        }
        if let travelConflict { draft.blockingConflict = travelConflict }
        if !sick { draft.awayToday = awayToday }
        if !sick, !sportSpecified, !workoutDone, !refuses(.workout),
           let done = facts.weekWorkouts, done < facts.weekTarget {
            draft.unavailableWorkoutDays = unavailableLater
            draft.availableWeekDays = state.workoutDayTarget(7, weekOf: day)
        }
        let leavingIDs = Set(draft.moving + draft.skipping + draft.replacing + draft.dropping)


        let remaining = r.tasks.filter { !doneIDs.contains($0.id) && !leavingIDs.contains($0.id) }
        func remains(_ k: TimedKind) -> Bool {
            existingFixed.contains {
                $0.end > nowMinute && state.fixedMark($0.id, on: day) == nil && kind($0.title) == k
            } || remaining.contains { $0.module == life && kind($0.title) == k }
        }
        var conflicts = [String]()
        if (sick || refuses(.workout)) && remains(.workout) { conflicts.append("spor") }
        if (sick || refuses(.drums)) && remains(.drums) { conflicts.append("bateri") }
        if skipStudy || (restDay && !askStudyDuration) {
            let openLesson = remaining.contains {
                ($0.module == study || tusBlock($0.title)) && !openNight.contains($0.id)
            }
            let fixedLesson = existingFixed.contains {
                $0.end > nowMinute && state.fixedMark($0.id, on: day) == nil && tusBlock($0.title)
            }
            if openLesson || fixedLesson { conflicts.append("ders") }
        }
        if !conflicts.isEmpty {
            let issue = "Önceki planda " + conflicts.joined(separator: " ve ") + " hâlâ var. Bu kayıtlar kalsın mı? Kaldırmak istiyorsan ilgili günün kaydını düzenleyip yeniden plan iste."
            question = issue
            draft.blockingConflict = issue
        }
        if askStudyDuration, draft.blockingConflict == nil {
            draft.blockingConflict = "Bugün TUS için kaç dakika ayırmak istersin?"
        }
        if !released.isEmpty {


            draft.whole = true
            draft.writtenAt = nowMinute
            draft.released = released
            draft.originalDay = .init(asIs)
        }
        draft.notes = notes + draft.notes
        draft.assumptions = assumptions + draft.assumptions
        return CoachedDay(draft: draft, goal: goal, studied: studied, placed: best.placed, unplaced: best.short,
                          earlyPlaced: early, question: draft.blockingConflict ?? question)
    }

    static let walkWords = ["yuruyus", "yuru", "kardiyo", "kosu", "cardio"]
    static func isWalk(_ title: String) -> Bool {
        TaskShaping.words(title).contains { w in walkWords.contains(where: w.hasPrefix) }
    }
    private static func wantsStudyWhileSick(_ text: String?) -> Bool {
        guard let text, !text.contains(where: { "?“”\"".contains($0) }) else { return false }
        let words = TaskShaping.words(text)
        guard !words.contains("yarin") else { return false }
        let statement = words.joined(separator: " ")
        return statement.range(of: #"\b(?:tus(?: u| a|u|a)?|ders(?:i)?) (?:birakmayacagim|calisacagim|calismak istiyorum|calismaya devam edecegim|devam edecegim)$"#,
                               options: .regularExpression) != nil
    }

    static func explicitStart(_ text: String?, now: Int) -> Int? {
        guard let text, !text.contains(where: { "?“”\"".contains($0) }) else { return nil }
        var words = TaskShaping.words(text)
        if words.dropLast().suffix(2).elementsEqual(["on", "birde"]) {
            words.replaceSubrange((words.count - 3)..<(words.count - 1), with: ["onbirde"])
        }
        guard words.count >= 2, let last = words.last, ["baslayacagim", "basliyorum", "baslayalim"].contains(last),
              words.dropLast(2).allSatisfy({ ["yok", "kral", "hayir", "bugun", "saat", "ogleden", "sonra", "kararim", "kesin"].contains($0) })
        else { return nil }
        let forms = ["birde", "ikide", "ucte", "dortte", "beste", "altida", "yedide", "sekizde", "dokuzda", "onda", "onbirde"]
        guard let index = forms.firstIndex(of: words[words.count - 2]) else { return nil }
        let morning = (index + 1) * 60
        if morning == 11 * 60, morning >= now, !words.contains("ogleden") { return morning }
        guard morning < now || words.contains("ogleden") else { return nil }
        let pm = morning + 720
        return pm >= now ? pm : nil
    }

    private static func isSocialMeal(_ title: String) -> Bool {
        TaskShaping.words(title).contains { ["ile", "arkadaslarla", "disarida"].contains($0) }
    }

    static func mealCorrection(_ message: String?) -> Int? {
        guard let message, !message.contains(where: { "?“”\"".contains($0) }) else { return nil }
        let words = TaskShaping.words(message)
        let units = ["bir bucuk saat", "1 bucuk saat", "90 dakika", "90 dk"]
        let clause = words.joined(separator: " ")
        guard ["yemek", "yemege", "aksam yemegi", "ogle yemegi"].contains(where: { name in
            units.contains { clause == "\(name) \($0) demistim" || clause == "\(name) \($0) olsun" }
        }) else { return nil }
        return 90
    }

    public static func plansMealOut(_ message: String?) -> Bool {
        guard let message, !message.contains(where: { "?“”\"".contains($0) }) else { return false }
        let line = " " + TaskShaping.words(message).joined(separator: " ") + " "
        guard !["dun", "iptal", "vazgectim", "belki", "demedim", "degil"].contains(where: { line.contains(" " + $0 + " ") }) else { return false }
        return ["yemege cikacagim", "yemege gidecegim", "disarida yiyecegim", "disarida yemek yiyecegim",
                "arkadaslarla yemek yiyecegim", "ile yemek yiyecegim", "arkadaslarla yemek yiyecegiz",
                "disarida yiyecegiz", "disarida yemek yiyecegiz"].contains { line.contains(" " + $0 + " ") }
    }



    public static func isMeal(_ title: String) -> Bool {
        let w = TaskShaping.words(title)
        return w == ["yemek"] || (w.last == "yemek" && (w.contains("ile") || w.contains("arkadaslarla") || w.contains("disarida")))
            || zip(w, w.dropFirst()).contains { ["ogle", "aksam", "ana"].contains($0) && ($1.hasPrefix("yemeg") || $1.hasPrefix("ogun")) }
            || (w.contains("okulda") && w.contains { $0.hasPrefix("yemek") || $0.hasPrefix("yemeg") })
    }


    static func isPlainStudy(_ title: String) -> Bool {
        let w = TaskShaping.words(title)
        return !w.isEmpty && w.allSatisfy { ["tus", "ders", "calisma", "calismasi"].contains($0) }
    }



    private static func freeStudyTime(_ plan: DailyPlan, from: Int, woke: Int?, until: Int?, state: CoachPilotState,
                                      tasks: [CoachPilotState.TaskRecord]) -> [(start: Int, end: Int)] {
        let wake = state.settings.timeRules?.enabled == true ? state.settings.timeRules?.wakeBufferMinutes ?? 0 : 0
        let first = OrderedPlacement.roundedUp(max(from, state.settings.windowStart + wake, woke.map { $0 + (state.settings.timeRules?.wakeBufferMinutes ?? 30) } ?? 0))
        let night = min(until ?? 0, MinuteRange.maxEnd)

        let last = from >= 24 * 60 ? MinuteRange.maxEnd
            : min(max(state.windowEnd(on: plan.day), night), max(state.studyEnd(on: plan.day), night))
        let byID = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func taken(_ id: RecordID, _ range: MinuteRange) -> OrderedPlacement.Taken {
            let t = byID[id.rawValue], module = t.flatMap { try? Codes.module($0.module) }
            return .init(range: range, study: module == .study, kind: t.flatMap { t in module.flatMap { TaskShaping.timedKind(forTitle: t.title, module: $0) } })
        }
        let busy = plan.blocks.map { b in
            b.kind == .completed ? taken(b.id, b.range) : .init(range: b.range, fixed: true, away: b.id.rawValue == DayOuting.blockID)
        } + plan.items.map { ($0, taken($0.taskID, $0.range)) }.filter { !($0.1.study && $0.0.origin == .scheduled) }.map(\.1)
        return OrderedPlacement.studyStretches(busy, first: first, last: last, gap: CoachPilotState.planBreakMinutes)
    }
}




public struct StudyRun: Equatable, Sendable {
    public var session: UUID?


    public var minutes: Int



    public var ranges: [Range<Int>]
    public var night: [Range<Int>]

    public var book: [String]
    public var topic: String?

    public var bookTopics: [String]

    public init(session: UUID? = nil, minutes: Int, ranges: [Range<Int>], night: [Range<Int>] = [], book: [String] = [], topic: String? = nil,
                bookTopics: [String] = []) {
        self.session = session; self.minutes = minutes; self.ranges = ranges; self.night = night; self.book = book; self.topic = topic
        self.bookTopics = bookTopics
    }


    var nightMinutes: Int { night.isEmpty ? 0 : ranges == night ? minutes : min(minutes, night.reduce(0) { $0 + $1.count }) }
}


struct NightShare: Equatable {

    var covered: [UUID: Int] = [:]

    var used: [Int] = []


    var beside = 0
}


public struct DayStudyParts: Codable, Equatable, Sendable {
    public var asked: Int?
    public var before: Int?
    public var night: Int?

    init(_ r: CoachPilotState.DayRecord) { asked = r.studyAsked; before = r.studyBefore; night = r.studyNight }
    init(asked: Int?, before: Int?, night: Int?) { self.asked = asked; self.before = before; self.night = night }

    func put(in r: inout CoachPilotState.DayRecord) { r.studyAsked = asked; r.studyBefore = before; r.studyNight = night }
}

extension CoachPilotState {
    private enum Tie { case same, other, unknown }






    private func tie(_ task: TaskRecord, _ run: StudyRun, on day: LocalDay) -> Tie {
        let from = run.session.flatMap { studyLinks(on: day)[$0.uuidString] }


        if let id = run.session, StudyTick.isRecordID(id) { return from == task.id ? .same : .other }
        if let from, LessonChain.key(from) == LessonChain.key(task.id), Self.inBook(task.title, run) { return .same }
        let named = LessonChain.links(task.title, book: run.book, topic: run.topic)
        if !named, Self.namesSubject(task.title), (run.book + [run.topic].compactMap { $0 }).contains(where: Self.namesSubject) { return .other }
        if let from {
            return LessonChain.key(from) == LessonChain.key(task.id) ? .same : .other
        }
        return named ? .same : .unknown
    }




    private static func inBook(_ title: String, _ run: StudyRun) -> Bool {
        func strong(_ t: String) -> Set<String> { Set(TaskShaping.words(t)).subtracting(LessonChain.genericWords).subtracting(["giris", "genel"]) }
        if let topic = run.topic { return !strong(topic).isEmpty && LessonChain.links(title, to: [topic]) }
        let own = strong(title)
        return !own.isEmpty && run.bookTopics.contains { strong($0) == own }
    }

    private static func namesSubject(_ t: String) -> Bool { TaskShaping.words(t).contains { !LessonChain.genericWords.contains($0) } }








    func serves(_ task: TaskRecord, _ run: StudyRun, on day: LocalDay, at: Int?, line: (TaskRecord) -> Int) -> Bool {
        let r = record(for: day)
        if let id = run.session, StudyTick.isRecordID(id) { return isOf(task, run, on: day) }
        if LessonChain.links(task.title, book: run.book, topic: run.topic) || !Self.namesSubject(task.title) { return true }
        guard let from = run.session.flatMap({ r.timerLinks?[$0.uuidString] }) else {
            return !r.tasks.contains { o in
                o.id != task.id && Self.activityKind(of: o) == .study && LessonChain.links(o.title, book: run.book, topic: run.topic)
                    && (at.map { $0 >= line(o) } ?? true)
            }
        }
        if LessonChain.key(from) == LessonChain.key(task.id) { return isOf(task, run, on: day) }

        guard let row = r.tasks.first(where: { $0.id == from }) ?? r.accepted.reversed().lazy.compactMap({ $0.input.tasks.first { $0.id == from } }).first
        else { return false }
        return isOf(row, run, on: day) && LessonChain.links(task.title, book: [row.title], topic: nil)
    }




    func giveLinked(_ lessons: [TaskRecord], _ runs: [StudyRun], on day: LocalDay, _ give: (TaskRecord, Int) -> Void) {
        let links = studyLinks(on: day)
        guard !links.isEmpty else { return }
        for piece in [false, true] {
            for t in lessons {
                for (i, run) in runs.enumerated() {
                    guard let from = run.session.flatMap({ links[$0.uuidString] }), (from != t.id) == piece,
                          LessonChain.key(from) == LessonChain.key(t.id), isOf(t, run, on: day) else { continue }
                    give(t, i)
                }
            }
        }
    }

    private static func common(_ ranges: [Range<Int>], _ l: TimedRecord) -> Int {
        ranges.reduce(0) { $0 + max(min($1.upperBound, l.end) - max($1.lowerBound, l.start), 0) }
    }












    func nightShare(_ facts: CoachDayFacts, on day: LocalDay) -> NightShare {
        let runs = facts.runs ?? [], locks = record(for: day).locks
        let done = Set(record(for: day).completed.map(\.taskID))
        let lessons = carriedStudy(on: day), links = studyLinks(on: day)
        var share = NightShare()


        let kept = heldMinutes(on: day, plannedOnly: true)
        let free = runs.map { run in max(run.minutes - (run.session.flatMap { kept[$0.uuidString] } ?? 0), 0) }
        var left = free
        for t in lessons { share.covered[t.id] = 0 }
        giveLinked(lessons, runs, on: day) { t, i in
            let part = min(left[i], t.minutes - share.covered[t.id]!)
            share.covered[t.id]! += part
            left[i] -= part
        }
        for t in lessons {
            guard let lock = locks.first(where: { $0.taskID == t.id }) else { continue }
            for (i, run) in runs.enumerated() {
                let ranges: [Range<Int>]
                switch tie(t, run, on: day) {
                case .same: ranges = run.ranges
                case .unknown: ranges = run.night
                case .other: continue
                }
                let part = min(Self.common(ranges, lock), left[i], t.minutes - share.covered[t.id]!)
                share.covered[t.id]! += part
                left[i] -= part
            }
        }
        let hisTicks = Set(record(for: day).completed.filter { $0.auto == nil }.map(\.taskID)), night = Set(lessons.map(\.id))
        let days = record(for: day).tasks.filter { $0.module == Codes.module(.study) && !night.contains($0.id) }
        for t in lessons {
            let need = t.minutes - share.covered[t.id]!
            let his = hisTicks.contains(t.id)

            let own = runs.indices.filter { i in
                guard left[i] > 0, runs[i].session.flatMap({ links[$0.uuidString] }) == nil else { return false }
                let tie = tie(t, runs[i], on: day)
                return tie == .same || (his && tie == .unknown && runs[i].ranges.isEmpty)
            }

            var free = left
            for d in days {

                var need = d.minutes - runs.filter { run in run.session.flatMap { links[$0.uuidString] } == d.id }.reduce(0) { $0 + $1.minutes }



                let from = min(max(d.createdAt ?? 0, 0), locks.first { $0.taskID == d.id }?.start ?? Int.max)
                for i in own where need > 0 && tie(d, runs[i], on: day) == .same {
                    guard runs[i].ranges.last.map({ $0.upperBound >= from }) ?? !done.contains(t.id) else { continue }
                    let part = min(need, free[i])
                    free[i] -= part
                    need -= part
                }
            }
            guard need > 0, his || own.reduce(0, { $0 + free[$1] }) >= need else { continue }
            for i in own {
                let part = min(free[i], t.minutes - share.covered[t.id]!)
                share.covered[t.id]! += part
                left[i] -= part
            }
        }

        for (i, run) in runs.enumerated() {


            if let id = run.session, StudyTick.isRecordID(id), let of = links[id.uuidString], night.contains(of) {
                share.used.append(free[i])
                if !done.contains(of) { share.beside += left[i] }
                continue
            }
            let taken = free[i] - left[i]
            let loose = min(max(run.nightMinutes - taken, 0), left[i])
            share.used.append(taken + loose)
            share.beside += loose
        }
        share.beside += lessons.filter { !done.contains($0.id) }.reduce(0) { $0 + share.covered[$1.id]! }
        return share
    }



    private func heldMinutes(on day: LocalDay, plannedOnly: Bool = false) -> [String: Int] {
        let r = record(for: day)
        let planned = Set(r.accepted.last?.input.completed.map(\.taskID) ?? [])
        var out: [String: Int] = [:]
        for tick in r.completed where tick.auto == ActivityKind.study.rawValue && (!plannedOnly || planned.contains(tick.taskID)) {
            for (id, m) in r.tickedBy?[tick.taskID.uuidString] ?? [:] { out[id] = min((out[id] ?? 0) + m, MinuteRange.maxEnd) }
        }
        return out
    }


    func isOf(_ task: TaskRecord, _ run: StudyRun, on day: LocalDay) -> Bool { tie(task, run, on: day) == .same }



    public func nightStudy(_ facts: CoachDayFacts, on day: LocalDay) -> Int { nightShare(facts, on: day).beside }





    func dayStudy(_ facts: CoachDayFacts, on day: LocalDay) -> (all: Int, beside: Int) {
        let r = record(for: day), done = Set(r.completed.map(\.taskID)), night = Set(carriedStudy(on: day).map(\.id))
        let ticked = r.tasks.filter { $0.module == Codes.module(.study) && done.contains($0.id) && !night.contains($0.id) }
            .reduce(0) { $0 + doneStudyMinutes($1, on: day, runs: facts.runs ?? []) }
        let used = nightShare(facts, on: day).used
        let recorded = max((facts.studiedMinutes ?? 0) - used.reduce(0, +), 0)
        let runs = facts.runs ?? []
        var left = zip(runs, used).map { $0.minutes - $1 }, open = 0, got: [UUID: Int] = [:]

        let held = heldMinutes(on: day)
        for i in runs.indices { if let id = runs[i].session, let m = held[id.uuidString] { left[i] = max(left[i] - m, 0) } }
        giveLinked(r.tasks.filter { $0.module == Codes.module(.study) && !night.contains($0.id) }, runs, on: day) { t, i in
            let part = min(left[i], t.minutes - (got[t.id] ?? 0))
            got[t.id, default: 0] += part
            left[i] -= part
            if !done.contains(t.id) { open += part }
        }
        let all = max(recorded, ticked + min(open, recorded))
        return (all, all - ticked)
    }







    public func nightTicks(_ facts: CoachDayFacts, on day: LocalDay, nowMinute: Int) -> ActivityChange {
        guard facts.runs != nil else { return .init(complete: [], reopen: []) }
        let r = record(for: day), share = nightShare(facts, on: day)
        var complete: [TimedRecord] = [], reopen: [UUID] = []
        for t in carriedStudy(on: day) where Self.activityKind(of: t) == .study {
            let covered = share.covered[t.id] ?? 0
            if let tick = r.completed.first(where: { $0.taskID == t.id }) {
                if tick.auto == ActivityKind.study.rawValue, covered < t.minutes { reopen.append(t.id) }
            } else if t.minutes > 0, covered >= t.minutes, !(r.ownerUnticked ?? []).contains(t.id) {
                let now = min(max(nowMinute, 1), MinuteRange.maxEnd)
                let lock = r.locks.first { $0.taskID == t.id }.flatMap { $0.end <= now ? $0 : nil }
                complete.append(TimedRecord(taskID: t.id, start: lock?.start ?? max(0, now - t.minutes), end: lock?.end ?? now,
                                            auto: ActivityKind.study.rawValue))
            }
        }
        return .init(complete: complete, reopen: reopen)
    }

    public mutating func applyNightTicks(_ facts: CoachDayFacts, on day: LocalDay, nowMinute: Int, operationID: OperationID) -> Bool {
        let ticks = nightTicks(facts, on: day, nowMinute: nowMinute)
        guard !ticks.isEmpty else { return false }
        return change(day, operationID) { r in
            r.completed.removeAll { ticks.reopen.contains($0.taskID) }
            r.completed.append(contentsOf: ticks.complete)
        }
    }


    public mutating func linkTimer(_ session: UUID, to task: UUID, on day: LocalDay, operationID: OperationID) -> Bool {
        guard record(for: day).tasks.contains(where: { $0.id == task && $0.module == Codes.module(.study) }), record(for: day).timerLinks?[session.uuidString] == nil else { return false }
        return change(day, operationID) { $0.timerLinks = ($0.timerLinks ?? [:]).merging([session.uuidString: task]) { a, _ in a } }
    }






    public func claudeStudyParts(_ draft: DayDraft, facts: CoachDayFacts, on day: LocalDay) -> DayStudyParts? {
        guard facts.runs != nil else { return nil }
        let r = record(for: day), study = Codes.module(.study)
        let night = nightStudy(facts, on: day)
        let adds = draft.tasks.contains { $0.module == study }
        guard draft.replacesEarlierPlan else {
            guard adds, r.studyNight == nil else { return nil }
            return .init(asked: r.studyAsked, before: max(r.studyBefore ?? 0, night), night: night)
        }
        let leaving = Set(draft.replacing + draft.moving + draft.skipping)
        guard adds || r.tasks.contains(where: { $0.module == study && !leaving.contains($0.id) }) else {
            return .init(asked: nil, before: nil, night: nil)
        }
        var before = max((r.studyBefore ?? 0) - (r.studyNight ?? 0), 0)
        if facts.studiedMinutes != nil { before = min(before, dayStudy(facts, on: day).beside) }
        return .init(asked: nil, before: before + night, night: night)
    }





    @discardableResult
    public mutating func refreshNight(_ facts: CoachDayFacts, on day: LocalDay, operationID: OperationID) -> Bool {
        guard facts.runs != nil, let known = record(for: day).studyNight else { return false }
        let now = nightStudy(facts, on: day)
        guard now != known else { return false }
        return change(day, operationID) { r in
            r.studyBefore = min(max((r.studyBefore ?? 0) + now - known, 0), 1440)
            r.studyNight = now
        }
    }
}
