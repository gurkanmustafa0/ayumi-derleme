import Foundation
import SharedKernel

public enum PilotWrongReason: String, Codable, CaseIterable, Sendable {
    case knowledgeGap, confusion, attention, time, other
}

public struct PilotWrongNote: Codable, Equatable, Sendable {
    public let id: UUID
    public let sourceID: UUID
    public let topicID: UUID?
    public let day: PilotStudyDay
    public let reason: PilotWrongReason

    public let note: String

    public init(id: UUID, sourceID: UUID, topicID: UUID? = nil, day: PilotStudyDay,
                reason: PilotWrongReason, note: String) {
        self.id = id; self.sourceID = sourceID; self.topicID = topicID
        self.day = day; self.reason = reason; self.note = note
    }
}

public enum PilotReviewSubject: Codable, Equatable, Hashable, Sendable {
    case source(UUID), topic(UUID), wrong(UUID)

    case pages(source: UUID, first: Int, last: Int)



    public func value() throws -> ReviewSubject {
        switch self {
        case .source(let id): return .source(RecordID(id))
        case .topic(let id): return .topic(RecordID(id))
        case .wrong(let id): return .wrongQuestion(RecordID(id))
        case let .pages(source, first, last):
            return .pages(RecordID(source), try PageSpan(first: first, last: last))
        }
    }

    public var isPageBlock: Bool {
        if case .pages = self { return true }
        return false
    }
}

public struct PilotRecallEvidence: Codable, Equatable, Sendable {
    public let day: PilotStudyDay
    public let recall: Int?
    public let correct: Int?
    public let incorrect: Int?
    public let blank: Int?

    public init(day: PilotStudyDay, recall: Int? = nil, correct: Int? = nil,
                incorrect: Int? = nil, blank: Int? = nil) {
        self.day = day; self.recall = recall
        self.correct = correct; self.incorrect = incorrect; self.blank = blank
    }

    public func value() throws -> ReviewEvidence {
        let rating = recall.flatMap { RecallRating(rawValue: $0) }
        guard recall == nil || rating != nil else { throw PilotNotebookError.invalidEvidence }
        let questions: QuestionResult?
        switch (correct, incorrect, blank) {
        case (nil, nil, nil): questions = nil
        case let (c?, i?, b?): questions = try QuestionResult(correct: c, incorrect: i, blank: b)
        default: throw PilotNotebookError.invalidEvidence
        }
        return try ReviewEvidence(day: day.value(), recall: rating, questions: questions)
    }
}


public struct PilotReviewApproval: Codable, Equatable, Sendable {
    public let id: UUID
    public let subject: PilotReviewSubject
    public let due: PilotStudyDay
    public let evidence: PilotRecallEvidence?
    public init(id: UUID, subject: PilotReviewSubject, due: PilotStudyDay,
                evidence: PilotRecallEvidence? = nil) {
        self.id = id; self.subject = subject; self.due = due; self.evidence = evidence
    }
    public func value() throws -> StudyReviewEntry {
        try StudyReviewEntry(id: RecordID(id), subject: subject.value(),
                             dueDay: due.value(), evidence: evidence?.value())
    }
}

public struct PilotReviewCompletion: Codable, Equatable, Sendable {
    public let approval: PilotReviewApproval
    public let evidence: PilotRecallEvidence
}

public enum PilotNotebookMutation: Codable, Equatable, Sendable {
    case addWrong(PilotWrongNote)
    case editWrong(expected: PilotWrongNote, updated: PilotWrongNote)
    case approve(PilotReviewApproval)
    case reschedule(expected: PilotReviewApproval, updated: PilotReviewApproval)
    case complete(expected: PilotReviewApproval, evidence: PilotRecallEvidence)


    case removeWrong(PilotWrongNote)
}

public struct PilotNotebookEvent: Codable, Equatable, Sendable {
    public let operation: UUID
    public let mutation: PilotNotebookMutation
    public init(operation: UUID, mutation: PilotNotebookMutation) {
        self.operation = operation; self.mutation = mutation
    }
}

