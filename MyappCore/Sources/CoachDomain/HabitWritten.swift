import Foundation

public extension DailyRoutine.Habit {




    static func written(_ old: DailyRoutine.Habit?, fields: [String: String], minimumMinutes: Int?, clear: String) throws -> DailyRoutine.Habit? {
        var h = old ?? DailyRoutine.Habit()
        for (key, value) in fields {
            let v: String? = value == clear ? nil : value
            switch key {
            case "identity": h.identity = v
            case "minimum": h.minimum = v
            case "after": h.afterText = v; h.afterItem = nil
            case "prep": h.prep = v
            default: throw CoachPilotError.invalidRecord("habit")
            }
        }
        if let minimumMinutes { h.minimumMinutes = minimumMinutes }
        return try h.cleaned()
    }
}
