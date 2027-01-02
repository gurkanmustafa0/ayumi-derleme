import Foundation
import SharedKernel




extension CoachPilotState {









    public var holdsOwnerContent: Bool {
        var plainSettings = settings
        plainSettings.timeRules = nil
        if (ownerDefaults ?? []).contains(Self.wednesdayDrumsDefault) {


            let plain = Settings.pilotDefault.everyDay
            let takenOut = (ownerDefaults ?? []).contains(Self.wednesdayDrumsRemovedDefault)


            if plainSettings.everyDay == plain + Self.wednesdayDrumsBlocks {
                if takenOut { return true }
                plainSettings.everyDay = plain
            } else if plainSettings.everyDay == plain, !takenOut { return true }
        }
        if plainSettings != Settings.pilotDefault { return true }
        if let rules = settings.timeRules, rules != .ownerDefault { return true }
        if let theme, theme != ThemeBook() { return true }
        if let goals, goals != GoalBook() { return true }
        if let memory, !memory.isEmpty { return true }
        if let schoolStudy, !schoolStudy.isEmpty { return true }
        if !(routineSkipped ?? [:]).isEmpty || !(leftoversDismissed ?? [:]).isEmpty { return true }
        let drums = Self.defaultDrumsItem
        let items = routine?.items ?? []
        if !items.allSatisfy({ $0 == drums }) { return true }

        if (ownerDefaults ?? []).contains(Self.drumsRemovedDefault), !items.isEmpty { return true }


        if (ownerDefaults ?? []).contains(Self.drumsDefault), !(ownerDefaults ?? []).contains(Self.drumsRemovedDefault),
           !items.contains(drums) { return true }
        let made = DailyRoutine(items: [drums])
        for (key, record) in days {
            var bare = DayRecord()
            bare.tasks = record.tasks
            if record != bare { return true }
            guard let day = try? Self.day(fromKey: key) else { return true }

            if !record.tasks.isEmpty && record.tasks != made.due(on: day, skip: []) { return true }
        }
        return false
    }


    static var defaultDrumsItem: DailyRoutine.Item {
        DailyRoutine.Item(task: TaskRecord(id: drumsItemID, title: drumsTitle, minutes: drumsMinutes, priority: 5,
                                           tier: .normal, module: .life),
                          weekdays: DailyRoutine.everyDay)
    }










    public static func syncMerge(base: Data, local: Data, remote: Data) -> Data? {
        guard let b = try? CoachPilotSession.decode(base), let l = try? CoachPilotSession.decode(local),
              let r = try? CoachPilotSession.decode(remote) else { return nil }
        func pick<T: Equatable>(_ base: T, _ local: T, _ remote: T) -> T? {
            if local == remote { return local }
            if local == base { return remote }
            if remote == base { return local }
            return nil
        }
        var out = r
        guard let settings = pick(b.settings, l.settings, r.settings),
              let routine = pick(b.routine, l.routine, r.routine),
              let skipped = pick(b.routineSkipped, l.routineSkipped, r.routineSkipped),
              let dismissed = pick(b.leftoversDismissed, l.leftoversDismissed, r.leftoversDismissed),
              let goals = pick(b.goals, l.goals, r.goals),
              let defaults = pick(b.ownerDefaults, l.ownerDefaults, r.ownerDefaults),
              let away = pick(b.away, l.away, r.away) else { return nil }
        out.settings = settings
        out.routine = routine
        out.routineSkipped = skipped
        out.leftoversDismissed = dismissed
        out.goals = goals
        out.ownerDefaults = defaults
        out.away = away
        do {
            let school = try SchoolStudyLedger.joined(base: b.schoolStudy, local: l.schoolStudy, remote: r.schoolStudy)
            out.schoolStudy = school.isEmpty ? nil : school
        } catch { return nil }
        guard !oneNoteTwice(b, l, r) else { return nil }
        out.memory = CoachMemory.merged(base: b.memory, l.memory, r.memory)
        out.theme = ThemeBook.merged(base: b.theme, l.theme, r.theme)
        var days: [String: DayRecord] = [:]
        for key in Set(b.days.keys).union(l.days.keys).union(r.days.keys) {
            if let day = pick(b.days[key], l.days[key], r.days[key]) {
                if let day { days[key] = day }
            } else {
                let common = Set(l.appliedOperations).intersection(r.appliedOperations).subtracting(b.appliedOperations)
                guard let left = l.days[key], let right = r.days[key],
                      let day = joinedSuggestion(base: b.days[key] ?? DayRecord(), left, right, common: common)
                else { return nil }
                days[key] = day
            }
        }
        out.days = days
        out.appliedOperations = joinedOperations(base: b.appliedOperations, local: l.appliedOperations,
                                                 remote: r.appliedOperations)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(out), (try? CoachPilotSession.decode(data)) != nil else { return nil }
        return data
    }





