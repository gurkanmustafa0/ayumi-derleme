import Foundation
import SharedKernel

public struct CustomMetricID: Hashable, Sendable {
    public let rawValue: UUID
    public init(_ rawValue: UUID) { self.rawValue = rawValue }
}

public enum BodySide: Hashable, Sendable { case left, right }



public enum BodyMetric: Hashable, Sendable {
    case weight, waist, hip, chest, neck, bodyFat
    case arm(BodySide), thigh(BodySide)
    case custom(CustomMetricID, QuantityDimension)

    public var dimension: QuantityDimension {
        switch self {
        case .weight: return .mass
        case .bodyFat: return .ratio
        case .waist, .hip, .chest, .neck, .arm, .thigh: return .length
        case .custom(_, let dimension): return dimension
        }
    }
}



public enum MeasurementCondition: Hashable, Sendable {
    case morningFasted, morning, evening, afterTraining, other
}

public enum MeasurementSource: Hashable, Sendable { case manual, appleHealth }


public enum BodyFatMethod: Hashable, Sendable { case scale, tapeFormula, caliper, other }

public enum MeasurementValidationError: Error, Equatable, Sendable {
    case invalidTimestamp, wrongDimension, notPositive, confirmationRequired
    case bodyFatMethodRequired, methodOnlyForBodyFat
}

public struct BodyMeasurement: Hashable, Sendable {
    public let id: RecordID
    public let metric: BodyMetric

    public let value: Quantity
    public let takenAt: Date
    public let timeZoneIdentifier: String
    public let condition: MeasurementCondition?
    public let source: MeasurementSource
    public let bodyFatMethod: BodyFatMethod?

    public let confirmedOutOfRange: Bool

    public let localDay: LocalDay

    public init(id: RecordID, metric: BodyMetric, value: Quantity, takenAt: Date,
                timeZone: TimeZone, condition: MeasurementCondition? = nil,
                source: MeasurementSource = .manual, bodyFatMethod: BodyFatMethod? = nil,
                confirmedOutOfRange: Bool = false) throws {
        guard let day = try? LocalDay(containing: takenAt, in: timeZone) else {
            throw MeasurementValidationError.invalidTimestamp
        }
        guard value.unit.dimension == metric.dimension else {
            throw MeasurementValidationError.wrongDimension
        }

        guard value.value > 0 else { throw MeasurementValidationError.notPositive }
        if metric == .bodyFat, bodyFatMethod == nil {
            throw MeasurementValidationError.bodyFatMethodRequired
        }
        if bodyFatMethod != nil, metric != .bodyFat {
            throw MeasurementValidationError.methodOnlyForBodyFat
        }
        if MeasurementValidator.check(metric: metric, value: value) == .needsConfirmation,
           !confirmedOutOfRange {
            throw MeasurementValidationError.confirmationRequired
        }
        self.id = id
        self.metric = metric
        self.value = value.standardized
        self.takenAt = takenAt
        self.timeZoneIdentifier = timeZone.identifier
        self.condition = condition
        self.source = source
        self.bodyFatMethod = bodyFatMethod
        self.confirmedOutOfRange = confirmedOutOfRange
        self.localDay = day
    }



    public func isLikelyDuplicate(of other: BodyMeasurement, within seconds: TimeInterval = 120) -> Bool {
        id != other.id && metric == other.metric && source == other.source
            && bodyFatMethod == other.bodyFatMethod
            && abs(takenAt.timeIntervalSince(other.takenAt)) <= seconds
            && abs(value.value - other.value.value) < 1e-9
    }
}

public enum RangeCheck: Equatable, Sendable { case plausible, needsConfirmation }



public enum MeasurementValidator {
    public static func plausibleRange(for metric: BodyMetric) -> ClosedRange<Double>? {
        switch metric {
        case .weight: return 30...300
        case .bodyFat: return 2...70
        case .waist, .hip, .chest: return 40...250
        case .neck: return 20...80
        case .arm: return 15...80
        case .thigh: return 25...120
        case .custom: return nil
        }
    }

    public static func check(metric: BodyMetric, value: Quantity) -> RangeCheck {
        guard let range = plausibleRange(for: metric) else { return .plausible }
        return range.contains(value.standardized.value) ? .plausible : .needsConfirmation
    }
}