public enum PilotNotebookError: Error, Equatable, Sendable {
    case invalidEvidence, unknownSubject, invalidReference, emptyNote
    case reusedIdentity, conflictingOperation, staleValue, alreadyScheduled
}

public struct PilotNotebookProjection: Sendable {
    public let wrongNotes: [PilotWrongNote]
    public let scheduled: [PilotReviewApproval]
    public let completed: [PilotReviewCompletion]

    public func queue(on day: LocalDay) throws -> ReviewQueueSnapshot {
        try StudyReviewQueue.evaluate(scheduled.map { try $0.value() }, on: day)
    }
}




public struct PilotStudyWorkspace: Codable, Equatable, Sendable {



















    public static let schemaVersion = 11
    public static let readableSchemas: ClosedRange<Int> = 1...11




    public static let syncDocumentLimit = 900_000


    public var usesBookPlan: Bool { bookPlan != nil }


    public var usesCards: Bool { cards != nil || cardReviews != nil || cardHistory != nil }


    public var usesContentGoal: Bool { contentGoal != nil || contentGoalHistory != nil }


    public var usesFillStage: Bool { fillStage != nil }

    public var usesVideoCounts: Bool { fillStage?.usesVideoCounts == true }


    public var usesSessionDiscard: Bool { journal.events.contains { $0.mutation.isDiscard } }


    public var usesSchema3Features: Bool { usesBookPlan || usesSessionDiscard }


    public var usesPageBlocks: Bool {
        notebookEvents.contains { event in
            switch event.mutation {
            case .approve(let a): return a.subject.isPageBlock
            case let .reschedule(e, u): return e.subject.isPageBlock || u.subject.isPageBlock
            case .complete(let e, _): return e.subject.isPageBlock
            case .addWrong, .editWrong, .removeWrong: return false
            }
        }
    }

    public var usesWrongRemoval: Bool {
        notebookEvents.contains { if case .removeWrong = $0.mutation { return true } else { return false } }
    }


    public var usesUnassignedWrongs: Bool {
        notebookEvents.contains { event in
            switch event.mutation {
            case .addWrong(let note), .removeWrong(let note):
                return UnassignedStudy.isUnassigned(note.sourceID)
            case let .editWrong(expected, updated):
                return UnassignedStudy.isUnassigned(expected.sourceID) || UnassignedStudy.isUnassigned(updated.sourceID)
            default: return false
            }
        }
    }
    public private(set) var journal: PilotStudyJournal
    public private(set) var notebookEvents: [PilotNotebookEvent]


    public private(set) var bookPlan: PilotBookPlan?
    public private(set) var studyStrategy: StudyStrategy?


    public private(set) var cards: StudyCardStore?


    public private(set) var cardReviews: [CardReviewEvent]?

    public private(set) var cardHistory: [CardFoldedProgress]?

    public private(set) var contentGoal: StudyContentGoal?

    public private(set) var contentGoalHistory: [StudyContentGoal]?



    public private(set) var fillStage: PilotFillStage?



    public private(set) var noteCards: [NoteCard]?

    public var usesNoteCards: Bool { noteCards != nil }

    public init(catalog: StudyCatalog) {
        journal = PilotStudyJournal(catalog: catalog); notebookEvents = []
    }

    private enum CodingKeys: String, CodingKey { case journal, notebookEvents, bookPlan, cards, cardReviews, cardHistory, contentGoal, contentGoalHistory, fillStage, noteCards, studyStrategy }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        journal = try c.decode(PilotStudyJournal.self, forKey: .journal)
        notebookEvents = try c.decode([PilotNotebookEvent].self, forKey: .notebookEvents)
        bookPlan = try c.decodeIfPresent(PilotBookPlan.self, forKey: .bookPlan)
        studyStrategy = try c.decodeIfPresent(StudyStrategy.self, forKey: .studyStrategy)
        try studyStrategy?.validate()
        cards = try c.decodeIfPresent(StudyCardStore.self, forKey: .cards)
        cardReviews = try c.decodeIfPresent([CardReviewEvent].self, forKey: .cardReviews)
        contentGoal = try c.decodeIfPresent(StudyContentGoal.self, forKey: .contentGoal)
        contentGoalHistory = try c.decodeIfPresent([StudyContentGoal].self, forKey: .contentGoalHistory)
        if c.contains(.cardHistory) {
            let list = cards?.cards ?? []
            var entries = try c.nestedUnkeyedContainer(forKey: .cardHistory)
            var history: [CardFoldedProgress] = []
            while !entries.isAtEnd { history.append(try CardFoldedProgress(from: &entries, cards: list)) }
            cardHistory = history
        }
        fillStage = try c.decodeIfPresent(PilotFillStage.self, forKey: .fillStage)

