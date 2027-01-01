import Foundation
import SharedKernel



public enum PlanForm: String, Codable, CaseIterable, Sendable {

    case timed = "saatli"

    case flexible = "esnek"

    case goal = "hedef"

    public var showsTimes: Bool { self == .timed }
}




public struct DayOuting: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case internship = "staj", library = "kutuphane", other = "disari"
        public var title: String {
            switch self {
            case .internship: return "Staj"
            case .library: return "Kütüphane"
            case .other: return "Dışarıda"
            }
        }
    }
    public var kind: Kind
    public var start: Int

    public var earliest: Int
    public var latest: Int

    public var breakStart: Int?
    public var breakEnd: Int?

    public var travel: Int?



    public var studies: Bool?

    public var worksThere: Bool { kind == .library || studies == true }

    public init(kind: Kind, start: Int, earliest: Int, latest: Int, breakStart: Int? = nil, breakEnd: Int? = nil, travel: Int? = nil) {
        self.travel = travel
        self.kind = kind; self.start = start; self.earliest = earliest; self.latest = latest
        self.breakStart = breakStart; self.breakEnd = breakEnd
    }

    public var isUncertain: Bool { earliest < latest }



    func names(_ title: String) -> Bool {
        let words = TaskShaping.words(title)
        guard let last = words.last else { return false }
        switch kind {
        case .internship: return ["staj", "staji", "stajim"].contains(last)
        case .library: return words.count == 1 && last.hasPrefix("kutuphane")
        case .other: return words.count == 1 && ["disari", "disarida"].contains(last)
        }
    }


    public static let blockID = UUID(uuidString: "0A7A0000-0025-4D00-8000-0000000000A7")!
    static let wayID = UUID(uuidString: "0A7A0000-0025-4D00-8000-0000000000C7")!
    static let breakID = UUID(uuidString: "0A7A0000-0025-4D00-8000-0000000000B7")!

    private var way: Int { min(max(travel ?? 0, 0), max((latest - start - 1) / 2, 0)) }



    var blocks: [CoachPilotState.BlockRecord] {
        func block(_ id: UUID, _ title: String, _ s: Int, _ e: Int) -> [CoachPilotState.BlockRecord] {
            s < e ? [.init(id: id, title: title, kind: .fixedObligation, start: s, end: e)] : []
        }
        guard worksThere else { return block(Self.blockID, kind.title, start, latest) }
        var out = block(Self.wayID, "Yol", start, start + way) + block(Self.blockID, "Eve dönüş", latest - way, latest)
        if let s = breakStart, let e = breakEnd { out += block(Self.breakID, "Kahve ve yemek arası", s, e) }
        return out
    }


    var studySpan: [Int]? { worksThere ? [start, latest] : nil }

    func validate() throws {
        guard start >= 0, start <= earliest, earliest <= latest, latest <= MinuteRange.maxEnd, start < latest else {
            throw CoachPilotError.invalidRecord("outing")
        }
        if let travel, !(0...180).contains(travel) { throw CoachPilotError.invalidRecord("outing") }
        switch (breakStart, breakEnd) {
        case (nil, nil): break
        case let (s?, e?) where start <= s && s < e && e <= latest: break
        default: throw CoachPilotError.invalidRecord("outing")
        }
    }
}


public enum DayRefusal: String, CaseIterable, Sendable { case workout = "spor", drums = "bateri", study = "ders" }

extension CoachPilotState.DayRecord {
    func validateDayFacts() throws {
        for (task, records) in tickedBy ?? [:] {
            guard UUID(uuidString: task) != nil, records.count <= 500,
                  records.allSatisfy({ UUID(uuidString: $0.key) != nil && (0...MinuteRange.maxEnd).contains($0.value) })
            else { throw CoachPilotError.invalidRecord("tickedBy") }
        }
        guard (typedBefore ?? [:]).allSatisfy({ UUID(uuidString: $0.key) != nil && (0...MinuteRange.maxEnd).contains($0.value) })
        else { throw CoachPilotError.invalidRecord("typedBefore") }
        if let woke, !(0..<MinuteRange.maxEnd).contains(woke) { throw CoachPilotError.invalidRecord("woke") }
        try outing?.validate()
        for m in [studyAsked, studyBefore, studyNight] { if let m, !(0...1440).contains(m) { throw CoachPilotError.invalidRecord("studyAsked") } }
        if let until, !(1...DayEnd.latest).contains(until) { throw CoachPilotError.invalidRecord("until") }
        if let form, PlanForm(rawValue: form) == nil { throw CoachPilotError.invalidRecord("form") }
        guard (refused ?? []).allSatisfy({ DayRefusal(rawValue: $0) != nil }) else { throw CoachPilotError.invalidRecord("refused") }
    }
}

extension CoachPilotState {

    public func planForm(on day: LocalDay) -> PlanForm {
        record(for: day).accepted.last?.input.form.flatMap(PlanForm.init(rawValue:)) ?? .timed
    }

    public func hasRefused(_ what: DayRefusal, on day: LocalDay) -> Bool {
        record(for: day).refused?.contains(what.rawValue) ?? false
    }



    @discardableResult
    public mutating func setWoke(_ minute: Int?, on day: LocalDay, operationID: OperationID) throws -> Bool {
        if let minute, !(0..<MinuteRange.maxEnd).contains(minute) { throw CoachPilotError.invalidRecord("woke") }
        guard record(for: day).woke != minute else { return false }
        return change(day, operationID) { $0.woke = minute }
    }


    @discardableResult
    public mutating func setTheme(_ next: ThemeBook, operationID: OperationID) throws -> Bool {
        guard next.validate() else { throw CoachPilotError.invalidRecord("theme") }
        guard next != theme, !appliedOperations.contains(operationID.rawValue) else { return false }
        theme = next
        remember(operationID)
        return true
    }
}
