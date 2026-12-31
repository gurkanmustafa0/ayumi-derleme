import Foundation
import SharedKernel






public struct DayIntent: Codable, Equatable, Sendable {
    public struct Fixed: Codable, Equatable, Sendable {
        public var title: String

        public var start: String
        public var end: String
        public init(title: String, start: String, end: String) {
            self.title = title; self.start = start; self.end = end
        }
    }

    public struct Task: Codable, Equatable, Sendable {
        public var title: String
        public var minutes: Int

        public var area: String

        public var must: Bool


        public var start: String?
        public init(title: String, minutes: Int, area: String, must: Bool = false, start: String? = nil) {
            self.title = title; self.minutes = minutes; self.area = area; self.must = must; self.start = start
        }
    }

    public struct Resize: Codable, Equatable, Sendable {
        public var title: String
        public var minutes: Int
        public init(title: String, minutes: Int) { self.title = title; self.minutes = minutes }
    }


    public var start: String?

    public var studyMinutes: Int?



    public var studyQuote: String?

    public var energy: String?
    public var fixed: [Fixed]
    public var tasks: [Task]


    public var postpone: [String]

    public var resize: [Resize]

    public var place: String?

    public var leave: String?

    public var returnFrom: String?
    public var returnBy: String?

    public var back: Bool?

    public var breakFrom: String?
    public var breakTo: String?
    public var travel: Int?

    public var woke: String?

    public var form: String?

    public var workout: String?
    public var drums: String?

    public var transfer: Int?

    public var tomorrow: Bool?


    public var forDate: String?


    public var whole: Bool?




    var declinedStudyDay: LocalDay?
    var declinedStudyMinutes: Int?
    var acceptedFiveHours = false
    var approvedActivityDay: LocalDay?
    var approvedActivities: [DayRefusal] = []

    var spokenRefusals: [DayRefusal] = []
    private enum CodingKeys: String, CodingKey {
        case start, studyMinutes, studyQuote, energy, fixed, tasks, postpone, resize
        case place, leave, returnFrom, returnBy, back, breakFrom, breakTo, travel
        case woke, form, workout, drums, transfer, tomorrow, forDate, whole
    }




    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ k: CodingKeys) throws -> String? { try c.decodeIfPresent(String.self, forKey: k) }
        func flag(_ k: CodingKeys) throws -> Bool? { try c.decodeIfPresent(Bool.self, forKey: k) }
        func number(_ k: CodingKeys) throws -> Int? { try c.decodeIfPresent(Int.self, forKey: k) }
        start = try text(.start); studyMinutes = try number(.studyMinutes); studyQuote = try text(.studyQuote); energy = try text(.energy)
        fixed = try c.decode([Fixed].self, forKey: .fixed)
        tasks = try c.decode([Task].self, forKey: .tasks)
        postpone = try c.decode([String].self, forKey: .postpone)

        resize = c.contains(.resize) ? try c.decode([Resize].self, forKey: .resize) : []
        place = try text(.place); leave = try text(.leave); returnFrom = try text(.returnFrom); returnBy = try text(.returnBy)
        back = try flag(.back); breakFrom = try text(.breakFrom); breakTo = try text(.breakTo); travel = try number(.travel)
        woke = try text(.woke); form = try text(.form); workout = try text(.workout); drums = try text(.drums)
        transfer = try number(.transfer); tomorrow = try flag(.tomorrow); forDate = try text(.forDate); whole = try flag(.whole)
    }



    static func clocks(in text: String) -> Set<Int> {
        var hours: Set<Int> = []
        guard let clock = try? NSRegularExpression(pattern: #"(?<![0-9:.])(?:([0-9]{1,2})[:.]([0-9]{2})|saat ([0-9]{1,2})|([0-9]{1,2})(?=['’ ]?(?:da|de|ta|te)\b))(?![0-9])"#) else { return [] }
        let line = text as NSString
        for m in clock.matches(in: text, range: NSRange(location: 0, length: line.length)) {
            let at = [1, 3, 4].first { m.range(at: $0).location != NSNotFound } ?? 1
            let h = Int(line.substring(with: m.range(at: at))) ?? 99
            let minutes = m.range(at: 2).location == NSNotFound ? 0 : Int(line.substring(with: m.range(at: 2))) ?? 99
            if h < 24, minutes < 60 { hours.insert(h * 60 + minutes) }
        }
        return hours
    }






    static func confirmsWoke(_ at: Int, ownerText: String?, nowMinute: Int, ahead: Bool) -> Bool {
        guard !ahead, at <= nowMinute else { return false }



        let text = TaskShaping.fold(spoken(ownerText) ?? "")
            .replacingOccurrences(of: #"([0-9])[.]([0-9])"#, with: "$1:$2", options: .regularExpression)
        func tokens(_ c: String) -> [String] {
            c.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == ":") }).map(String.init)
        }
        func wakes(_ w: [String]) -> Bool { w.contains { $0.hasPrefix("kalk") || $0.hasPrefix("uyan") } }
        let did: Set<String> = ["kalktim", "uyandim", "kalkmistim", "uyanmistim", "kalkabildim", "uyanabildim"]
        let plain: Set<String> = ["bugun", "sabah", "sabahleyin", "saat", "ben", "aslinda", "da", "de", "ta", "te"]
        let justNow: Set<String> = ["yeni", "simdi", "demin", "az", "once"]
        let all = tokens(text)

        guard !all.contains(where: { ["hayir", "yok", "yanlis", "pardon", "degil", "duzelt", "sakin"].contains($0) }) else { return false }
        let sentences = text.components(separatedBy: CharacterSet(charactersIn: ".;!?\n"))
        let clauses = sentences.flatMap { $0.components(separatedBy: ",") }.map(tokens)
        guard !text.contains("?"), clauses.filter(wakes).count == 1 else { return false }
        for s in sentences {

            let parts = s.components(separatedBy: ",")
            guard let i = parts.firstIndex(where: { tokens($0).contains(where: did.contains) }) else { continue }
            let first = tokens(parts[i])
            guard parts[..<i].allSatisfy({ tokens($0).allSatisfy(["gunaydin", "selam", "merhaba"].contains) }) else { return false }
            let hours = first.filter { $0.range(of: #"^[0-9]{1,2}(:[0-9]{2})?$"#, options: .regularExpression) != nil }
            let known = first.allSatisfy { did.contains($0) || plain.contains($0) || justNow.contains($0) || hours.contains($0) }

            let now = zip(first, first.dropFirst()).contains { justNow.contains($0) && did.contains($1) }
            guard known || (now && hours.isEmpty) else { return false }

            let rest = tokens(s)
            let off = ["dun", "yarin", "gecen", "evvel", "dedi", "demis", "diyor", "soyled", "soyluyor", "galiba", "sanirim", "hatirlam", "bilmiyorum", "acaba"]
            guard !rest.contains(where: { x in off.contains { x == $0 || ($0.count > 3 && x.hasPrefix($0)) } }) else { return false }
            let said = clocks(in: parts[i])
            if hours.count == 1, said.count == 1, said.contains(at % (24 * 60)) { return true }
            if hours.isEmpty, now, nowMinute - at <= 30 { return true }
        }
        return false
    }





    public static func openEndQuestion(_ day: Data?, today: LocalDay?) -> String? {
        guard let day, let today, var o = (try? JSONSerialization.jsonObject(with: day)) as? [String: Any],
              var fixed = o["fixed"] as? [[String: Any]] else { return nil }
        var open = 0
        for i in fixed.indices {
            guard let start = fixed[i]["start"] as? String, let end = fixed[i]["end"] as? String,
                  end.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            guard let at = try? minute(start) else { return nil }
            fixed[i]["end"] = String(format: "%02d:%02d", ((at + 1) / 60) % 24, (at + 1) % 60)
            open += 1
        }
        o["fixed"] = fixed
        guard open == 1, let data = try? JSONSerialization.data(withJSONObject: o),
              let whole = try? JSONDecoder().decode(DayIntent.self, from: data), (try? whole.validate()) != nil,
              whole.whole == true, whole.tomorrow != true, whole.forDate == nil || whole.forDate == today.description else { return nil }
        return "Koç'un yazdığı planda bitişi belli olmayan bir randevu var; planı kaydetmedim, hiçbir şey değişmedi. O iş kaçta biter, eve kaçta dönersin? Yazınca gün ona göre kurulur."
    }




    public func matchesCommandDay(_ target: LocalDay) -> Bool {
        forDate == nil || forDate == target.description
    }



    public func unresolvedDateWarning(today: LocalDay) -> String {
        if let forDate, let parsed = try? CoachPilotState.day(fromKey: forDate), parsed < today,
           let warning = CoachPilotState.planDateWarning(for: parsed, today: today) {
            return warning
        }
        return "Planın günü okunamadı. Hangi gün için olduğunu yazar mısın?"
    }


    public func laterDay(saidOn today: LocalDay) throws -> LocalDay? {
        if let forDate {
            guard let day = try? CoachPilotState.day(fromKey: forDate), day >= today else { throw Problem.time(forDate) }
            return day == today ? nil : day
        }
        return tomorrow == true ? CoachPilotState.nextDay(after: today) : nil
    }

    public init(start: String? = nil, studyMinutes: Int? = nil, studyQuote: String? = nil, energy: String? = nil,
                fixed: [Fixed] = [], tasks: [Task] = [], postpone: [String] = [], resize: [Resize] = []) {
        self.start = start; self.studyMinutes = studyMinutes; self.studyQuote = studyQuote; self.energy = energy
        self.fixed = fixed; self.tasks = tasks; self.postpone = postpone; self.resize = resize
    }

    public enum Problem: Error, Equatable, Sendable {
        case time(String), title, minutes, energy, area, tooMany, fixedOrder(String)
    }





    public static let floorStudyMinutes = 180

    public static let studyTitle = "TUS çalışma"





    static let coachStudyMark: [UInt8] = [0xC0, 0xAC, 0x57, 0xD1]

    public static func coachStudyID(_ id: UUID) -> UUID {
        var u = id.uuid
        (u.0, u.1, u.2, u.3) = (coachStudyMark[0], coachStudyMark[1], coachStudyMark[2], coachStudyMark[3])
        return UUID(uuid: u)
    }

    public static func isCoachStudyID(_ id: UUID) -> Bool {
        let u = id.uuid
        return [u.0, u.1, u.2, u.3] == coachStudyMark
    }

    static func isCoachStudyBlock(_ t: CoachPilotState.TaskRecord) -> Bool {
        t.module == Codes.module(.study) && t.title == studyTitle && t.routine != true && isCoachStudyID(t.id)
    }








    static let planTaskMark: [UInt8] = [0xC0, 0xAC, 0xDA, 0x7E]

    public static func planTaskID(_ id: UUID) -> UUID {
        var u = id.uuid
        (u.0, u.1, u.2, u.3) = (planTaskMark[0], planTaskMark[1], planTaskMark[2], planTaskMark[3])
        return UUID(uuid: u)
    }

    public static func isPlanTaskID(_ id: UUID) -> Bool {
        let u = id.uuid
        return [u.0, u.1, u.2, u.3] == planTaskMark
    }







    static let aheadTaskMark: [UInt8] = [0xC0, 0xAC, 0xA4, 0xEA]

    public static func aheadTaskID(_ id: UUID) -> UUID {
        var u = id.uuid
        (u.0, u.1, u.2, u.3) = (aheadTaskMark[0], aheadTaskMark[1], aheadTaskMark[2], aheadTaskMark[3])
        return UUID(uuid: u)
    }

    public static func isAheadTaskID(_ id: UUID) -> Bool {
        let u = id.uuid
        return [u.0, u.1, u.2, u.3] == aheadTaskMark
    }

    static let titleLimit = 80
    static let listLimit = 20


    public static func minute(_ text: String) throws -> Int {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ (1...2).contains($0.count) && $0.allSatisfy { ("0"..."9").contains($0) } }),
              let h = Int(parts[0]), let m = Int(parts[1]), (0...23).contains(h), (0...59).contains(m)
        else { throw Problem.time(text) }
        let value = h * 60 + m
        return value < MinuteRange.rolloverMinute ? value + 24 * 60 : value
    }

    static func cleanTitle(_ s: String) throws -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= titleLimit, !t.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
        else { throw Problem.title }
        return t
    }

    public func validate() throws {
        guard fixed.count <= Self.listLimit, tasks.count <= Self.listLimit,
              postpone.count <= Self.listLimit, resize.count <= Self.listLimit else { throw Problem.tooMany }
        if let start { _ = try Self.minute(start) }
        if let s = studyMinutes, !(0...900).contains(s) { throw Problem.minutes }
        if let e = energy, !["normal", "yorgun", "hasta"].contains(e) { throw Problem.energy }
        for time in [leave, returnFrom, returnBy, breakFrom, breakTo, woke] { if let time { _ = try Self.minute(time) } }
        if let place, !["ev", "staj", "kutuphane", "disari"].contains(place) { throw Problem.area }
        if let form, PlanForm(rawValue: form) == nil { throw Problem.area }
        for answer in [workout, drums] { if let answer, !["evet", "hayir"].contains(answer) { throw Problem.area } }
        for m in [travel, transfer] { if let m, !(0...180).contains(m) { throw Problem.minutes } }
        for f in fixed {
            _ = try Self.cleanTitle(f.title)
            guard try Self.minute(f.start) < Self.minute(f.end) else { throw Problem.fixedOrder(f.title) }
        }
        for t in tasks {
            _ = try Self.cleanTitle(t.title)
            guard (5...720).contains(t.minutes) else { throw Problem.minutes }
            guard ["tus", "yasam"].contains(t.area) else { throw Problem.area }
            if let s = t.start { _ = try Self.minute(s) }
        }
        for d in postpone { _ = try Self.cleanTitle(d) }
        if let q = studyQuote { guard q.count <= Self.titleLimit else { throw Problem.title } }
        for r in resize {
            _ = try Self.cleanTitle(r.title)
            guard (5...720).contains(r.minutes) else { throw Problem.minutes }
        }
    }
}