    private static func joinedSuggestion(base: DayRecord, _ left: DayRecord, _ right: DayRecord,
                                         common: Set<UUID>) -> DayRecord? {
        let start = base.tasks.count
        let count = left.tasks.count - start
        guard !common.isEmpty, count > 0, count <= TaskShaping.blocks(for: 1440).count,
              left.tasks.count == right.tasks.count,
              let first = left.tasks.last?.createdAt, let second = right.tasks.last?.createdAt,

              first != second, (first >= 24 * 60) == (second >= 24 * 60) else { return nil }
        let ids = left.tasks.dropFirst(start).map(\.id)
        guard Set(ids).isDisjoint(with: base.tasks.map(\.id)),
              common.contains(where: { WorkCode.partIDs(count, origin: $0) == ids }) else { return nil }
        var stripped = left
        stripped.tasks.removeLast(count)

        stripped.typedBefore = base.typedBefore
        guard stripped == base else { return nil }
        var adjusted = right
        for i in start..<left.tasks.count {
            guard left.tasks[i].createdAt == first, right.tasks[i].createdAt == second else { return nil }
            adjusted.tasks[i].createdAt = first
        }
        adjusted.typedBefore = left.typedBefore
        guard adjusted == left else { return nil }
        var out = first < second ? left : right



        let earliest = max(min(first, second) - 1, 0)
        for (id, minute) in (left.typedBefore ?? [:]).merging(right.typedBefore ?? [:], uniquingKeysWith: min) {
            out.typedBefore = (out.typedBefore ?? [:]).merging([id: base.typedBefore?[id] ?? min(minute, earliest)]) { _, new in new }
        }
        return out
    }





    private static func oneNoteTwice(_ b: CoachPilotState, _ l: CoachPilotState, _ r: CoachPilotState) -> Bool { !twice(b, l, r).isEmpty }

    private static func twice(_ b: CoachPilotState, _ l: CoachPilotState, _ r: CoachPilotState) -> Set<UUID> {
        let was = Dictionary((b.memory?.thoughts ?? []).compactMap { t in t.turn.map { (t.id, $0) } }, uniquingKeysWith: { x, _ in x })
        let known = Set((b.memory?.thoughts ?? []).map(\.id))
        let notes = known.union((l.memory?.thoughts ?? []).map(\.id)).union((r.memory?.thoughts ?? []).map(\.id))

        return notes.filter { id in (was[id] == nil || was[id] == .done) && madeTwice(id, l, r) }
    }




    private static func answeredApart(_ b: CoachPilotState, _ l: CoachPilotState, _ r: CoachPilotState) -> Set<UUID> {
        Set((l.memory?.thoughts ?? []).filter { a in
            guard let c = r.memory?.thoughts?.first(where: { $0.id == a.id }) else { return false }
            let said = Thought.answers(a, c, base: b.memory?.thoughts?.first { $0.id == a.id })
            return Set(said.filter { $0 != Thought.all }).count == 2
        }.map(\.id))
    }

    private static func madeTwice(_ id: UUID, _ l: CoachPilotState, _ r: CoachPilotState) -> Bool {
        func turn(_ s: CoachPilotState) -> Thought.Turn? { s.memory?.thoughts?.first { $0.id == id }?.turn.flatMap { $0 == .done ? nil : $0 } }
        func work(_ s: CoachPilotState) -> [String: [TaskRecord]] {
            func mine(_ t: UUID) -> Bool { isWork(t, of: id) }
            return s.days.compactMapValues { d in
                let own = d.tasks.filter { mine($0.id) }
                return own.isEmpty && !d.fixed.contains { mine($0.id) } ? nil : own
            }
        }
        let here = work(l), there = work(r), a = turn(l), c = turn(r)
        let madeHere = a != nil || !here.isEmpty, madeThere = c != nil || !there.isEmpty
        guard madeHere, madeThere else { return false }
        return here != there || (a != nil && c != nil && a != c)
    }




    public static func notesMadeTwice(base: Data, local: Data, remote: Data) -> [String] {
        guard let b = try? CoachPilotSession.decode(base), let l = try? CoachPilotSession.decode(local), let r = try? CoachPilotSession.decode(remote) else { return [] }
        var left = twice(b, l, r).union(answeredApart(b, l, r))
        let named = [l, r, b].flatMap { $0.memory?.thoughts ?? [] }.filter { $0.text != Thought.goneText && left.remove($0.id) != nil }.map { $0.title(60) }
        return named + left.map { _ in Thought.goneText }
    }






    static func joinedOperations(base: [UUID], local: [UUID], remote: [UUID]) -> [UUID] {
        let inBase = Set(base)
        let kept = Set(local).union(remote)
        var seen = Set<UUID>()
        var operations = base.filter { kept.contains($0) && seen.insert($0).inserted }
        let localNew = local.filter { !inBase.contains($0) }
        let remoteNew = remote.filter { !inBase.contains($0) }
        var newestFirst: [UUID] = []
        var li = localNew.count, ri = remoteNew.count
        while li > 0 || ri > 0 {
            if li > 0 { li -= 1; newestFirst.append(localNew[li]) }
            if ri > 0 { ri -= 1; newestFirst.append(remoteNew[ri]) }
        }

        var placed = Set<UUID>()
        let fresh = newestFirst.filter { !seen.contains($0) && placed.insert($0).inserted }
        operations += fresh.reversed()
        return Array(operations.suffix(operationMemory))
    }
}
