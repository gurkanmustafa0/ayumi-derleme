import Foundation
import SharedKernel








public enum LifePilotError: Error, Equatable, Sendable {
    case invalidRecord(String)
    case invalidInput(String)
    case unknownRecord

    case noWorkout

    case saveFailed(String)
}

public struct LifePilotState: Codable, Equatable, Sendable {
























    public static let schemaVersion = 14
    static let operationMemory = 2000

    public static let targetRange = 1...14
    public static let maximumExercises = 5
    public static let maximumSets = 10
    public static let repsRange = 1...200
    public static let loadRangeKg = 0.0...500.0
    public static let maximumTextLength = 60


    public var weeklyWorkoutTarget: Int

    public var workouts: [WorkoutRecord]
    public var meals: [MealRecord]

    public var dayMarks: [DayMarkRecord]
    public var measurements: [MeasurementRecord]

    public var practices: [PracticeRecord]

    public var reminders: [ReminderRecord]

    public var dayRatings: [DayRatingRecord]

    public var events: [EventRecord]

    public var water: [WaterRecord]
    public var waterTarget: Int

    public var proteinTarget: Int?

    public var kcalTarget: Int?
    public var carbsTarget: Int?
    public var fatTarget: Int?

    public var recipes: [RecipeRecord]

    public var pieces: [DrumPiece]

    public var sleep: [SleepRecord]


    var healthImportKeys: [String]?



    public internal(set) var scheduleImports: [ScheduleSession]?
    public var appliedOperations: [UUID]

    public init(weeklyWorkoutTarget: Int = 4) {
        self.weeklyWorkoutTarget = weeklyWorkoutTarget
        workouts = []
        meals = []
        dayMarks = []
        measurements = []
        practices = []
        reminders = []
        dayRatings = []
        events = []
        water = []
        waterTarget = Self.defaultWaterTarget
        proteinTarget = nil
        kcalTarget = nil
        carbsTarget = nil
        fatTarget = nil
        recipes = []
        pieces = []
        sleep = []
        appliedOperations = []
    }

    enum CodingKeys: String, CodingKey {
        case weeklyWorkoutTarget, workouts, meals, dayMarks, measurements, practices, reminders, dayRatings, events,
             proteinTarget, kcalTarget, carbsTarget, fatTarget, recipes, pieces, sleep, appliedOperations