public struct DayDraft: Equatable, Sendable {
    public var startMinute: Int?
    public var dayType: DayType?
    public var blocks: [CoachPilotState.BlockRecord]
    public var tasks: [CoachPilotState.TaskRecord]



    public var moving: [UUID]



    public var skipping: [UUID]



    public var replacing: [UUID]
    public var resizing: [UUID: Int]



    public var removingBlocks: [UUID] = []


    public var skippingFixed: [UUID] = []


    public var unskippingFixed: [UUID] = []



    public var studyTimerRunning: Bool = false


    public var baseRevision: UUID?


    var originalTasks: [CoachPilotState.TaskRecord] = []
    var originalBlocks: [CoachPilotState.BlockRecord] = []


    struct OriginalDay: Equatable, Sendable {
        let woke: Int?
        let outing: DayOuting?
        let refused: Set<String>
        let form: String?
        let study: DayStudyParts
        let energy: String
        let until: Int?
        let locks: [CoachPilotState.TimedRecord]

        init(_ r: CoachPilotState.DayRecord) {
            woke = r.woke
            outing = r.outing
            refused = Set(r.refused ?? [])
            form = r.form
            study = DayStudyParts(r)
            energy = r.dayType
            until = r.until
            locks = r.locks
        }

        func matches(_ r: CoachPilotState.DayRecord, for draft: DayDraft) -> Bool {

            if draft.whole, locks != r.locks { return false }
            if draft.patch != nil {
                guard woke == r.woke, outing == r.outing, refused == Set(r.refused ?? []), form == r.form
                else { return false }
            }
            if draft.patch != nil || draft.studyParts != nil {
                guard study == DayStudyParts(r) else { return false }
            }
            return (draft.dayType == nil || energy == r.dayType) && (draft.until == nil || until == r.until)
        }
    }
    var originalDay: OriginalDay? = nil


    var whole = false


    var writtenAt: Int? = nil


    var released: Set<UUID> = []


    public internal(set) var problems: [String] = []


    public internal(set) var isReturned = false


    var calendarCheckedAt: Int? = nil
    var unavailableWorkoutDays: Int? = nil
    var availableWeekDays: Int? = nil
    var awayToday: Bool? = nil

    public static func unavailableWorkoutDays(after day: LocalDay, in state: CoachPilotState) -> Int {
        (1..<(8 - day.isoWeekday)).filter { offset in
            guard let later = try? day.adding(days: offset) else { return false }
            return state.isAway(later) || state.days[later.description]?.refused?.contains(DayRefusal.workout.rawValue) == true
        }.count
    }



    public var replacesEarlierPlan: Bool = false


    public var pins: [CoachPilotState.TimedRecord] = []

    public var changes: [String]


    public var assumptions: [String]





    public var studyGoal: Int? = nil

    public var notes: [String]

    public var patch: DayPatch? = nil

    public var dropping: [UUID] = []

    public var untiming: [UUID] = []

    public var until: Int? = nil


    public var studyParts: DayStudyParts? = nil

    public var nextPins: [CoachPilotState.TimedRecord] = []


    public var recalling: [UUID] = []


    public var unmet: [String] = []

    public var blockingConflict: String? = nil



    public func canSaveOvernight(question: String?, overflow: Bool, placedStudy: Int) -> Bool {
        guard baseRevision == nil, question == nil, !overflow, blockingConflict == nil,
              assumptions.isEmpty, unmet.isEmpty, !replacesEarlierPlan,
              !tasks.isEmpty || !blocks.isEmpty, !studyTimerRunning,
              moving.isEmpty, skipping.isEmpty, replacing.isEmpty, resizing.isEmpty,
              removingBlocks.isEmpty, skippingFixed.isEmpty, unskippingFixed.isEmpty,
              dropping.isEmpty, untiming.isEmpty, nextPins.isEmpty, recalling.isEmpty,
              pins.allSatisfy({ pin in tasks.contains { $0.id == pin.taskID } }) else { return false }
        return studyGoal.map { $0 == placedStudy } ?? true
    }


    public var changesNothing: Bool {
        startMinute == nil && dayType == nil && blocks.isEmpty && tasks.isEmpty && moving.isEmpty && skipping.isEmpty && replacing.isEmpty
            && resizing.isEmpty && removingBlocks.isEmpty && skippingFixed.isEmpty && unskippingFixed.isEmpty && pins.isEmpty
            && dropping.isEmpty && untiming.isEmpty && until == nil && nextPins.isEmpty && recalling.isEmpty && studyGoal == nil && patch == nil
    }
}


public struct DayPatch: Equatable, Sendable {
    public var woke: Int?
    public var outing: DayOuting?
    public var refused: [String]
    public var form: PlanForm
    public var studyAsked: Int?
    public var studyBefore: Int?
    public var studyNight: Int?
}

extension DayIntent {


















