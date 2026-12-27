import Foundation
import SharedKernel



public struct WorkoutLog: Hashable, Sendable {
    public let id: RecordID
    public let day: LocalDay
    public init(id: RecordID, day: LocalDay) {
        self.id = id
        self.day = day
    }
}

public struct WeeklyWorkoutCount: Equatable, Sendable {
    public let weekStart: LocalDay
    public let completed: Int
    public let target: Int

    public let conflictingRecordIDs: [RecordID]
}

public enum TrainingSummary {


    public static func weeklyCount(_ logs: [WorkoutLog], weekContaining day: LocalDay,
                                   target: Int = 4) throws -> WeeklyWorkoutCount {
        let start = day.startOfISOWeek
        let end = try start.adding(days: 6)
        let snapshot = RecordSnapshot(logs, id: \.id)
        let count = snapshot.items.filter { $0.day >= start && $0.day <= end }.count
        return WeeklyWorkoutCount(weekStart: start, completed: count, target: max(0, target),
                                  conflictingRecordIDs: snapshot.conflicts)
    }
}

public struct LiftKey: Hashable, Sendable {
    public let exercise: String
    public let equipment: String
    public init(exercise: String, equipment: String) {
        self.exercise = exercise
        self.equipment = equipment
    }
}

public struct LiftSet: Hashable, Sendable {
    public let reps: Int

    public let load: Quantity
    public init(reps: Int, load: Quantity) throws {
        guard reps > 0 else { throw TrainingError.invalidReps }
        guard load.unit.dimension == .mass, load.value >= 0 else { throw TrainingError.invalidLoad }
        self.reps = reps
        self.load = load.standardized
    }
}

public struct LiftLog: Hashable, Sendable {
    public let id: RecordID
    public let key: LiftKey
    public let performedAt: Date
    public let sets: [LiftSet]
    public init(id: RecordID, key: LiftKey, performedAt: Date, sets: [LiftSet]) {
        self.id = id
        self.key = key
        self.performedAt = performedAt
        self.sets = sets
    }
}

public enum TrainingError: Error, Equatable, Sendable { case invalidReps, invalidLoad }

public enum LiftHistory {


    public static func lastSets(_ logs: [LiftLog], for key: LiftKey) -> [LiftSet]? {
        RecordSnapshot(logs, id: \.id).items.filter { $0.key == key }
            .max { ($0.performedAt, $0.id.rawValue.uuidString) < ($1.performedAt, $1.id.rawValue.uuidString) }?
            .sets
    }




    public static func topLoadSeries(_ logs: [LiftLog], for key: LiftKey) -> [(Date, Double)] {
        RecordSnapshot(logs, id: \.id).items.filter { $0.key == key && !$0.sets.isEmpty }
            .sorted { ($0.performedAt, $0.id.rawValue.uuidString) < ($1.performedAt, $1.id.rawValue.uuidString) }
            .map { ($0.performedAt, $0.sets.map(\.load.value).max()!) }
    }
}



public struct MealLog: Hashable, Sendable {
    public let id: RecordID
    public let day: LocalDay

    public let proteinGrams: Double?
    public let kilocalories: Double?

    public let carbsGrams: Double?
    public let fatGrams: Double?
    public let isEstimate: Bool


    public static let maximumProteinGrams = 1_000.0
    public static let maximumKilocalories = 20_000.0
    public static let maximumCarbsGrams = 2_000.0
    public static let maximumFatGrams = 1_000.0

    public init(id: RecordID, day: LocalDay, proteinGrams: Double?, kilocalories: Double?,
                carbsGrams: Double? = nil, fatGrams: Double? = nil, isEstimate: Bool = false) throws {
        let checks: [(Double?, Double)] = [(proteinGrams, Self.maximumProteinGrams), (kilocalories, Self.maximumKilocalories),
                                           (carbsGrams, Self.maximumCarbsGrams), (fatGrams, Self.maximumFatGrams)]
        for (value, limit) in checks {
            guard let value else { continue }
            guard value.isFinite, value >= 0, value <= limit else { throw NutritionError.invalidAmount }
        }
        self.id = id
        self.day = day
        self.proteinGrams = proteinGrams
        self.kilocalories = kilocalories
        self.carbsGrams = carbsGrams
        self.fatGrams = fatGrams
        self.isEstimate = isEstimate
    }
}

public enum NutritionError: Error, Equatable, Sendable { case invalidAmount }





