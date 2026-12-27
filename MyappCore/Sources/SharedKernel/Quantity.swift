public enum QuantityError: Error, Equatable, Sendable {
    case nonFinite
    case incompatibleUnits


    case outOfRange
}

public enum QuantityDimension: Hashable, Sendable {
    case mass
    case length
    case ratio
}



public enum MeasurementUnit: Hashable, Sendable, CaseIterable {
    case kilogram, pound, centimeter, inch, percent

    public var dimension: QuantityDimension {
        switch self {
        case .kilogram, .pound: return .mass
        case .centimeter, .inch: return .length
        case .percent: return .ratio
        }
    }

    public var standard: MeasurementUnit {
        switch dimension {
        case .mass: return .kilogram
        case .length: return .centimeter
        case .ratio: return .percent
        }
    }


    var factorToStandard: Double {
        switch self {
        case .kilogram, .centimeter, .percent: return 1
        case .pound: return 0.45359237
        case .inch: return 2.54
        }
    }
}



public struct Quantity: Hashable, Sendable {
    public let value: Double
    public let unit: MeasurementUnit

    public init(_ value: Double, _ unit: MeasurementUnit) throws {
        guard value.isFinite else { throw QuantityError.nonFinite }
        try Self.checkRepresentable(value, from: 1, to: unit.factorToStandard)
        self.value = value
        self.unit = unit
    }

    private init(validated value: Double, unit: MeasurementUnit) {
        self.value = value
        self.unit = unit
    }


    private static func checkRepresentable(_ value: Double, from: Double, to: Double) throws {
        let result = value * to / from
        guard result.isFinite else { throw QuantityError.outOfRange }
        guard value == 0 || result != 0 else { throw QuantityError.outOfRange }
    }


    public var standardized: Quantity {
        Quantity(validated: value * unit.factorToStandard, unit: unit.standard)
    }

    public func converted(to target: MeasurementUnit) throws -> Quantity {
        guard target.dimension == unit.dimension else { throw QuantityError.incompatibleUnits }
        let standard = standardized.value
        try Self.checkRepresentable(standard, from: target.factorToStandard, to: 1)
        return try Quantity(standard / target.factorToStandard, target)
    }
}