        case water = "waterMl", waterTarget = "waterTargetMl"
        case healthImportKeys, scheduleImports
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weeklyWorkoutTarget = try c.decode(Int.self, forKey: .weeklyWorkoutTarget)
        workouts = try c.decode([WorkoutRecord].self, forKey: .workouts)
        meals = try c.decode([MealRecord].self, forKey: .meals)
        let storedMarks = try c.decode([StoredDayMark].self, forKey: .dayMarks)
        let allMeals = meals
        dayMarks = try storedMarks.map { try $0.expanded(meals: allMeals) }
        measurements = try c.decode([MeasurementRecord].self, forKey: .measurements)
        practices = try c.decodeIfPresent([PracticeRecord].self, forKey: .practices) ?? []
        reminders = try c.decodeIfPresent([ReminderRecord].self, forKey: .reminders) ?? []
        dayRatings = try c.decodeIfPresent([DayRatingRecord].self, forKey: .dayRatings) ?? []
        events = try c.decodeIfPresent([EventRecord].self, forKey: .events) ?? []
        water = try c.decodeIfPresent([WaterRecord].self, forKey: .water) ?? []
        waterTarget = try c.decodeIfPresent(Int.self, forKey: .waterTarget) ?? Self.defaultWaterTarget
        proteinTarget = try c.decodeIfPresent(Int.self, forKey: .proteinTarget)
        kcalTarget = try c.decodeIfPresent(Int.self, forKey: .kcalTarget)
        carbsTarget = try c.decodeIfPresent(Int.self, forKey: .carbsTarget)
        fatTarget = try c.decodeIfPresent(Int.self, forKey: .fatTarget)
        recipes = try c.decodeIfPresent([RecipeRecord].self, forKey: .recipes) ?? []
        pieces = try c.decodeIfPresent([DrumPiece].self, forKey: .pieces) ?? []
        sleep = try c.decodeIfPresent([SleepRecord].self, forKey: .sleep) ?? []
        healthImportKeys = try c.decodeIfPresent([String].self, forKey: .healthImportKeys)
        scheduleImports = try c.decodeIfPresent([ScheduleSession].self, forKey: .scheduleImports)
        appliedOperations = try c.decode([UUID].self, forKey: .appliedOperations)
    }


    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(weeklyWorkoutTarget, forKey: .weeklyWorkoutTarget)
        try c.encode(workouts, forKey: .workouts)
        try c.encode(meals, forKey: .meals)
        try c.encode(dayMarks.map { StoredDayMark($0, meals: meals) }, forKey: .dayMarks)
        try c.encode(measurements, forKey: .measurements)
        try c.encode(practices, forKey: .practices)
        try c.encode(reminders, forKey: .reminders)
        try c.encode(dayRatings, forKey: .dayRatings)
        try c.encode(events, forKey: .events)
        try c.encode(water, forKey: .water)
        try c.encode(waterTarget, forKey: .waterTarget)
        try c.encodeIfPresent(proteinTarget, forKey: .proteinTarget)
        try c.encodeIfPresent(kcalTarget, forKey: .kcalTarget)
        try c.encodeIfPresent(carbsTarget, forKey: .carbsTarget)
        try c.encodeIfPresent(fatTarget, forKey: .fatTarget)
        try c.encode(recipes, forKey: .recipes)
        try c.encode(pieces, forKey: .pieces)
        try c.encode(sleep, forKey: .sleep)
        try c.encodeIfPresent(healthImportKeys, forKey: .healthImportKeys)
        try c.encodeIfPresent(scheduleImports, forKey: .scheduleImports)
        try c.encode(appliedOperations, forKey: .appliedOperations)
    }






    struct StoredDayMark: Codable, Equatable {
        var day: String
        var meals: [MealRecord]


        var mealRefs: [Int]?

        init(_ mark: DayMarkRecord, meals all: [MealRecord]) {
            day = mark.day
            meals = mark.meals
            var place: [UUID: Int] = [:]
            for (i, m) in all.enumerated() where place[m.id] == nil { place[m.id] = i }
            var refs: [Int] = [], kept: [MealRecord] = []
            for m in mark.meals {
                if let i = place[m.id], all[i] == m {
                    refs.append(i)
                } else {
                    refs.append(-1)
                    kept.append(m)
                }
            }
            if refs.contains(where: { $0 >= 0 }) {
                meals = kept
                mealRefs = refs
            }
        }

        func expanded(meals all: [MealRecord]) throws -> DayMarkRecord {
            guard let refs = mealRefs else { return DayMarkRecord(day: day, meals: meals) }
            var rest = meals[...]
            var whole: [MealRecord] = []
            for r in refs {
                if r == -1, let m = rest.popFirst() {
                    whole.append(m)
                } else if all.indices.contains(r) {
                    whole.append(all[r])
                } else {
                    throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "mealRefs"))
                }
            }
            guard rest.isEmpty else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "mealRefs")) }
            return DayMarkRecord(day: day, meals: whole)
        }
    }



    public struct WorkoutRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var day: String
        public var exercises: [ExerciseRecord]

        public init(id: UUID, day: LocalDay, exercises: [ExerciseRecord] = []) {
            self.id = id
            self.day = day.description
            self.exercises = exercises
        }
    }

    public struct ExerciseRecord: Codable, Equatable, Sendable {
        public var name: String
        public var sets: [SetRecord]

        public init(name: String, sets: [SetRecord]) {
            self.name = name
            self.sets = sets
        }
    }


    public struct SetRecord: Codable, Equatable, Sendable {
        public var reps: Int
        public var kg: Double?

        public init(reps: Int, kg: Double? = nil) {
            self.reps = reps
            self.kg = kg
        }
    }


    public struct MealRecord: Codable, Equatable, Hashable, Sendable {
        public var id: UUID
        public var day: String
        public var title: String
        public var proteinGrams: Double?
        public var kilocalories: Double?
        public var isEstimate: Bool


        public var carbsGrams: Double? = nil
        public var fatGrams: Double? = nil




        public var eatenMinute: Int? = nil

        public var loggedMinute: Int? = nil

        public var timeByOwner: Bool? = nil

        public static let minutes = 0..<(24 * 60 + LocalDay.planningRolloverMinutes)

        public static let together = 30

        public init(id: UUID, day: LocalDay, title: String, proteinGrams: Double?, kilocalories: Double?,
                    carbsGrams: Double? = nil, fatGrams: Double? = nil, isEstimate: Bool = false) {
            self.id = id
            self.day = day.description
            self.title = title
            self.proteinGrams = proteinGrams
            self.kilocalories = kilocalories
            self.carbsGrams = carbsGrams
            self.fatGrams = fatGrams
            self.isEstimate = isEstimate
        }
    }

    public struct DayMarkRecord: Codable, Equatable, Sendable {
        public var day: String
        public var meals: [MealRecord]
    }

    public enum Metric: String, Codable, CaseIterable, Sendable {
        case weight, waist

        case neck, hip, rightArm, leftArm, chest

        public var title: String {
            switch self {
            case .weight: return "Kilo"
            case .waist: return "Bel"
            case .neck: return "Boyun"
            case .hip: return "Kalça"
            case .rightArm: return "Sağ kol"
            case .leftArm: return "Sol kol"
            case .chest: return "Göğüs"
            }
        }
        public var unitText: String { self == .weight ? "kg" : "cm" }

        var domain: BodyMetric {
            switch self {
            case .weight: return .weight
            case .waist: return .waist
            case .neck: return .neck
            case .hip: return .hip
            case .rightArm: return .arm(.right)
            case .leftArm: return .arm(.left)
            case .chest: return .chest
            }
        }
        var unit: MeasurementUnit { self == .weight ? .kilogram : .centimeter }
    }

    public enum Condition: String, Codable, CaseIterable, Sendable {
        case morningFasted, morning, evening, afterTraining, other

        var domain: MeasurementCondition {
            switch self {
            case .morningFasted: return .morningFasted
            case .morning: return .morning
            case .evening: return .evening
            case .afterTraining: return .afterTraining
            case .other: return .other
            }
        }
    }


    public struct MeasurementRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var metric: Metric

        public var value: Double
        public var takenAt: Date
        public var timeZone: String
        public var condition: Condition?
        public var confirmedOutOfRange: Bool



        public var fat: Double? = nil
        public var fatUnit: FatUnit? = nil


        public var fatPercent: Double? {
            guard let fat, let fatUnit, metric == .weight, value > 0 else { return nil }
            return fatUnit == .percent ? fat : fat / value * 100
        }


        public var fatKg: Double? {
            guard let fat, let fatUnit, metric == .weight else { return nil }
            return fatUnit == .kg ? fat : value * fat / 100
        }
    }


    public enum FatUnit: String, Codable, CaseIterable, Sendable {
        case percent, kg
    }

    public static let fatPercentRange = 3.0...60.0



    public static func checkFat(_ fat: Double?, unit: FatUnit?, weightKg: Double, metric: Metric) throws {
        guard fat != nil || unit != nil else { return }
        guard metric == .weight, let fat, let unit, fat.isFinite else { throw LifePilotError.invalidInput("fat") }
        switch unit {
        case .percent: guard fatPercentRange.contains(fat) else { throw LifePilotError.invalidInput("fat") }
        case .kg: guard fat > 0, fat < weightKg else { throw LifePilotError.invalidInput("fat") }
        }
    }



    func workoutLogs() throws -> [WorkoutLog] {
        try workouts.map { WorkoutLog(id: RecordID($0.id), day: try Self.day($0.day)) }
    }

    func mealLogs() throws -> [MealLog] { try meals.map(Self.mealLog) }

    func nutritionMarks() throws -> [NutritionDayMark] {
        try dayMarks.map { NutritionDayMark(day: try Self.day($0.day), meals: Set(try $0.meals.map(Self.mealLog))) }
    }

    func bodyMeasurements() throws -> [BodyMeasurement] { try measurements.map(Self.bodyMeasurement) }

    static func mealLog(_ m: MealRecord) throws -> MealLog {
        guard [m.eatenMinute, m.loggedMinute].allSatisfy({ $0.map(MealRecord.minutes.contains) ?? true }) else { throw LifePilotError.invalidInput("meal") }
        do {
            return try MealLog(id: RecordID(m.id), day: try day(m.day), proteinGrams: m.proteinGrams,
                               kilocalories: m.kilocalories, carbsGrams: m.carbsGrams, fatGrams: m.fatGrams,
                               isEstimate: m.isEstimate)
        } catch { throw LifePilotError.invalidInput("meal") }
    }

    static func bodyMeasurement(_ m: MeasurementRecord) throws -> BodyMeasurement {
        guard let zone = TimeZone(identifier: m.timeZone) else { throw LifePilotError.invalidInput("timeZone") }
        do {
            return try BodyMeasurement(id: RecordID(m.id), metric: m.metric.domain,
                                       value: try Quantity(m.value, m.metric.unit), takenAt: m.takenAt,
                                       timeZone: zone, condition: m.condition?.domain,
                                       confirmedOutOfRange: m.confirmedOutOfRange)
        } catch MeasurementValidationError.confirmationRequired {
            throw LifePilotError.invalidInput("needsConfirmation")
        } catch {
            throw LifePilotError.invalidInput("measurement")
        }
    }

    static func day(_ text: String) throws -> LocalDay {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              let day = try? LocalDay(year: y, month: m, day: d) else {
            throw LifePilotError.invalidRecord("day")
        }
        return day
    }

    static func cleanText(_ text: String, allowEmpty: Bool) throws -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard allowEmpty || !t.isEmpty else { throw LifePilotError.invalidInput("emptyText") }
        guard t.count <= maximumTextLength else { throw LifePilotError.invalidInput("textTooLong") }
        return t
    }

    static func checkExercises(_ exercises: [ExerciseRecord]) throws {
        guard exercises.count <= maximumExercises else { throw LifePilotError.invalidInput("tooManyExercises") }
        for e in exercises {
            guard try cleanText(e.name, allowEmpty: false) == e.name else { throw LifePilotError.invalidInput("exerciseName") }
            guard (1...maximumSets).contains(e.sets.count) else { throw LifePilotError.invalidInput("sets") }
            for s in e.sets {
                guard repsRange.contains(s.reps) else { throw LifePilotError.invalidInput("reps") }
                if let kg = s.kg { guard kg.isFinite, loadRangeKg.contains(kg) else { throw LifePilotError.invalidInput("kg") } }
            }
        }
    }


    func validate() throws {
        func record(_ body: () throws -> Void, _ name: String) throws {
            do { try body() } catch { throw LifePilotError.invalidRecord(name) }
        }
        try record({ guard Self.targetRange.contains(weeklyWorkoutTarget) else { throw LifePilotError.invalidRecord("") } }, "target")
        try record({ try validateHabits() }, "habits")
        try record({ try validateSleep() }, "sleep")
        if let keys = healthImportKeys {
            guard keys.count <= 4096, keys == Set(keys).sorted(), keys.allSatisfy(HealthImport.validKey)
            else { throw LifePilotError.invalidRecord("healthImportKeys") }
        }
        if let sessions = scheduleImports {
            guard sessions.count <= Self.scheduleMemory, Set(sessions.map(\.id)).count == sessions.count,
                  sessions.allSatisfy({ !$0.seen.isEmpty && $0.seen.count <= 400 }) else { throw LifePilotError.invalidRecord("scheduleImports") }
        }
        try record({ try validateNutritionTargets() }, "nutritionTargets")
        try record({ guard recipes.count <= Self.maximumRecipes else { throw LifePilotError.invalidRecord("") } }, "recipes")
        try record({ try validatePieces() }, "piece")
        var workoutDays = Set<String>(), ids = Set<UUID>()
        for w in workouts {
            try record({
                _ = try Self.day(w.day)
                try Self.checkExercises(w.exercises)
                guard workoutDays.insert(w.day).inserted, ids.insert(w.id).inserted else { throw LifePilotError.invalidRecord("") }
            }, "workout")
        }
        for m in meals {
            try record({
                _ = try Self.mealLog(m)
                guard try Self.cleanText(m.title, allowEmpty: true) == m.title, ids.insert(m.id).inserted else {
                    throw LifePilotError.invalidRecord("")
                }
            }, "meal")
        }
        var recipeNames = Set<String>()
        for r in recipes {
            try record({
                try Self.checkRecipe(r)
                guard ids.insert(r.id).inserted, recipeNames.insert(Self.recipeKey(r.name)).inserted else {
                    throw LifePilotError.invalidRecord("")
                }
            }, "recipe")
        }
        var markDays = Set<String>()
        for mark in dayMarks {
            try record({
                let day = try Self.day(mark.day)
                guard markDays.insert(mark.day).inserted else { throw LifePilotError.invalidRecord("") }
                for m in mark.meals { guard try Self.mealLog(m).day == day else { throw LifePilotError.invalidRecord("") } }
            }, "dayMark")
        }
        for m in measurements {
            try record({
                _ = try Self.bodyMeasurement(m)
                try Self.checkFat(m.fat, unit: m.fatUnit, weightKg: m.value, metric: m.metric)
                guard ids.insert(m.id).inserted else { throw LifePilotError.invalidRecord("") }
            }, "measurement")
        }
        var practiceKeys = Set<String>()
        for p in practices {
            try record({
                _ = try Self.day(p.day)
                try Self.checkPractice(minutes: p.minutes, done: p.done)
                guard practiceKeys.insert(p.activity.rawValue + p.day).inserted, ids.insert(p.id).inserted else {
                    throw LifePilotError.invalidRecord("")
                }
            }, "practice")
        }
        for r in reminders {
            try record({
                try Self.checkReminder(r)
                guard ids.insert(r.id).inserted else { throw LifePilotError.invalidRecord("") }
            }, "reminder")
        }
        var ratedDays = Set<String>()
        for r in dayRatings {
            try record({
                _ = try Self.day(r.day)
                guard ratedDays.insert(r.day).inserted else { throw LifePilotError.invalidRecord("") }
            }, "dayRating")
        }
        for e in events {
            try record({
                try Self.checkEvent(e)
                guard ids.insert(e.id).inserted else { throw LifePilotError.invalidRecord("") }
            }, "event")
        }
        try record({
            guard appliedOperations.count <= Self.operationMemory,
                  Set(appliedOperations).count == appliedOperations.count else { throw LifePilotError.invalidRecord("") }
        }, "operations")
    }



    mutating func once(_ op: OperationID, _ body: (inout LifePilotState) throws -> Void) throws -> Bool {
        guard !appliedOperations.contains(op.rawValue) else { return false }
        var next = self
        try body(&next)
        next.appliedOperations.append(op.rawValue)
        if next.appliedOperations.count > Self.operationMemory {
            next.appliedOperations.removeFirst(next.appliedOperations.count - Self.operationMemory)
        }
        try next.validate()
        self = next
        return true
    }

    public mutating func setWeeklyTarget(_ target: Int, operationID: OperationID) throws -> Bool {
        guard Self.targetRange.contains(target) else { throw LifePilotError.invalidInput("target") }
        return try once(operationID) { $0.weeklyWorkoutTarget = target }
    }



    public mutating func markWorkoutDone(on day: LocalDay, id: UUID = UUID(), operationID: OperationID) throws -> Bool {
        guard workout(on: day) == nil else { return false }
        return try once(operationID) { $0.workouts.append(WorkoutRecord(id: id, day: day)) }
    }


    public mutating func undoWorkout(on day: LocalDay, operationID: OperationID) throws -> Bool {
        guard workout(on: day) != nil else {
            if appliedOperations.contains(operationID.rawValue) { return false }
            throw LifePilotError.noWorkout
        }
        return try once(operationID) { s in s.workouts.removeAll { $0.day == day.description } }
    }


    public mutating func setExercises(_ exercises: [ExerciseRecord], on day: LocalDay,
                                      operationID: OperationID) throws -> Bool {
        let cleaned = try exercises.map { ExerciseRecord(name: try Self.cleanText($0.name, allowEmpty: false), sets: $0.sets) }
        try Self.checkExercises(cleaned)
        guard let index = workouts.firstIndex(where: { $0.day == day.description }) else {
            if appliedOperations.contains(operationID.rawValue) { return false }
            throw LifePilotError.noWorkout
        }
        return try once(operationID) { $0.workouts[index].exercises = cleaned }
    }








    public mutating func saveMeal(_ meal: MealRecord, operationID: OperationID, loggedAt: Int? = nil) throws -> Bool {
        var m = meal
        m.title = try Self.cleanText(meal.title, allowEmpty: true)
        var together: [UUID] = []
        if let old = meals.first(where: { $0.id == m.id }) {
            guard old.day == m.day else { throw LifePilotError.invalidInput("mealDay") }
            m.loggedMinute = old.loggedMinute
            if m.timeByOwner != true { m.eatenMinute = old.eatenMinute; m.timeByOwner = old.timeByOwner }
        } else {
            m.loggedMinute = loggedAt
            let near = loggedAt.map { at in meals.filter { o in o.day == m.day && o.loggedMinute.map { abs($0 - at) < MealRecord.together } == true } } ?? []
            if m.timeByOwner != true {
                m.timeByOwner = nil
                m.eatenMinute = near.isEmpty ? loggedAt : nil
            }
            together = near.filter { $0.timeByOwner != true && $0.eatenMinute != nil }.map(\.id)
        }
        _ = try Self.mealLog(m)
        return try once(operationID) { s in
            for id in together { if let i = s.meals.firstIndex(where: { $0.id == id }) { s.meals[i].eatenMinute = nil } }
            if let i = s.meals.firstIndex(where: { $0.id == m.id }) { s.meals[i] = m } else { s.meals.append(m) }
        }
    }


    public func mealTimeLines(on day: LocalDay) -> [String] {
        let timed = meals(on: day).compactMap { m in m.eatenMinute.map { (m, $0) } }.sorted { $0.1 < $1.1 }
        guard !timed.isEmpty else { return [] }
        let parts = timed.map { m, at in
            "\(m.title.isEmpty ? "Öğün" : m.title) \(String(format: "%02d:%02d", (at / 60) % 24, at % 60))\(m.timeByOwner == true ? "" : " (kaydettiği an)")"
        }
        return ["Bugün saati bilinen öğünler: " + parts.joined(separator: ", ") + ". «Kaydettiği an» yeme saati olmayabilir; saati olmayan öğün için saat söyleme."]
    }




    public func timedMealCount(through last: LocalDay, days: Int) -> Int {
        guard let first = try? last.adding(days: -(days - 1)) else { return 0 }
        return meals.filter { $0.timeByOwner == true && $0.eatenMinute != nil && $0.day >= first.description && $0.day <= last.description }.count
    }




    public func ownerMealMinute(on day: LocalDay) -> Int? {
        meals(on: day).filter { $0.timeByOwner == true }.compactMap(\.eatenMinute).max()
    }

    public mutating func removeMeal(_ id: UUID, operationID: OperationID) throws -> Bool {
        guard meals.contains(where: { $0.id == id }) else {
            if appliedOperations.contains(operationID.rawValue) { return false }
            throw LifePilotError.unknownRecord
        }
        return try once(operationID) { s in s.meals.removeAll { $0.id == id } }
    }



    public mutating func markNutritionComplete(_ day: LocalDay, operationID: OperationID) throws -> Bool {
        let current = meals.filter { $0.day == day.description }
        guard !current.isEmpty else { throw LifePilotError.invalidInput("noMeals") }
        return try once(operationID) { s in
            s.dayMarks.removeAll { $0.day == day.description }
            s.dayMarks.append(DayMarkRecord(day: day.description, meals: current))
        }
    }

    public mutating func clearNutritionMark(_ day: LocalDay, operationID: OperationID) throws -> Bool {
        try once(operationID) { s in s.dayMarks.removeAll { $0.day == day.description } }
    }


    public mutating func addMeasurement(_ metric: Metric, value: Double, takenAt: Date, timeZone: TimeZone,
                                        condition: Condition?, confirmedOutOfRange: Bool = false,
                                        fat: Double? = nil, fatUnit: FatUnit = .percent,
                                        id: UUID = UUID(), operationID: OperationID) throws -> Bool {
        let record = MeasurementRecord(id: id, metric: metric, value: value, takenAt: takenAt,
                                       timeZone: timeZone.identifier, condition: condition,
                                       confirmedOutOfRange: confirmedOutOfRange,
                                       fat: fat, fatUnit: fat == nil ? nil : fatUnit)
        _ = try Self.bodyMeasurement(record)
        try Self.checkFat(record.fat, unit: record.fatUnit, weightKg: value, metric: metric)
        return try once(operationID) { $0.measurements.append(record) }
    }

    public struct MeasurementEntry: Equatable, Sendable {
        public let metric: Metric
        public let value: Double
        public init(_ metric: Metric, _ value: Double) { self.metric = metric; self.value = value }

        public var isUnusual: Bool {
            (try? Quantity(value, metric.unit)).map { MeasurementValidator.check(metric: metric.domain, value: $0) == .needsConfirmation } ?? false
        }
    }



    public mutating func addMeasurements(_ entries: [MeasurementEntry], takenAt: Date, timeZone: TimeZone,
                                         condition: Condition?, confirmedOutOfRange: Bool = false,
                                         fat: Double? = nil, fatUnit: FatUnit = .percent,
                                         operationID: OperationID) throws -> Bool {
        guard !entries.isEmpty, Set(entries.map(\.metric)).count == entries.count else { throw LifePilotError.invalidInput("measurement") }
        guard fat == nil || entries.contains(where: { $0.metric == .weight }) else { throw LifePilotError.invalidInput("fat") }
        return try once(operationID) { s in
            for entry in entries {

                _ = try s.addMeasurement(entry.metric, value: entry.value, takenAt: takenAt, timeZone: timeZone, condition: condition,
                                         confirmedOutOfRange: confirmedOutOfRange && entry.isUnusual,
                                         fat: entry.metric == .weight ? fat : nil, fatUnit: fatUnit, operationID: OperationID(UUID()))
            }
        }
    }

    public mutating func removeMeasurement(_ id: UUID, operationID: OperationID) throws -> Bool {
        guard measurements.contains(where: { $0.id == id }) else {
            if appliedOperations.contains(operationID.rawValue) { return false }
            throw LifePilotError.unknownRecord
        }
        return try once(operationID) { s in s.measurements.removeAll { $0.id == id } }
    }



    public func workout(on day: LocalDay) -> WorkoutRecord? {
        workouts.first { $0.day == day.description }
    }

    public func weeklyWorkouts(containing day: LocalDay) throws -> WeeklyWorkoutCount {
        try TrainingSummary.weeklyCount(try workoutLogs(), weekContaining: day, target: weeklyWorkoutTarget)
    }

    public func meals(on day: LocalDay) -> [MealRecord] {
        meals.filter { $0.day == day.description }
    }

    public func nutrition(on day: LocalDay) throws -> DailyNutrition {
        NutritionSummary.daily(try mealLogs(), day: day, marks: try nutritionMarks())
    }


    public func measurements(_ metric: Metric) -> [MeasurementRecord] {
        measurements.filter { $0.metric == metric }.sorted { ($0.takenAt, $0.id.uuidString) > ($1.takenAt, $1.id.uuidString) }
    }

    public func weightTrend(referenceDay: LocalDay) throws -> WeightTrendResult {
        try WeightTrend.evaluate(try bodyMeasurements().filter { $0.metric == .weight }, referenceDay: referenceDay)
    }


    public func lastExercise(named name: String, before day: LocalDay) -> ExerciseRecord? {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return workouts.filter { $0.day < day.description }
            .sorted { $0.day > $1.day }
            .lazy.compactMap { $0.exercises.first { $0.name.lowercased() == key } }.first
    }
}





