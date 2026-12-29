import Foundation
import SharedKernel







public enum ShortcutRequest: Equatable, Sendable {

    case addWater(milliliters: Int)

    case logWeight(tenthsOfKilogram: Int)

    case openToday

    case openStudy

    case thought(String)

    public static let prefix = "myapp.shortcut."
    static let thoughtMark = "thought."

    public static let openThoughts = "myapp.quick.thought"

    public static func thought(said: String) -> ShortcutRequest? { Thought.clean(said).map { .thought($0) } }

    public static let defaultWaterMilliliters = 250
    public static let waterRange = 50...2000

    public static let weightRange = 30.0...250.0



    public static func water(_ milliliters: Int?) -> ShortcutRequest? {
        let ml = milliliters ?? defaultWaterMilliliters
        return waterRange.contains(ml) ? .addWater(milliliters: ml) : nil
    }


    public static func weight(_ kilograms: Double) -> ShortcutRequest? {
        guard kilograms.isFinite else { return nil }
        let tenths = (kilograms * 10).rounded()
        guard weightRange.contains(tenths / 10) else { return nil }
        return .logWeight(tenthsOfKilogram: Int(tenths))
    }


    public var kilograms: Double? {
        if case .logWeight(let t) = self { return Double(t) / 10 }
        return nil
    }


    public var action: String {
        switch self {
        case .addWater(let ml): return Self.prefix + "water.\(ml)"
        case .logWeight(let t): return Self.prefix + "weight.\(t)"
        case .openToday: return Self.prefix + "today"
        case .openStudy: return Self.prefix + "study"
        case .thought(let text): return Self.prefix + Self.thoughtMark + Data(text.utf8).base64EncodedString()
        }
    }


    public init?(action: String) {
        guard action.hasPrefix(Self.prefix) else { return nil }
        let rest = action.dropFirst(Self.prefix.count)
        if rest.hasPrefix(Self.thoughtMark) {
            guard let data = Data(base64Encoded: String(rest.dropFirst(Self.thoughtMark.count))), let said = String(data: data, encoding: .utf8), let text = Thought.clean(said) else { return nil }
            self = .thought(text)
            return
        }
        let parts = rest.split(separator: ".", omittingEmptySubsequences: false)
        func number(_ s: Substring) -> Int? {
            guard !s.isEmpty, s.count <= 5, s.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return Int(s)
        }
        switch (parts.first, parts.count) {
        case ("today", 1): self = .openToday
        case ("study", 1): self = .openStudy
        case ("water", 2):
            guard let ml = number(parts[1]), let r = Self.water(ml) else { return nil }
            self = r
        case ("weight", 2):
            guard let t = number(parts[1]), let r = Self.weight(Double(t) / 10) else { return nil }
            self = r
        default: return nil
        }
    }


    public static func weightNeedsCheck(_ kilograms: Double) -> String {
        "Siri'den gelen \(formatted(kilograms)) kg alışılmadık görünüyor; kaydetmedim. Doğruysa Kilo kartından kaydet."
    }


    public static func formatted(_ kilograms: Double) -> String {
        let tenths = Int((kilograms * 10).rounded())
        return tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10),\(abs(tenths % 10))"
    }
}













