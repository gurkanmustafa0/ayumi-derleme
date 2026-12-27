import Foundation








public enum LegacyRoutineMove {
    public static let routineKey = "today.routine"
    public static let skippedKey = "today.routineSkipped"

    public static let appliedKey = "today.routineApplied"

    public static let asideMarker = ".kenarda."

    public enum Outcome: Equatable, Sendable {

        case nothingToDo

        case cleaned


        case setAside

        case moved

        case notSaved

        case locked


        case unreadableMarks


        public var clearsVault: Bool { self == .cleaned || self == .setAside || self == .moved }
    }


    public static func open(_ defaults: UserDefaults) -> RoutineVault {
        defaults.removeObject(forKey: appliedKey)
        return RoutineVault.open(storedValue: defaults.object(forKey: routineKey))
    }



    public static func run(_ defaults: UserDefaults, vault: RoutineVault, documentRoutine: DailyRoutine?,
                           documentSkipped: [String: [String]]?, now: Date,
                           adopt: (_ routine: DailyRoutine, _ skipped: [String: [String]]) -> Bool) -> Outcome {
        let rawMarks = defaults.object(forKey: skippedKey)
        if let documentRoutine {
            let hasRoutineKey = defaults.object(forKey: routineKey) != nil
            guard hasRoutineKey || rawMarks != nil else { return .nothingToDo }
            let sameRoutine = !hasRoutineKey || (!vault.isLocked && vault.routine == documentRoutine)
            var sameMarks = true
            if let rawMarks {
                if let legacy = rawMarks as? [String: [String]] {
                    let known = documentSkipped ?? [:]
                    sameMarks = legacy.allSatisfy { Set($0.value).isSubset(of: Set(known[$0.key] ?? [])) }
                } else {
                    sameMarks = false
                }
            }
            if sameRoutine && sameMarks {
                defaults.removeObject(forKey: routineKey)
                defaults.removeObject(forKey: skippedKey)
                return .cleaned
            }
            setAside(defaults, now: now)
            return .setAside
        }
        guard !vault.isLocked else { return .locked }

        var marks: [String: [String]] = [:]
        if let rawMarks {
            guard let readable = rawMarks as? [String: [String]] else { return .unreadableMarks }
            marks = readable
        }
        guard adopt(vault.routine, marks) else { return .notSaved }
        defaults.removeObject(forKey: routineKey)
        defaults.removeObject(forKey: skippedKey)
        return .moved
    }



    static func setAside(_ defaults: UserDefaults, now: Date) {
        let stamp = Int(now.timeIntervalSince1970)
        for key in [routineKey, skippedKey] {
            guard let value = defaults.object(forKey: key) else { continue }
            var name = "\(key)\(asideMarker)\(stamp)"
            var n = 1
            while defaults.object(forKey: name) != nil { n += 1; name = "\(key)\(asideMarker)\(stamp)-\(n)" }
            defaults.set(value, forKey: name)
            defaults.removeObject(forKey: key)
        }
    }
}