    public func draft(on day: LocalDay, in state: CoachPilotState, nowMinute: Int, ownerText: String?,
                      studyTimerRunning: Bool = false, replacingEarlierPlan: Bool = false,
                      fromClaude: Bool = false, calendar: CalendarBusy = .none, study coached: CoachedStudy? = nil,
                      offerShorterDay: Bool = false,
                      makeID: () -> UUID = { UUID() }) throws -> DayDraft {
        try draft(on: day, in: state, nowMinute: nowMinute, ownerText: ownerText, studyTimerRunning: studyTimerRunning,
                  replacingEarlierPlan: replacingEarlierPlan, fromClaude: fromClaude, calendar: calendar, study: coached,
                  offerShorterDay: offerShorterDay, released: [], makeID: makeID)
    }


    func draft(on day: LocalDay, in state: CoachPilotState, nowMinute: Int, ownerText: String?,
               studyTimerRunning: Bool = false, replacingEarlierPlan: Bool = false,
               fromClaude: Bool = false, calendar: CalendarBusy = .none, study coached: CoachedStudy? = nil,
               offerShorterDay: Bool = false, released: Set<UUID>,
               makeID: () -> UUID = { UUID() }) throws -> DayDraft {
        try validate()
        let r = state.record(for: day)
        let until = try nightEnd(ownerText, nowMinute: nowMinute)
        let fixed = self.fixed.filter { !DayEnd.names($0.title) }
        let noTimes = UntimedWork.asked(ownerText)
        var unmet: [String] = []
        let locale = Locale(identifier: "tr_TR")
        func key(_ s: String) -> String {
            s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: locale)
        }
        var running = Set<UUID>()
        let autoStudy = Set(r.tasks.filter(Self.isCoachStudyBlock).map(\.id))
        if let plan = try? state.acceptedPlan(for: day) {
            for item in plan.items where item.range.start <= nowMinute && nowMinute < item.range.end {
                if !studyTimerRunning && autoStudy.contains(item.taskID.rawValue) { continue }
                running.insert(item.taskID.rawValue)
            }
        }
        running.subtract(released)


        let freed = replacingEarlierPlan ? try supersededLocks(on: day, in: state) : []

        if !studyTimerRunning {
            running.subtract(r.tasks.filter { $0.module == Codes.module(.study) && freed.contains($0.id) }.map(\.id))
        }
        let held = Set(r.completed.map(\.taskID) + r.locks.map(\.taskID).filter { !freed.contains($0) }).union(running)
        let open = r.tasks.filter { !held.contains($0.id) }
        var notes: [String] = [], assumptions: [String] = [], changes: [String] = []




        func job(_ title: String, _ what: String) throws -> (open: [CoachPilotState.TaskRecord], heldMinutes: Int)? {
            _ = try Self.cleanTitle(title)
            let (plain, code) = WorkCode.split(title)
            let all = WorkCode.named(title, in: r.tasks)
            let name = plain.isEmpty ? all.first?.title ?? title : plain
            func no(_ why: String) { notes.append(why); unmet.append(why) }
            guard !all.isEmpty else { no("\"\(name)\" bugünkü listede yok; \(what) değişmedi."); return nil }
            let found = all.filter { !held.contains($0.id) }
            guard let first = found.first else { no("\"\(name)\" bitti, kilitli ya da şu an sürüyor; dokunmadım."); return nil }
            let jobs = Set(found.map { LessonChain.key($0.id) })
            guard jobs.count == 1 || (code == nil && first.module == Codes.module(.study)
                                      && found.allSatisfy { $0.module == first.module && $0.routine != true }) else {
                no("\"\(name)\" birden fazla; hangisi olduğunu kimliğiyle söyle ya da Bugün ekranında seç."); return nil
            }
            let rest = all.filter { held.contains($0.id) && jobs.contains(LessonChain.key($0.id)) }
            return (found, rest.reduce(0) { $0 + $1.minutes })
        }
        var moving: [UUID] = [], skipping: [UUID] = []
        for title in postpone {
            guard let found = try job(title, "yeri") else { continue }
            for t in found.open where !moving.contains(t.id) && !skipping.contains(t.id) {
            guard t.routine == true else {
                moving.append(t.id); changes.append("\(t.title) → yarına")
                continue
            }
            switch state.routineCopyReturnsTomorrow(t.id, on: day) {
            case .notTomorrow(let item)?:




                moving.append(t.id); skipping.append(t.id)
                changes.append(item.map {
                    "\(t.title) → yarına (yalnız bu sefer; tekrarı değişmedi: \(DailyRoutine.repeatText($0)))"
                } ?? "\(t.title) → yarına")
            case .skippedTomorrow?:



                moving.append(t.id); skipping.append(t.id)
                changes.append("\(t.title) → yarına (yalnız bu sefer; yarınki tekrarı önceden kaldırılmıştı)")
            case .alreadyTomorrow?:


                skipping.append(t.id); changes.append("\(t.title) → bugün yok (yarın zaten listede)")
            case .comesBack?, nil:


                skipping.append(t.id); changes.append("\(t.title) → bugün yok (her gün eklenen iş; yarın yine gelir)")
            }
            }
        }
        var resizing: [UUID: Int] = [:]
        var dropping: [UUID] = [], grown: [CoachPilotState.TaskRecord] = [], resized = Set<UUID>()
        for z in resize {
            guard let found = try job(z.title, "süresi") else { continue }
            let parts = found.open.filter { !moving.contains($0.id) && !skipping.contains($0.id) && !resized.contains($0.id) }
            guard let first = parts.first else { continue }
            resized.formUnion(parts.map(\.id))

            let had = parts.reduce(0) { $0 + $1.minutes } + found.heldMinutes
            guard had != z.minutes else { continue }
            let left = z.minutes - found.heldMinutes
            if left < 5 {
                dropping += parts.map(\.id)
            } else {
                let cut = JobResize(parts, to: left, used: Set(r.tasks.map(\.id) + grown.map(\.id)))
                resizing.merge(cut.minutes) { _, b in b }
                dropping += cut.dropped
                grown += cut.added
            }
            changes.append("\(first.title): \(TodayText.duration(had)) → \(TodayText.duration(max(z.minutes, found.heldMinutes)))"
                + (left < 5 ? " (yapılan kısım kalıyor)" : ""))
        }




        let earlierPlan = replacingEarlierPlan ? open.filter {
            Self.isPlanTaskID($0.id) && !moving.contains($0.id) && !skipping.contains($0.id) && !resized.contains($0.id)
                && (freed.contains($0.id) || !r.locks.map(\.taskID).contains($0.id)) && state.isUntouchedPlanTask($0, on: day)
        } : []
        var replacedTitles: [String] = []
        for t in earlierPlan where !replacedTitles.contains(t.title) { replacedTitles.append(t.title) }
        for title in replacedTitles {
            let minutes = earlierPlan.filter { $0.title == title }.reduce(0) { $0 + $1.minutes }
            changes.append("Önceki plandan çıkacak: \(title) (\(TodayText.duration(minutes)))")
        }
        let earlierIDs = Set(earlierPlan.map(\.id))


        var newTasks: [CoachPilotState.TaskRecord] = grown
        func add(_ title: String, _ minutes: Int, _ module: OwnerModule, _ tier: TaskTier, _ priority: Int, untimed: Bool = false) {
            let parts = module == .study && !untimed ? TaskShaping.blocks(for: minutes) : [minutes]



            let coach = module == .study && title == Self.studyTitle
            let marked = replacingEarlierPlan && !coach



            let origin = coach ? Self.coachStudyID(makeID()) : marked ? Self.planTaskID(makeID()) : makeID()
            let ids = parts.count == 1 ? [origin]
                : parts.indices.map { LessonChain.pieceID(origin, $0) }.sorted { $0.uuidString < $1.uuidString }
            for (i, m) in parts.enumerated() {
                newTasks.append(.init(id: ids[i], title: title, minutes: m, priority: priority, tier: tier, module: module,
                                      createdAt: min(max(nowMinute, 0), MinuteRange.maxEnd), untimed: untimed ? true : nil))
            }
        }

        func addPieces(_ parts: [Int]) {
            guard !parts.isEmpty else { return }
            let origin = Self.coachStudyID(makeID())
            let ids = parts.count == 1 ? [origin]
                : parts.indices.map { LessonChain.pieceID(origin, $0) }.sorted { $0.uuidString < $1.uuidString }
            for (i, m) in parts.enumerated() {
                newTasks.append(.init(id: ids[i], title: Self.studyTitle, minutes: m, priority: 9, tier: .normal, module: .study,
                                      createdAt: min(max(nowMinute, 0), MinuteRange.maxEnd)))
            }
        }


        let staying = r.tasks.filter { !moving.contains($0.id) && !skipping.contains($0.id) && !dropping.contains($0.id) }


        let replaceable = Set(staying.filter { Self.isCoachStudyBlock($0) && !held.contains($0.id) }.map(\.id))




        let carried = state.carriedStudy(on: day), carriedIDs = Set(carried.map(\.id))
        let carriedMinutes = carried.reduce(0) { $0 + $1.minutes }
        let matching = staying.filter { !replaceable.contains($0.id) && !earlierIDs.contains($0.id) && !carriedIDs.contains($0.id) }
        var listed = Set(matching.map { key($0.title) })




        var planStudy = false
        let studyModule = Codes.module(.study)


        var pinAsks: [(title: String, key: String, start: Int, ids: [UUID])] = []
        var untiming: [UUID] = []
        func planTitle(_ t: Task) throws -> String {
            let cleaned = try Self.cleanTitle(UntimedWork.split(t.title).title)
            return t.area == "tus" && key(cleaned) == key(Self.studyTitle) ? Self.studyTitle : cleaned
        }


        var namedStarts = Set<String>()
        for t in tasks { if let s = t.start { namedStarts.insert("\(key(try planTitle(t)))@\(try Self.minute(s))") } }
        let done = Set(r.completed.map(\.taskID))






