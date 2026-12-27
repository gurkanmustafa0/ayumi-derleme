import Foundation
import SharedKernel



public enum TimedKind: String, Hashable, Sendable, CaseIterable {
    case workout
    case drums
    case dinner

    case shower

    case snack
}





public struct TimeRules: Codable, Hashable, Sendable {

    public var enabled: Bool

    public var wakeBufferMinutes: Int

    public var morningEnd: Int

    public var drumsStart: Int
    public var drumsEnd: Int


    public var dinnerStart: Int
    public var dinnerMinutes: Int

    public init(enabled: Bool, wakeBufferMinutes: Int, morningEnd: Int, drumsStart: Int, drumsEnd: Int,
                dinnerStart: Int, dinnerMinutes: Int) {
        self.enabled = enabled
        self.wakeBufferMinutes = wakeBufferMinutes
        self.morningEnd = morningEnd
        self.drumsStart = drumsStart
        self.drumsEnd = drumsEnd
        self.dinnerStart = dinnerStart
        self.dinnerMinutes = dinnerMinutes
    }



    public static let ownerDefault = TimeRules(enabled: true, wakeBufferMinutes: 30, morningEnd: 12 * 60,
                                               drumsStart: 15 * 60, drumsEnd: 19 * 60,
                                               dinnerStart: 19 * 60 + 30, dinnerMinutes: 60)

    public func validate() throws {
        guard (0...180).contains(wakeBufferMinutes),
              (1...MinuteRange.maxEnd).contains(morningEnd),
              drumsStart >= 0, drumsStart < drumsEnd, drumsEnd <= MinuteRange.maxEnd,
              (15...180).contains(dinnerMinutes),
              dinnerStart >= 0, dinnerStart + dinnerMinutes <= MinuteRange.maxEnd
        else { throw PlannerError.invalidRange }
    }


    public var dinnerRange: MinuteRange? {
        try? MinuteRange(start: dinnerStart, end: dinnerStart + dinnerMinutes)
    }


    func window(for kind: TimedKind, windowStart: Int) -> (start: Int, end: Int) {
        switch kind {
        case .workout: return (windowStart, morningEnd)
        case .drums: return (drumsStart, drumsEnd)
        case .dinner: return (dinnerStart, dinnerStart + dinnerMinutes)
        case .shower, .snack: return (windowStart, MinuteRange.maxEnd)
        }
    }
}

extension TaskShaping {




    static let sportWords: Set<String> = ["spor", "sporu", "spora", "sporda", "spordan", "sporun"]
    static let sportPrefixes = ["antrenman", "idman", "gym", "fitness"]
    static let drumsWords = ["bateri", "davul", "drum"]


    static func namesSport(_ w: [String]) -> Bool {
        w.contains(where: sportWords.contains) || w.contains { word in sportPrefixes.contains { word.hasPrefix($0) } }
    }



    static func namesDinner(_ w: [String]) -> Bool {
        if w == ["yemek"] || w.contains("dinner") { return true }
        return zip(w, w.dropFirst()).contains { $0 == "aksam" && $1.hasPrefix("yemeg") }
    }









    public static func timedKind(forTitle title: String, module: OwnerModule,
                                 rules: Int = PlanningInput.currentRules) -> TimedKind? {
        guard module != .study else { return nil }
        let w = words(title)
        if w.contains(where: { word in drumsWords.contains { word.hasPrefix($0) } }) { return .drums }






        guard rules >= 5 else { return legacyTimedKind(w) }
        if namesSport(w) { return .workout }
        if namesDinner(w) { return .dinner }
        guard rules >= 6 else { return nil }
        if w.first == "dus" { return .shower }
        if w == ["protein", "bar"] || w == ["bar"] { return .snack }
        return nil
    }



    static let legacyWorkoutWords = ["spor", "antrenman", "salon", "gym", "fitness", "egzersiz", "workout"]
    static let legacyDinnerWords = ["yemek", "aksam yemegi", "dinner"]

    static func legacyTimedKind(_ w: [String]) -> TimedKind? {
        func has(_ keys: [String]) -> Bool {
            keys.contains { key in
                key.contains(" ") ? w.joined(separator: " ").contains(key) : w.contains { $0.hasPrefix(key) }
            }
        }
        if has(legacyWorkoutWords) { return .workout }
        if has(legacyDinnerWords) { return .dinner }
        return nil
    }


    public static func isDrums(_ title: String) -> Bool {
        let w = words(title)
        return w.contains { word in drumsWords.contains { word.hasPrefix($0) } }
    }
}
