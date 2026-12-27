import Foundation
import SharedKernel


public struct CoachBill: Codable, Equatable, Sendable {
    public let operationID: UUID
    public let kurus: Int64
    public init(operationID: UUID, cost: Money) { self.operationID = operationID; kurus = cost.kurus }
}




public struct CoachKeptReply: Codable, Equatable, Sendable, Identifiable {

    public struct Turn: Codable, Equatable, Sendable {

        public var queueID: UUID?
        public var chat: UUID?
        public var ownerWords: String

        public var shownWords: String

        public var day: String?
        public var readOnly: Bool
        public var web: Bool
        public var photo: Bool
        public var startedAt: Date

        public var planningDay: LocalDay? {
            let p = (day ?? "").split(separator: "-").compactMap { Int($0) }
            return p.count == 3 ? try? LocalDay(year: p[0], month: p[1], day: p[2]) : nil
        }

        public init(queueID: UUID?, chat: UUID?, ownerWords: String, shownWords: String, day: String?, readOnly: Bool,
                    web: Bool, photo: Bool, startedAt: Date) {
            self.queueID = queueID; self.chat = chat; self.ownerWords = ownerWords; self.shownWords = shownWords
            self.day = day; self.readOnly = readOnly; self.web = web; self.photo = photo; self.startedAt = startedAt
        }
    }


    public let id: UUID
    public let turn: Turn

    let raw: String
    let isPlain: Bool
    let truncated: Bool
    let usedWeb: Bool
    let inputTokens: Int
    let outputTokens: Int
    public let bills: [CoachBill]

    public internal(set) var shown: Bool?

    public init(id: UUID, turn: Turn, result: CoachCallResult, bills: [CoachBill]) {
        self.id = id; self.turn = turn
        raw = result.raw; isPlain = result.isPlain; truncated = result.truncated; usedWeb = result.usedWeb
        inputTokens = result.inputTokens; outputTokens = result.outputTokens
        self.bills = bills
    }



    public static func noteID(answer: UUID, index: Int) -> UUID {
        var b = answer.uuid
        b.14 ^= UInt8(truncatingIfNeeded: (index + 1) >> 8)
        b.15 ^= UInt8(truncatingIfNeeded: index + 1)
        return UUID(uuid: b)
    }

    public var result: CoachCallResult? {
        guard let answer = isPlain ? CoachAnswer.plain(raw) : CoachAnswer.parse(raw) else { return nil }
        return CoachCallResult(answer: answer, cost: Money(kurus: bills.reduce(0) { $0 + $1.kurus }), truncated: truncated,
                               usedWeb: usedWeb, inputTokens: inputTokens, outputTokens: outputTokens, raw: raw, isPlain: isPlain)
    }
}


public struct CoachReplyBox: Codable, Equatable, Sendable {
    public private(set) var items: [CoachKeptReply] = []
    public static let limit = 20
    public init() {}

    public mutating func keep(_ reply: CoachKeptReply) {
        items.removeAll { $0.id == reply.id }
        items = Array((items + [reply]).suffix(Self.limit))
    }
    public mutating func remove(_ id: UUID) { items.removeAll { $0.id == id } }
    public mutating func markShown(_ id: UUID) {
        if let i = items.firstIndex(where: { $0.id == id }) { items[i].shown = true }
    }
}

extension AIBudgetLedger {


    public mutating func settle(kept bills: [CoachBill]) {
        for bill in bills where bill.kurus >= 0 { closeKnown(bill.operationID, kurus: bill.kurus) }
    }
}
