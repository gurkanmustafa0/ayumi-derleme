import Foundation
import SharedKernel








public enum QuickTap: String, CaseIterable, Sendable {

    case water

    case drums

    public var amount: Int {
        switch self {
        case .water: return 250
        case .drums: return 15
        }
    }
}

extension LifePilotState {





    public mutating func recordQuickTap(_ tap: QuickTap, on day: LocalDay, operationID: OperationID) throws -> Bool {
        switch tap {
        case .water: return try changeWater(by: tap.amount, on: day, operationID: operationID)
        case .drums: return try addPracticeMinutes(tap.amount, .drums, on: day, operationID: operationID)
        }
    }





    public mutating func undoQuickTap(_ tap: QuickTap, on day: LocalDay, totalAfterTap: Int,
                                      operationID: OperationID) throws -> Bool {
        if appliedOperations.contains(operationID.rawValue) { return false }
        switch tap {
        case .water:
            return try changeWater(by: -tap.amount, on: day, operationID: operationID)
        case .drums:
            guard practice(.drums, on: day)?.minutes == totalAfterTap, totalAfterTap >= tap.amount else {
                throw LifePilotError.invalidInput("quickTapChanged")
            }
            return try setPracticeMinutes(totalAfterTap - tap.amount, .drums, on: day, operationID: operationID)
        }
    }
}





public enum QuickRecordKind: String, CaseIterable, Sendable {
    case water, drums, favouriteMeal, study, workout, meal, weight, sleep, task
}

public enum QuickRecordOrder {





    public static func ordered(_ available: [QuickRecordKind], usageDays: [QuickRecordKind: Int],
                               doneToday: Set<QuickRecordKind>) -> [QuickRecordKind] {
        let base = QuickRecordKind.allCases
        func rank(_ kind: QuickRecordKind) -> (Int, Int, Int) {
            let done = doneToday.contains(kind) ? 1 : 0
            let used = -(usageDays[kind] ?? 0)
            let fixed = base.firstIndex(of: kind) ?? base.count
            return (done, used, fixed)
        }
        var seen = Set<QuickRecordKind>()
        let unique = available.filter { seen.insert($0).inserted }
        return unique.sorted { rank($0) < rank($1) }
    }
}

extension LifePilotState {



    public func quickUsageDays(endingOn day: LocalDay, days: Int = 14,
                               timeZone: TimeZone) -> [QuickRecordKind: Int] {
        let window = Set((0..<max(0, days)).compactMap { try? day.adding(days: -$0).description })
        var used: [QuickRecordKind: Set<String>] = [:]
        func note(_ kind: QuickRecordKind, _ d: String) {
            guard window.contains(d) else { return }
            used[kind, default: []].insert(d)
        }
        for w in water where w.ml > 0 { note(.water, w.day) }
        for p in practices where p.activity == .drums && (p.minutes > 0 || p.done) { note(.drums, p.day) }
        for w in workouts { note(.workout, w.day) }
        for s in sleep { note(.sleep, s.day) }
        for m in meals { note(.meal, m.day); note(.favouriteMeal, m.day) }
        for m in measurements where m.metric == .weight {
            let zone = TimeZone(identifier: m.timeZone) ?? timeZone
            if let d = try? LocalDay(containing: m.takenAt, in: zone) { note(.weight, d.description) }
        }
        return used.mapValues(\.count)
    }
}






public struct BodyReading: Equatable, Sendable {
    public enum Fat: Equatable, Sendable {
        case measured(percent: Double, kg: Double)

        case missing
    }

    public let weight: LifePilotState.MeasurementRecord
    public let fat: Fat


    public let olderFatAt: Date?

    static func fat(of m: LifePilotState.MeasurementRecord) -> Fat {
        guard let p = m.fatPercent, let kg = m.fatKg else { return .missing }
        return .measured(percent: p, kg: kg)
    }
}

public struct MeasurementHistoryEntry: Equatable, Sendable {
    public let record: LifePilotState.MeasurementRecord

    public let fat: BodyReading.Fat?
}

extension LifePilotState {
    public var latestBodyReading: BodyReading? {
        let weights = measurements(.weight)
        guard let latest = weights.first else { return nil }
        let fat = BodyReading.fat(of: latest)
        let older = fat == .missing ? weights.dropFirst().first { $0.fatPercent != nil }?.takenAt : nil
        return BodyReading(weight: latest, fat: fat, olderFatAt: older)
    }



    public var measurementHistory: [MeasurementHistoryEntry] {
        measurements
            .sorted { ($0.takenAt, $0.id.uuidString) > ($1.takenAt, $1.id.uuidString) }
            .map { MeasurementHistoryEntry(record: $0, fat: $0.metric == .weight ? BodyReading.fat(of: $0) : nil) }
    }
}





public enum HealthReadStatus: Equatable, Sendable {

    case unavailable

    case notConnected

    case notReadYet

    case otherDay

    case readToday(steps: Int?, walkMinutes: Int?, isLate: Bool)


    public static let lateAfter: TimeInterval = 3 * 3600

    public static func evaluate(builtIn: Bool, connected: Bool, figuresDay: LocalDay?, steps: Int?,
                                walkMinutes: Int?, readAt: Date?, today: LocalDay?, now: Date) -> HealthReadStatus {
        guard builtIn else { return .unavailable }
        guard connected else { return .notConnected }
        guard let figuresDay, let today else { return .notReadYet }
        guard figuresDay == today else { return .otherDay }
        let late = readAt.map { now.timeIntervalSince($0) > lateAfter } ?? true
        return .readToday(steps: steps, walkMinutes: walkMinutes, isLate: late)
    }

    public var summary: String {
        switch self {
        case .unavailable: return "Bu sürümde Apple Sağlık yok"
        case .notConnected: return "Bağlı değil"
        case .notReadYet: return "Henüz okunmadı"
        case .otherDay: return "Bugünün verisi henüz okunmadı"
        case let .readToday(steps, walk, late):
            var parts: [String] = []
            if let steps { parts.append(Self.grouped(steps) + " adım") }
            if let walk { parts.append("yürüyüş \(walk) dk") }
            if parts.isEmpty { parts.append("Bugün adım verisi yok") }
            if late { parts.append("son okuma eski") }
            return parts.joined(separator: " · ")
        }
    }


    static func grouped(_ value: Int) -> String {
        let digits = String(value.magnitude)
        var out = ""
        for (i, c) in digits.enumerated() {
            if i > 0, (digits.count - i) % 3 == 0 { out.append(".") }
            out.append(c)
        }
        return (value < 0 ? "-" : "") + out
    }
}
