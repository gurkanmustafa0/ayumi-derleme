import Foundation
import SharedKernel


public enum CardAnswer: String, Codable, CaseIterable, Sendable {
    case known, unknown
}









public struct CardReviewEvent: Codable, Equatable, Sendable {
    public let id: UUID
    public let cardID: UUID

    public let cardRevision: Int

    public let day: PilotStudyDay


    public let atSeconds: Double
    public let answer: CardAnswer

    public init(id: UUID, cardID: UUID, cardRevision: Int, day: LocalDay, at: Date, answer: CardAnswer) {
        self.init(id: id, cardID: cardID, cardRevision: cardRevision, day: PilotStudyDay(day),
                  atSeconds: Self.milliseconds(at.timeIntervalSinceReferenceDate), answer: answer)
    }

    init(id: UUID, cardID: UUID, cardRevision: Int, day: PilotStudyDay, atSeconds: Double, answer: CardAnswer) {
        self.id = id; self.cardID = cardID; self.cardRevision = cardRevision
        self.day = day; self.atSeconds = atSeconds; self.answer = answer
    }



    static func milliseconds(_ seconds: Double) -> Double {
        guard seconds.isFinite, abs(seconds) < 1e12 else { return seconds }
        return (seconds * 1000).rounded() / 1000
    }

    public enum Problem: Error, Equatable, Sendable { case invalidDay(UUID), invalidTime(UUID), invalidRevision(UUID) }

    func validate() throws {
        guard (try? day.value()) != nil else { throw Problem.invalidDay(id) }
        guard atSeconds.isFinite, abs(atSeconds) < 1e12 else { throw Problem.invalidTime(id) }
        guard cardRevision > 0 else { throw Problem.invalidRevision(id) }
    }


    private enum CodingKeys: String, CodingKey { case i, c, r, d, t, a }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let answer: CardAnswer
        switch try c.decode(String.self, forKey: .a) {
        case "k": answer = .known
        case "u": answer = .unknown
        default: throw DecodingError.dataCorruptedError(forKey: .a, in: c, debugDescription: "answer")
        }
        let ms = try c.decode(Int64.self, forKey: .t)
        try self.init(id: c.decode(UUID.self, forKey: .i), cardID: c.decode(UUID.self, forKey: .c),
                      cardRevision: c.decode(Int.self, forKey: .r),
                      day: PilotStudyDay(compact: c.decode(Int.self, forKey: .d)),
                      atSeconds: Double(ms) / 1000, answer: answer)
    }

    public func encode(to encoder: Encoder) throws {
        guard atSeconds.isFinite, abs(atSeconds) < 1e12 else {
            throw EncodingError.invalidValue(atSeconds, .init(codingPath: encoder.codingPath, debugDescription: "time"))
        }
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .i)
        try c.encode(cardID, forKey: .c)
        try c.encode(cardRevision, forKey: .r)
        try c.encode(day.compact, forKey: .d)
        try c.encode(Int64((atSeconds * 1000).rounded()), forKey: .t)
        try c.encode(answer == .known ? "k" : "u", forKey: .a)
    }
}

extension PilotStudyDay {

    var compact: Int { year * 10_000 + month * 100 + day }


    init(compact: Int) {
        self.init(year: compact / 10_000, month: (compact / 100) % 100, day: compact % 100)
    }
}















public struct CardSchedule: Sendable {
    public static let ladder = [1, 3, 7, 21]
    public static let newCardsPerDay = 20
    public static let secondsPerCard = 20

    public enum State: Equatable, Sendable {

        case new

        case due(overdueDays: Int)

        case notDue(next: LocalDay)
    }


    public struct Progress: Equatable, Sendable {

        public let step: Int
        public let due: LocalDay
        public let firstDay: LocalDay
        public let lastDay: LocalDay
        public let reviews: Int
        public let wrong: Int
    }

    public let today: LocalDay
    public let states: [UUID: State]
    public let progress: [UUID: Progress]

    public let queue: [UUID]
    public let dueCount: Int
    public let newInQueue: Int

    public let newStartedToday: Int

    public let answeredToday: Int

    public var newLimitLeft: Int { max(0, Self.newCardsPerDay - newStartedToday) }
    public var summary: CardDaySummary { CardDaySummary(due: dueCount, new: newInQueue, answered: answeredToday) }


    public init(store: StudyCardStore, history: CardReviewHistory, today: LocalDay) throws {
        try self.init(store: store, events: history.recent, folded: history.folded, today: today)
    }


    public init(store: StudyCardStore, events: [CardReviewEvent], folded: [CardFoldedProgress] = [],
                today: LocalDay) throws {
        let archivedDecks = Set(store.decks.filter(\.isArchived).map(\.id))
        let deckOrder = Dictionary(uniqueKeysWithValues: store.decks.enumerated().map { ($0.element.id, $0.offset) })
        let ordered = store.cards.enumerated().sorted {


            let x = AskedAgainCard.isMine($0.element), y = AskedAgainCard.isMine($1.element)
            if x != y { return x }
            let a = deckOrder[$0.element.deckID] ?? 0, b = deckOrder[$1.element.deckID] ?? 0
            return a != b ? a < b : $0.offset < $1.offset
        }.map(\.element)
        try self.init(cards: ordered.filter { $0.status == .active && !archivedDecks.contains($0.deckID) }.map(\.id),
                      events: events, folded: folded, today: today)
    }




