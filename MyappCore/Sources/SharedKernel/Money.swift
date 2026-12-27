public enum MoneyError: Error, Equatable, Sendable {
    case overflow
    case invalidKurus
}



public struct Money: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let kurus: Int64

    public static let zero = Money(kurus: 0)

    public init(kurus: Int64) {
        self.kurus = kurus
    }


    public init(lira: Int64, kurus: Int64 = 0) throws {
        guard (0...99).contains(kurus) else { throw MoneyError.invalidKurus }
        let (base, overflow1) = lira.multipliedReportingOverflow(by: 100)
        let signed = lira < 0 ? -kurus : kurus
        let (total, overflow2) = base.addingReportingOverflow(signed)
        guard !overflow1, !overflow2 else { throw MoneyError.overflow }
        self.kurus = total
    }

    public func adding(_ other: Money) throws -> Money {
        let (value, overflow) = kurus.addingReportingOverflow(other.kurus)
        guard !overflow else { throw MoneyError.overflow }
        return Money(kurus: value)
    }

    public func subtracting(_ other: Money) throws -> Money {
        let (value, overflow) = kurus.subtractingReportingOverflow(other.kurus)
        guard !overflow else { throw MoneyError.overflow }
        return Money(kurus: value)
    }

    public static func < (lhs: Money, rhs: Money) -> Bool { lhs.kurus < rhs.kurus }

    public var description: String {
        let sign = kurus < 0 ? "-" : ""
        let magnitude = kurus.magnitude
        let lira = magnitude / 100
        let rest = magnitude % 100
        return "\(sign)\(lira),\(rest < 10 ? "0" : "")\(rest) TL"
    }
}