public struct PendingActionQueue: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public let action: String
        public let queuedAt: Date

        public let planningDay: LocalDay?
    }


    public struct Taken: Equatable, Sendable {
        public let action: String

        public let planningDay: LocalDay?


        public let inferredDay: LocalDay?

        public init(action: String, planningDay: LocalDay?, inferredDay: LocalDay?) {
            self.action = action
            self.planningDay = planningDay
            self.inferredDay = inferredDay
        }
    }


    public enum WriteDay: Equatable, Sendable {

        case current

        case earlier(LocalDay)

        case refused
    }


    public static let capacity = 8


    public static let maxAge: TimeInterval = 15 * 60
    public static let maxActionLength = 120

    static let maxThoughtLength = 3_000

    public private(set) var entries: [Entry]

    public init() {
        entries = []
    }



    public init(stored: [String]) {
        entries = Array(stored.compactMap(Self.entry).prefix(Self.capacity))
    }

    public var stored: [String] {
        entries.map { e in
            let seconds = Int(e.queuedAt.timeIntervalSince1970)
            guard let day = e.planningDay else { return "\(seconds)|\(e.action)" }
            return "\(seconds)|\(day.description)|\(e.action)"
        }
    }



    public mutating func enqueue(_ action: String, at now: Date, timeZone: TimeZone) -> Bool {
        guard entries.count < Self.capacity, Self.isPlain(action), now.timeIntervalSince1970.isFinite,
              let day = try? LocalDay(planningDayContaining: now, in: timeZone) else { return false }
        entries.append(Entry(action: action, queuedAt: Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down)),
                             planningDay: day))
        return true
    }



    public mutating func takeAll(now: Date, timeZone: TimeZone) -> (actions: [Taken], expired: Int) {
        let taken = entries
        entries = []
        var actions: [Taken] = []
        var expired = 0
        for entry in taken {
            if !Self.isThought(entry.action), abs(now.timeIntervalSince(entry.queuedAt)) > Self.maxAge {
                expired += 1
            } else {
                let inferred = entry.planningDay == nil
                    ? try? LocalDay(planningDayContaining: entry.queuedAt, in: timeZone) : nil
                actions.append(Taken(action: entry.action, planningDay: entry.planningDay, inferredDay: inferred))
            }
        }
        return (actions, expired)
    }







    public static func writeDay(_ taken: Taken, current: LocalDay, takesDay: Bool) -> WriteDay {
        guard let day = taken.planningDay else {
            return taken.inferredDay == current ? .current : .refused
        }
        if day == current { return .current }
        return day < current && takesDay ? .earlier(day) : .refused
    }


    public static func expiredLine(_ count: Int) -> String {
        "Siri'den gelen \(count) istek uzun süre beklediği için kaydedilmedi; gerekirse yeniden söyle."
    }



    public static let dayChangedLine = "Siri'den gelen bir kayıt başka bir planlama gününe aitti; kaydetmedim. Gün değişti; kaydı yeniden yap."


    public static func waterOnEarlierDayLine(_ milliliters: Int, day: LocalDay) -> String {
        "Siri'den gelen \(milliliters) ml su, istendiği gün olan \(day.day) \(GoalText.months[day.month - 1]) gününe eklendi."
    }


    private static func isThought(_ action: String) -> Bool { action.hasPrefix(ShortcutRequest.prefix + ShortcutRequest.thoughtMark) }

    private static func isPlain(_ action: String) -> Bool {
        !action.isEmpty && action.count <= (isThought(action) ? maxThoughtLength : maxActionLength)
            && !action.contains(where: { $0.isNewline || $0 == "|" })
    }



    private static func entry(_ line: String) -> Entry? {
        let parts = line.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3, let seconds = Int(parts[0]) else { return nil }
        let action = String(parts[parts.count - 1])
        guard isPlain(action) else { return nil }
        var day: LocalDay?
        if parts.count == 3 {
            guard let d = Self.day(parts[1]) else { return nil }
            day = d
        }
        return Entry(action: action, queuedAt: Date(timeIntervalSince1970: TimeInterval(seconds)), planningDay: day)
    }

    private static func day(_ text: Substring) -> LocalDay? {
        let p = text.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 3, p[0].count == 4, p[1].count == 2, p[2].count == 2,
              p.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]) else { return nil }
        return try? LocalDay(year: y, month: m, day: d)
    }
}




public struct QuickActionBatchOutcome: Equatable, Sendable {
    public enum Result: Equatable, Sendable {

        case done

        case noted(String)

        case failed(String)
    }

    public private(set) var results: [Result] = []
    private var expired = 0

    public init() {}

    public mutating func record(_ result: Result) {
        results.append(result)
    }

    public mutating func recordExpired(_ count: Int) {
        expired += max(0, count)
    }




    public var message: String? {
        var lines: [String] = []
        for r in results {
            switch r {
            case .done: continue
            case .noted(let t), .failed(let t):
                if !t.isEmpty, !lines.contains(t) { lines.append(t) }
            }
        }
        if expired > 0 { lines.append(PendingActionQueue.expiredLine(expired)) }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }



    public var needsLook: Bool { message != nil }
}
