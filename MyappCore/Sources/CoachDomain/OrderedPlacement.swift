import Foundation
import SharedKernel









enum OrderedPlacement {

    static let drumsLatestEnd = 20 * 60


    static func workoutLatestEnd(_ rules: Int) -> Int { rules >= 7 ? 24 * 60 : 24 * 60 + 30 }

    static let dinnerSoonMinutes = 90


    static let mealRoom = 19 * 60 + 30

    static let step = 5


    struct Taken {
        let range: MinuteRange
        var study = false

        var fixed = false

        var away = false
        var kind: TimedKind?
    }


    static func clearance(_ a: Taken, _ b: Taken, gap: Int) -> Int {
        if a.fixed && b.fixed { return 0 }
        if b.fixed { return gap }
        if a.fixed { return a.away ? 0 : gap }
        func rests(_ t: Taken) -> Bool { t.kind == .dinner || t.kind == .snack }
        if rests(a) || rests(b) || (a.kind == .workout && b.kind == .shower) { return 0 }
        return gap
    }


    static func studyStretches(_ taken: [Taken], first: Int, last: Int, gap: Int) -> [(start: Int, end: Int)] {
        let probe = Taken(range: MinuteRange(checkedStart: 0, end: 1), study: true)
        var out: [(start: Int, end: Int)] = [], cursor = first
        for t in taken.sorted(by: { ($0.range.start, $0.range.end) < ($1.range.start, $1.range.end) }) {
            let end = min(t.range.start - clearance(probe, t, gap: gap), last)
            if end > cursor { out.append((cursor, end)) }
            cursor = max(cursor, t.range.end + clearance(t, probe, gap: gap))
        }
        if last > cursor { out.append((cursor, last)) }
        return out
    }




    static func pack(_ lengths: [Int], into rooms: [Int], gap: Int) -> [Int]? {
        let order = lengths.indices.sorted { (-lengths[$0], $0) < (-lengths[$1], $1) }
        var place = [Int](repeating: 0, count: lengths.count), rooms = rooms
        var dead = Set<[Int]>()
        func go(_ n: Int) -> Bool {
            guard n < order.count else { return true }
            let state = [n] + rooms.sorted()

            guard !dead.contains(state), dead.count < 20_000 else { return false }
            var tried = Set<Int>()
            for r in rooms.indices where rooms[r] >= lengths[order[n]] && tried.insert(rooms[r]).inserted {
                let was = rooms[r]
                rooms[r] -= lengths[order[n]] + gap
                place[order[n]] = r
                if go(n + 1) { return true }
                rooms[r] = was
            }
            dead.insert(state)
            return false
        }
        return go(0) ? place : nil
    }

