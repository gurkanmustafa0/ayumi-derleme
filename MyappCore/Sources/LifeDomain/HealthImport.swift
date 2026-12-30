import Foundation
import SharedKernel








public enum HealthImport {


    public struct SleepSample: Equatable, Sendable {
        public var start: Date
        public var end: Date
        public init(start: Date, end: Date) {
            self.start = start
            self.end = end
        }
    }


    public struct ValueSample: Equatable, Sendable {
        public var value: Double
        public var date: Date
        public init(value: Double, date: Date) {
            self.value = value
            self.date = date
        }
    }

    public struct WorkoutSample: Equatable, Sendable {

        public var activity: UInt
        public var start: Date
        public var duration: TimeInterval

        public var isWalk: Bool
        public init(activity: UInt, start: Date, duration: TimeInterval, isWalk: Bool = false) {
            self.activity = activity
            self.start = start
            self.duration = duration
            self.isWalk = isWalk
        }
    }

    public struct Samples: Equatable, Sendable {
        public var sleep: [SleepSample]



        public var inBed: [SleepSample]
        public var bodyMass: [ValueSample]
        public var bodyFat: [ValueSample]
        public var workouts: [WorkoutSample]
        public init(sleep: [SleepSample] = [], inBed: [SleepSample] = [], bodyMass: [ValueSample] = [],
                    bodyFat: [ValueSample] = [], workouts: [WorkoutSample] = []) {
            self.sleep = sleep
            self.inBed = inBed
            self.bodyMass = bodyMass
            self.bodyFat = bodyFat
            self.workouts = workouts
        }
    }

    public struct Options: Equatable, Sendable {

        public var countWorkouts: Bool

        public var lookbackDays: Int
        public init(countWorkouts: Bool = true, lookbackDays: Int = 14) {
            self.countWorkouts = countWorkouts
            self.lookbackDays = lookbackDays
        }
    }


    public static let sleepGapMinutes = 90


    public static let nightSettleMinutes = 60

    public static let minimumWorkoutMinutes = 15

    public struct Night: Equatable, Sendable {

        public let day: LocalDay

        public let bed: Int
        public let wake: Int
    }

    public struct DayValue: Equatable, Sendable {
        public let day: LocalDay
        public let value: Double
        public let takenAt: Date
    }

    public struct Plan: Equatable, Sendable {
        public var nights: [Night] = []
        public var weights: [DayValue] = []

        public var bodyFat: [DayValue] = []
        public var workoutDays: [LocalDay] = []
        public var isEmpty: Bool { nights.isEmpty && weights.isEmpty && workoutDays.isEmpty }
    }

    public static func key(_ kind: String, _ day: LocalDay) -> String { "\(kind):\(day)" }





    public static func displayNights(_ samples: Samples, now: Date, timeZone: TimeZone) -> [Night] {


        var byDay: [LocalDay: (night: Night, length: TimeInterval)] = [:]
        for n in nightsWithLength(samples.sleep, settleMinutes: nightSettleMinutes, now: now, timeZone: timeZone) {
            byDay[n.night.day] = n
        }
        for n in nightsWithLength(samples.inBed, settleMinutes: inBedSettleMinutes, now: now, timeZone: timeZone) {
            if let real = byDay[n.night.day], real.length * 2 >= n.length { continue }
            byDay[n.night.day] = n
        }
        return byDay.values.map(\.night).sorted { $0.day < $1.day }
    }




    public static func nights(_ samples: [SleepSample], now: Date, timeZone: TimeZone) -> [Night] {
        nightsWithLength(samples, settleMinutes: nightSettleMinutes, now: now, timeZone: timeZone).map(\.night)
    }



    public static let inBedSettleMinutes = 240

