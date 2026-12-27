import Foundation
import SharedKernel












extension CoachPilotState {




    public static func isTraining(_ title: String) -> Bool {
        let words = TaskShaping.words(title)
        guard words.contains(where: trainingWords.contains) else { return false }
        return words.allSatisfy { trainingWords.contains($0) || trainingExtras.contains($0) }
    }




    static let trainingWords: Set<String> = [
        "antrenman", "antrenmani", "antrenmana", "idman", "idmani", "spor", "sporu", "spora", "fitness", "gym",
        "kosu", "kosusu", "kosuya",
    ]
    static let trainingExtras: Set<String> = [
        "site", "sitede", "sitenin", "salon", "salonu", "salona", "salonda", "salonunda", "ev", "evde", "sabah", "ogle",
        "aksam", "gunluk", "kisa", "hafif", "agirlik", "kardiyo",
    ]



    public func trainingBlock(on day: LocalDay) -> BlockRecord? {
        let found = (settings.fixed(on: day) + record(for: day).fixed).filter { Self.isTraining($0.title) }
        guard found.count == 1 else { return nil }
        return found[0]
    }





    public func trainingBlockToMark(on day: LocalDay) -> UUID? {
        guard let block = trainingBlock(on: day), fixedMark(block.id, on: day) == nil,
              !DayIntent.isAheadTaskID(block.id) else { return nil }
        return block.id
    }



    @discardableResult
    public mutating func markTrainingFromWorkout(on day: LocalDay, operationID: OperationID) -> Bool {
        guard let id = trainingBlockToMark(on: day) else { return false }
        return markFixed(id, .done, on: day, operationID: operationID)
    }




    public static func recordsWorkout(fixedTitle title: String, done: Bool, workoutRecorded: Bool) -> Bool {
        done && !workoutRecorded && isTraining(title)
    }
}
