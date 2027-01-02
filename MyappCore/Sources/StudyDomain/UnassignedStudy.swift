import Foundation
import SharedKernel







public enum UnassignedStudy {
    public static let sourceID = UUID(uuidString: "A7A00000-0000-4000-8000-000000000025")!

    public static let title = "Atanmamış çalışma"

    public static let phase = PilotStudyPhase.firstLearning

    public static func isUnassigned(_ source: UUID) -> Bool { source == sourceID }


    static func draft() throws -> StudySourceDraft {
        StudySourceDraft(id: sourceID, title: title, course: "TUS", group: .basic, pageCount: nil)
    }


    static func isName(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: Locale(identifier: "tr_TR"))
        return t.isEmpty || t == "atanmamış" || t == title.lowercased(with: Locale(identifier: "tr_TR"))
    }



    public static func partID(_ session: UUID, _ index: Int) -> UUID {
        guard index > 0 else { return session }
        var u = session.uuid
        (u.0, u.1, u.2, u.3) = (0xA7, 0xA0, 0x05, UInt8(truncatingIfNeeded: index))
        return UUID(uuid: u)
    }
}



public enum StudyDayShare {


    static let longestPause: TimeInterval = 3600


    static func days(_ intervals: [StudyInterval], in zone: TimeZone) throws -> [LocalDay] {
        var out: [LocalDay] = [], end: Date?
        for i in intervals {
            if let day = out.last, let end, i.start.timeIntervalSince(end) <= longestPause { out.append(day) }
            else { out.append(try LocalDay(planningDayContaining: i.start, in: zone)) }
            end = i.end
        }
        return out
    }


    static func day(_ intervals: [StudyInterval], at now: Date, in zone: TimeZone) throws -> LocalDay {
        try days(intervals + [StudyInterval(phase: .firstLearning, start: now, end: now, seconds: 0)], in: zone).last!
    }




    public static func shares(_ intervals: [StudyInterval], in zone: TimeZone) throws -> [LocalDay: [StudyPhase: TimeInterval]] {
        var result: [LocalDay: [StudyPhase: TimeInterval]] = [:]
        for (day, i) in zip(try days(intervals, in: zone), intervals) {
            result[day, default: [:]][i.phase, default: 0] += i.seconds
        }
        return result.values.contains { total($0) > StudyTimeReading.maximumSecondsPerDay } ? try divided(intervals, in: zone) : result
    }



    static func divided(_ intervals: [StudyInterval], in zone: TimeZone) throws -> [LocalDay: [StudyPhase: TimeInterval]] {
        var result: [LocalDay: [StudyPhase: TimeInterval]] = [:]
        for interval in intervals {
            let first = try LocalDay(planningDayContaining: interval.start, in: zone)
            let wall = interval.end.timeIntervalSince(interval.start)
            guard wall > 0, interval.seconds > 0 else {
                result[first, default: [:]][interval.phase, default: 0] += interval.seconds
                continue
            }
            var day = first, cursor = interval.start, given: TimeInterval = 0
            while cursor < interval.end {
                let boundary = try rollover(after: day, in: zone)
                let stop = min(boundary, interval.end)
                let isLast = stop >= interval.end

                let part = isLast ? interval.seconds - given
                    : interval.seconds * (stop.timeIntervalSince(cursor) / wall)
                result[day, default: [:]][interval.phase, default: 0] += part
                given += part
                cursor = stop
                if !isLast { day = try day.adding(days: 1) }
            }
        }
        return result
    }


    static func rollover(after day: LocalDay, in zone: TimeZone) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let start = try day.adding(days: 1).start(in: zone)
        return calendar.date(bySettingHour: LocalDay.planningRolloverMinutes / 60, minute: 0, second: 0, of: start)
            ?? start.addingTimeInterval(TimeInterval(LocalDay.planningRolloverMinutes * 60))
    }

    static func total(_ byPhase: [StudyPhase: TimeInterval]) -> TimeInterval {
        StudyPhase.allCases.reduce(0) { $0 + (byPhase[$1] ?? 0) }
    }
}




public struct StudyLiveTime: Equatable, Sendable {

    public let session: TimeInterval?


    public let dayTotal: TimeInterval?

    public let isLowerBound: Bool