        func timedAgain(_ title: String, _ k: String, _ module: OwnerModule, _ start: Int, _ t: Task) {
            let mod = Codes.module(module)
            if pinAsks.contains(where: { $0.key == k && $0.start == start }) { return }
            let same = matching.filter { key($0.title) == k && $0.module == mod }
            let sameIDs = Set(same.map(\.id))
            var chainStart: [UUID: Int] = [:]
            for x in r.locks + r.completed where sameIDs.contains(x.taskID) {
                let c = LessonChain.key(x.taskID)
                chainStart[c] = min(chainStart[c] ?? x.start, x.start)
            }
            if let at = chainStart.first(where: { $0.value == start })?.key {
                if module == .study && same.contains(where: { LessonChain.key($0.id) == at && !done.contains($0.id) }) {
                    planStudy = true
                }


                let have = same.filter { LessonChain.key($0.id) == at }.reduce(0) { $0 + $1.minutes }
                if have != t.minutes {
                    let clock = TodayText.clock(start)
                    let had = TodayText.duration(have), asked = TodayText.duration(t.minutes)
                    notes.append("\"\(title)\" \(clock) dersi listede \(had) olarak kilitli; planda \(asked) yazıyor, süresini değiştirmedim. Gerekirse Bugün'de Düzenle ile değiştir.")
                }
                return
            }
            let accounted = Set(chainStart.filter { namedStarts.contains("\(k)@\($0.value)") }.keys)
            guard !same.contains(where: { ($0.routine == true || held.contains($0.id)) && !accounted.contains(LessonChain.key($0.id)) })
            else {
                notes.append("\"\(title)\" bitti, kilitli, şu an sürüyor ya da her gün eklenen iş; saatine dokunmadım. Gerekirse Bugün'de Düzenle ile taşı.")
                return
            }
            let pinned = Set(pinAsks.flatMap(\.ids))
            let free = (same + newTasks.filter { key($0.title) == k && $0.module == mod })
                .filter { !held.contains($0.id) && $0.routine != true && !pinned.contains($0.id) }
            if !free.isEmpty {
                pinAsks.append((title, k, start, free.map(\.id)))
            } else {
                let before = newTasks.count
                add(title, t.minutes, module, t.must ? .minimum : .normal, module == .study ? 8 : 5)
                pinAsks.append((title, k, start, newTasks[before...].map(\.id)))
                changes.append("Eklenecek: \(title) (\(TodayText.duration(t.minutes)))")
            }
            if module == .study { planStudy = true }
        }
        for t in tasks {
            let lesson = t.area == "tus"

            let title = try planTitle(t)
            let k = key(title)
            let startAt = try t.start.map(Self.minute)
            let untimed = startAt == nil && (noTimes || UntimedWork.split(t.title).untimed)
            if untimed, case let there = matching.filter({ key($0.title) == k && !held.contains($0.id) }), !there.isEmpty {
                untiming += there.filter { $0.untimed != true }.map(\.id)
                if lesson { planStudy = true }
                changes.append("\(title): saatsiz")
                continue
            }
            guard listed.insert(k).inserted else {
                if let startAt {
                    timedAgain(title, k, lesson ? .study : .life, startAt, t)
                    continue
                }






                let same = (matching + newTasks).filter { key($0.title) == k && $0.module == studyModule }
                let openSame = same.filter { !done.contains($0.id) }
                if lesson && !same.isEmpty {
                    let have = same.reduce(0) { $0 + (resizing[$1.id] ?? $1.minutes) }
                    if t.minutes > have {
                        add(title, t.minutes - have, .study, t.must ? .minimum : .normal, 8)
                        planStudy = true
                        changes.append("\(title): zaten \(TodayText.duration(have)) var, \(TodayText.duration(t.minutes - have)) eklenecek (toplam \(TodayText.duration(t.minutes)))")
                    } else {
                        if !openSame.isEmpty { planStudy = true }
                        notes.append(t.minutes < have
                            ? "\"\(title)\" listede \(TodayText.duration(have)); planda \(TodayText.duration(t.minutes)) yazıyor, kısaltmadım."
                            : "\"\(title)\" zaten listede; bir daha eklemedim.")
                    }
                } else if lesson {
                    notes.append("\"\(title)\" listede Yaşam işi olarak var; TUS dersi olarak eklemedim, dersi saymadım.")
                } else {
                    notes.append("\"\(title)\" zaten listede; bir daha eklemedim.")
                }
                continue
            }
            let module: OwnerModule = lesson ? .study : .life
            let before = newTasks.count
            add(title, t.minutes, module, t.must ? .minimum : .normal, module == .study ? 8 : 5, untimed: untimed)
            if let startAt { pinAsks.append((title, k, startAt, newTasks[before...].map(\.id))) }
            if lesson { planStudy = true }
            changes.append("Eklenecek: \(title) (\(TodayText.duration(t.minutes))\(untimed ? ", saatsiz" : ""))")
        }



        var rejectedDuration: String?
        var stated: Int? = nil
        if let coached {
            stated = coached.goal
        } else if let s = studyMinutes, fromClaude {
            stated = s + carriedMinutes
            let said = s == 0 ? "TUS yok" : TodayText.duration(s) + " TUS"
            notes.append("Claude planı: \(said).")
        } else if let s = studyMinutes {
            let verdict = StudyQuote.verdict(quote: studyQuote, minutes: s, ownerText: ownerText)
            if verdict == .accepted {
                stated = s + carriedMinutes
            } else if let note = StudyQuote.note(verdict, claimed: s, quote: studyQuote) {
                if verdict == .declined { rejectedDuration = note }
                else { notes.append(note) }
            }
        }
        if stated == nil, rejectedDuration == nil, !fromClaude, StudyQuote.rejectsStudyLoad(ownerText) {
            rejectedDuration = "Daha kısa bir çalışma planlayalım. Ne kadar süre sana uyar?"
        }
        if offerShorterDay, rejectedDuration != nil {
            rejectedDuration = "Bugünkü net ders hedefini 5 saate indirelim mi?"
        }
        if carriedMinutes > 0, stated != nil || planStudy {
            notes.append("Geceden taşan \(TodayText.duration(carriedMinutes)) ders bunun dışında; geceden sayıldı.")
        }
        let oldCoachBlocks = open.filter { Self.isCoachStudyBlock($0) && !moving.contains($0.id) }



        let unproven = open.filter {
            $0.module == studyModule && $0.title == Self.studyTitle && $0.routine != true
                && !Self.isCoachStudyID($0.id) && !moving.contains($0.id) && !skipping.contains($0.id)
                && coached?.resplit.contains($0.id) != true
        }
        let gone = Set(moving + skipping + dropping).union(earlierIDs)
        func studyIn(_ list: [CoachPilotState.TaskRecord]) -> Int {
            list.filter { $0.module == studyModule }.reduce(0) { $0 + (resizing[$1.id] ?? $1.minutes) }
        }
        let heldStudy = studyIn(r.tasks.filter { held.contains($0.id) })
        let keptStudy = studyIn(open.filter { t in !gone.contains(t.id) && !oldCoachBlocks.contains { $0.id == t.id } })
        let ownStudy = keptStudy + heldStudy + studyIn(newTasks)


        let reference = state.studyDayKind(on: day).map {
            " (referans: \($0.title.lowercased(with: locale)) genelde \(TodayText.duration($0.referenceMinutes)), hedef değil)"
        } ?? ""




        if (stated != nil || planStudy), !unproven.isEmpty {
            notes.append("Listedeki \"\(Self.studyTitle)\" (\(TodayText.duration(studyIn(unproven)))) senin eklediğin olabilir; dokunmadım. İstemiyorsan Bugün'den kaldır.")
        }
        let goal: Int?


        var replacing: [UUID] = earlierPlan.map(\.id)
        if let stated {
            goal = stated
        } else if planStudy {
            goal = nil
            replacing += oldCoachBlocks.map(\.id)
            if !oldCoachBlocks.isEmpty {
                changes.append("\(Self.studyTitle): \(TodayText.duration(studyIn(oldCoachBlocks))) → yerine plandaki dersler")
            }
        } else {
            goal = nil



            if rejectedDuration == nil, oldCoachBlocks.isEmpty && ownStudy == 0 {
                notes.append("Ders süresini söylemedin; plana TUS süresi eklemedim\(reference). Süreyi yazarsan eklerim.")
            }
        }
        if let goal {
            replacing += oldCoachBlocks.map(\.id)
            let again = open.filter { coached?.resplit.contains($0.id) == true }
            if !again.isEmpty {
                replacing += again.map(\.id)
                changes.append("\(again[0].title) (\(TodayText.duration(studyIn(again)))): bugünkü boş süreye göre yeniden bölündü, toplamın içinde")
            }
            let before = studyIn(oldCoachBlocks)
            let missing = coached.map { $0.pieces.reduce(0, +) } ?? max(goal - ownStudy, 0)
            if let coached {
                addPieces(coached.pieces)
            } else if missing > 0 { add(Self.studyTitle, missing, .study, .normal, 9) }
            if !oldCoachBlocks.isEmpty && before != missing {
                changes.append("\(Self.studyTitle): \(TodayText.duration(before)) → \(TodayText.duration(missing))")
            }
            if goal < ownStudy && coached == nil {
                notes.append("Listede zaten \(TodayText.duration(ownStudy)) ders var; hedeften fazla, kısaltmadım.")
            }


            if coached == nil, !fromClaude, stated != nil, goal > 0, goal < Self.floorStudyMinutes,
               studyMinutes != 0, energy != "hasta" {
                notes.append("Bugünkü ders hedefi en kötü günün (\(Self.floorStudyMinutes / 60) saat) altında; senin kararınla.")
            }
        }





