import Foundation
import SharedKernel




public enum PilotStudyError: Error, Equatable, Sendable {
    case unknownSource, unknownTopic, invalidPageRange, invalidClock
    case operationReused, duplicateEvent, invalidRecord, timerBindingMismatch

    case sessionAlreadySaved
}

public enum PilotStudyPhase: String, Codable, CaseIterable, Hashable, Sendable {
    case bookFilling, video, firstLearning, activeRecall, questions, errorAnalysis, review

    public var domain: StudyPhase {
        switch self {
        case .bookFilling: return .bookFilling
        case .video: return .video
        case .firstLearning: return .firstLearning
        case .activeRecall: return .activeRecall
        case .questions: return .questions
        case .errorAnalysis: return .errorAnalysis
        case .review: return .review
        }
    }
    public init(_ phase: StudyPhase) {
        switch phase {
        case .bookFilling: self = .bookFilling
        case .video: self = .video
        case .firstLearning: self = .firstLearning
        case .activeRecall: self = .activeRecall
        case .questions: self = .questions
        case .errorAnalysis: self = .errorAnalysis
        case .review: self = .review
        }
    }
}

public struct PilotStudyDay: Codable, Equatable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int
    public init(_ value: LocalDay) {
        year = value.year; month = value.month; day = value.day
    }

    init(year: Int, month: Int, day: Int) {
        self.year = year; self.month = month; self.day = day
    }
    public func value() throws -> LocalDay { try LocalDay(year: year, month: month, day: day) }
}



public struct PilotStudyClock: Codable, Equatable, Sendable {
    public let atSeconds: Double
    public let bootID: UUID?
    public let uptime: Double?

    public init(at: Date, evidence: ElapsedEvidence? = nil) {
        atSeconds = at.timeIntervalSinceReferenceDate
        bootID = evidence?.bootSessionID
        uptime = evidence?.uptimeSeconds
    }
    func values() throws -> (Date, ElapsedEvidence?) {
        guard atSeconds.isFinite else { throw PilotStudyError.invalidClock }
        let at = Date(timeIntervalSinceReferenceDate: atSeconds)
        switch (bootID, uptime) {
        case (nil, nil): return (at, nil)
        case let (id?, seconds?): return (at, try ElapsedEvidence(bootSessionID: id, uptimeSeconds: seconds))
        default: throw PilotStudyError.invalidClock
        }
    }
}

public struct PilotStudyRecord: Codable, Equatable, Sendable {
    public let id: UUID
    public let day: PilotStudyDay
    public let sourceID: UUID
    public let topicID: UUID?
    public let firstPage: Int?
    public let lastPage: Int?
    public let secondsByPhase: [PilotStudyPhase: Double]
    public let correct: Int?
    public let incorrect: Int?
    public let blank: Int?
    public let recall: Int?
    public let note: String

    public init(_ record: StudyWorkRecord) {
        id = record.id.rawValue; day = PilotStudyDay(record.day)
        sourceID = record.sourceID.rawValue; topicID = record.topicID?.rawValue
        firstPage = record.pages?.first; lastPage = record.pages?.last
        secondsByPhase = Dictionary(uniqueKeysWithValues: record.secondsByPhase.map { (PilotStudyPhase($0.key), $0.value) })
        correct = record.questions?.correct; incorrect = record.questions?.incorrect; blank = record.questions?.blank
        recall = record.recall?.rawValue; note = record.note
    }

    public func value() throws -> StudyWorkRecord {
        let pages: PageSpan?
        switch (firstPage, lastPage) {
        case (nil, nil): pages = nil
        case let (first?, last?): pages = try PageSpan(first: first, last: last)
        default: throw PilotStudyError.invalidPageRange
        }
        let questions: QuestionResult?
        switch (correct, incorrect, blank) {
        case (nil, nil, nil): questions = nil
        case let (c?, i?, b?): questions = try QuestionResult(correct: c, incorrect: i, blank: b)
        default: throw PilotStudyError.invalidRecord
        }
        let rating = recall.flatMap { RecallRating(rawValue: $0) }
        guard recall == nil || rating != nil else { throw PilotStudyError.invalidRecord }
        return try StudyWorkRecord(id: RecordID(id), day: day.value(), sourceID: RecordID(sourceID),
            topicID: topicID.map { RecordID($0) }, pages: pages,
            secondsByPhase: Dictionary(uniqueKeysWithValues: secondsByPhase.map { ($0.key.domain, $0.value) }),
            questions: questions, recall: rating, note: note)
    }
}

