import Foundation
import SharedKernel




extension CoachPilotState {
    public struct TimingObservation: Codable, Equatable, Sendable {
        public let revisionID: UUID
        public let plannedStart: Int
        public let plannedEnd: Int
        public let title: String
        public let module: String
        public let routineID: UUID?
        public let timeZoneID: String
        public let actualMinutes: Int
    }




    public static func supportsMeasuredTime(on day: LocalDay, in timeZone: TimeZone) -> Bool {
        guard let start = try? day.start(in: timeZone) else { return false }
        let end = start.addingTimeInterval(TimeInterval(MinuteRange.maxEnd * 60))
        if let next = timeZone.nextDaylightSavingTimeTransition(after: start.addingTimeInterval(-1)), next <= end {
            return false
        }
        let offset = timeZone.secondsFromGMT(for: start)

        return (0...MinuteRange.maxEnd).allSatisfy {
            timeZone.secondsFromGMT(for: start.addingTimeInterval(TimeInterval($0 * 60))) == offset
        }
    }



    @discardableResult
    public mutating func markDoneMeasured(_ taskID: RecordID, start: Int, end: Int,
                                         expectedRevision: UUID, expectedRange: MinuteRange,
                                         nowMinute: Int, on day: LocalDay, timeZone: TimeZone,
                                         operationID: OperationID) throws -> Bool {
        if appliedOperations.contains(operationID.rawValue) { return false }
        let r = record(for: day)
        if r.completed.contains(where: { $0.taskID == taskID.rawValue }) { return false }
        guard Self.supportsMeasuredTime(on: day, in: timeZone), end <= nowMinute,
              (try? MinuteRange(start: start, end: end)) != nil else {
            throw CoachPilotError.invalidRecord("measurement")
        }
        guard let accepted = r.accepted.last, accepted.revisionID == expectedRevision,
              let task = r.tasks.first(where: { $0.id == taskID.rawValue }),
              let oldTask = accepted.input.tasks.first(where: { $0.id == taskID.rawValue }),
              task == oldTask,
              let item = try acceptedPlan(for: day)?.items.first(where: { $0.taskID == taskID }),
              item.range == expectedRange else { throw CoachPilotError.stalePreview }
        let routineMatches = (routine?.items ?? []).filter {
            task.routine == true && task.module != "study" && DailyRoutine.taskID(item: $0.id, day: day) == taskID.rawValue
                && $0.task.title == task.title && $0.task.module == task.module
        }
        let observation = TimingObservation(revisionID: expectedRevision,
            plannedStart: expectedRange.start, plannedEnd: expectedRange.end,
            title: task.title, module: task.module,
            routineID: routineMatches.count == 1 ? routineMatches.first?.id : nil,
            timeZoneID: timeZone.identifier, actualMinutes: end - start)
        return change(day, operationID) { r in
            r.completed.append(TimedRecord(taskID: taskID.rawValue, start: start, end: end,
                                           observation: observation))
        }
    }




    @discardableResult
    public mutating func markDoneUnmeasuredFromSheet(_ taskID: RecordID, start: Int, end: Int,
                                                     on day: LocalDay, operationID: OperationID) throws -> Bool {
        try markDone(taskID, start: start, end: end, on: day, operationID: operationID)
    }




    private static func verifiedTimingObservation(_ c: TimedRecord, in r: DayRecord, day: LocalDay,
                                                   checkedZones: inout [String: Bool],
                                                   checkedPlans: inout [UUID: Set<TimingSlot>]) -> TimingObservation? {
        guard let o = c.observation, c.auto == nil,
              let actualRange = try? MinuteRange(start: c.start, end: c.end),
              o.actualMinutes == actualRange.duration,
              !o.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              r.accepted.filter({ $0.revisionID == o.revisionID }).count == 1,
              let revision = r.accepted.first(where: { $0.revisionID == o.revisionID }),
              let task = revision.input.tasks.first(where: { $0.id == c.taskID }),
              task.title == o.title, task.module == o.module,


              o.routineID.map({ task.routine == true && DailyRoutine.taskID(item: $0, day: day) == task.id }) ?? (task.routine != true),
              let range = try? MinuteRange(start: o.plannedStart, end: o.plannedEnd),
              range.duration == task.minutes else { return nil }
        if checkedZones[o.timeZoneID] == nil {
            checkedZones[o.timeZoneID] = TimeZone(identifier: o.timeZoneID).map { supportsMeasuredTime(on: day, in: $0) } ?? false
        }
        guard checkedZones[o.timeZoneID] == true else { return nil }
        if checkedPlans[o.revisionID] == nil {
            guard let input = try? Self.input(revision.input, day: day) else { return nil }
            checkedPlans[o.revisionID] = Set(DailyPlanner.plan(input).items.map {
                TimingSlot(taskID: $0.taskID.rawValue, range: $0.range)
            })
        }
        guard checkedPlans[o.revisionID]?.contains(TimingSlot(taskID: c.taskID, range: range)) == true else { return nil }
        return o
    }