    public init(cards: [UUID], events: [CardReviewEvent], folded: [CardFoldedProgress] = [],
                today: LocalDay) throws {
        self.today = today
        let byCard = try Self.sortedByCard(events)
        var start: [UUID: Progress] = [:]
        for entry in folded {
            try entry.validate()
            guard start.updateValue(entry.progress, forKey: entry.cardID) == nil else {
                throw CardFoldedProgress.Problem.duplicate(entry.cardID)
            }
        }
        var progress: [UUID: Progress] = [:]
        var newToday = 0, answered = 0
        for card in Set(byCard.keys).union(start.keys) {
            let list = byCard[card] ?? []
            guard let p = try Self.replay(list, from: start[card]) else { continue }
            progress[card] = p
            if p.firstDay == today { newToday += 1 }

            if list.contains(where: { (try? $0.day.value()) == today }) || start[card]?.lastDay == today {
                answered += 1
            }
        }
        var states: [UUID: State] = [:]
        var due: [(UUID, LocalDay, Int)] = []
        var fresh: [UUID] = []
        for (index, card) in cards.enumerated() {
            if let p = progress[card] {
                if p.due <= today {
                    states[card] = .due(overdueDays: today.days(since: p.due))
                    due.append((card, p.due, index))
                } else {
                    states[card] = .notDue(next: p.due)
                }
            } else {
                states[card] = .new
                fresh.append(card)
            }
        }
        due.sort { $0.1 != $1.1 ? $0.1 < $1.1 : $0.2 < $1.2 }
        let newCount = min(fresh.count, max(0, Self.newCardsPerDay - newToday))
        self.states = states
        self.progress = progress
        self.queue = due.map(\.0) + fresh.prefix(newCount)
        self.dueCount = due.count
        self.newInQueue = newCount
        self.newStartedToday = newToday
        self.answeredToday = answered
    }






    public func free(_ cards: [UUID]) -> [UUID] {
        func rank(_ id: UUID) -> (Int, Int)? {
            switch states[id] {
            case .due(let days)?: return (0, -days)
            case .new?: return (1, 0)
            case .notDue(let next)?: return (progress[id]?.lastDay == today ? 3 : 2, next.days(since: today))
            case nil: return nil
            }
        }
        return cards.enumerated().compactMap { i, id in rank(id).map { (id, $0.0, $0.1, i) } }
            .sorted { ($0.1, $0.2, $0.3) < ($1.1, $1.2, $1.3) }.map(\.0)
    }


    static func sortedByCard(_ events: [CardReviewEvent]) throws -> [UUID: [CardReviewEvent]] {
        var byCard: [UUID: [(offset: Int, event: CardReviewEvent)]] = [:]
        for (offset, event) in events.enumerated() {
            try event.validate()
            byCard[event.cardID, default: []].append((offset, event))
        }
        return byCard.mapValues { list in
            list.sorted {
                let a = $0.event.day, b = $1.event.day
                if a != b { return (a.year, a.month, a.day) < (b.year, b.month, b.day) }
                if $0.event.atSeconds != $1.event.atSeconds { return $0.event.atSeconds < $1.event.atSeconds }
                return $0.offset < $1.offset
            }.map(\.event)
        }
    }



    static func replay(_ events: [CardReviewEvent], from start: Progress? = nil) throws -> Progress? {
        var step = start?.step ?? 0
        var due = start?.due
        var wrong = start?.wrong ?? 0
        var lastDay = start?.lastDay
        guard let firstDay = try start?.firstDay ?? events.first?.day.value() else { return nil }
        for event in events {
            let day = try event.day.value()
            lastDay = day
            switch event.answer {
            case .unknown:
                step = 0
                wrong += 1
                due = try day.adding(days: 1)
            case .known:
                if let current = due, day < current { continue }
                step = min(step + 1, ladder.count)
                due = try day.adding(days: ladder[step - 1])
            }
        }

        return Progress(step: step, due: due ?? firstDay, firstDay: firstDay, lastDay: lastDay ?? firstDay,
                        reviews: (start?.reviews ?? 0) + events.count, wrong: wrong)
    }


    public static func planningDay(at date: Date, in timeZone: TimeZone = .current) throws -> LocalDay {
        try LocalDay(planningDayContaining: date, in: timeZone)
    }
}



public struct CardDaySummary: Equatable, Sendable {
    public let due: Int
    public let new: Int

    public let answered: Int
    public init(due: Int, new: Int, answered: Int = 0) {
        self.due = due; self.new = new; self.answered = answered
    }

    public var total: Int { due + new }

    public var estimatedMinutes: Int { Self.minutes(total) }



    public var dayMinutes: Int { Self.minutes(answered + total) }

    private static func minutes(_ cards: Int) -> Int { (max(0, cards) * CardSchedule.secondsPerCard + 59) / 60 }
}