public enum PilotTimerAction: Codable, Equatable, Sendable {
    case pause, resume, phase(PilotStudyPhase), finish, confirmSeconds(Double)
    var domain: TimerCommand.Kind {
        switch self {
        case .pause: return .pause
        case .resume: return .resume
        case .phase(let p): return .changePhase(p.domain)
        case .finish: return .finish
        case .confirmSeconds(let s): return .confirmUncertainSeconds(s)
        }
    }
}

public enum PilotStudyMutation: Codable, Equatable, Sendable {
    case start(session: UUID, source: UUID, topic: UUID?, phase: PilotStudyPhase, clock: PilotStudyClock)
    case control(session: UUID, action: PilotTimerAction, clock: PilotStudyClock)
    case save(record: PilotStudyRecord, fromTimer: Bool)
    case replace(expected: PilotStudyRecord, updated: PilotStudyRecord)


    case discard(session: UUID, clock: PilotStudyClock)



    case assign(session: UUID, source: UUID, topic: UUID?, phase: PilotStudyPhase?)


    case saveParts(session: UUID, records: [PilotStudyRecord])

    var isDiscard: Bool {
        if case .discard = self { return true }
        return false
    }
}

public struct PilotStudyEvent: Codable, Equatable, Sendable {
    public let operation: UUID
    public let mutation: PilotStudyMutation
    public init(operation: UUID, mutation: PilotStudyMutation) {
        self.operation = operation; self.mutation = mutation
    }
}

public struct PilotStudyProjection: Sendable {
    public let coordinator: StudySessionCoordinator
    public let records: [StudyWorkRecord]
}

public struct PilotStudyJournal: Codable, Equatable, Sendable {
    public static let schemaVersion = 1
    public private(set) var catalog: StudyCatalog
    public private(set) var events: [PilotStudyEvent]

    public init(catalog: StudyCatalog) {
        self.catalog = catalog; events = []
    }