        let stored = Set((cards?.cards ?? []).map(\.id))
        var pairs = Set<[UUID]>()
        let links = (try c.decodeIfPresent([NoteCard].self, forKey: .noteCards) ?? []).filter { stored.contains($0.card) && pairs.insert([$0.note, $0.card]).inserted }
        noteCards = links.isEmpty ? nil : links
        _ = try notebook()
        try bookPlan?.validate(against: journal.catalog)
        try validateContentGoals(against: journal.catalog)
        try fillStage?.validate(against: journal.catalog)
        try validateCards()
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(journal, forKey: .journal)
        try c.encode(notebookEvents, forKey: .notebookEvents)
        try c.encodeIfPresent(bookPlan, forKey: .bookPlan)
        try c.encodeIfPresent(studyStrategy, forKey: .studyStrategy)
        try c.encodeIfPresent(cards, forKey: .cards)
        try c.encodeIfPresent(cardReviews, forKey: .cardReviews)
        try c.encodeIfPresent(contentGoal, forKey: .contentGoal)
        try c.encodeIfPresent(contentGoalHistory, forKey: .contentGoalHistory)
        if let cardHistory {

            let index = Dictionary(uniqueKeysWithValues: (cards?.cards ?? []).enumerated().map { ($0.element.id, $0.offset) })
            var entries = c.nestedUnkeyedContainer(forKey: .cardHistory)
            for entry in cardHistory {
                guard let i = index[entry.cardID] else { throw PilotCardError.unknownCard(entry.cardID) }
                try entry.encode(into: &entries, index: i)
            }
        }
        try c.encodeIfPresent(fillStage, forKey: .fillStage)
        try c.encodeIfPresent(noteCards, forKey: .noteCards)
    }

    public mutating func updateCatalog(_ catalog: StudyCatalog) throws {
        var next = self
        try next.journal.updateCatalog(catalog)
        _ = try next.notebook()

        try next.bookPlan?.validate(against: catalog)
        try next.validateContentGoals(against: catalog)

        try next.fillStage?.validate(against: catalog)


        try next.validateCards()
        self = next
    }


    public mutating func setStudyStrategy(_ strategy: StudyStrategy) throws {
        try strategy.validate()
        studyStrategy = strategy
    }



    public mutating func setBookPlan(_ plan: PilotBookPlan?) throws {
        try plan?.validate(against: journal.catalog)
        bookPlan = plan
    }



    public mutating func setContentGoal(_ goal: StudyContentGoal?) throws {
        guard goal != contentGoal else { return }
        var next = self
        if let old = contentGoal {
            if let goal, old.id == goal.id {

                guard old.target == goal.target, old.sourceID == goal.sourceID,
                      old.topicID == goal.topicID, old.start == goal.start else {
                    throw PilotNotebookError.staleValue
                }
            } else {
                next.contentGoalHistory = (next.contentGoalHistory ?? []) + [old]
            }
        }
        next.contentGoal = goal
        try next.validateContentGoals(against: journal.catalog)
        self = next
    }

    private func validateContentGoals(against catalog: StudyCatalog) throws {
        guard (contentGoalHistory?.count ?? 0) <= 1_000 else {
            throw StudyContentGoalError.invalidTarget
        }
        var seen = Set<UUID>()
        for goal in (contentGoalHistory ?? []) + (contentGoal.map { [$0] } ?? []) {
            guard seen.insert(goal.id).inserted else { throw PilotNotebookError.reusedIdentity }
            try goal.validate(against: catalog)
        }
    }




    public mutating func setFillStage(_ stage: PilotFillStage?) throws {
        try setFillStage(stage, previous: fillStage)
    }



    private mutating func setFillStage(_ stage: PilotFillStage?, previous: PilotFillStage?) throws {
        let kept = (stage?.isEmpty ?? true) ? nil : stage
        try kept?.validate(against: journal.catalog)
        try kept?.validateNewEntries(against: journal.catalog, previous: previous)
        fillStage = kept
    }




    public mutating func updateCatalog(_ catalog: StudyCatalog, fillStage stage: PilotFillStage?) throws {
        var next = self
        next.fillStage = nil
        try next.updateCatalog(catalog)
        try next.setFillStage(stage, previous: fillStage)
        self = next
    }


    mutating func setNoteCards(_ links: [NoteCard]) throws {
        var next = self
        next.noteCards = links.isEmpty ? nil : links
        try next.validateCards()
        self = next
    }





    mutating func replaceCards(_ store: StudyCardStore, reviews: [CardReviewEvent]) throws {
        let live = Set(store.cards.map(\.id))
        let history = try CardReviewHistory(folded: (cardHistory ?? []).filter { live.contains($0.cardID) },
                                            recent: reviews).compacted()
        var next = self
        next.cards = store.isEmpty ? nil : store
        next.cardReviews = history.recent.isEmpty ? nil : history.recent
        next.cardHistory = history.folded.isEmpty ? nil : history.folded

        let links = (noteCards ?? []).filter { live.contains($0.card) }
        next.noteCards = links.isEmpty ? nil : links
        try next.validateCards()
        self = next
    }

    @discardableResult
    public mutating func appendStudy(_ event: PilotStudyEvent) throws -> Bool {
        guard !notebookEvents.contains(where: { $0.operation == event.operation }),
              !cardReviewEvents.contains(where: { $0.id == event.operation }) else {
            throw PilotNotebookError.conflictingOperation
        }
        return try journal.append(event)
    }



    @discardableResult
    public mutating func saveTimeOnly(sessionID: RecordID, day: LocalDay, operation: UUID) throws -> Bool {
        let projection = try journal.projection()
        guard let timer = projection.coordinator.sessions[sessionID] else {
            throw PilotStudyError.timerBindingMismatch
        }
        guard let binding = journal.timerBinding(sessionID.rawValue) else {
            throw PilotStudyError.timerBindingMismatch
        }
        let snapshot = try timer.snapshot(at: timer.lastTransitionAt)
        guard snapshot.isReadyToRecord else { throw StudyRecordError.timerNotReady }
        let seconds = binding.phase.map { [$0.domain: snapshot.confirmedTotalSeconds] } ?? snapshot.confirmedSecondsByPhase
        let record = try StudyWorkRecord(id: sessionID, day: day, sourceID: RecordID(binding.source),
                                         topicID: binding.topic.map { RecordID($0) }, secondsByPhase: seconds)
        let event = PilotStudyEvent(operation: operation, mutation: .save(
            record: PilotStudyRecord(record), fromTimer: true))

        if notebookEvents.contains(where: { $0.operation == operation }) ||
            journal.events.contains(where: { $0.operation == operation }) {
            return try appendStudy(event)
        }
        if let existing = projection.records.first(where: { $0.id == sessionID }) {


            guard PilotStudyRecord(existing) == PilotStudyRecord(record) else {
                throw PilotStudyError.invalidRecord
            }
            return false
        }
        return try appendStudy(event)
    }

    @discardableResult
    public mutating func appendNotebook(_ event: PilotNotebookEvent) throws -> Bool {
        if let prior = notebookEvents.first(where: { $0.operation == event.operation }) {
            guard prior == event else { throw PilotNotebookError.conflictingOperation }
            return false
        }
        guard !cardReviewEvents.contains(where: { $0.id == event.operation }) else {
            throw PilotNotebookError.conflictingOperation
        }
        var next = self
        next.notebookEvents.append(event)
        _ = try next.notebook()
        self = next
        return true
    }

    public func notebook() throws -> PilotNotebookProjection {
        let catalog = journal.catalog
        var wrong: [UUID: PilotWrongNote] = [:]
        var removedWrong = Set<UUID>()
        var active: [UUID: PilotReviewApproval] = [:]
        var usedReviews = Set<UUID>()
        var completed: [PilotReviewCompletion] = []
        var operations = Set(journal.events.map(\.operation))

        func validateWrong(_ note: PilotWrongNote) throws {
            if UnassignedStudy.isUnassigned(note.sourceID) {
                guard note.topicID == nil else { throw PilotNotebookError.invalidReference }



                guard !note.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw PilotNotebookError.emptyNote }
            } else if !catalog.sources.contains(where: { $0.id == note.sourceID }) {
                throw PilotNotebookError.invalidReference
            }
            if let topic = note.topicID,
               !catalog.topics.contains(where: { $0.id == topic && $0.sourceID == note.sourceID }) {
                throw PilotNotebookError.invalidReference
            }
            _ = try note.day.value()
            guard !note.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw PilotNotebookError.emptyNote
            }
        }
        func validateApproval(_ approval: PilotReviewApproval) throws {
            _ = try approval.value()
            switch approval.subject {
            case .source(let id) where catalog.sources.contains(where: { $0.id == id }): break
            case .topic(let id) where catalog.topics.contains(where: { $0.id == id }): break
            case .wrong(let id) where wrong[id] != nil: break
            case let .pages(source, _, last):
                guard let s = catalog.sources.first(where: { $0.id == source }) else {
                    throw PilotNotebookError.unknownSubject
                }
                if let count = s.pageCount, last > count { throw PilotNotebookError.invalidReference }
            default: throw PilotNotebookError.unknownSubject
            }
        }

        for event in notebookEvents {
            guard operations.insert(event.operation).inserted else {
                throw PilotNotebookError.conflictingOperation
            }
            switch event.mutation {
            case .addWrong(let note):
                try validateWrong(note)
                guard wrong[note.id] == nil, !removedWrong.contains(note.id) else { throw PilotNotebookError.reusedIdentity }
                wrong[note.id] = note
            case let .editWrong(expected, updated):
                try validateWrong(updated)
                guard expected.id == updated.id, wrong[expected.id] == expected else {
                    throw PilotNotebookError.staleValue
                }
                wrong[updated.id] = updated
            case .approve(let entry):
                try validateApproval(entry)
                guard usedReviews.insert(entry.id).inserted else { throw PilotNotebookError.reusedIdentity }
                guard !active.values.contains(where: { $0.subject == entry.subject }) else {
                    throw PilotNotebookError.alreadyScheduled
                }
                active[entry.id] = entry
            case let .reschedule(expected, updated):
                try validateApproval(updated)
                guard expected.id == updated.id, expected.subject == updated.subject,
                      active[expected.id] == expected else { throw PilotNotebookError.staleValue }
                active[updated.id] = updated
            case let .complete(expected, evidence):
                guard active[expected.id] == expected else { throw PilotNotebookError.staleValue }
                _ = try evidence.value()
                active.removeValue(forKey: expected.id)
                completed.append(.init(approval: expected, evidence: evidence))
            case .removeWrong(let expected):
                guard wrong[expected.id] == expected else { throw PilotNotebookError.staleValue }
                wrong.removeValue(forKey: expected.id)
                removedWrong.insert(expected.id)
                active = active.filter { $0.value.subject != .wrong(expected.id) }
            }
        }
        return PilotNotebookProjection(
            wrongNotes: wrong.values.sorted { $0.id.uuidString < $1.id.uuidString },
            scheduled: active.values.sorted { $0.id.uuidString < $1.id.uuidString },
            completed: completed)
    }
}

extension PilotStudyWorkspace {



    public var holdsOwnerContent: Bool {
        guard let fresh = try? StudyCatalog() else { return true }
        return self != PilotStudyWorkspace(catalog: fresh)
    }
}