    static func nightsWithLength(_ samples: [SleepSample], settleMinutes: Int, now: Date,
                                 timeZone: TimeZone) -> [(night: Night, length: TimeInterval)] {
        let spans = samples.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        var sessions: [(start: Date, end: Date)] = []
        for s in spans {
            if let last = sessions.last, s.start <= last.end.addingTimeInterval(TimeInterval(sleepGapMinutes * 60)) {
                sessions[sessions.count - 1].end = max(last.end, s.end)
            } else {
                sessions.append((s.start, s.end))
            }
        }
        let settled = now.addingTimeInterval(-TimeInterval(settleMinutes * 60))
        var best: [LocalDay: (length: TimeInterval, night: Night)] = [:]
        for session in sessions where session.end <= settled {
            let length = session.end.timeIntervalSince(session.start)
            guard LifePilotState.sleepMinutesRange.contains(Int(length / 60)),
                  var day = try? LocalDay(planningDayContaining: session.end, in: timeZone) else { continue }



            if best[day] != nil, let wakeDate = try? LocalDay(containing: session.end, in: timeZone),
               wakeDate > day, let bedDate = try? LocalDay(containing: session.start, in: timeZone),
               bedDate < wakeDate {
                day = wakeDate
            }
            let night = Night(day: day, bed: minuteOfDay(session.start, timeZone), wake: minuteOfDay(session.end, timeZone))
            if let current = best[day], current.length >= length { continue }
            best[day] = (length, night)
        }
        return best.values.map { (night: $0.night, length: $0.length) }.sorted { $0.night.day < $1.night.day }
    }


    public static func latestPerDay(_ samples: [ValueSample], timeZone: TimeZone) -> [DayValue] {
        var latest: [LocalDay: ValueSample] = [:]
        for s in samples where s.value.isFinite {
            guard let day = try? LocalDay(containing: s.date, in: timeZone) else { continue }
            if let current = latest[day], current.date >= s.date { continue }
            latest[day] = s
        }
        return latest.map { DayValue(day: $0.key, value: $0.value.value, takenAt: $0.value.date) }.sorted { $0.day < $1.day }
    }



    public static func workoutDays(_ samples: [WorkoutSample], timeZone: TimeZone) -> [LocalDay] {
        let days = samples.filter { !$0.isWalk && $0.duration >= TimeInterval(minimumWorkoutMinutes * 60) }
            .compactMap { try? LocalDay(planningDayContaining: $0.start, in: timeZone) }
        return Array(Set(days)).sorted()
    }



    public static func walkMinutes(_ samples: [WorkoutSample], on day: LocalDay, timeZone: TimeZone) -> Int? {
        let walks = samples.filter { $0.isWalk && (try? LocalDay(planningDayContaining: $0.start, in: timeZone)) == day }
        guard !walks.isEmpty else { return nil }
        return Int((walks.reduce(0) { $0 + max(0, $1.duration) } / 60).rounded())
    }





    public static func plan(_ samples: Samples, state: LifePilotState, imported: Set<String>, options: Options,
                            now: Date, timeZone: TimeZone) -> Plan {
        guard let today = try? LocalDay(planningDayContaining: now, in: timeZone),
              let first = try? today.adding(days: -(max(1, options.lookbackDays) - 1)) else { return Plan() }
        func inWindow(_ day: LocalDay) -> Bool { day >= first && day <= today }

        let imported = imported.union(state.healthImportKeys ?? [])
        var plan = Plan()
        plan.nights = displayNights(samples, now: now, timeZone: timeZone).filter {
            inWindow($0.day) && state.sleep(on: $0.day) == nil && !imported.contains(key("sleep", $0.day))
        }
        let weighed = state.weightDays()
        plan.weights = latestPerDay(samples.bodyMass, timeZone: timeZone).filter {
            inWindow($0.day) && !weighed.contains($0.day) && !imported.contains(key("weight", $0.day))
                && (MeasurementValidator.plausibleRange(for: .weight)?.contains($0.value) ?? false) && $0.takenAt <= now
        }
        plan.bodyFat = latestPerDay(samples.bodyFat, timeZone: timeZone).filter {
            inWindow($0.day) && !imported.contains(key("fat", $0.day))
                && (MeasurementValidator.plausibleRange(for: .bodyFat)?.contains($0.value) ?? false) && $0.takenAt <= now
        }
        if options.countWorkouts {
            plan.workoutDays = workoutDays(samples.workouts, timeZone: timeZone).filter {
                inWindow($0) && state.workout(on: $0) == nil && !imported.contains(key("workout", $0))
            }
        }
        return plan
    }



