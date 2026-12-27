import Foundation
import SharedKernel



public struct CardReviewAssessment: Equatable, Sendable {
    public let operationID: UUID
    public let cardID: UUID
    public let cardRevision: Int
    public let answer: CardAnswer
    public let ratedAt: Date

    fileprivate init(operationID: UUID, cardID: UUID, cardRevision: Int,
                     answer: CardAnswer, ratedAt: Date) {
        self.operationID = operationID
        self.cardID = cardID
        self.cardRevision = cardRevision
        self.answer = answer
        self.ratedAt = ratedAt
    }


    public func event(on day: LocalDay) -> CardReviewEvent {
        CardReviewEvent(id: operationID, cardID: cardID, cardRevision: cardRevision,
                        day: day, at: ratedAt, answer: answer)
    }
}




public struct CardStudyAttempt: Sendable {
    public enum Failure: Error, Equatable, Sendable {
        case missingCard, inactiveCard, answerNotRevealed, alreadyRated
        case invalidTime, noAssessment, changedCard
    }

    public let operationID: UUID
    private let card: StudyCard
    public private(set) var isAnswerRevealed = false
    public private(set) var assessment: CardReviewAssessment?

    public var cardID: UUID { card.id }
    public var front: String { card.front }
    public var revealedAnswer: String? { isAnswerRevealed ? card.back : nil }

    public init(cardID: UUID, store: StudyCardStore, catalog: StudyCatalog,
                operationID: UUID = UUID()) throws {
        try store.validate(in: catalog)
        guard let found = store.cards.first(where: { $0.id == cardID }) else {
            throw Failure.missingCard
        }
        guard Self.studied(found, in: store) else { throw Failure.inactiveCard }
        self.card = found
        self.operationID = operationID
    }

    public mutating func revealAnswer() {
        isAnswerRevealed = true
    }



    @discardableResult
    public mutating func rate(_ answer: CardAnswer, at now: Date) throws -> CardReviewAssessment {
        guard isAnswerRevealed else { throw Failure.answerNotRevealed }
        guard assessment == nil else { throw Failure.alreadyRated }
        guard now.timeIntervalSinceReferenceDate.isFinite else { throw Failure.invalidTime }
        let value = CardReviewAssessment(operationID: operationID, cardID: card.id,
                                         cardRevision: card.revision, answer: answer, ratedAt: now)
        assessment = value
        return value
    }



    public func validateForWrite(current: StudyCardStore, catalog: StudyCatalog) throws -> CardReviewAssessment {
        guard let assessment else { throw Failure.noAssessment }
        try current.validate(in: catalog)
        guard let found = current.cards.first(where: { $0.id == card.id }) else {
            throw Failure.missingCard
        }
        guard Self.studied(found, in: current) else { throw Failure.inactiveCard }


        guard found == card,
              found.front.utf8.elementsEqual(card.front.utf8),
              found.back.utf8.elementsEqual(card.back.utf8) else {
            throw Failure.changedCard
        }
        return assessment
    }

    private static func studied(_ card: StudyCard, in store: StudyCardStore) -> Bool {
        card.status == .active && store.decks.contains { $0.id == card.deckID && !$0.isArchived }
    }
}
