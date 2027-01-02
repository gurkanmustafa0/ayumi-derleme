import Foundation
import SharedKernel







public struct AIPrice: Codable, Equatable, Sendable {
    public var input: Int64
    public var cacheWrite: Int64
    public var cacheRead: Int64
    public var output: Int64

    public init(input: Int64, cacheWrite: Int64, cacheRead: Int64, output: Int64) {
        self.input = input
        self.cacheWrite = cacheWrite
        self.cacheRead = cacheRead
        self.output = output
    }


    public static let coachModel = CoachModel.opus.price(inputTokens: 0)
}




public enum CoachModel: String, Codable, CaseIterable, Sendable {
    case opus = "claude-opus-5-5"
    case sonnet = "claude-sonnet-5-5"
    case haiku = "claude-haiku-5-5"


    public static let haikuLongPrompt = 100_000



    public func price(inputTokens: Int) -> AIPrice {
        switch self {
        case .opus:
            return AIPrice(input: 4_000, cacheWrite: 5_000, cacheRead: 200, output: 20_000)
        case .sonnet:
            return AIPrice(input: 2_000, cacheWrite: 2_500, cacheRead: 100, output: 10_000)
        case .haiku:
            return inputTokens > Self.haikuLongPrompt
                ? AIPrice(input: 500, cacheWrite: 625, cacheRead: 50, output: 2_500)
                : AIPrice(input: 100, cacheWrite: 125, cacheRead: 10, output: 500)
        }
    }

    public var title: String {
        switch self {
        case .opus: return "Opus 5.5 · en güçlü"
        case .sonnet: return "Sonnet 5.5 · dengeli"
        case .haiku: return "Haiku 5.5 · en ucuz"
        }
    }


    public var shortName: String {
        switch self {
        case .opus: return "Opus"
        case .sonnet: return "Sonnet"
        case .haiku: return "Haiku"
        }
    }


    public var typicalDollars: Double {
        let p = price(inputTokens: 3_000)
        return Double(3_000 * p.input + 1_500 * p.output) / 1_000_000_000
    }
}


public struct AIExchange: Codable, Equatable, Sendable {

    public var kurusPerDollar: Int64

    public var taxPercent: Int64

    public init(kurusPerDollar: Int64, taxPercent: Int64) {
        self.kurusPerDollar = kurusPerDollar
        self.taxPercent = taxPercent
    }



    public static let cautious = AIExchange(kurusPerDollar: 5_500, taxPercent: 20)


    public func money(nanoDollars: Int64) -> Money {
        let n = Decimal(nanoDollars) * Decimal(kurusPerDollar) * Decimal(100 + taxPercent)
        var kurus = n / Decimal(100) / Decimal(1_000_000_000)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &kurus, 0, .up)
        return Money(kurus: NSDecimalNumber(decimal: rounded).int64Value)
    }
}


public struct AIUsage: Codable, Equatable, Sendable {
    public var input: Int
    public var cacheWrite: Int
    public var cacheRead: Int
    public var output: Int

    public init(input: Int, cacheWrite: Int = 0, cacheRead: Int = 0, output: Int) {
        self.input = input
        self.cacheWrite = cacheWrite
        self.cacheRead = cacheRead
        self.output = output
    }



    public static let maximumTokens = 2_000_000



    public func nanoDollars(_ price: AIPrice) -> Int64? {
        let parts: [(Int, Int64)] = [(input, price.input), (cacheWrite, price.cacheWrite),
                                     (cacheRead, price.cacheRead), (output, price.output)]
        return Self.checkedSum(parts)
    }




    public static func worstCase(inputTokens: Int, maxOutputTokens: Int, price: AIPrice) -> Int64? {
        let dearestInput: Int64 = max(price.input, price.cacheWrite, price.cacheRead)


        return checkedSum([(inputTokens, dearestInput), (maxOutputTokens, price.output)], most: 10 * maximumTokens)
    }

    static func checkedSum(_ parts: [(Int, Int64)], most: Int = maximumTokens) -> Int64? {
        var total: Int64 = 0
        for (tokens, rate) in parts {
            guard (0...most).contains(tokens), rate >= 0 else { return nil }
            let (cost, o1) = Int64(tokens).multipliedReportingOverflow(by: rate)
            guard !o1 else { return nil }
            let (sum, o2) = total.addingReportingOverflow(cost)
            guard !o2 else { return nil }
            total = sum
        }
        return total
    }
}