    static func validKey(_ key: String) -> Bool {
        let parts = key.components(separatedBy: ":")
        guard parts.count == 2, ["sleep", "weight", "fat", "workout"].contains(parts[0]),
              let day = try? LifePilotState.day(parts[1]) else { return false }
        return day.description == parts[1]
    }

    public static func prune(_ imported: Set<String>, keepingFrom day: LocalDay) -> Set<String> {
        imported.filter { k in
            guard let text = k.split(separator: ":").last, let d = try? LifePilotState.day(String(text)) else { return false }
            return d >= day
        }
    }

    static func minuteOfDay(_ date: Date, _ timeZone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return ((c.hour ?? 0) * 60 + (c.minute ?? 0)) % 1440
    }
}

extension LifePilotState {

    func weightDays() -> Set<LocalDay> {
        Set(measurements.filter { $0.metric == .weight }.compactMap { m in
            TimeZone(identifier: m.timeZone).flatMap { try? LocalDay(containing: m.takenAt, in: $0) }
        })
    }







    public mutating func applyHealthImport(_ plan: HealthImport.Plan, timeZone: TimeZone) -> [String] {
        var added: [String] = []
        for night in plan.nights where sleep(on: night.day) == nil {
            if (try? setSleep(bed: night.bed, wake: night.wake, on: night.day, operationID: OperationID(UUID()))) == true {
                added.append(HealthImport.key("sleep", night.day))
            }
        }
        for weight in plan.weights where !weightDays().contains(weight.day) {


            let fat = plan.bodyFat.first { $0.day == weight.day && Self.fatPercentRange.contains($0.value) }
            if (try? addMeasurement(.weight, value: weight.value, takenAt: weight.takenAt, timeZone: timeZone,
                                    condition: nil, fat: fat.map { ($0.value * 10).rounded() / 10 }, fatUnit: .percent,
                                    operationID: OperationID(UUID()))) == true {
                added.append(HealthImport.key("weight", weight.day))
                if let fat { added.append(HealthImport.key("fat", fat.day)) }
            }
        }
        for day in plan.workoutDays where workout(on: day) == nil {
            if (try? markWorkoutDone(on: day, operationID: OperationID(UUID()))) == true {
                added.append(HealthImport.key("workout", day))
            }
        }
        if !added.isEmpty {
            healthImportKeys = Set(healthImportKeys ?? []).union(added).sorted()
        }
        return added
    }
}




public enum HealthImportResult: Equatable, Sendable {
    case added([String])
    case noNewRecords
    case saveFailed
    case unavailable
}

extension LifePilotSession {
    public mutating func importHealth(_ samples: HealthImport.Samples, imported: Set<String>,
                                      options: HealthImport.Options, now: Date, timeZone: TimeZone) -> HealthImportResult {
        var added: [String] = []
        do {
            let saved = try apply { state in
                let plan = HealthImport.plan(samples, state: state, imported: imported,
                                             options: options, now: now, timeZone: timeZone)
                added = state.applyHealthImport(plan, timeZone: timeZone)
                let keys = state.healthImportKeys
                if let today = try? LocalDay(planningDayContaining: now, in: timeZone),
                   let first = try? today.adding(days: -max(45, options.lookbackDays)) {
                    let known = Set(keys ?? []).union(imported.filter(HealthImport.validKey))
                    let current = HealthImport.prune(known, keepingFrom: first)
                    state.healthImportKeys = current.isEmpty ? nil : current.sorted()
                }
                return !added.isEmpty || keys != state.healthImportKeys
            }
            return saved && !added.isEmpty ? .added(added) : .noNewRecords
        } catch {
            return .saveFailed
        }
    }
}