        var seen = Set<String>()
        var blocks: [CoachPilotState.BlockRecord] = []
        var removingBlocks: [UUID] = [], skippingFixed: [UUID] = [], unskippingFixed: [UUID] = []
        let weekly = state.settings.fixed(on: day)
        func mark(_ b: CoachPilotState.BlockRecord) -> CoachPilotState.FixedMark? { state.fixedMark(b.id, on: day) }


        let said = try fixed.map { (try Self.cleanTitle($0.title), try Self.minute($0.start), try Self.minute($0.end)) }
        let named = Set((r.fixed + weekly).filter { b in
            said.contains { CoachPilotState.sameFixedName(b.title, $0.0) && b.start == $0.1 && b.end == $0.2 }
        }.map(\.id))
        for f in fixed {
            let title = try Self.cleanTitle(f.title)
            let start = try Self.minute(f.start), end = try Self.minute(f.end)
            guard seen.insert("\(key(title))|\(start)|\(end)").inserted else { continue }
            func same(_ b: CoachPilotState.BlockRecord) -> Bool { CoachPilotState.sameFixedName(b.title, title) }
            func exact(_ b: CoachPilotState.BlockRecord) -> Bool { same(b) && b.start == start && b.end == end }
            let there = (r.fixed + weekly).filter(exact)
            let back = there.filter { mark($0) == .skipped && !unskippingFixed.contains($0.id) }
            let old = r.fixed.filter { same($0) && !named.contains($0.id) && mark($0) == nil && !removingBlocks.contains($0.id) }
            let oldWeekly = weekly.filter { same($0) && !named.contains($0.id) && mark($0) == nil
                && !skippingFixed.contains($0.id) }


            let ownThere = there.filter { b in mark(b) == nil && r.fixed.contains { $0.id == b.id } }
            removingBlocks += ownThere.dropFirst().map(\.id).filter { !removingBlocks.contains($0) }
            removingBlocks += old.map(\.id)
            skippingFixed += oldWeekly.map(\.id)
            unskippingFixed += back.map(\.id)
            if there.isEmpty {
                blocks.append(.init(id: makeID(), title: title, kind: .fixedObligation, start: start, end: end))
            }
            let now = "\(TodayText.clock(start))–\(TodayText.clock(end))"
            if let o = old.first ?? oldWeekly.first {
                changes.append("Sabit: \(title) \(TodayText.clock(o.start))–\(TodayText.clock(o.end)) → \(now)")
            } else if there.isEmpty {
                changes.append("Sabit: \(title) \(now)")
            } else if !back.isEmpty {
                changes.append("Sabit: \(title) \(now) geri geldi")
            }
        }




        var pins: [CoachPilotState.TimedRecord] = []
        var approvalConflict: String?
        let approving = Self.acknowledges(ownerText ?? "")


        let incoming = blocks + (r.fixed + weekly).filter { unskippingFixed.contains($0.id) }
        let fixedNow = state.fixedBlocks(on: day).filter {
            !removingBlocks.contains($0.id) && !skippingFixed.contains($0.id)
        } + incoming
        let leaving = Set(moving + skipping + replacing + dropping)
        for added in incoming where added.end > nowMinute {
            if let other = fixedNow.first(where: {
                $0.id != added.id && $0.end > nowMinute && $0.start < added.end && added.start < $0.end
            }) {
                let time = TodayText.clock(max(added.start, other.start))
                approvalConflict = "\(time) itibarıyla “\(added.title)” ve “\(other.title)” çakışıyor. Hangisini değiştirelim?"
                break
            }
            if let minute = calendar.conflictingMinute(for: added, after: nowMinute) {
                approvalConflict = "\(TodayText.clock(minute)) itibarıyla “\(added.title)” takvimdeki bir etkinlikle çakışıyor. Hangi saati kullanalım?"
                break
            }
            if let lock = r.locks.first(where: {
                !done.contains($0.taskID) && !leaving.contains($0.taskID) && $0.end > nowMinute
                    && $0.start < added.end && added.start < $0.end
            }) {
                let time = TodayText.clock(max(added.start, lock.start))
                let title = r.tasks.first(where: { $0.id == lock.taskID })?.title ?? "Kilitli iş"
                approvalConflict = "\(time) itibarıyla “\(added.title)” ve “\(title)” çakışıyor. Hangisini değiştirelim?"
                break
            }
        }
        if !pinAsks.isEmpty, let window = try? MinuteRange(start: state.settings.windowStart, end: max(state.windowEnd(on: day), min(until ?? 0, MinuteRange.maxEnd))) {
            let asked = Set(pinAsks.flatMap(\.ids))
            func range(_ s: Int, _ e: Int) -> MinuteRange? { try? MinuteRange(start: s, end: e) }
            var taken = fixedNow.compactMap { range($0.start, $0.end) } + calendar.ranges(in: window)
            taken += r.completed.filter { $0.auto == nil }.compactMap { range($0.start, $0.end) }
            taken += r.locks.filter { !leaving.contains($0.taskID) && !asked.contains($0.taskID) }.compactMap { range($0.start, $0.end) }
            for ask in pinAsks {
                let units = ask.ids.compactMap { id in newTasks.first { $0.id == id } ?? r.tasks.first { $0.id == id } }
                guard units.count == ask.ids.count else { continue }
                let study = units.allSatisfy { $0.module == studyModule }
                let clock = TodayText.clock(ask.start)


                if approving, !study, ask.start >= nowMinute {
                    let end = ask.start + units.reduce(0) { $0 + (resizing[$1.id] ?? $1.minutes) }
                    if taken.contains(where: { $0.start < end && ask.start < $0.end }) {
                        if approvalConflict == nil {
                            approvalConflict = "“\(ask.title)” için \(clock)–\(TodayText.clock(end)) aralığı dolu. Hangi saati kullanalım?"
                        }
                        continue
                    }
                }
                guard let bound = range(window.start, study ? min(window.end, max(state.studyEnd(on: day), min(until ?? 0, MinuteRange.maxEnd))) : window.end),
                      let placed = LessonChain.place(units.map { resizing[$0.id] ?? $0.minutes }, from: ask.start,
                                                     taken: taken, bound: bound, gap: study ? CoachPilotState.planBreakMinutes : 0)
                else {
                    notes.append("\"\(ask.title)\" için verilen saat (\(clock)) kullanılamadı: o saatte sabit saat ya da başka iş var ya da gün dışında. Uygulama boş bir yere yerleştirdi.")
                    continue
                }
                guard let lastEnd = placed.last?.last?.end, lastEnd > nowMinute else {
                    notes.append("\"\(ask.title)\" için verilen saat (\(clock)) geçmiş; uygulama şimdiden sonraya yerleştirdi.")
                    continue
                }
                var pieces: [MinuteRange] = []
                for (unit, ranges) in zip(units, placed) {
                    for (i, piece) in ranges.enumerated() {
                        var id = unit.id
                        if i == 0 {
                            if let at = newTasks.firstIndex(where: { $0.id == unit.id }) {
                                newTasks[at].minutes = piece.duration
                            } else if piece.duration != (resizing[unit.id] ?? unit.minutes) {
                                resizing[unit.id] = piece.duration
                            }
                        } else {


                            var rest = unit
                            rest.id = LessonChain.nextPiece(of: unit.id, avoiding: Set(r.tasks.map(\.id) + newTasks.map(\.id)))
                            rest.minutes = piece.duration
                            rest.createdAt = min(max(nowMinute, 0), MinuteRange.maxEnd)
                            newTasks.append(rest)
                            id = rest.id
                        }
                        pins.append(.init(taskID: id, start: piece.start, end: piece.end))
                        pieces.append(piece)
                    }
                }
                taken += pieces
                changes.append("Saat: \(ask.title) \(LessonChain.text(pieces))"
                    + (pieces.count > units.count ? " (sabit saate gelen kısmı sonraki boşluğa geçti)" : ""))
            }
        }
        let dayType: DayType? = energy.map { $0 == "normal" ? .normal : .lowEnergy }
        var out = DayDraft(startMinute: try start.map(Self.minute), dayType: dayType, blocks: blocks, tasks: newTasks,
                        moving: moving, skipping: skipping, replacing: replacing, resizing: resizing,
                        removingBlocks: removingBlocks, skippingFixed: skippingFixed,
                        unskippingFixed: unskippingFixed, studyTimerRunning: studyTimerRunning, baseRevision: r.accepted.last?.revisionID,
                        changes: changes, assumptions: assumptions, notes: notes)
        let taskIDs = Set(moving + skipping + replacing + dropping + Array(resizing.keys) + untiming)
        let blockIDs = Set(removingBlocks + skippingFixed + unskippingFixed)
        out.originalDay = .init(r)
        out.originalTasks = r.tasks.filter { taskIDs.contains($0.id) }
        out.originalBlocks = (r.fixed + weekly).filter { blockIDs.contains($0.id) }
        out.pins = pins
        out.blockingConflict = approvalConflict ?? rejectedDuration
        if !incoming.isEmpty { out.calendarCheckedAt = nowMinute }
        out.replacesEarlierPlan = replacingEarlierPlan
        out.studyGoal = goal
        out.dropping = dropping
        out.untiming = untiming
        out.recalling = state.untouchedLate(on: day).map(\.task).filter {
            (replacingEarlierPlan && Self.isPlanTaskID($0.id)) || ((stated != nil || planStudy) && Self.isCoachStudyBlock($0))
        }.map(\.id)
        out.until = until
        out.unmet = unmet
        if let until { out.changes.append("Günün bitişi: \(TodayText.clock(until % (24 * 60)))") }
        return out
    }





    func supersededLocks(on day: LocalDay, in state: CoachPilotState) throws -> Set<UUID> {
        let r = state.record(for: day)
        let own = r.tasks.filter { state.hasOnlyPlanLock($0, on: day) }
        var named = Set<String>()
        for t in tasks {
            guard let start = try t.start.map(Self.minute) else { continue }
            let title = TaskShaping.matchKey(UntimedWork.split(t.title).title)
            named.insert("\(title)|\(t.area == "tus")|\(start)|\(t.minutes)")
        }
        let resized = Set(resize.map { TaskShaping.matchKey(WorkCode.split($0.title).title) })
        let resizedIDs = Set(resize.flatMap { WorkCode.named($0.title, in: r.tasks) }.map(\.id))
        var out = Set<UUID>()
        for (_, parts) in Dictionary(grouping: own, by: { LessonChain.key($0.id) }) {
            guard let first = parts.first else { continue }
            let title = TaskShaping.matchKey(first.title)
            let start = r.locks.filter { l in parts.contains { $0.id == l.taskID } }.map(\.start).min() ?? 0
            let same = "\(title)|\(first.module == Codes.module(.study))|\(start)|\(parts.reduce(0) { $0 + $1.minutes })"
            guard !named.contains(same), !resized.contains(title), !parts.contains(where: { resizedIDs.contains($0.id) }) else { continue }
            out.formUnion(parts.map(\.id))
        }
        return out
    }



    func nightEnd(_ ownerText: String?, nowMinute: Int) throws -> Int? {
        let named = try self.fixed.last { DayEnd.names($0.title) }.map { DayEnd.minute(try Self.minute($0.end)) }
        guard let end = named ?? DayEnd.said(ownerText, now: nowMinute), end > nowMinute, end <= DayEnd.latest else { return nil }
        return end
    }
}