public enum AIBudgetError: Error, Equatable, Sendable {

    case busy

    case overBudget(remaining: Money, needed: Money)
    case unknownOperation
    case alreadyClosed
    case invalidLimit

    case invalidMonth
}


public enum AISpending: Equatable, Sendable {


    case capped



    case recorded
}

public struct AIBudgetLedger: Codable, Equatable, Sendable {
    public static let schemaVersion = 1
    public static let defaultLimit = Money(kurus: 50_000)
    public static let tolerance = Money(kurus: 2_000)
    public static let limitRange: ClosedRange<Int64> = 5_000...500_000

    public enum State: String, Codable, Sendable {

        case pending


        case unknown
        case settled

        case released
    }

    public struct Entry: Codable, Equatable, Sendable {
        public let operationID: UUID
        public internal(set) var month: String
        var reservedKurus: Int64
        var actualKurus: Int64?
        public var state: State

        public var reserved: Money { Money(kurus: reservedKurus) }
        public var actual: Money? { actualKurus.map { Money(kurus: $0) } }
    }

    private var monthlyLimitKurus: Int64
    public var monthlyLimit: Money { Money(kurus: monthlyLimitKurus) }
    public private(set) var entries: [Entry]

    public private(set) var latestMonth: String?



    public private(set) var trustedMonth: String?

    public init(monthlyLimit: Money = AIBudgetLedger.defaultLimit) {
        self.monthlyLimitKurus = monthlyLimit.kurus
        self.entries = []
        self.latestMonth = nil
        self.trustedMonth = nil
    }



    public mutating func recoverAfterRestart() {
        for i in entries.indices where entries[i].state == .pending { entries[i].state = .unknown }
    }

    mutating func take(_ others: [Entry], latest: String?, trusted: String?) {
        func step(_ s: State) -> Int { switch s { case .pending: 0; case .unknown: 1; case .settled, .released: 2 } }
        var missing: [Entry] = []
        for other in others {
            guard let i = entries.firstIndex(where: { $0.operationID == other.operationID }) else { missing.append(other); continue }
            if step(other.state) > step(entries[i].state) { entries[i] = other }
        }
        entries = missing + entries
        latestMonth = [latestMonth, latest].compactMap { $0 }.max()
        trustedMonth = [trustedMonth, trusted].compactMap { $0 }.max()
    }


    public mutating func observeServerMonth(_ month: String) {
        guard Self.isValidMonth(month) else { return }
        if trustedMonth.map({ month > $0 }) ?? true { trustedMonth = month }
        if latestMonth.map({ month > $0 }) ?? true { latestMonth = month }
    }



    private static func isValidMonth(_ key: String) -> Bool {
        let p = key.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 2, p[0].count == 4, p[1].count == 2,
              p.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let year = Int(p[0]), year > 0, let m = Int(p[1]) else { return false }
        return (1...12).contains(m)
    }

    public static func month(of date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }


    public var operatingLimit: Money {
        guard monthlyLimit > Self.tolerance else { return .zero }
        return Money(kurus: monthlyLimit.kurus - Self.tolerance.kurus)
    }

    mutating func setLimitUnchecked(_ limit: Money) { monthlyLimitKurus = limit.kurus }

    public mutating func setMonthlyLimit(_ limit: Money) throws {
        guard Self.limitRange.contains(limit.kurus) else { throw AIBudgetError.invalidLimit }
        monthlyLimitKurus = limit.kurus
    }

    private func effectiveMonth(_ month: String) -> String {
        if let trustedMonth { return trustedMonth }
        guard let latestMonth, latestMonth > month else { return month }
        return latestMonth
    }



    public func used(month: String) -> Money {
        let month = effectiveMonth(month)
        var total: Int64 = 0
        for entry in entries {
            let amount: Int64
            switch entry.state {
            case .pending, .unknown: amount = entry.reserved.kurus
            case .settled where entry.month == month: amount = (entry.actual ?? entry.reserved).kurus
            case .settled, .released: continue
            }

            let (sum, overflow) = total.addingReportingOverflow(amount)
            guard amount >= 0, !overflow else { return Money(kurus: .max) }
            total = sum
        }
        return Money(kurus: total)
    }