public struct NutritionDayMark: Hashable, Sendable {
    public let day: LocalDay
    public let meals: Set<MealLog>

    public init(day: LocalDay, meals: Set<MealLog>) {
        self.day = day
        self.meals = meals
    }


    public static func marking(_ day: LocalDay, currentMeals: [MealLog]) -> NutritionDayMark {
        NutritionDayMark(day: day, meals: Set(currentMeals.filter { $0.day == day }))
    }
}



public struct NutrientDay: Equatable, Sendable {

    public let recorded: Double?

    public let mealsMissingValue: Int
    public let isComplete: Bool
}

public struct DailyNutrition: Equatable, Sendable {
    public let day: LocalDay
    public let protein: NutrientDay
    public let kilocalories: NutrientDay
    public let carbs: NutrientDay
    public let fat: NutrientDay
    public let containsEstimate: Bool

    public let markedComplete: Bool

    public let markOutdated: Bool

    public let conflictingRecordIDs: [RecordID]

    public let belowCalorieFloor: Bool
}

public struct WeeklyNutrition: Equatable, Sendable {
    public let days: [DailyNutrition]

    public let averageProteinGrams: Double?
    public let completeProteinDays: Int
    public let averageKilocalories: Double?
    public let completeKilocalorieDays: Int

    public let partialDays: Int
}

public enum NutritionSummary {

    public static func daily(_ meals: [MealLog], day: LocalDay, marks: [NutritionDayMark] = [],
                             calorieFloor: Double? = nil) -> DailyNutrition {
        let snapshot = RecordSnapshot(meals, id: \.id)
        let conflictingIDs = Set(snapshot.conflicts)

        let conflicts = meals.filter { conflictingIDs.contains($0.id) && $0.day == day }.map(\.id)
        let items = snapshot.items.filter { $0.day == day }


        let dayMarks = marks.filter { $0.day == day }
        let marked = dayMarks.contains { $0.meals == Set(items) }

        func nutrient(_ path: KeyPath<MealLog, Double?>) -> NutrientDay {
            let values = items.compactMap { $0[keyPath: path] }
            let missing = items.count - values.count
            return NutrientDay(recorded: values.isEmpty ? nil : values.reduce(0, +),
                               mealsMissingValue: missing,
                               isComplete: marked && conflicts.isEmpty && missing == 0 && !values.isEmpty)
        }
        let uniqueConflicts = Array(Set(conflicts)).sorted { $0.rawValue.uuidString < $1.rawValue.uuidString }
        let protein = nutrient(\.proteinGrams)
        let kcal = nutrient(\.kilocalories)
        var below = false
        if let floor = calorieFloor, kcal.isComplete, let total = kcal.recorded { below = total < floor }
        return DailyNutrition(day: day, protein: protein, kilocalories: kcal,
                              carbs: nutrient(\.carbsGrams), fat: nutrient(\.fatGrams),
                              containsEstimate: items.contains(where: \.isEstimate), markedComplete: marked,
                              markOutdated: !dayMarks.isEmpty && !marked,
                              conflictingRecordIDs: uniqueConflicts,
                              belowCalorieFloor: below)
    }


    public static func week(_ meals: [MealLog], endingOn lastDay: LocalDay, marks: [NutritionDayMark] = [],
                            calorieFloor: Double? = nil) throws -> WeeklyNutrition {
        let days = try (0..<7).map {
            daily(meals, day: try lastDay.adding(days: $0 - 6), marks: marks,
                  calorieFloor: calorieFloor)
        }
        let protein = days.filter(\.protein.isComplete).compactMap(\.protein.recorded)
        let kcal = days.filter(\.kilocalories.isComplete).compactMap(\.kilocalories.recorded)
        let partial = days.filter {
            ($0.protein.recorded != nil || $0.kilocalories.recorded != nil
                || $0.protein.mealsMissingValue > 0 || !$0.conflictingRecordIDs.isEmpty)
                && !($0.protein.isComplete && $0.kilocalories.isComplete)
        }.count
        return WeeklyNutrition(
            days: days,
            averageProteinGrams: protein.isEmpty ? nil : protein.reduce(0, +) / Double(protein.count),
            completeProteinDays: protein.count,
            averageKilocalories: kcal.isEmpty ? nil : kcal.reduce(0, +) / Double(kcal.count),
            completeKilocalorieDays: kcal.count,
            partialDays: partial)
    }
}
