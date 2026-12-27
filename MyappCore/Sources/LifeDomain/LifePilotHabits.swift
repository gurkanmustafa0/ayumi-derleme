import Foundation
import SharedKernel




extension LifePilotState {

    public static let defaultWaterTarget = 2500
    public static let waterTargetRange = 500...6000
    public static let maximumWaterPerDay = 10_000
    public static let proteinTargetRange = 20...400

    public struct WaterRecord: Codable, Equatable, Sendable {
        public var day: String

        public var ml: Int
    }

    func validateHabits() throws {
        guard Self.waterTargetRange.contains(waterTarget) else { throw LifePilotError.invalidRecord("waterTarget") }
        if let p = proteinTarget, !Self.proteinTargetRange.contains(p) { throw LifePilotError.invalidRecord("proteinTarget") }
        var days = Set<String>()
        for w in water {
            _ = try Self.day(w.day)
            guard (1...Self.maximumWaterPerDay).contains(w.ml), days.insert(w.day).inserted else {
                throw LifePilotError.invalidRecord("water")
            }
        }
    }


    public func water(on day: LocalDay) -> Int {
        water.first { $0.day == day.description }?.ml ?? 0
    }



    public mutating func changeWater(by delta: Int, on day: LocalDay, operationID: OperationID) throws -> Bool {
        let next = water(on: day) + delta
        guard (0...Self.maximumWaterPerDay).contains(next) else { throw LifePilotError.invalidInput("water") }
        return try once(operationID) { s in
            s.water.removeAll { $0.day == day.description }
            if next > 0 { s.water.append(WaterRecord(day: day.description, ml: next)) }
        }
    }

    public mutating func setWaterTarget(_ target: Int, operationID: OperationID) throws -> Bool {
        guard Self.waterTargetRange.contains(target) else { throw LifePilotError.invalidInput("waterTarget") }
        return try once(operationID) { $0.waterTarget = target }
    }

    public mutating func setProteinTarget(_ grams: Int?, operationID: OperationID) throws -> Bool {
        if let g = grams, !Self.proteinTargetRange.contains(g) { throw LifePilotError.invalidInput("proteinTarget") }
        return try once(operationID) { $0.proteinTarget = grams }
    }



    public func fatSeries(days: Int, endingOn day: LocalDay,
                          timeZone: TimeZone) -> [(date: Date, percent: Double, kg: Double)] {
        guard let start = try? day.adding(days: -(days - 1)).start(in: timeZone),
              let end = try? day.adding(days: 1).start(in: timeZone) else { return [] }
        return measurements(.weight)
            .filter { $0.takenAt >= start && $0.takenAt < end }
            .sorted { $0.takenAt < $1.takenAt }
            .compactMap { m in
                guard let p = m.fatPercent, let kg = m.fatKg else { return nil }
                return (m.takenAt, p, kg)
            }
    }


    public func series(_ metric: Metric, days: Int, endingOn day: LocalDay,
                       timeZone: TimeZone) -> [(date: Date, value: Double)] {
        guard let start = try? day.adding(days: -(days - 1)).start(in: timeZone),
              let end = try? day.adding(days: 1).start(in: timeZone) else { return [] }
        return measurements(metric)
            .filter { $0.takenAt >= start && $0.takenAt < end }
            .sorted { $0.takenAt < $1.takenAt }
            .map { ($0.takenAt, $0.value) }
    }
}