    private struct TimingSlot: Hashable {
        let taskID: UUID
        let range: MinuteRange
    }

}



public struct RoutineTimingEvidence: Equatable, Sendable {



    public struct Identity: Hashable, Sendable {
        public let module: String
        public let routineID: UUID?
        public let titleKey: String

        fileprivate init(module: String, routineID: UUID?, title: String) {
            self.module = module
            self.routineID = routineID
            self.titleKey = TaskShaping.matchKey(title)
        }

        public func matchesAdHoc(title: String, module: String) -> Bool {
            self.module == module && routineID == nil && !titleKey.isEmpty
                && titleKey == TaskShaping.matchKey(title)
        }



        public func matchesRoutine(id: UUID, title: String, module: String) -> Bool {
            self.module == module && routineID == id && !titleKey.isEmpty
                && titleKey == TaskShaping.matchKey(title)
        }
    }

    public let identity: Identity
    public let title: String
    public let sampleCount: Int
    public let distinctDayCount: Int
    public let plannedMinutes: Int
    public let actualMinutes: Int
    public var averagePlannedMinutes: Double { Double(plannedMinutes) / Double(sampleCount) }
    public var averageActualMinutes: Double { Double(actualMinutes) / Double(sampleCount) }
    public var averageDifferenceMinutes: Double { averageActualMinutes - averagePlannedMinutes }



    public var learnedDurationMinutes: Int? {
        guard distinctDayCount >= 3, sampleCount >= 3, averageActualMinutes > 0 else { return nil }
        return Int(averageActualMinutes.rounded())
    }



    public var measuredDifferenceMinutes: Int { actualMinutes - plannedMinutes }



    public var suggestionMinutes: Int? {
        guard distinctDayCount >= 3, averageDifferenceMinutes >= 10 else { return nil }
        return Int(averageDifferenceMinutes.rounded())
    }
}

extension CoachPilotState {
    public func routineTimingEvidence(on days: [LocalDay]) -> [RoutineTimingEvidence] {
        struct Sample {
            var title: String
            var count = 0
            var days: Set<String> = []
            var planned = 0
            var actual = 0
        }
        var groups: [RoutineTimingEvidence.Identity: Sample] = [:]
        func groupKey(_ o: TimingObservation) -> RoutineTimingEvidence.Identity {
            .init(module: o.module, routineID: o.routineID, title: o.title)
        }
        for day in Set(days).sorted(by: { $0.description < $1.description }) {
            let r = record(for: day)



            guard (r.completed + r.locks + r.accepted.flatMap { $0.input.completed + $0.input.locks })
                    .filter({ !$0.isUntimed })
                    .allSatisfy({ (try? MinuteRange(start: $0.start, end: $0.end)) != nil }) else { continue }
            var checkedZones: [String: Bool] = [:]
            var checkedPlans: [UUID: Set<TimingSlot>] = [:]
            let measured = r.completed.filter { $0.observation != nil }
            for c in measured {
                guard let o = Self.verifiedTimingObservation(c, in: r, day: day,
                                    checkedZones: &checkedZones, checkedPlans: &checkedPlans),
                      o.module == "life" || o.module == "coach",
                      measured.filter({ $0.taskID == c.taskID }).count == 1,
                      !measured.contains(where: { $0.taskID != c.taskID && $0.start < c.end && c.start < $0.end })
                else { continue }
                let key = groupKey(o)

                guard measured.filter({ $0.observation.map(groupKey) == key }).count == 1 else { continue }
                let title = o.routineID == nil ? o.title + " (aynı adlı işler)" : o.title
                var sample = groups[key] ?? Sample(title: title)
                sample.count += 1
                sample.days.insert(day.description)
                sample.planned += o.plannedEnd - o.plannedStart
                sample.actual += o.actualMinutes
                groups[key] = sample
            }
        }
        return groups.keys.sorted {
            ($0.module, $0.routineID?.uuidString ?? "", $0.titleKey)
                < ($1.module, $1.routineID?.uuidString ?? "", $1.titleKey)
        }.compactMap { key in
            guard let s = groups[key] else { return nil }
            return RoutineTimingEvidence(identity: key, title: s.title, sampleCount: s.count, distinctDayCount: s.days.count,
                                         plannedMinutes: s.planned, actualMinutes: s.actual)
        }
    }
}