public protocol LifeStateSink: Sendable {
    func save(_ data: Data, schemaVersion: Int) throws
}



public struct LifePilotSession: Sendable {
    public private(set) var state: LifePilotState
    private let sink: LifeStateSink

    public init(state: LifePilotState, sink: LifeStateSink) {
        self.state = state
        self.sink = sink
    }


    public static func decode(_ data: Data) throws -> LifePilotState {
        let state: LifePilotState
        do { state = try JSONDecoder().decode(LifePilotState.self, from: data) } catch {
            throw LifePilotError.invalidRecord("document")
        }
        try state.validate()
        return state
    }

    public static func encode(_ state: LifePilotState) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        do { return try encoder.encode(state) } catch { throw LifePilotError.saveFailed("encode") }
    }



    @discardableResult
    public mutating func apply(_ change: (inout LifePilotState) throws -> Bool) throws -> Bool {
        var next = state
        guard try change(&next) else { return false }
        let data = try Self.encode(next)
        do {
            try sink.save(data, schemaVersion: LifePilotState.schemaVersion)
        } catch {
            throw LifePilotError.saveFailed(String(describing: error))
        }
        state = next
        return true
    }
}

extension LifePilotState {



    public var holdsOwnerContent: Bool {
        var plain = self
        plain.appliedOperations = []
        return plain != LifePilotState()
    }
}