extension CoachPilotState {





    public func stretched(_ draft: DayDraft, on day: LocalDay, nowMinute: Int, calendar: CalendarBusy = .none,
                          nextCalendar: CalendarBusy = .none) throws -> DayDraft {
        guard let until = draft.until ?? record(for: day).until, until > MinuteRange.maxEnd else { return draft }
        let next = try day.adding(days: 1)
        let left = try previewing(draft, on: day, nowMinute: nowMinute, calendar: calendar).plan.overflow.map(\.taskID.rawValue)
        var out = draft
        let tasks = record(for: day).tasks + draft.tasks
        let waiting = left.compactMap { id in tasks.last { $0.id == id } }.filter { t in t.routine != true && !draft.nextPins.contains { $0.taskID == t.id } }
        let study = Codes.module(.study)
        let cursor = MinuteRange.rolloverMinute
        let end = until - 24 * 60
        var taken = fixedBlocks(on: next).map { ($0.start, $0.end) }
        taken += record(for: next).locks.filter { !draft.recalling.contains($0.taskID) }.map { ($0.start, $0.end + Self.planBreakMinutes) }
        taken += draft.nextPins.map { ($0.start, $0.end + Self.planBreakMinutes) }
        if let morning = try? MinuteRange(start: cursor, end: end) { taken += nextCalendar.ranges(in: morning).map { ($0.start, $0.end) } }
        taken.sort { $0 < $1 }
        for t in waiting.filter({ $0.module == study }) + waiting.filter({ $0.module != study }) {
            let minutes = draft.resizing[t.id] ?? t.minutes
            var at = cursor
            for t in taken where at < t.1 && at + minutes > t.0 { at = t.1 }
            guard at + minutes <= end else { continue }

            if !draft.tasks.contains(where: { $0.id == t.id }),
               !out.originalTasks.contains(where: { $0.id == t.id }) {
                out.originalTasks.append(t)
            }
            out.nextPins.append(.init(taskID: t.id, start: at, end: at + minutes))
            out.changes.append("\(TodayText.clock(at))–\(TodayText.clock(at + minutes)) \(t.title) (gün 05.00'te döner; yarının listesinde)")
            taken.append((at, at + minutes + Self.planBreakMinutes))
            taken.sort { $0 < $1 }
        }
        return out
    }
}

extension CoachPilotState {


    public mutating func apply(_ draft: DayDraft, on day: LocalDay, operationID: OperationID) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        for t in draft.tasks { try t.validate() }
        for b in draft.blocks { try b.validate() }
        for (_, m) in draft.resizing where !(1...(24 * 60)).contains(m) { throw CoachPilotError.invalidTask("minutes") }
        let r = record(for: day)
        guard r.accepted.last?.revisionID == draft.baseRevision,
              draft.originalDay?.matches(r, for: draft) != false else { throw CoachPilotError.stalePreview }
        if let away = draft.awayToday, away != isAway(day) { throw CoachPilotError.stalePreview }
        if let available = draft.availableWeekDays, available != workoutDayTarget(7, weekOf: day) {
            throw CoachPilotError.stalePreview
        }
        if let count = draft.unavailableWorkoutDays,
           count != DayDraft.unavailableWorkoutDays(after: day, in: self) {
            throw CoachPilotError.stalePreview
        }
        let currentBlocks = r.fixed + settings.fixed(on: day)
        guard draft.originalTasks.allSatisfy({ r.tasks.contains($0) }),
              draft.originalBlocks.allSatisfy({ currentBlocks.contains($0) })
        else { throw CoachPilotError.stalePreview }
        let superseded = draft.replacesEarlierPlan ? Set(r.tasks.filter { hasOnlyPlanLock($0, on: day) }.map(\.id)) : []
        let held = Set(r.completed.map(\.taskID) + (draft.whole ? [] : r.locks.map(\.taskID).filter { !superseded.contains($0) }))
        let ids = Set(r.tasks.map(\.id))
        let newIDs = Set(draft.tasks.map(\.id))
        let touched = draft.moving + draft.skipping + draft.replacing + Array(draft.resizing.keys) + draft.dropping + draft.untiming
            + (draft.pins + draft.nextPins).map(\.taskID).filter { !newIDs.contains($0) }
        guard draft.nextPins.allSatisfy({ (MinuteRange.rolloverMinute..<$0.end).contains($0.start) && $0.end <= DayEnd.latest - 24 * 60 })
        else { throw CoachPilotError.invalidRecord("lock") }
        guard Set(draft.recalling).isSubset(of: untouchedLate(on: day).map(\.task.id)) else { throw CoachPilotError.stalePreview }
        guard touched.allSatisfy({ ids.contains($0) && !held.contains($0) }) else { throw CoachPilotError.stalePreview }


        guard draft.whole || r.tasks.filter({ draft.replacing.contains($0.id) && DayIntent.isPlanTaskID($0.id) })
            .allSatisfy({ isUntouchedPlanTask($0, on: day) }) else { throw CoachPilotError.stalePreview }

        var length: [UUID: Int] = [:]
        for t in r.tasks { length[t.id] = draft.resizing[t.id] ?? t.minutes }
        for t in draft.tasks { length[t.id] = t.minutes }
        guard Set(draft.pins.map(\.taskID)).count == draft.pins.count,
              draft.pins.allSatisfy({ p in (try? MinuteRange(start: p.start, end: p.end)) != nil && length[p.taskID] == p.end - p.start })
        else { throw CoachPilotError.invalidRecord("lock") }

        let own = Set(r.fixed.map(\.id)), weekly = Set(settings.fixed(on: day).map(\.id))
        guard draft.removingBlocks.allSatisfy({ own.contains($0) && fixedMark($0, on: day) == nil }),
              draft.skippingFixed.allSatisfy({ weekly.contains($0) && fixedMark($0, on: day) == nil }),
              draft.unskippingFixed.allSatisfy({ fixedMark($0, on: day) == .skipped })
        else { throw CoachPilotError.stalePreview }




        for id in draft.skipping where !draft.moving.contains(id) {
            switch routineCopyReturnsTomorrow(id, on: day) {
            case .notTomorrow?, .skippedTomorrow?: throw CoachPilotError.stalePreview
            case .comesBack?, .alreadyTomorrow?, nil: break
            }
        }