    public func known(month: String) -> Money {
        let month = effectiveMonth(month)
        let all = entries.filter { $0.state == .settled && $0.month == month }.compactMap(\.actualKurus)
        return Money(kurus: all.reduce(0) { $0.addingReportingOverflow($1).overflow ? .max : $0 + $1 })
    }

    public func remaining(month: String) -> Money {
        guard Self.isValidMonth(month), Self.isValidMonth(effectiveMonth(month)) else { return .zero }
        return Money(kurus: max(0, operatingLimit.kurus - used(month: month).kurus))
    }

    public var hasOpenRequest: Bool {
        entries.contains { $0.state == .pending || $0.state == .unknown }
    }




    public func mayHaveBilled(since before: AIBudgetLedger) -> Bool {
        let known = Set(before.entries.map(\.operationID))
        return entries.contains { !known.contains($0.operationID) && $0.state != .released }
    }


    public var isSending: Bool { entries.contains { $0.state == .pending } }




    public mutating func record(operationID: UUID, worstCase: Money, month: String) throws {
        guard !isSending else { throw AIBudgetError.busy }
        guard !entries.contains(where: { $0.operationID == operationID }) else { throw AIBudgetError.alreadyClosed }
        guard worstCase.kurus >= 0 else { throw AIBudgetError.invalidLimit }
        let kept = effectiveMonth(month)
        let month = Self.isValidMonth(kept) ? kept : month
        latestMonth = month
        entries.append(Entry(operationID: operationID, month: month, reservedKurus: worstCase.kurus, actualKurus: nil, state: .pending))
    }

    public mutating func reserve(operationID: UUID, worstCase: Money, month: String) throws {
        guard !hasOpenRequest else { throw AIBudgetError.busy }
        guard !entries.contains(where: { $0.operationID == operationID }) else { throw AIBudgetError.alreadyClosed }
        guard worstCase.kurus >= 0 else { throw AIBudgetError.invalidLimit }
        guard Self.isValidMonth(month) else { throw AIBudgetError.invalidMonth }
        let month = effectiveMonth(month)
        guard Self.isValidMonth(month) else { throw AIBudgetError.invalidMonth }
        let left = remaining(month: month)
        guard worstCase <= left else { throw AIBudgetError.overBudget(remaining: left, needed: worstCase) }
        latestMonth = month
        entries.append(Entry(operationID: operationID, month: month, reservedKurus: worstCase.kurus, actualKurus: nil, state: .pending))
    }



    public mutating func settle(operationID: UUID, actual: Money) throws {
        let index = try openIndex(operationID)
        guard actual.kurus >= 0 else { throw AIBudgetError.invalidLimit }
        entries[index].actualKurus = actual.kurus
        entries[index].state = .settled
    }




    public mutating func release(operationID: UUID) throws {
        let index = try openIndex(operationID)
        entries[index].state = .released
    }


    public mutating func markUnknown(operationID: UUID) throws {
        let index = try openIndex(operationID)
        entries[index].state = .unknown
    }






    public mutating func markOverrun(operationID: UUID, reported: Money) throws {
        let index = try openIndex(operationID)
        entries[index].reservedKurus = max(entries[index].reservedKurus, reported.kurus)
        entries[index].state = .unknown
    }





    public mutating func resolveUnknown(operationID: UUID, actual: Money, billedMonth: String) throws {
        guard let index = entries.firstIndex(where: { $0.operationID == operationID }) else {
            throw AIBudgetError.unknownOperation
        }
        guard entries[index].state == .unknown else { throw AIBudgetError.alreadyClosed }
        guard actual.kurus >= 0 else { throw AIBudgetError.invalidLimit }


        guard Self.isValidMonth(billedMonth), billedMonth >= entries[index].month else { throw AIBudgetError.invalidMonth }
        entries[index].month = billedMonth
        entries[index].actualKurus = actual.kurus
        entries[index].state = .settled
    }

    mutating func closeKnown(_ id: UUID, kurus: Int64) {
        guard let i = entries.firstIndex(where: { $0.operationID == id && ($0.state == .pending || $0.state == .unknown) }) else { return }
        entries[i].actualKurus = kurus
        entries[i].state = .settled
    }

    private func openIndex(_ id: UUID) throws -> Int {
        guard let index = entries.firstIndex(where: { $0.operationID == id }) else {
            throw AIBudgetError.unknownOperation
        }
        guard entries[index].state == .pending else { throw AIBudgetError.alreadyClosed }
        return index
    }
}
