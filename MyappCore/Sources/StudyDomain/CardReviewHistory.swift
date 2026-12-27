import Foundation
import SharedKernel









public struct CardFoldedProgress: Equatable, Sendable {
    public let cardID: UUID
    public let progress: CardSchedule.Progress

    public init(cardID: UUID, progress: CardSchedule.Progress) {
        self.cardID = cardID
        self.progress = progress
    }

    public enum Problem: Error, Equatable, Sendable { case invalid(UUID), duplicate(UUID), unknownCardIndex(Int) }

    func validate() throws {
        let p = progress
        guard (0...CardSchedule.ladder.count).contains(p.step), p.reviews > 0,
              (0...p.reviews).contains(p.wrong), p.due > p.lastDay else {
            throw Problem.invalid(cardID)
        }
    }


    init(from c: inout UnkeyedDecodingContainer, cards: [StudyCard]) throws {
        var entry = try c.nestedUnkeyedContainer()
        let index = try entry.decode(Int.self)
        guard cards.indices.contains(index) else { throw Problem.unknownCardIndex(index) }
        let step = try entry.decode(Int.self)
        func day() throws -> LocalDay { try PilotStudyDay(compact: entry.decode(Int.self)).value() }
        let due = try day(), first = try day(), last = try day()
        let reviews = try entry.decode(Int.self), wrong = try entry.decode(Int.self)
        guard entry.isAtEnd else {
            throw DecodingError.dataCorruptedError(in: entry, debugDescription: "extra values")
        }
        self.init(cardID: cards[index].id,
                  progress: CardSchedule.Progress(step: step, due: due, firstDay: first, lastDay: last,
                                                  reviews: reviews, wrong: wrong))
        try validate()
    }


    func encode(into c: inout UnkeyedEncodingContainer, index: Int) throws {
        var entry = c.nestedUnkeyedContainer()
        try entry.encode(index)
        try entry.encode(progress.step)
        for day in [progress.due, progress.firstDay, progress.lastDay] { try entry.encode(PilotStudyDay(day).compact) }
        try entry.encode(progress.reviews)
        try entry.encode(progress.wrong)
    }
}















public struct CardReviewHistory: Equatable, Sendable {
    public static let keepDays = 2

    public let folded: [CardFoldedProgress]
    public let recent: [CardReviewEvent]

    public init(folded: [CardFoldedProgress] = [], recent: [CardReviewEvent] = []) {
        self.folded = folded
        self.recent = recent
    }




    public func compacted() throws -> CardReviewHistory {
        guard !recent.isEmpty else { return self }
        let byCard = try CardSchedule.sortedByCard(recent)
        let newest = try recent.map { try $0.day.value() }.max()!
        var start: [UUID: CardSchedule.Progress] = [:]
        for entry in folded { start[entry.cardID] = entry.progress }

        var foldedIDs = Set<UUID>()
        var changed: [UUID: CardSchedule.Progress] = [:]
        for (card, events) in byCard {


            var keep = events.count - 1
            if let last = events.last, newest.days(since: try last.day.value()) > Self.keepDays { keep = events.count }
            guard keep > 0 else { continue }
            let old = Array(events.prefix(keep))
            guard let p = try CardSchedule.replay(old, from: start[card]) else { continue }
            changed[card] = p
            foldedIDs.formUnion(old.map(\.id))
        }
        guard !changed.isEmpty else { return self }


        var entries = folded.map { CardFoldedProgress(cardID: $0.cardID, progress: changed[$0.cardID] ?? $0.progress) }
        var placed = Set(folded.map(\.cardID))
        for event in recent where !placed.contains(event.cardID) {
            guard let p = changed[event.cardID] else { continue }
            entries.append(CardFoldedProgress(cardID: event.cardID, progress: p))
            placed.insert(event.cardID)
        }
        return CardReviewHistory(folded: entries, recent: recent.filter { !foldedIDs.contains($0.id) })
    }
}