    public static func read(_ projection: PilotStudyProjection, at now: Date, evidence: ElapsedEvidence?,
                            in zone: TimeZone) -> StudyLiveTime {
        let timer = StudyOpenSession.timer(in: projection)
        let session = timer.flatMap { try? $0.snapshot(at: now, evidence: evidence).totalSeconds }

        let intervals = timer?.intervals(at: now, evidence: evidence) ?? []
        guard let day = try? StudyDayShare.day(intervals, at: now, in: zone) else {
            return StudyLiveTime(session: session, dayTotal: nil, isLowerBound: false)
        }
        let records = projection.records.filter { $0.day == day }
        var total = records.compactMap(\.totalSeconds).reduce(0, +)
        if let shares = try? StudyDayShare.shares(intervals, in: zone) {
            total += shares[day].map(StudyDayShare.total) ?? 0
        }
        guard total.isFinite, total >= 0, total <= StudyTimeReading.maximumSecondsPerDay else {
            return StudyLiveTime(session: session, dayTotal: nil, isLowerBound: false)
        }
        return StudyLiveTime(session: session, dayTotal: total,
                             isLowerBound: records.contains { $0.totalSeconds == nil })
    }
}



public struct StudyFinishDraft: Codable, Equatable, Sendable {
    public var session: UUID
    public var source: UUID?
    public var topic: UUID?
    public var phase: PilotStudyPhase?
    public var firstPage = ""
    public var lastPage = ""
    public var note = ""
    public var correct = ""
    public var incorrect = ""
    public var blank = ""

    public var recall = 0

    public var isExam = false

    public var day: PilotStudyDay?

    public init(session: UUID) { self.session = session }