    static func place(_ ranked: [PlanTask], input: PlanningInput, blocks: [ProtectedBlock], locks: [LockedPlacement],
                      remaining capacity: Int) -> (scheduled: [PlannedItem], overflow: [OverflowItem], considered: [RecordID]) {
        let rules = input.timeRules.flatMap { $0.enabled ? $0 : nil }


        let earliest = roundedUp(max(input.window.start + (rules?.wakeBufferMinutes ?? 0), input.notBefore))
        let studyIDs = Set(input.tasks.filter { $0.module == .study }.map(\.id))
        let kinds = Dictionary(input.tasks.map { ($0.id, $0.timedKind) }, uniquingKeysWith: { a, _ in a })
        var taken = blocks.map { b in
            b.kind == .completed ? Taken(range: b.range, study: studyIDs.contains(b.id), kind: kinds[b.id] ?? nil)
                : Taken(range: b.range, fixed: true, away: b.id.rawValue == DayOuting.blockID)
        } + locks.map { Taken(range: $0.range, study: studyIDs.contains($0.taskID), kind: kinds[$0.taskID] ?? nil) }
        var remaining = capacity
        var spots: [RecordID: MinuteRange] = [:]
        var why: [RecordID: OverflowReason] = [:]


        func dayEnd(_ task: PlanTask) -> Int { task.addedAtNight ? MinuteRange.maxEnd : input.window.end }

        func fits(_ start: Int, _ task: PlanTask, _ study: Bool) -> Bool {
            guard let range = try? MinuteRange(start: start, end: start + task.durationMinutes),
                  range.end <= dayEnd(task) else { return false }
            if !study, let only = input.studyOnly, only.overlaps(range) { return false }
            let mine = Taken(range: range, study: study, kind: task.timedKind)
            return taken.allSatisfy { other in
                if other.range.overlaps(range) { return false }
                return other.range.end <= range.start ? range.start - other.range.end >= clearance(other, mine, gap: input.gapMinutes)
                    : other.range.start - range.end >= clearance(mine, other, gap: input.gapMinutes)
            }
        }

        func start(_ task: PlanTask, study: Bool, latestEnd: Int, near goal: Int? = nil) -> Int? {
            let last = min(latestEnd, dayEnd(task)) - task.durationMinutes
            guard earliest <= last else { return nil }
            var candidates = Array(stride(from: earliest, through: last, by: step))

            for t in taken { candidates += [t.range.end, t.range.end + input.gapMinutes] }
            candidates = candidates.filter { $0 >= earliest && $0 <= last }
            let ordered = goal.map { g in candidates.sorted { (abs($0 - g), $0) < (abs($1 - g), $1) } } ?? candidates.sorted()
            return ordered.first { fits($0, task, study) }
        }
        func put(_ task: PlanTask, at start: Int, study: Bool) {
            let range = MinuteRange(checkedStart: start, end: start + task.durationMinutes)
            taken.append(Taken(range: range, study: study, kind: task.timedKind))
            spots[task.id] = range
            if input.limitByCapacity { remaining -= task.durationMinutes }
        }

        var considered: [RecordID] = []
        var open: [PlanTask] = []
        for task in ranked {
            guard task.tier.isIncluded(in: input.level) else { why[task.id] = .notInLevel; continue }
            considered.append(task.id)
            if input.dayType == .lowEnergy, task.module != .study, task.tier != .minimum { why[task.id] = .tiredDay; continue }
            open.append(task)
        }
        func kind(_ k: TimedKind) -> [PlanTask] { rules == nil ? [] : open.filter { $0.timedKind == k } }
        let special = Set((kind(.workout) + kind(.shower) + kind(.drums) + kind(.dinner) + kind(.snack)).map(\.id))
        func fail(_ task: PlanTask, _ reason: OverflowReason = .noFreeSlot) { why[task.id] = reason }
        func enough(_ task: PlanTask) -> Bool {
            if task.durationMinutes <= remaining { return true }
            fail(task, .capacityExceeded)
            return false
        }


        var showers = kind(.shower)
        var drumsPlaced = false
        let workoutEnd = workoutLatestEnd(input.rules)
        func placeDrums() {
            for task in kind(.drums) where enough(task) {
                if let at = start(task, study: false, latestEnd: drumsLatestEnd) { put(task, at: at, study: false) }
                else { fail(task, .tooLate) }
            }
        }
        func placeSport() {
        for task in kind(.workout) where enough(task) {
            let shower = showers.first
            let length = task.durationMinutes + (shower?.durationMinutes ?? 0)
            let joined = shower.flatMap { s in try? PlanTask(id: s.id, module: s.module, durationMinutes: length, priority: 0, tier: s.tier, timedKind: .workout) }


            if let joined, let shower, length <= remaining,
               let at = start(joined, study: false, latestEnd: min(workoutEnd + shower.durationMinutes, input.window.end)) {
                put(task, at: at, study: false)
                put(shower, at: at + task.durationMinutes, study: false)
                showers.removeFirst()
            } else if let at = start(task, study: false, latestEnd: workoutEnd) {
                put(task, at: at, study: false)
            } else { fail(task) }
        }
        }
        let empty = (taken, remaining, spots, why, showers)
        placeSport()


        if input.rules >= 7, !kind(.drums).isEmpty, !kind(.workout).isEmpty {
            let sportFirst = (taken, remaining, spots, why, showers)
            placeDrums()
            if kind(.drums).contains(where: { why[$0.id] == .tooLate }) {
                let withSport = kind(.drums).filter { spots[$0.id] != nil }.count
                (taken, remaining, spots, why, showers) = empty
                placeDrums()
                placeSport()

                let all = kind(.workout).allSatisfy { spots[$0.id] != nil || sportFirst.2[$0.id] == nil } && showers.count <= sportFirst.4.count
                    && kind(.drums).filter { spots[$0.id] != nil }.count > withSport
                if !all { (taken, remaining, spots, why, showers) = sportFirst } else { drumsPlaced = true }
            } else { (taken, remaining, spots, why, showers) = sportFirst }
        }

        if input.rules >= 7, let sport = kind(.workout).first, !kind(.workout).contains(where: { spots[$0.id] != nil }) {
            for task in showers { fail(task, why[sport.id] ?? .noFreeSlot) }
            showers = []
        }
        for task in showers where enough(task) {
            if let at = start(task, study: false, latestEnd: Int.max) { put(task, at: at, study: false) } else { fail(task) }
        }
        if !drumsPlaced { placeDrums() }

        let dinnerAt = input.rules >= 7 ? mealRoom : rules.map { $0.dinnerStart } ?? 0
        for task in kind(.dinner) where enough(task) {

            let home = max(earliest, taken.filter(\.away).map(\.range.end).max() ?? 0)
            let at0 = home >= dinnerAt - dinnerSoonMinutes ? home : dinnerAt
            if let at = start(task, study: false, latestEnd: Int.max, near: at0) { put(task, at: at, study: false) }
            else { fail(task) }
        }



        let latest = input.studyLatestEnd ?? Int.max
        let allLessons = open.filter { $0.module == .study && !special.contains($0.id) }
        let lessons = allLessons.filter { !$0.addedAtNight }
        let before = (taken, remaining)
        for task in lessons where enough(task) {
            if let at = start(task, study: true, latestEnd: latest) { put(task, at: at, study: true) } else { fail(task) }
        }
        if lessons.contains(where: { why[$0.id] == .noFreeSlot }) {
            let stretches = studyStretches(before.0, first: earliest, last: min(latest, input.window.end), gap: input.gapMinutes)
            let rooms = stretches.map { $0.end - $0.start }

            var kept: [PlanTask] = [], spent = 0, places: [Int] = []
            for task in lessons where task.durationMinutes <= before.1 - spent {
                guard let fit = pack((kept + [task]).map(\.durationMinutes), into: rooms, gap: input.gapMinutes) else { continue }
                kept.append(task); places = fit
                spent += input.limitByCapacity ? task.durationMinutes : 0
            }
            if Set(kept.map(\.id)) != Set(lessons.map(\.id).filter { spots[$0] != nil }) {
                (taken, remaining) = before
                for task in lessons { spots[task.id] = nil; why[task.id] = nil }
                var at = stretches.map(\.start)
                for (task, r) in zip(kept, places) {
                    put(task, at: at[r], study: true)
                    at[r] += task.durationMinutes + input.gapMinutes
                }
                for task in lessons where spots[task.id] == nil && enough(task) { fail(task) }
            }
        }
        for task in allLessons where task.addedAtNight && enough(task) {
            if let at = start(task, study: true, latestEnd: Int.max) { put(task, at: at, study: true) } else { fail(task) }
        }

        for task in kind(.snack) where enough(task) {
            if let at = start(task, study: false, latestEnd: Int.max, near: max(earliest, 16 * 60 + 30)) { put(task, at: at, study: false) }
            else { fail(task) }
        }
        for task in open where task.module != .study && !special.contains(task.id) && enough(task) {
            if let at = start(task, study: false, latestEnd: Int.max) { put(task, at: at, study: false) } else { fail(task) }
        }

        let scheduled = ranked.compactMap { t in spots[t.id].map { PlannedItem(taskID: t.id, range: $0, origin: .scheduled) } }
        let overflow = ranked.compactMap { t in why[t.id].map { OverflowItem(taskID: t.id, reason: $0) } }
        return (scheduled, overflow, considered)
    }

    static func roundedUp(_ minute: Int) -> Int { (minute + step - 1) / step * step }
}
