import Foundation
import SharedKernel

public enum WeightTrendPolicyError: Error, Equatable, Sendable {

    case minimumDaysOutOfRange
    case invalidThreshold
}

public struct WeightTrendPolicy: Equatable, Sendable {

    public let preferredCondition: MeasurementCondition?
    public let minimumDaysPerWindow: Int

    public let lossWarningPercent: Double


    public let source: MeasurementSource

    public init(preferredCondition: MeasurementCondition? = .morning,
                minimumDaysPerWindow: Int = 3, lossWarningPercent: Double = 1.0,
                source: MeasurementSource = .manual) throws {
        guard (3...7).contains(minimumDaysPerWindow) else {
            throw WeightTrendPolicyError.minimumDaysOutOfRange
        }
        guard lossWarningPercent.isFinite, lossWarningPercent > 0 else {
            throw WeightTrendPolicyError.invalidThreshold
        }
        self.init(validated: preferredCondition, minimumDaysPerWindow, lossWarningPercent, source)
    }

    private init(validated condition: MeasurementCondition?, _ days: Int, _ percent: Double,
                 _ source: MeasurementSource) {
        self.preferredCondition = condition
        self.minimumDaysPerWindow = days
        self.lossWarningPercent = percent
        self.source = source
    }


    public static let standard = WeightTrendPolicy(validated: .morning, 3, 1.0, .manual)
}

public enum InsufficiencyReason: Equatable, Sendable {
    case tooFewDays(current: Int, previous: Int)
    case mixedConditions



    case conflictingRevisions([RecordID])

    case nonFiniteResult
}

public struct WeightTrendSummary: Equatable, Sendable {
    public let currentAverageKg: Double
    public let previousAverageKg: Double

    public let changePercent: Double

    public let rapidLossWarning: Bool

    public let conditionUnstated: Bool
}

public enum WeightTrendStatus: Equatable, Sendable {
    case sufficient(WeightTrendSummary)
    case insufficient(InsufficiencyReason)
}

public struct WeightTrendResult: Equatable, Sendable {
    public let status: WeightTrendStatus
    public let source: MeasurementSource

    public let usedMeasurementIDs: [RecordID]

    public let daysWithoutPreferredCondition: [LocalDay]

    public let otherSourceCount: Int
}



public enum WeightTrend {

    public static func evaluate(_ measurements: [BodyMeasurement], referenceDay: LocalDay,
                                policy: WeightTrendPolicy = .standard) throws -> WeightTrendResult {
        let currentStart = try referenceDay.adding(days: -6)
        let previousStart = try referenceDay.adding(days: -13)


        let snapshot = RecordSnapshot(measurements, id: \.id)
        guard snapshot.conflicts.isEmpty else {
            return WeightTrendResult(
                status: .insufficient(.conflictingRevisions(snapshot.conflicts)),
                source: policy.source, usedMeasurementIDs: [], daysWithoutPreferredCondition: [],
                otherSourceCount: 0)
        }
        var series: [BodyMeasurement] = []
        var otherSource = Set<RecordID>()
        for item in snapshot.items where item.metric == .weight
            && item.localDay >= previousStart && item.localDay <= referenceDay {
            if item.source == policy.source { series.append(item) } else { otherSource.insert(item.id) }
        }

        var byDay: [LocalDay: [BodyMeasurement]] = [:]
        for item in series { byDay[item.localDay, default: []].append(item) }

        var representatives: [LocalDay: BodyMeasurement] = [:]
        var mismatched: [LocalDay] = []
        for (day, items) in byDay {
            let ordered = items.sorted { ($0.takenAt, $0.id.rawValue.uuidString) < ($1.takenAt, $1.id.rawValue.uuidString) }
            if let match = ordered.first(where: { $0.condition == policy.preferredCondition }) {
                representatives[day] = match
            } else {
                representatives[day] = ordered[0]
                mismatched.append(day)
            }
        }

        let chosen = representatives.sorted { $0.key < $1.key }.map(\.value)
        let current = chosen.filter { $0.localDay >= currentStart }.map(\.value.value)
        let previous = chosen.filter { $0.localDay < currentStart }.map(\.value.value)
        func result(_ status: WeightTrendStatus) -> WeightTrendResult {
            WeightTrendResult(status: status, source: policy.source, usedMeasurementIDs: chosen.map(\.id),
                              daysWithoutPreferredCondition: mismatched.sorted(),
                              otherSourceCount: otherSource.count)
        }

        guard current.count >= policy.minimumDaysPerWindow,
              previous.count >= policy.minimumDaysPerWindow else {
            return result(.insufficient(.tooFewDays(current: current.count, previous: previous.count)))
        }
        let conditions = Set(chosen.map(\.condition))
        guard conditions.count == 1, let condition = conditions.first else {
            return result(.insufficient(.mixedConditions))
        }


        let currentAverage = current.reduce(0) { $0 + $1 / Double(current.count) }
        let previousAverage = previous.reduce(0) { $0 + $1 / Double(previous.count) }
        let change = (currentAverage - previousAverage) / previousAverage * 100
        guard currentAverage.isFinite, previousAverage.isFinite, change.isFinite else {
            return result(.insufficient(.nonFiniteResult))
        }
        let summary = WeightTrendSummary(
            currentAverageKg: currentAverage, previousAverageKg: previousAverage,
            changePercent: change, rapidLossWarning: -change > policy.lossWarningPercent,
            conditionUnstated: condition == nil)
        return result(.sufficient(summary))
    }
}