        for id in draft.skipping where draft.moving.contains(id) {
            if routineCopyReturnsTomorrow(id, on: day) == .comesBack { throw CoachPilotError.stalePreview }
        }
        let next: LocalDay
        do { next = try day.adding(days: 1) } catch { throw CoachPilotError.invalidRecord("day") }
        if !draft.nextPins.isEmpty {
            let present = Set(record(for: next).tasks.map(\.id)).subtracting(draft.recalling)
            guard !draft.nextPins.contains(where: { present.contains($0.taskID) })
            else { throw CoachPilotError.stalePreview }
        }
        applyDraftChange(draft, on: day, next: next, operationID: operationID)
        return true
    }







    public func fittedStudyMinutes(_ draft: DayDraft, on day: LocalDay, plan: DailyPlan) -> Int? {
        var copy = self
        guard (try? copy.apply(draft, on: day, operationID: OperationID(UUID()))) != nil else { return nil }
        let r = copy.record(for: day)
        let done = Set(r.completed.map(\.taskID))
        var slot: [UUID: Int] = [:]
        for item in plan.items { slot[item.taskID.rawValue] = item.range.duration }
        var total = 0
        for t in r.tasks where t.module == Codes.module(.study) {
            total += done.contains(t.id) ? t.minutes : min(t.minutes, slot[t.id] ?? 0)
        }
        return total
    }

    public func previewing(_ draft: DayDraft, on day: LocalDay, nowMinute: Int, calendar: CalendarBusy = .none) throws
        -> (input: InputRecord, plan: DailyPlan, diff: PlanDiff?) {
        var copy = self
        _ = try copy.apply(draft, on: day, operationID: OperationID(UUID()))
        let input = try copy.previewInput(for: day, nowMinute: max(nowMinute, draft.startMinute ?? nowMinute),
                                          calendar: calendar)
        let shown = try copy.preview(of: input, on: day)
        return (input, shown.plan, shown.diff)
    }

    private func checkCalendarChanges(_ draft: DayDraft, on day: LocalDay, after now: Int, calendar: CalendarBusy) throws {
        guard !calendar.entries.isEmpty else { return }
        let restored = (record(for: day).fixed + settings.fixed(on: day)).filter { draft.unskippingFixed.contains($0.id) }
        if (draft.blocks + restored).contains(where: { calendar.conflictingMinute(for: $0, after: now) != nil }) {
            throw CoachPilotError.stalePreview
        }
    }






    public mutating func confirm(_ draft: DayDraft, shown: InputRecord, shownOn: LocalDay, today: LocalDay,
                                 draftOperation: OperationID, acceptOperation: OperationID,
                                 revisionID: RevisionID, calendar: CalendarBusy = .none,
                                 nextCalendar: CalendarBusy = .none,
                                 studyTimerRunning: Bool = false, nowMinute: Int? = nil) throws -> Bool {
        guard shownOn == today else { throw CoachPilotError.dayChanged }
        if appliedOperations.contains(draftOperation.rawValue) && appliedOperations.contains(acceptOperation.rawValue) {
            return false
        }
        guard draft.blockingConflict == nil else { throw CoachPilotError.stalePreview }
        try checkCalendarChanges(draft, on: today, after: nowMinute ?? draft.calendarCheckedAt ?? 0, calendar: calendar)
        if studyTimerRunning && !draft.replacing.isEmpty {
            if !draft.studyTimerRunning { throw CoachPilotError.stalePreview }



            if let nowMinute, let plan = try? acceptedPlan(for: today),
               plan.items.contains(where: { $0.range.start <= nowMinute && nowMinute < $0.range.end
                                            && draft.replacing.contains($0.taskID.rawValue) }) {
                throw CoachPilotError.stalePreview
            }
        }


        if studyTimerRunning, let nowMinute, let plan = try? acceptedPlan(for: today) {
            let r = record(for: today), done = Set(r.completed.map(\.taskID)), leaving = Set(draft.moving + draft.skipping + draft.dropping + draft.untiming)
            let lessons = Set(r.tasks.filter { $0.module == Codes.module(.study) && !done.contains($0.id) }.map(\.id))
            if plan.items.contains(where: { $0.range.start <= nowMinute && nowMinute < $0.range.end
                                            && lessons.contains($0.taskID.rawValue) && leaving.contains($0.taskID.rawValue) }) {
                throw CoachPilotError.stalePreview
            }
        }
        if let nowMinute, let made = draft.writtenAt {
            try checkWrittenHours(draft, on: today, madeAt: made, nowMinute: nowMinute, studyTimerRunning: studyTimerRunning)
        } else if let nowMinute, draft.replacesEarlierPlan {
            try checkBegunWork(draft, on: today, nowMinute: nowMinute, studyTimerRunning: studyTimerRunning)
        }
        var copy = self
        try checkCarried(draft, from: today, nextCalendar: nextCalendar)
        _ = try copy.apply(draft, on: today, operationID: draftOperation)

        copy.markSkipped(draft.skipping, on: today, today: today)
        _ = try copy.accept(shown, shownOn: shownOn, today: today, operationID: acceptOperation, revisionID: revisionID,
                            calendar: calendar)
        copy.recordReplacement(draft, on: today, revisionID: revisionID, before: self)
        copy.recordStudyParts(draft, on: today, revisionID: revisionID, before: self)
        if !draft.nextPins.isEmpty || !draft.recalling.isEmpty, let next = Self.nextDay(after: today) {
            try copy.replanNext(next, calendar: nextCalendar)
            copy.noteNextPlan(of: revisionID, on: today, next: next)
        }
        self = copy
        return true
    }




    private func checkWrittenHours(_ draft: DayDraft, on day: LocalDay, madeAt: Int, nowMinute: Int, studyTimerRunning: Bool) throws {
        let accepted = (try? acceptedPlan(for: day))?.items ?? []

        func stands(_ p: TimedRecord) -> Bool {
            p.start < madeAt && accepted.contains { $0.taskID.rawValue == p.taskID && $0.range.start == p.start }
        }
        guard !draft.pins.contains(where: { ($0.start < nowMinute - DayIntent.startGrace || $0.end <= nowMinute) && !stands($0) })
        else { throw CoachPilotError.stalePreview }
        try checkBegunWork(draft, on: day, nowMinute: nowMinute, studyTimerRunning: studyTimerRunning)
    }



    private func checkBegunWork(_ draft: DayDraft, on day: LocalDay, nowMinute: Int, studyTimerRunning: Bool) throws {
        let accepted = (try? acceptedPlan(for: day))?.items ?? []
        let r = record(for: day), done = Set(r.completed.map(\.taskID))
        let gone = Set(draft.moving + draft.skipping + draft.replacing + draft.dropping + draft.untiming + Array(draft.resizing.keys))
        for item in accepted where item.range.start <= nowMinute && nowMinute < item.range.end {
            let id = item.taskID.rawValue
            guard !done.contains(id), !(draft.released.contains(id) && !r.accepted.contains { $0.started == id }), studyTimerRunning || r.tasks.first(where: { $0.id == id })?.module != Codes.module(.study) else { continue }
            let moved = draft.pins.contains { $0.taskID == id && $0.start != item.range.start }
            if gone.contains(id) || moved { throw CoachPilotError.stalePreview }
        }
    }




    private func checkCarried(_ draft: DayDraft, from day: LocalDay, nextCalendar: CalendarBusy) throws {
        guard !draft.nextPins.isEmpty, let next = Self.nextDay(after: day) else { return }
        var taken = fixedBlocks(on: next).map { ($0.start, $0.end) }
        taken += record(for: next).locks.filter { !draft.recalling.contains($0.taskID) }.map { ($0.start, $0.end) }
        if let whole = try? MinuteRange(start: 0, end: MinuteRange.maxEnd) { taken += nextCalendar.ranges(in: whole).map { ($0.start, $0.end) } }
        guard !draft.nextPins.contains(where: { p in taken.contains { p.start < $0.1 && $0.0 < p.end } }) else { throw CoachPilotError.stalePreview }
    }



    private mutating func recordStudyParts(_ draft: DayDraft, on day: LocalDay, revisionID: RevisionID, before: CoachPilotState) {
        guard draft.patch != nil || draft.studyParts != nil,
              let i = days[day.description]?.accepted.lastIndex(where: { $0.revisionID == revisionID.rawValue }) else { return }
        days[day.description]?.accepted[i].studyWas = DayStudyParts(before.record(for: day))
    }



    private mutating func recordReplacement(_ draft: DayDraft, on day: LocalDay, revisionID: RevisionID, before: CoachPilotState) {
        guard var r = days[day.description], let i = r.accepted.indices.last,
              r.accepted[i].revisionID == revisionID.rawValue else { return }
        if draft.replacesEarlierPlan {
            r.accepted[i].replaced = draft.replacing + draft.recalling
            r.accepted[i].added = draft.tasks.map(\.id)
        } else if !draft.recalling.isEmpty {
            r.accepted[i].replaced = draft.recalling
        }


        let gone = Set(draft.moving + draft.skipping + draft.dropping + draft.replacing.filter { !DayIntent.isOwnPlanWork($0) })
        if !gone.isEmpty, let next = Self.nextDay(after: day) {
            let old = before.record(for: day), there = record(for: next).tasks, already = Set(before.record(for: next).tasks.map(\.id))
            let noted = Set(before.routineSkipped?[day.description] ?? [])
            let left = old.tasks.filter { gone.contains($0.id) }.map { t in
                LeftTask(was: t, lock: old.locks.first { $0.taskID == t.id },
                         there: draft.moving.contains(t.id) && !already.contains(t.id) ? there.first { $0.id == t.id } : nil,
                         skipped: draft.skipping.contains(t.id) && !noted.contains(t.id.uuidString) ? true : nil)
            }
            if !left.isEmpty { r.accepted[i].left = left }
        }
        let off = before.record(for: day).tasks.filter { draft.replacing.contains($0.id) && $0.untimed == true }
        if !off.isEmpty { r.accepted[i].untimedOff = off }
        if draft.whole {
            let was = Dictionary(before.record(for: day).tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let changed = r.tasks.compactMap { t in was[t.id].flatMap { $0 == t ? nil : ChangedTask(was: $0, became: t) } }
            if !changed.isEmpty { r.accepted[i].changed = changed }

            let old = before.record(for: day)
            if let at = Self.effectivePosition(in: old.accepted) {
                let resized = old.accepted[at].input.tasks.compactMap { t in
                    old.tasks.first { $0.id == t.id && $0.minutes != t.minutes }.flatMap { now in
                        old.locks.first { $0.taskID == t.id }.map { LateRecord(task: now, lock: $0) }
                    }
                }
                if !resized.isEmpty { r.accepted[i].resized = resized }
            }
        }
        let back = before.untouchedLate(on: day).filter { draft.recalling.contains($0.task.id) }
        if !back.isEmpty { r.accepted[i].recalled = back }
        let new = Set(draft.tasks.map(\.id)), untimed = r.tasks.filter { new.contains($0.id) && $0.untimed == true }
        if !untimed.isEmpty { r.accepted[i].untimed = untimed }
        if !draft.nextPins.isEmpty, let next = Self.nextDay(after: day) {
            let there = record(for: next).tasks
            r.accepted[i].late = draft.nextPins.compactMap { p in there.first { $0.id == p.taskID }.map { LateRecord(task: $0, lock: p) } }
        }
        days[day.description] = r
    }


    private mutating func noteNextPlan(of revisionID: RevisionID, on day: LocalDay, next: LocalDay) {
        guard var r = days[day.description], let i = r.accepted.indices.last, r.accepted[i].revisionID == revisionID.rawValue,
              let left = r.accepted[i].left, let plan = record(for: next).accepted.last?.revisionID else { return }
        r.accepted[i].left = left.map { l in
            var l = l
            if l.there != nil { l.nextPlan = plan }
            return l
        }
        days[day.description] = r
    }



    static let planTaskLookBack = 8




    func hasOnlyPlanLock(_ t: TaskRecord, on day: LocalDay) -> Bool {
        let r = record(for: day)
        guard DayIntent.isOwnPlanWork(t.id), !r.completed.contains(where: { $0.taskID == t.id }),
              let lock = r.locks.first(where: { $0.taskID == t.id }),
              let made = r.accepted.first(where: { $0.input.tasks.contains { $0.id == t.id } }) else { return false }
        return made.input.locks.contains(lock) && !changedByHand(t, on: day)
            && !carriedStudy(on: day).contains { $0.id == t.id }
    }







    public func isUntouchedPlanTask(_ task: TaskRecord, on day: LocalDay) -> Bool {
        guard DayIntent.isPlanTaskID(task.id) else { return false }
        let r = record(for: day)
        guard !r.completed.contains(where: { $0.taskID == task.id }),
              !r.locks.contains(where: { $0.taskID == task.id }) || hasOnlyPlanLock(task, on: day),
              !(r.ownerUnticked ?? []).contains(task.id),
              let saved = r.accepted.lazy.compactMap({ ($0.input.tasks + ($0.untimed ?? [])).first { $0.id == task.id } }).first,
              saved == task
        else { return false }
        let from = (try? day.adding(days: -Self.planTaskLookBack))?.description ?? day.description
        for (key, other) in days where key >= from && key < day.description {
            if other.tasks.contains(where: { $0.id == task.id })
                || other.completed.contains(where: { $0.taskID == task.id })
                || other.accepted.contains(where: { $0.input.tasks.contains { $0.id == task.id } }) {
                return false
            }
        }
        return true
    }




    public static let aheadNowMinute = MinuteRange.rolloverMinute



    public static func canPlanAhead(_ day: LocalDay, today: LocalDay) -> Bool {
        (try? AheadPlan.checkDay(day, today: today)) != nil
    }


    public static func planDateWarning(for day: LocalDay, today: LocalDay) -> String? {
        if day < today { return "Bu plan geçmiş bir gün içindi. Bugüne uygulanmadı." }
        if day == today || canPlanAhead(day, today: today) { return nil }
        return "En çok \(AheadPlan.maxDaysAhead) gün sonrasına plan eklenebilir."
    }




    @discardableResult
    public mutating func changeAhead(on day: LocalDay, today: LocalDay, operationID: OperationID,
                                     revisionID: RevisionID = RevisionID(UUID()), calendar: CalendarBusy = .none,
                                     _ change: (inout CoachPilotState) throws -> Bool) throws -> Bool {
        try AheadPlan.checkDay(day, today: today)
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        var copy = self
        guard try change(&copy) else { return false }
        if copy.record(for: day).accepted.last?.carried == true {

            try copy.replanNext(day, calendar: calendar)
            copy.remember(operationID)
        } else if copy.hasOwnPlan(on: day) {
            let input = try copy.previewInput(for: day, nowMinute: Self.aheadNowMinute, calendar: calendar)
            _ = try copy.accept(input, on: day, operationID: operationID, revisionID: revisionID, calendar: calendar)
        } else {

            copy.remember(operationID)
        }
        self = copy
        return true
    }



    @discardableResult
    public mutating func removeAheadWork(_ ids: Set<UUID>, on day: LocalDay, today: LocalDay, operationID: OperationID,
                                         calendar: CalendarBusy = .none) throws -> Bool {


        let copies = record(for: day).tasks.filter { ids.contains($0.id) && $0.routine == true }.map(\.id)
        return try changeAhead(on: day, today: today, operationID: operationID, calendar: calendar) { s in
            var changed = false
            for id in ids where s.record(for: day).fixed.contains(where: { $0.id == id }) {
                changed = s.change(day, OperationID(UUID())) { r in Self.clear(id, in: &r) } || changed
            }
            let tasks = s.record(for: day).tasks.map(\.id).filter(ids.contains)
            if !tasks.isEmpty {
                s.markSkipped(copies, on: day, today: today)
                changed = s.removeTasks(tasks.map { RecordID($0) }, on: day, routineCopies: [], operationID: OperationID(UUID())) || changed
            }
            return changed
        }
    }



    @discardableResult
    public mutating func moveAhead(_ id: UUID, to start: Int, on day: LocalDay, today: LocalDay, operationID: OperationID,
                                   calendar: CalendarBusy = .none) throws -> Bool {
        guard let task = record(for: day).tasks.first(where: { $0.id == id }) else { throw CoachPilotError.unknownTask }
        let range: MinuteRange
        do { range = try MinuteRange(start: start, end: start + task.minutes) } catch { throw CoachPilotError.invalidRecord("lock") }
        var copy = self
        let changed = try copy.changeAhead(on: day, today: today, operationID: operationID, calendar: calendar) { s in
            s.change(day, OperationID(UUID())) { r in
                r.locks.removeAll { $0.taskID == id }
                r.locks.append(TimedRecord(taskID: id, start: range.start, end: range.end))
                for i in r.tasks.indices where r.tasks[i].id == id { r.tasks[i].untimed = nil }
            }
        }
        if !copy.hasOwnPlan(on: day) {


            let taken = copy.record(for: day).locks.filter { $0.taskID != id }.map { ($0.start, $0.end) }
                + copy.fixedBlocks(on: day).map { ($0.start, $0.end) } + calendar.entries.map { ($0.start, $0.end) }
            guard !taken.contains(where: { $0.0 < range.end && range.start < $0.1 }) else { throw CoachPilotError.invalidRecord("move") }
        } else if let plan = try copy.acceptedPlan(for: day), plan.items.first(where: { $0.taskID.rawValue == id })?.range.start != start { throw CoachPilotError.invalidRecord("move") }
        self = copy
        return changed
    }


    public static func nextDay(after today: LocalDay) -> LocalDay? { try? today.adding(days: 1) }
















    public mutating func confirmAhead(_ draft: DayDraft, shown: InputRecord, for day: LocalDay, today: LocalDay,
                                      routineCopies: [TaskRecord] = [], routineOperation: OperationID,
                                      draftOperation: OperationID, acceptOperation: OperationID,
                                      revisionID: RevisionID, calendar: CalendarBusy = .none,
                                      nextCalendar: CalendarBusy = .none) throws -> Bool {
        guard Self.canPlanAhead(day, today: today) else { throw CoachPilotError.dayChanged }
        if appliedOperations.contains(draftOperation.rawValue) && appliedOperations.contains(acceptOperation.rawValue) {
            return false
        }
        guard draft.blockingConflict == nil else { throw CoachPilotError.stalePreview }
        try checkCalendarChanges(draft, on: day, after: Self.aheadNowMinute, calendar: calendar)
        if let routine {
            let there = Set(record(for: day).tasks.map(\.id))
            let due = withoutDrumsCopies(routine.due(on: day, skip: skippedCopies(on: day).union(there)), on: day)
            guard due == routineCopies.filter({ !there.contains($0.id) }) else { throw CoachPilotError.stalePreview }
        }
        var copy = self
        try copy.withAheadCopies(routineCopies, on: day, operationID: routineOperation)
        let listed = copy
        try checkCarried(draft, from: day, nextCalendar: nextCalendar)
        _ = try copy.apply(draft, on: day, operationID: draftOperation)
        copy.markSkipped(draft.skipping, on: day, today: today)
        _ = try copy.accept(shown, on: day, operationID: acceptOperation, revisionID: revisionID, calendar: calendar)
        copy.recordReplacement(draft, on: day, revisionID: revisionID, before: listed)
        copy.recordStudyParts(draft, on: day, revisionID: revisionID, before: self)
        if !draft.nextPins.isEmpty || !draft.recalling.isEmpty, let next = Self.nextDay(after: day) {
            try copy.replanNext(next, calendar: nextCalendar)
            copy.noteNextPlan(of: revisionID, on: day, next: next)
        }
        self = copy
        return true
    }



    public mutating func withAheadCopies(_ copies: [TaskRecord], on day: LocalDay, operationID: OperationID) throws {
        let there = Set(record(for: day).tasks.map(\.id))
        let missing = copies.filter { !there.contains($0.id) }
        guard !missing.isEmpty else { return }
        _ = try addRoutineCopies(missing, on: day, operationID: operationID)
    }
}

extension CoachPilotState {



    public static func sameFixedName(_ a: String, _ b: String) -> Bool {
        let x = TaskShaping.matchKey(a)
        return !x.isEmpty && x == TaskShaping.matchKey(b)
    }

}


private extension CalendarBusy {


    func conflictingMinute(for block: CoachPilotState.BlockRecord, after now: Int) -> Int? {
        guard block.end > now else { return nil }
        var matched = false
        for event in entries where event.end > now && event.start < block.end && block.start < event.end {
            if !matched, block.start == event.start, block.end == event.end, block.title == event.title {
                matched = true
                continue
            }
            return max(block.start, event.start)
        }
        return nil
    }
}
