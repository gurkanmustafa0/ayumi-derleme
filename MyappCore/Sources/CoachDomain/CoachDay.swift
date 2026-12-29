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
                              placeKnown: Bool, asked: Bool) -> WeekSport {
        if doneToday { return .notNeeded }
        if refused { return .refused }
        if asked { return .write(forced: false) }
        guard let done else { return .unknown }
        let need = target - done
        guard need > 0 else { return .notNeeded }
        let daysLeft = 8 - day.isoWeekday
        if need >= daysLeft { return .write(forced: true) }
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
        func counted(_ can: [Bool]) -> [Int] { can.reduce(into: [0]) { $0.append($0.last! + ($1 ? 1 : 0)) } }
        counts[rooms.count] = counted((0...total).map { $0 == 0 })
        func can(_ n: Int, _ room: Int, then next: Int) -> Bool {
            guard n >= 0 else { return false }
            if counts[next][n + 1] > counts[next][n] { return true }
            return sums(room).contains { r in
                r.lowerBound <= n && counts[next][n - r.lowerBound + 1] > counts[next][max(n - r.upperBound, 0)]
            }
        }
        for i in rooms.indices.reversed() { counts[i] = counted((0...total).map { can($0, rooms[i], then: i + 1) }) }

        func next(_ n: Int, _ first: Int, _ room: Int, _ limit: Int) -> (at: Int, size: Int)? {
            for i in first..<rooms.count {
                let free = i == first ? room : rooms[i], top = min(limit, free, n)
                guard top >= shortest else { continue }
                let sizes = (shortest...top).reversed()
                for size in sizes.filter({ $0 % step == 0 }) + sizes.filter({ $0 % step != 0 })
                where can(n - size, free - size - gap, then: i + 1) { return (i, size) }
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
    static let mealMinutes = 40
    static let showerMinutes = 35





    public func coachedDay(on day: LocalDay, in state: CoachPilotState, nowMinute: Int, ownerText: String?,
                           facts: CoachDayFacts, studyTimerRunning: Bool = false, calendar: CalendarBusy = .none,
                           nextCalendar: CalendarBusy = .none,
                           makeID: () -> UUID = { UUID() }) throws -> CoachedDay {
        try validate()
        let r = state.record(for: day)
        let sick = energy == "hasta"
        var notes: [String] = [], assumptions: [String] = []
        var question: String?


        var patch = DayPatch(woke: r.woke, outing: r.outing, refused: r.refused ?? [], form: r.form.flatMap(PlanForm.init(rawValue:)) ?? .timed)
        if let woke { patch.woke = try Self.minute(woke) }
        if let form { patch.form = PlanForm(rawValue: form) ?? .timed }
        let cameBack = back == true || (place == "ev" && (r.outing.map { nowMinute >= $0.start } ?? false))
        if cameBack { patch.outing = nil }
        if !cameBack, place != nil && place != "ev" || returnBy != nil || returnFrom != nil {
            let kind: DayOuting.Kind = place == "staj" ? .internship : place == "kutuphane" ? .library : .other
            let start = try leave.map(Self.minute) ?? max(nowMinute, 0)
            let first = try returnFrom.map(Self.minute), last = try returnBy.map(Self.minute)
            if let latest = last ?? first {
                let outing = DayOuting(kind: kind, start: start, earliest: min(first ?? latest, latest), latest: max(first ?? latest, latest),
                                       breakStart: try breakFrom.map(Self.minute), breakEnd: try breakTo.map(Self.minute), travel: travel)
                do { try outing.validate() } catch { throw Problem.fixedOrder(kind.title) }
                patch.outing = outing
            } else if fixed.isEmpty {
                question = "Eve yaklaşık kaçta dönersin?"
            }
        }
        for (answer, what) in [(workout, DayRefusal.workout), (drums, DayRefusal.drums)] {
            if answer == "hayir", !patch.refused.contains(what.rawValue) { patch.refused.append(what.rawValue) }
            if answer == "evet" { patch.refused.removeAll { $0 == what.rawValue } }
        }
        if studyMinutes == 0 { if !patch.refused.contains(DayRefusal.study.rawValue) { patch.refused.append(DayRefusal.study.rawValue) } }
        else if studyMinutes != nil { patch.refused.removeAll { $0 == DayRefusal.study.rawValue } }


        let doneIDs = Set(r.completed.map(\.taskID))
        let openTasks = r.tasks.filter { !doneIDs.contains($0.id) && !postpone.map(TaskShaping.matchKey).contains(TaskShaping.matchKey($0.title)) }
        let life = Codes.module(.life)
        func kind(_ title: String) -> TimedKind? { TaskShaping.timedKind(forTitle: title, module: .life) }
        func openHas(_ k: TimedKind) -> Bool { openTasks.contains { $0.module == life && kind($0.title) == k } }
        let fixedTitles = state.fixedBlocks(on: day).map(\.title) + fixed.map(\.title)
        func fixedHas(_ k: TimedKind) -> Bool { fixedTitles.contains { kind($0) == k } }
        let workoutDone = facts.workoutDone || r.tasks.contains { doneIDs.contains($0.id) && kind($0.title) == .workout }
        let drumsDone = facts.drumsMinutes > 0 || r.tasks.contains { doneIDs.contains($0.id) && kind($0.title) == .drums }


        let said = TaskShaping.words(ownerText ?? "")
        var wanted: [Task] = []
        var haveMeal = facts.mainMealDone || openHas(.dinner) || fixedTitles.contains { Self.isMeal($0) }
            || patch.outing?.breakStart != nil
        for t in tasks {
            if t.area == "yasam" {
                if Self.isWalk(t.title), !said.contains(where: { Self.walkWords.contains(where: $0.hasPrefix) }) { continue }
                switch kind(t.title) {
                case .workout?:
                    if workoutDone || openHas(.workout) || fixedHas(.workout) { continue }
                case .drums?:
                    if drumsDone { notes.append("Bateri bugün yapıldı; yeniden yazmadım."); continue }
                    if fixedHas(.drums) { notes.append("Bugün bateri dersi var; ikinci çalışma eklemedim."); continue }
                    if openHas(.drums) { continue }
                default: break
                }
                if Self.isMeal(t.title) {
                    if haveMeal { continue }
                    haveMeal = true
                }
            }
            wanted.append(t)
        }
        func wants(_ k: TimedKind) -> Bool { wanted.contains { $0.area == "yasam" && kind($0.title) == k } }
        func refuses(_ what: DayRefusal) -> Bool { patch.refused.contains(what.rawValue) }
        if refuses(.workout) { wanted.removeAll { $0.area == "yasam" && kind($0.title) == .workout } }
        if refuses(.drums) { wanted.removeAll { $0.area == "yasam" && kind($0.title) == .drums } }

        let sport = WeekSport.decide(done: facts.weekWorkouts, target: facts.weekTarget, day: day, doneToday: workoutDone,
                                     refused: refuses(.workout), placeKnown: place != nil || r.outing != nil,
                                     asked: workout == "evet" || wants(.workout) || openHas(.workout) || fixedHas(.workout))
        let tired = energy == "yorgun" || (energy == nil && r.dayType == Codes.dayType(.lowEnergy))
        var addedSport = false
        if !sick, !tired || workout == "evet", !wants(.workout), !openHas(.workout), !fixedHas(.workout) {
            switch sport {
            case .write(let forced):
                wanted.append(Task(title: Self.workoutTitle, minutes: 60, area: "yasam"))
                addedSport = true
                if let done = facts.weekWorkouts {
                    notes.append("Spor bu hafta \(done)/\(facts.weekTarget)"
                        + (forced ? "; hedef için kalan her gün gerekli, bugün de yazdım." : "; bugüne yazdım."))
                }
            case .ask(let behind):
                if question == nil {
                    question = "Spora bugün gidiyor musun?"
                    if behind, let done = facts.weekWorkouts {
                        notes.append("Spor \(done)/\(facts.weekTarget); bugünü boş geçersen kalan günlerin hepsine gitmen gerekir. Bence git.")
                    }
                }
            case .notNeeded, .refused, .unknown: break
            }
        }
        let hasSport = wants(.workout) || openHas(.workout)
        if hasSport, !tasks.contains(where: { kind($0.title) == .shower }), !openHas(.shower) {
            wanted.append(Task(title: facts.smoothie.map { "Duş ve " + $0 } ?? "Duş", minutes: Self.showerMinutes, area: "yasam", must: false))
        }
        let atHome = place == "ev" || cameBack || (place == nil && patch.outing == nil)
        if !sick, !tired, place == "ev", !drumsDone, !refuses(.drums), !wants(.drums), !openHas(.drums), !fixedHas(.drums) {
            wanted.append(Task(title: CoachPilotState.drumsTitle, minutes: 60, area: "yasam"))
        }

        let homeFrom = max(patch.outing.map { $0.kind == .library ? $0.latest : $0.latest } ?? nowMinute, nowMinute)
        if !haveMeal, atHome || patch.outing?.kind != .library, homeFrom <= 21 * 60 + 30, homeFrom < 23 * 60 {
            wanted.append(Task(title: "Akşam yemeği", minutes: Self.mealMinutes, area: "yasam", must: true))
        }
        if let snack = facts.snack, atHome, !openHas(.snack), !wants(.snack), kind(snack) == .snack, nowMinute < 18 * 60 {
            wanted.append(Task(title: snack, minutes: 10, area: "yasam", must: true))
        }



        let study = Codes.module(.study)
        let ownLessons = wanted.contains { $0.area == "tus" }
        var goal: Int?


        let nightLoose = state.nightStudy(facts, on: day)
        let openNight = Set(state.carriedStudy(on: day).map(\.id)).subtracting(doneIDs)
        let nightMinutes = state.carriedStudy(on: day).filter { doneIDs.contains($0.id) }.reduce(0) { $0 + $1.minutes } + nightLoose
        if nightLoose > 0 { notes.append("05:00'ten sonra süren \(TodayText.duration(nightLoose)) gece çalışması bunun dışında; geceden sayıldı.") }
        if let s = studyMinutes {
            let verdict = StudyQuote.verdict(quote: studyQuote, minutes: s, ownerText: ownerText)
            if verdict == .accepted { goal = s + nightMinutes } else if let note = StudyQuote.note(verdict, claimed: s, quote: studyQuote) { notes.append(note) }
        }
        if goal == nil, !refuses(.study), !sick, !ownLessons {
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
            notes.append("Hastaysan bugün önce dinlen; spor ve bateri yazmadım. Şiddetli, ani ya da olağan dışı bir belirti varsa planı bırak, sağlık kuruluşuna başvur.")
        }
        let own = state.dayStudy(facts, on: day)
        let studied = nightMinutes + own.all
        if facts.studiedMinutes == nil { notes.append("Bugünkü ders süresinin tamamı bilinmiyor; kalan süreyi yalnız bilinen kısma göre hesapladım.") }


        patch.studyAsked = goal.map { max($0 - nightMinutes, 0) }

        patch.studyBefore = goal != nil ? nightLoose + own.beside : ownLessons && nightLoose > 0 ? nightLoose : nil
        patch.studyNight = (goal != nil || ownLessons) && facts.runs != nil ? nightLoose : nil


        var out = self
        out.tasks = wanted
        out.start = nil
        let from = max(nowMinute + (transfer ?? 0), try start.map(Self.minute) ?? 0)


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
                                             studyTimerRunning: studyTimerRunning, calendar: calendar, study: coached, makeID: makeID)
                draft.patch = patch
                draft.startMinute = from
                let leaving = Set(draft.moving + draft.skipping + draft.replacing + Array(draft.resizing.keys) + draft.pins.map(\.taskID))
                draft.pins += underway.filter { !leaving.contains($0.taskID) }
                return (draft, try state.previewing(draft, on: day, nowMinute: nowMinute, calendar: calendar).plan)
            }
            func isStudy(_ draft: DayDraft, _ id: RecordID) -> Bool {
                (draft.tasks + r.tasks).contains { $0.id == id.rawValue && $0.module == study }
            }
            let (bare, skeleton) = try make([])
            guard let goal else { return (bare, 0, 0, true) }
            let lessons = skeleton.items.filter { isStudy(bare, $0.taskID) && !openNight.contains($0.taskID.rawValue) }
            let kept = lessons.reduce(0) { $0 + $1.range.duration }
            let missing = max(goal - studied - kept, 0)
            guard missing > 0 else { return (bare, kept, 0, true) }
            let free = Self.freeStudyTime(skeleton, from: from, woke: patch.woke, until: bare.until, state: state, tasks: r.tasks + bare.tasks)
            let cut = StudyFit.pieces(missing, beside: lessons.filter { $0.origin == .scheduled }.map(\.range.duration),
                                         rooms: free.map { $0.end - $0.start }, gap: CoachPilotState.planBreakMinutes)
            var pieces = cut.pieces, exact = cut.exact
            while true {
                let (draft, plan) = try make(pieces)


                let placed = plan.items.filter { isStudy(draft, $0.taskID) && !openNight.contains($0.taskID.rawValue) }.reduce(0) { $0 + $1.range.duration }
                if placed == kept + pieces.reduce(0, +) || pieces.isEmpty { return (draft, placed, goal - studied - placed, exact) }
                pieces.removeLast()
                exact = false
            }
        }
        var best = try attempt(out, patch)
        func shrinkDrums(to minutes: Int?) -> Bool {
            var changed = false
            if let i = out.tasks.firstIndex(where: { $0.area == "yasam" && kind($0.title) == .drums }) {
                if let minutes { if out.tasks[i].minutes > minutes { out.tasks[i].minutes = minutes; changed = true } }
                else { out.tasks.remove(at: i); changed = true }
            }
            for t in openTasks where t.module == life && kind(t.title) == .drums && !doneIDs.contains(t.id) {
                if let minutes {
                    if t.minutes > minutes, !out.resize.contains(where: { TaskShaping.matchKey($0.title) == TaskShaping.matchKey(t.title) }) {
                        out.resize.append(Resize(title: t.title, minutes: minutes)); changed = true
                    }
                } else if !out.postpone.contains(t.title) {
                    out.resize.removeAll { TaskShaping.matchKey($0.title) == TaskShaping.matchKey(t.title) }
                    out.postpone.append(t.title); changed = true
                }
            }
            return changed
        }
        if best.short > 0, drums != "evet" {
            for minutes in [45, nil] as [Int?] where best.short > 0 {
                let before = out
                guard shrinkDrums(to: minutes) else { continue }
                let next = try attempt(out, patch)
                if next.short < best.short {
                    best = next
                    notes.append(minutes == nil ? "Ders sığsın diye bateriyi bugünden çıkardım." : "Ders sığsın diye bateriyi 45 dakikaya indirdim.")
                } else { out = before }
            }
        }
        if best.short > 0, addedSport, workout != "evet", case .write(forced: false) = sport {
            var next = out
            next.tasks.removeAll { $0.area == "yasam" && [.workout, .shower].contains(kind($0.title)) }
            let tried = try attempt(next, patch)
            if tried.short < best.short {
                out = next; best = tried
                notes.removeAll { $0.hasPrefix("Spor bu hafta") }
                notes.append("Ders sığsın diye sporu bugün yazmadım; bu haftanın kalan günleri yetiyor.")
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
                notes.append("\(TodayText.duration(goal)) bugüne sığmıyor: \(studied > 0 ? "yapılanla birlikte " : "")\(TodayText.duration(total)) olur. Kalan \(TodayText.duration(best.short)) yarına aday; borç olarak eklenmez.")
                if !best.exact { notes.append("Gün çok parçalı; bütün yerleşimleri deneyemedim, biraz daha ders sığabilir.") }
            }
            if let outing = patch.outing, outing.isUncertain {
                var soon = patch
                soon.outing?.latest = outing.earliest
                early = try attempt(out, soon).placed
                if patch.form.showsTimes {
                    notes.append("Plan \(TodayText.clock(outing.latest)) dönüşe göre: ek \(TodayText.duration(best.placed)), toplam \(TodayText.duration(total)). \(TodayText.clock(outing.earliest)) dönersen ek \(TodayText.duration(early ?? 0)), toplam \(TodayText.duration(studied + (early ?? 0))). Dönünce yaz, gerçek saate göre kurarım.")
                }
            }
        }
        var draft = best.draft
        draft.notes = notes + draft.notes
        draft.assumptions = assumptions + draft.assumptions
        return CoachedDay(draft: draft, goal: goal, studied: studied, placed: best.placed, unplaced: best.short,
                          earlyPlaced: early, question: question)
    }

    static let walkWords = ["yuruyus", "yuru", "kardiyo", "kosu", "cardio"]
    static func isWalk(_ title: String) -> Bool {
        TaskShaping.words(title).contains { w in walkWords.contains(where: w.hasPrefix) }
    }


    static func isMeal(_ title: String) -> Bool {
        let w = TaskShaping.words(title)
        return w == ["yemek"] || zip(w, w.dropFirst()).contains { ["ogle", "aksam", "ana"].contains($0) && ($1.hasPrefix("yemeg") || $1.hasPrefix("ogun")) }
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
        let from = run.session.flatMap { record(for: day).timerLinks?[$0.uuidString] }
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
        guard let links = record(for: day).timerLinks, !links.isEmpty else { return }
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
        let lessons = carriedStudy(on: day)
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
                guard left[i] > 0, runs[i].session.flatMap({ record(for: day).timerLinks?[$0.uuidString] }) == nil else { return false }
                let tie = tie(t, runs[i], on: day)
                return tie == .same || (his && tie == .unknown && runs[i].ranges.isEmpty)
            }

            var free = left
            for d in days {

                var need = d.minutes - runs.filter { run in run.session.flatMap { record(for: day).timerLinks?[$0.uuidString] } == d.id }.reduce(0) { $0 + $1.minutes }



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
        let ticked = r.tasks.filter { $0.module == Codes.module(.study) && done.contains($0.id) && !night.contains($0.id) }.reduce(0) { $0 + $1.minutes }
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
