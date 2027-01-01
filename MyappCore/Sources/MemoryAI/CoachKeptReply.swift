import Foundation
import SharedKernel


public struct CoachBill: Codable, Equatable, Sendable {
    public let operationID: UUID
    public let kurus: Int64
    public init(operationID: UUID, cost: Money) { self.operationID = operationID; kurus = cost.kurus }


    fileprivate static func total(_ bills: [CoachBill]) -> Money? {
        var seen = Set<UUID>()
        var total = Money.zero
        for bill in bills {
            guard bill.kurus >= 0, seen.insert(bill.operationID).inserted,
                  let next = try? total.adding(Money(kurus: bill.kurus)) else { return nil }
            total = next
        }
        return total
    }
}




public struct CoachKeptReply: Codable, Equatable, Sendable, Identifiable {

    public struct Turn: Codable, Equatable, Sendable {

        public var queueID: UUID?
        public var planOnly: Bool?

        public var selfStart: Bool?



        public private(set) var learnedMark: String?



        public func keepsLearning(_ mark: String, none: String) -> Bool {
            learnedMark.map { $0 == CoachChatLog.digest([mark]) } ?? (mark == none)
        }
        public var chat: UUID?
        public var ownerWords: String

        public var shownWords: String

        public var day: String?
        public var readOnly: Bool
        public var learningPaused: Bool?
        public var web: Bool
        public var photo: Bool
        public var startedAt: Date




        public var safetyHold: Bool?
        public var isHeld: Bool { safetyHold != false }



        public var importOnly: Bool?


        private var profileMarks: [String]?

        public var hasProfileSnapshot: Bool { profileMarks != nil }

        public func retainsProfile(_ lines: [String]) -> Bool {
            guard let profileMarks else { return false }
            return Set(profileMarks).isSubset(of: Set(lines.map { CoachChatLog.digest([$0]) }))
        }

        public var planningDay: LocalDay? {


            guard let day, let parsed = CoachChatLog.day(day), parsed.description == day else { return nil }
            return parsed
        }

        public init(queueID: UUID?, chat: UUID?, ownerWords: String, shownWords: String, day: String?, readOnly: Bool,
                    web: Bool, photo: Bool, startedAt: Date, profileLines: [String]? = nil, learningPaused: Bool = false,
                    planOnly: Bool = false, safetyHold: Bool = false, selfStart: Bool = false, learnedMark: String? = nil) {
            self.learnedMark = learnedMark.map { CoachChatLog.digest([$0]) }
            self.planOnly = planOnly ? true : nil
            self.safetyHold = safetyHold
            self.selfStart = selfStart ? true : nil
            self.learningPaused = learningPaused ? true : nil
            profileMarks = profileLines?.map { CoachChatLog.digest([$0]) }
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

        let textOnly = result.isPlain || result.truncated || result.answer.hasIncompleteWarning
            || result.answer.decision?.textOnly != false || !CoachStance.read(turn.ownerWords).allowsPlan || turn.isHeld
        if textOnly && !result.isPlain {
            let words = result.answer.reply
            raw = words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "Yanıtta gösterilebilecek metin yok. Hiçbir işlem uygulanmadı." : words
        } else {
            raw = result.raw
        }
        isPlain = textOnly
        truncated = result.truncated
        usedWeb = result.usedWeb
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
        guard let cost = CoachBill.total(bills),
              let answer = isPlain ? CoachAnswer.plain(raw) : CoachAnswer.parse(raw) else { return nil }
        return CoachCallResult(answer: answer, cost: cost, truncated: truncated,
                               usedWeb: usedWeb, inputTokens: inputTokens, outputTokens: outputTokens, raw: raw, isPlain: isPlain)
    }
}


public struct CoachReplyBox: Codable, Equatable, Sendable {
    public private(set) var items: [CoachKeptReply] = []
    public static let limit = 20
    public init() {}


    public var hasValidBills: Bool {


        var seen: [UUID: (kurus: Int64, detached: Bool)] = [:]
        for reply in items {
            guard CoachBill.total(reply.bills) != nil else { return false }
            let detached = !reply.turn.hasProfileSnapshot || reply.turn.chat == nil
            for bill in reply.bills {
                if let known = seen[bill.operationID] {
                    guard detached, known.detached, known.kurus == bill.kurus else { return false }
                }
                seen[bill.operationID] = (bill.kurus, detached)
            }
        }
        return true
    }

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
        guard CoachBill.total(bills) != nil else { return }
        for bill in bills { closeKnown(bill.operationID, kurus: bill.kurus) }
    }
}