    public var hasDetails: Bool {
        recall != 0 || [firstPage, lastPage, note, correct, incorrect, blank].contains {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public static let key = "tus.finishDraft"


    public static func read(_ text: String, for session: UUID) -> StudyFinishDraft? {
        guard let data = text.data(using: .utf8), let draft = try? JSONDecoder().decode(StudyFinishDraft.self, from: data),
              draft.session == session else { return nil }
        return draft
    }

    public var text: String {
        (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

public enum UnassignedStudyError: Error, Equatable, Sendable {
    case notFinished
    case unknownRecord

    case confirmationRequired


    case alreadyWritten
}

extension PilotStudyWorkspace {


    public var usesFreeSessions: Bool {
        journal.events.contains { event in
            switch event.mutation {
            case let .start(_, source, _, _, _): return UnassignedStudy.isUnassigned(source)
            case .assign, .saveParts: return true
            case let .save(record, _): return UnassignedStudy.isUnassigned(record.sourceID)
            case let .replace(_, updated): return UnassignedStudy.isUnassigned(updated.sourceID)
            case .control, .discard: return false
            }
        }
    }






    public mutating func startFreeTimer(session: UUID, operation: UUID, clock: PilotStudyClock,
                                        in zone: TimeZone, savingWaitingAs saveOperation: UUID) throws {
        if journal.events.contains(where: { $0.operation == operation }) { return }
        var next = self
        let projection = try next.journal.projection()
        if let waiting = StudyOpenSession.timer(in: projection), waiting.status == .finished {
            guard waiting.pendingSegment == nil else { throw UnassignedStudyError.confirmationRequired }
            try next.saveSession(waiting.sessionID, in: zone, operation: saveOperation)
        }
        try next.appendStudy(PilotStudyEvent(operation: operation, mutation: .start(
            session: session, source: UnassignedStudy.sourceID, topic: nil, phase: UnassignedStudy.phase, clock: clock)))
        self = next
    }



    public mutating func assignSession(_ session: RecordID, source: UUID, topic: UUID?, phase: PilotStudyPhase? = nil,
                                       operation: UUID) throws {
        let now = journal.timerBinding(session.rawValue)
        if let now, now.source == source, now.topic == topic, now.phase == phase || phase == nil { return }
        try appendStudy(PilotStudyEvent(operation: operation, mutation: .assign(session: session.rawValue, source: source,
                                                                                topic: topic, phase: phase)))
    }





    @discardableResult
    public mutating func saveSession(_ session: RecordID, day chosen: LocalDay? = nil, pages: PageSpan? = nil,
                                     questions: QuestionResult? = nil, recall: RecallRating? = nil, note: String = "",
                                     in zone: TimeZone, operation: UUID) throws -> [StudyWorkRecord] {
        let projection = try journal.projection()
        guard let timer = projection.coordinator.sessions[session],
              let binding = journal.timerBinding(session.rawValue) else { throw PilotStudyError.timerBindingMismatch }
        guard timer.status == .finished else { throw UnassignedStudyError.notFinished }
        guard timer.pendingSegment == nil else { throw UnassignedStudyError.confirmationRequired }

        if let first = projection.records.first(where: { $0.id == session }) { return [first] }
        let whole = try timer.snapshot(at: timer.lastTransitionAt).confirmedSecondsByPhase
        var days: [(day: LocalDay, seconds: [StudyPhase: TimeInterval])]
        if let chosen {
            days = [(chosen, whole)]
        } else {
            let shares = try StudyDayShare.shares(timer.closedIntervals, in: zone)
                .filter { StudyDayShare.total($0.value) > 0 }
            days = shares.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
            if days.count < 2 {
                let only = try days.first?.day ?? LocalDay(planningDayContaining: timer.startedAt, in: zone)
                days = [(only, whole)]
            }
        }


        let exam = UnassignedStudy.isUnassigned(binding.source) && MockExams.isMarked(note)
        let records = try days.enumerated().map { index, part in
            let seconds = binding.phase.map { [$0.domain: StudyDayShare.total(part.seconds)] } ?? part.seconds
            return try StudyWorkRecord(
                id: RecordID(UnassignedStudy.partID(session.rawValue, index)), day: part.day,
                sourceID: RecordID(binding.source), topicID: binding.topic.map { RecordID($0) },
                pages: index == 0 ? pages : nil, secondsByPhase: seconds,
                questions: index == 0 ? questions : nil, recall: index == 0 ? recall : nil, note: index == 0 ? note : exam ? MockExams.noteMark : "")
        }
        let stored = records.map { PilotStudyRecord($0) }
        let mutation: PilotStudyMutation = stored.count == 1 ? .save(record: stored[0], fromTimer: true)
            : .saveParts(session: session.rawValue, records: stored)
        try appendStudy(PilotStudyEvent(operation: operation, mutation: mutation))
        return records
    }




    public mutating func saveUnassignedTime(record: UUID, day: LocalDay, minutes: Int, note: String, operation: UUID) throws {
        if try journal.projection().records.contains(where: { $0.id.rawValue == record }) { return }
        let value = try StudyWorkRecord(id: RecordID(record), day: day, sourceID: RecordID(UnassignedStudy.sourceID),
                                        secondsByPhase: [UnassignedStudy.phase.domain: TimeInterval(minutes * 60)], note: note)
        try appendStudy(PilotStudyEvent(operation: operation, mutation: .save(record: PilotStudyRecord(value), fromTimer: false)))
    }





    public mutating func saveUnassignedTimes(_ parts: [(record: UUID, minutes: Int)], day: LocalDay, note: String,
                                             operation: () -> UUID = { UUID() }) throws {
        let have = Set(try journal.projection().records.map(\.id.rawValue))
        guard !parts.contains(where: { have.contains($0.record) }) else { throw UnassignedStudyError.alreadyWritten }
        for part in parts {
            try saveUnassignedTime(record: part.record, day: day, minutes: part.minutes, note: note, operation: operation())
        }
    }


    public mutating func assignRecord(_ id: RecordID, source: UUID, topic: UUID?, operation: UUID) throws {
        guard let old = try journal.projection().records.first(where: { $0.id == id }) else {
            throw UnassignedStudyError.unknownRecord
        }
        if let session = journal.sessionOfRecord(id.rawValue) {
            try assignSession(RecordID(session), source: source, topic: topic, operation: operation)
            return
        }
        let updated = try StudyWorkRecord(id: old.id, day: old.day, sourceID: RecordID(source),
                                          topicID: topic.map { RecordID($0) }, pages: old.pages,
                                          secondsByPhase: old.secondsByPhase, questions: old.questions,
                                          recall: old.recall, note: old.note)
        try appendStudy(PilotStudyEvent(operation: operation, mutation: .replace(expected: PilotStudyRecord(old),
                                                                                 updated: PilotStudyRecord(updated))))
    }
}