    private enum CodingKeys: String, CodingKey { case catalog, events }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        catalog = try c.decode(StudyCatalog.self, forKey: .catalog)
        events = try c.decode([PilotStudyEvent].self, forKey: .events)
        _ = try projection()
    }

    public mutating func updateCatalog(_ candidate: StudyCatalog) throws {
        var next = self
        next.catalog = candidate
        _ = try next.projection()
        self = next
    }



    @discardableResult
    public mutating func append(_ event: PilotStudyEvent) throws -> Bool {
        if let prior = events.first(where: { $0.operation == event.operation }) {
            guard prior == event else { throw PilotStudyError.operationReused }
            return false
        }
        var next = self
        next.events.append(event)
        _ = try next.projection()
        self = next
        return true
    }

    private func validate(source: UUID, topic: UUID?, pages: PageSpan? = nil) throws {
        if UnassignedStudy.isUnassigned(source) {

            guard topic == nil else { throw PilotStudyError.unknownTopic }
            guard pages == nil else { throw PilotStudyError.invalidPageRange }
            return
        }
        guard let s = catalog.sources.first(where: { $0.id == source }) else { throw PilotStudyError.unknownSource }
        if let topic {
            guard catalog.topics.contains(where: { $0.id == topic && $0.sourceID == source }) else {
                throw PilotStudyError.unknownTopic
            }
        }
        if let pages, let count = s.pageCount, pages.last > count { throw PilotStudyError.invalidPageRange }
    }

    public func projection() throws -> PilotStudyProjection {
        var coordinator = StudySessionCoordinator()
        var ledger = StudyRecordLedger()
        var bindings: [UUID: (UUID, UUID?)] = [:]

        var phases: [UUID: StudyPhase] = [:]

        var saved: [UUID: [UUID]] = [:]
        func measured(_ session: UUID, _ seconds: [StudyPhase: TimeInterval]) -> [StudyPhase: TimeInterval] {
            phases[session].map { [$0: StudyDayShare.total(seconds)] } ?? seconds
        }
        var operations = Set<UUID>()
        for event in events {
            guard operations.insert(event.operation).inserted else { throw PilotStudyError.duplicateEvent }
            let op = OperationID(event.operation)
            switch event.mutation {
            case let .start(session, source, topic, phase, clock):
                try validate(source: source, topic: topic)
                guard ledger.records[RecordID(session)] == nil else { throw PilotStudyError.invalidRecord }
                let (at, evidence) = try clock.values()
                try coordinator.start(StartSessionCommand(operationID: op, sessionID: RecordID(session),
                    phase: phase.domain, at: at, evidence: evidence))
                bindings[session] = (source, topic)
            case let .control(session, action, clock):
                let (at, evidence) = try clock.values()
                try coordinator.apply(TimerCommand(id: op, kind: action.domain, at: at, evidence: evidence),
                                      to: RecordID(session))
            case let .save(record, fromTimer):
                let value = try record.value()
                try validate(source: record.sourceID, topic: record.topicID, pages: value.pages)
                if fromTimer {
                    guard let timer = coordinator.sessions[value.id],
                          let binding = bindings[record.id], binding.0 == record.sourceID, binding.1 == record.topicID else {
                        throw PilotStudyError.timerBindingMismatch
                    }
                    let snapshot = try timer.snapshot(at: timer.lastTransitionAt)
                    guard snapshot.isReadyToRecord,
                          measured(record.id, snapshot.confirmedSecondsByPhase) == value.secondsByPhase else {
                        throw StudyRecordError.timerNotReady
                    }
                    saved[record.id] = [record.id]
                } else if bindings[record.id] != nil {
                    throw PilotStudyError.timerBindingMismatch
                }
                try ledger.apply(.create(value), operationID: op)
            case let .replace(expected, updated):
                let old = try expected.value(), new = try updated.value()
                try validate(source: updated.sourceID, topic: updated.topicID, pages: new.pages)


                if let binding = bindings[updated.id] {
                    guard updated.sourceID == binding.0, updated.topicID == binding.1,
                          old.secondsByPhase == new.secondsByPhase else { throw PilotStudyError.timerBindingMismatch }
                }
                try ledger.apply(.replace(expected: old, updated: new), operationID: op)
            case let .assign(session, source, topic, phase):
                guard coordinator.sessions[RecordID(session)] != nil, bindings[session] != nil else {
                    throw PilotStudyError.timerBindingMismatch
                }
                try validate(source: source, topic: topic)
                let binding = (source, topic)
                bindings[session] = binding
                if let phase { phases[session] = phase.domain }


                for (index, id) in (saved[session] ?? []).enumerated() {
                    guard let old = ledger.records[RecordID(id)] else { throw PilotStudyError.invalidRecord }
                    try validate(source: source, topic: topic, pages: old.pages)
                    bindings[id] = binding
                    let seconds = phase == nil ? old.secondsByPhase : measured(session, old.secondsByPhase)
                    let moved = try StudyWorkRecord(id: old.id, day: old.day, sourceID: RecordID(source),
                        topicID: topic.map { RecordID($0) }, pages: old.pages, secondsByPhase: seconds,
                        questions: old.questions, recall: old.recall, note: old.note)
                    try ledger.apply(.replace(expected: old, updated: moved),
                                     operationID: OperationID(UnassignedStudy.partID(event.operation, index + 1)))
                }
            case let .saveParts(session, records):
                guard records.count > 1, let timer = coordinator.sessions[RecordID(session)],
                      let binding = bindings[session], saved[session] == nil else {
                    throw PilotStudyError.timerBindingMismatch
                }
                let snapshot = try timer.snapshot(at: timer.lastTransitionAt)
                guard snapshot.isReadyToRecord else { throw StudyRecordError.timerNotReady }
                var sum: [StudyPhase: TimeInterval] = [:]
                var last: LocalDay?
                for (index, record) in records.enumerated() {
                    let value = try record.value()
                    guard record.id == UnassignedStudy.partID(session, index), record.sourceID == binding.0,
                          record.topicID == binding.1, last.map({ $0 < value.day }) ?? true else {
                        throw PilotStudyError.timerBindingMismatch
                    }
                    try validate(source: record.sourceID, topic: record.topicID, pages: value.pages)
                    last = value.day
                    for (phase, seconds) in value.secondsByPhase { sum[phase, default: 0] += seconds }
                    bindings[record.id] = binding
                    try ledger.apply(.create(value), operationID: index == 0 ? op
                        : OperationID(UnassignedStudy.partID(event.operation, index)))
                }
                let whole = measured(session, snapshot.confirmedSecondsByPhase)
                guard StudyPhase.allCases.allSatisfy({ abs((sum[$0] ?? 0) - (whole[$0] ?? 0)) < 0.001 }) else {
                    throw StudyRecordError.invalidDuration
                }
                saved[session] = records.map(\.id)
            case let .discard(session, clock):
                let id = RecordID(session)
                guard ledger.records[id] == nil else { throw PilotStudyError.sessionAlreadySaved }
                let (at, _) = try clock.values()
                try coordinator.discard(DiscardSessionCommand(operationID: op, sessionID: id, at: at,
                    confirmed: true, finishedUnsaved: true))
            }
        }


        let kept = ledger.records.values.filter { bindings[$0.id.rawValue] != nil || !ChatStudyTime.isErased($0) }
        return PilotStudyProjection(coordinator: coordinator,
            records: kept.sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString })
    }



    public func timerBinding(_ session: UUID) -> (source: UUID, topic: UUID?, phase: PilotStudyPhase?)? {
        var binding: (source: UUID, topic: UUID?, phase: PilotStudyPhase?)?
        for event in events {
            switch event.mutation {
            case let .start(id, source, topic, _, _) where id == session:
                binding = (source, topic, nil)
            case let .assign(id, source, topic, phase) where id == session:
                binding = (source, topic, phase ?? binding?.phase)
            default: continue
            }
        }
        return binding
    }


    public func sessionOfRecord(_ record: UUID) -> UUID? {
        for event in events {
            switch event.mutation {
            case let .save(saved, fromTimer) where fromTimer && saved.id == record: return record
            case let .saveParts(session, records) where records.contains(where: { $0.id == record }): return session
            default: continue
            }
        }
        return nil
    }



    public struct SavedRun: Equatable, Sendable {
        public let session: UUID

        public let minutes: Int




        public let ranges: [Range<Int>]
        public let night: [Range<Int>]

        public let book: [String]
        public let topic: String?

        public let bookTopics: [String]



        public let seconds: Double
        public let end: Int?
    }



    public func savedRuns(on day: LocalDay, in zone: TimeZone) throws -> [SavedRun] {
        try savedRuns(on: day, in: zone, projection: projection(), session: sessionOfRecord)
    }


    public func savedRuns(on days: [LocalDay], in zone: TimeZone) throws -> [LocalDay: [SavedRun]] {
        let projection = try projection()
        var session: [UUID: UUID] = [:]
        for event in events {
            switch event.mutation {
            case let .save(saved, fromTimer) where fromTimer: session[saved.id] = session[saved.id] ?? saved.id
            case let .saveParts(id, records): for r in records { session[r.id] = session[r.id] ?? id }
            default: continue
            }
        }
        let with = Set(projection.records.map(\.day))
        var out: [LocalDay: [SavedRun]] = [:]
        for day in Set(days) where with.contains(day) { out[day] = try savedRuns(on: day, in: zone, projection: projection) { session[$0] } }
        return out
    }




    public func nightRuns(before day: LocalDay, in zone: TimeZone) throws -> [SavedRun] {
        let projection = try projection()
        let dawn = try day.start(in: zone).addingTimeInterval(Double(LocalDay.planningRolloverMinutes * 60))
        let sessions = Dictionary(projection.coordinator.sessions.values.map { ($0.sessionID.rawValue, $0) }, uniquingKeysWith: { a, _ in a })
        let past = try savedRuns(on: day.adding(days: -1), in: zone, projection: projection, session: sessionOfRecord)
        return try past.compactMap { run in
            guard let all = sessions[run.session]?.closedIntervals.sorted(by: { $0.start < $1.start }),
                  let first = all.first, first.start < dawn else { return nil }
            let days = try StudyDayShare.days(all, in: zone), start = days[0]
            let sitting = zip(all, days).filter { $0.1 == start }.map(\.0), parts = sitting.filter { $0.end > dawn }

            guard abs(sitting.reduce(0) { $0 + $1.seconds } - run.seconds) < 1 else { return nil }
            let seconds = parts.reduce(0.0) { sum, i in
                let wall = i.end.timeIntervalSince(i.start)
                return sum + (wall > 0 ? i.seconds * (i.end.timeIntervalSince(max(i.start, dawn)) / wall) : 0)
            }
            func minute(_ date: Date) -> Int {
                min(LocalDay.planningRolloverMinutes + Int((date.timeIntervalSince(dawn) / 60).rounded()), LocalDay.planningRolloverMinutes + 24 * 60)
            }
            let ranges = parts.map { minute(max($0.start, dawn))..<minute($0.end) }.filter { !$0.isEmpty }
            guard !ranges.isEmpty, seconds > 0 else { return nil }
            return SavedRun(session: run.session, minutes: Int((seconds / 60).rounded()), ranges: ranges, night: ranges, book: run.book,
                            topic: run.topic, bookTopics: run.bookTopics, seconds: seconds, end: ranges.last?.upperBound)
        }
    }

    private func savedRuns(on day: LocalDay, in zone: TimeZone, projection: PilotStudyProjection, session: (UUID) -> UUID?) throws -> [SavedRun] {
        var records: [UUID: [StudyWorkRecord]] = [:]
        for r in projection.records where r.day == day {
            records[session(r.id.rawValue) ?? r.id.rawValue, default: []].append(r)
        }
        let midnight = try day.start(in: zone), first = LocalDay.planningRolloverMinutes, last = first + 24 * 60
        let dawn = midnight.addingTimeInterval(Double(first * 60))
        func minutes(_ intervals: [StudyInterval]) -> [Range<Int>] {
            func minute(_ date: Date) -> Int { min(max(Int((date.timeIntervalSince(midnight) / 60).rounded()), first), last) }
            return intervals.compactMap { let a = minute($0.start), b = minute($0.end); return a < b ? a..<b : nil }
        }
        let sessions = Dictionary(projection.coordinator.sessions.values.map { ($0.sessionID.rawValue, $0) }, uniquingKeysWith: { a, _ in a })

        func ended(_ id: UUID, _ all: [StudyInterval]) -> Int? {
            guard let timer = sessions[id] else { return nil }
            let from = dawn, to = midnight.addingTimeInterval(Double(last * 60))
            let own = all.last { $0.start < to && $0.end > from }.map { min($0.end, to) } ?? timer.lastTransitionAt
            return min(max(Int((own.timeIntervalSince(midnight) / 60).rounded(.down)), 0), last)
        }
        return records.map { id, own -> SavedRun in
            var all = (sessions[id]?.closedIntervals ?? []).sorted { $0.start < $1.start }
            let seconds = own.reduce(0) { $0 + $1.secondsByPhase.values.reduce(0, +) }

            if let days = try? StudyDayShare.days(all, in: zone) {
                let mine = zip(all, days).filter { $0.1 == day }.map(\.0)
                if !mine.isEmpty, abs(mine.reduce(0) { $0 + $1.seconds } - seconds) < 1 { all = mine }
            }
            var night: [StudyInterval] = [], end: Date?
            for i in all {
                guard i.start < dawn || end.map({ i.start.timeIntervalSince($0) <= 3600 }) == true else { break }
                night.append(i)
                end = i.end
            }
            let source = own[0].sourceID.rawValue, topic = own[0].topicID?.rawValue
            let book = UnassignedStudy.isUnassigned(source) ? nil : catalog.sources.first { $0.id == source }
            return SavedRun(session: id, minutes: Int((seconds / 60).rounded()), ranges: minutes(all), night: minutes(night),
                            book: [book?.title, book?.course].compactMap { $0 },
                            topic: topic.flatMap { id in catalog.topics.first { $0.id == id }?.title },
                            bookTopics: book.map { b in catalog.topics.filter { $0.sourceID == b.id }.map(\.title) } ?? [],
                            seconds: seconds, end: ended(id, all))
        }.sorted { ($0.ranges.first?.lowerBound ?? 0, $0.session.uuidString) < ($1.ranges.first?.lowerBound ?? 0, $1.session.uuidString) }
    }






    public func timerNames(_ session: UUID) -> [String] {
        guard let source = timerSource(session) else { return [] }
        let book = catalog.sources.first { $0.id == source }
        return [book?.title, book?.course].compactMap { $0 }
    }


    public func timerSource(_ session: UUID) -> UUID? { timerBinding(session)?.source }


    public func timerTopic(_ session: UUID) -> String? {
        guard let topic = timerBinding(session)?.topic else { return nil }
        return catalog.topics.first { $0.id == topic }?.title
    }


    public func sourceTitle(_ source: UUID) -> String? {
        UnassignedStudy.isUnassigned(source) ? UnassignedStudy.title : catalog.sources.first { $0.id == source }?.title
    }
}