public struct MorningRoutineTimingRecommendation: Equatable, Sendable, Identifiable {
    public let day: LocalDay
    public let task: CoachPilotState.TaskRecord
    public let routineID: UUID
    public let evidence: RoutineTimingEvidence
    public let suggestedMinutes: Int
    public var id: UUID { task.id }
}

public struct MorningRoutineTimingChoice: Equatable, Sendable {
    public let recommendation: MorningRoutineTimingRecommendation
    public let minutes: Int

    public init(recommendation: MorningRoutineTimingRecommendation, minutes: Int) {
        self.recommendation = recommendation
        self.minutes = minutes
    }
}

extension CoachPilotState {



    public func morningRoutineTimingRecommendations(on day: LocalDay, nowMinute: Int)
        -> [MorningRoutineTimingRecommendation] {
        guard let routine, (MinuteRange.rolloverMinute..<MinuteRange.maxEnd).contains(nowMinute)
        else { return [] }
        let record = record(for: day)
        var held = Set(record.completed.map(\.taskID) + record.locks.map(\.taskID))
        do {
            if let plan = try acceptedPlan(for: day) {
                held.formUnion(plan.items.filter {
                    $0.range.start <= nowMinute && nowMinute < $0.range.end
                }.map { $0.taskID.rawValue })
            }
        } catch { return [] }
        let history = (1...28).compactMap { try? day.adding(days: -$0) }
        let samples = routineTimingEvidence(on: history)
        return record.tasks.compactMap { task in
            guard task.routine == true, task.module == "life" || task.module == "coach",
                  !held.contains(task.id), record.tasks.filter({ $0.id == task.id }).count == 1,
                  (1...360).contains(task.minutes) else { return nil }
            let items = routine.items.filter {
                $0.isDue(on: day) && DailyRoutine.taskID(item: $0.id, day: day) == task.id
                    && $0.task.title == task.title && $0.task.module == task.module
                    && $0.task.minutes == task.minutes
            }
            guard items.count == 1, let item = items.first else { return nil }
            let matching = samples.filter {
                $0.identity.matchesRoutine(id: item.id, title: task.title, module: task.module)
            }
            guard matching.count == 1, let evidence = matching.first,
                  let learned = evidence.learnedDurationMinutes else { return nil }
            return MorningRoutineTimingRecommendation(day: day, task: task, routineID: item.id,
                evidence: evidence, suggestedMinutes: min(360, max(5, learned)))
        }
    }




    public func validatedMorningRoutineTimingChoices(_ choices: [MorningRoutineTimingChoice],
                                                     on day: LocalDay, nowMinute: Int) throws -> [UUID: Int] {
        guard !choices.isEmpty else { return [:] }
        let fresh = morningRoutineTimingRecommendations(on: day, nowMinute: nowMinute)
        var result: [UUID: Int] = [:]
        for choice in choices {
            guard (5...360).contains(choice.minutes),
                  choice.recommendation.day == day, fresh.contains(choice.recommendation),
                  result[choice.recommendation.id] == nil else { throw CoachPilotError.stalePreview }
            result[choice.recommendation.id] = choice.minutes
        }
        return result
    }



    public func morningRoutineTimingDraft(_ draft: DayDraft, choices: [MorningRoutineTimingChoice],
                                          on day: LocalDay, nowMinute: Int) throws -> DayDraft {
        let minutes = try validatedMorningRoutineTimingChoices(choices, on: day, nowMinute: nowMinute)
        let touched = Set(draft.moving + draft.skipping + draft.replacing + Array(draft.resizing.keys))
        guard touched.isDisjoint(with: minutes.keys) else { throw CoachPilotError.stalePreview }
        var next = draft
        for choice in choices {
            let task = choice.recommendation.task
            guard choice.minutes != task.minutes else { continue }
            next.resizing[task.id] = choice.minutes
            next.changes.append("\(task.title) (rutin, yalnız bugün): \(TodayText.duration(task.minutes)) → \(TodayText.duration(choice.minutes))")
        }
        return next
    }
}
