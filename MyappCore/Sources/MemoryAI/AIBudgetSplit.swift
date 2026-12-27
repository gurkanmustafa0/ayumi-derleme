import SharedKernel






public enum AIBudgetSplitError: Error, Equatable, Sendable {
    case negativeSlice

    case overTotal
    case unknownDevice

    case giverHasOpenRequest

    case moreThanLeft

    case staleGeneration

    case sameDevice

    case overflow

    case wrongLedger
}

public struct AIBudgetSplit: Equatable, Sendable {
    public let total: Money
    public private(set) var slices: [String: Money]

    public private(set) var generation: Int

    public init(total: Money, slices: [String: Money], generation: Int = 1) throws {
        guard slices.values.allSatisfy({ $0.kurus >= 0 }) else { throw AIBudgetSplitError.negativeSlice }
        guard generation >= 1 else { throw AIBudgetSplitError.staleGeneration }
        var sum: Int64 = 0
        for value in slices.values {
            let (next, overflow) = sum.addingReportingOverflow(value.kurus)
            guard !overflow else { throw AIBudgetSplitError.overflow }
            sum = next
        }
        guard sum <= total.kurus else { throw AIBudgetSplitError.overTotal }
        self.total = total
        self.slices = slices
        self.generation = generation
    }

    public func slice(for device: String) -> Money? { slices[device] }




    public var combinedStopPoint: Money {
        Money(kurus: slices.values.reduce(0) { $0 + max(0, $1.kurus - AIBudgetLedger.tolerance.kurus) })
    }




    public mutating func move(_ amount: Money, from giver: String, to taker: String,
                              giverLedger: inout AIBudgetLedger, month: String,
                              expectedGeneration: Int) throws {
        guard expectedGeneration == generation else { throw AIBudgetSplitError.staleGeneration }
        guard giver != taker else { throw AIBudgetSplitError.sameDevice }
        guard generation < Int.max else { throw AIBudgetSplitError.overflow }
        guard let from = slices[giver], let to = slices[taker] else { throw AIBudgetSplitError.unknownDevice }
        guard amount.kurus >= 0 else { throw AIBudgetSplitError.negativeSlice }
        guard giverLedger.monthlyLimit == from else { throw AIBudgetSplitError.wrongLedger }
        guard !giverLedger.hasOpenRequest else { throw AIBudgetSplitError.giverHasOpenRequest }
        let left = from.kurus - giverLedger.used(month: month).kurus
        guard amount.kurus <= left else { throw AIBudgetSplitError.moreThanLeft }
        var ledger = giverLedger
        try ledger.lowerSlice(to: Money(kurus: from.kurus - amount.kurus))
        slices[giver] = Money(kurus: from.kurus - amount.kurus)
        slices[taker] = Money(kurus: to.kurus + amount.kurus)
        generation += 1
        giverLedger = ledger
    }
}

extension AIBudgetLedger {


    mutating func lowerSlice(to slice: Money) throws {
        guard slice.kurus >= 0, slice <= monthlyLimit else { throw AIBudgetSplitError.overTotal }
        setLimitUnchecked(slice)
    }
}
