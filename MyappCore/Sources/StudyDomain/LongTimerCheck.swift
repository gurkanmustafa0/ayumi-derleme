import Foundation
import SharedKernel







public enum LongTimerCheck {

    public static let step: TimeInterval = 3 * 3600







    public static func net(_ timer: StudyTimer, at now: Date, evidence: ElapsedEvidence?) -> TimeInterval? {
        guard timer.pendingSegment == nil else { return nil }
        if let snapshot = try? timer.snapshot(at: now, evidence: evidence), snapshot.pendingSegment == nil {
            return snapshot.totalSeconds
        }
        guard timer.status == .running, let closed = try? timer.snapshot(at: timer.lastTransitionAt).confirmedTotalSeconds else { return nil }
        let wall = now.timeIntervalSince(timer.lastTransitionAt)
        return wall.isFinite && wall >= 0 ? closed + wall : nil
    }



    public static func due(continuedAt: TimeInterval?) -> TimeInterval {
        guard let continuedAt, continuedAt.isFinite, continuedAt >= 0 else { return step }
        return max(step, continuedAt + step)
    }




    public static func asks(_ timer: StudyTimer, at now: Date, evidence: ElapsedEvidence?, continuedAt: TimeInterval?) -> Bool {
        guard timer.status == .running, let net = net(timer, at: now, evidence: evidence) else { return false }
        return net >= due(continuedAt: continuedAt)
    }



    public static func fire(_ timer: StudyTimer, at now: Date, evidence: ElapsedEvidence?, continuedAt: TimeInterval?) -> Date? {
        guard timer.status == .running, let net = net(timer, at: now, evidence: evidence) else { return nil }
        let left = due(continuedAt: continuedAt) - net
        return left > 0 ? now.addingTimeInterval(left) : nil
    }

    public enum Refusal: Error, Equatable, Sendable {

        case outside

        case unmeasured

        case length

        case twoDays
    }







    public static func cut(_ timer: StudyTimer, endingAt end: Date, now: Date, evidence: ElapsedEvidence?) throws -> [StudyInterval] {
        guard end > timer.startedAt, end < now else { throw Refusal.outside }
        if timer.pendingSegment != nil { throw Refusal.unmeasured }
        var parts = timer.intervals(at: now, evidence: evidence)
        if timer.status == .running, parts.count == timer.closedIntervals.count {
            let wall = now.timeIntervalSince(timer.lastTransitionAt)
            guard wall.isFinite, wall >= 0 else { throw Refusal.unmeasured }
            parts.append(StudyInterval(phase: timer.phase, start: timer.lastTransitionAt, end: now, seconds: wall))
        }
        return parts.compactMap { part in
            guard part.start < end else { return nil }



            if part.end <= end { return part }
            let span = part.end.timeIntervalSince(part.start)
            guard span > 0 else { return nil }
            let seconds = part.seconds * min(1, end.timeIntervalSince(part.start) / span)
            return seconds > 0 ? StudyInterval(phase: part.phase, start: part.start, end: end, seconds: seconds) : nil
        }
    }
}

extension PilotStudyWorkspace {










    @discardableResult
    public mutating func finishTimerEarlier(at end: Date, session expected: UUID? = nil, clock: PilotStudyClock,
                                            in zone: TimeZone) throws -> (startedAt: Date, end: Date, minutes: Int) {
        let projection = try journal.projection()
        guard let open = StudyCoachEdit.openSession(projection), open.status != .finished else {
            throw StudyCoachRefusal("Açık bir TUS sayacı yok.")
        }
        if let expected, expected != open.sessionID.rawValue {
            throw StudyCoachRefusal("Bu soru başka bir oturum içindi; o oturum kapanmış. Hiçbir şey yazmadım.")
        }
        guard let binding = journal.timerBinding(open.sessionID.rawValue) else {
            throw StudyCoachRefusal("Oturumun kitabı bulunamadı; TUS ekranından kaydet.")
        }
        let (now, evidence) = try clock.values()
        let parts: [StudyInterval]
        do {
            parts = try LongTimerCheck.cut(open, endingAt: end, now: now, evidence: evidence)
        } catch LongTimerCheck.Refusal.outside {
            throw StudyCoachRefusal("Bıraktığın saat sayacın başlangıcından sonra ve şu andan önce olmalı.")
        } catch {
            throw StudyCoachRefusal("Bu oturumun önceki bir bölümü onayını bekliyor; TUS ekranında süreyi onaylayıp kaydet.")
        }



        let shares = try StudyDayShare.shares(parts, in: zone).filter { StudyDayShare.total($0.value) > 0 }
            .sorted { $0.key < $1.key }
        guard shares.count <= 2 else {
            throw StudyCoachRefusal("Bu oturum ikiden çok güne yayılıyor; TUS ekranından düzelt.")
        }

        let total = parts.reduce(0) { $0 + $1.seconds }
        guard total >= 60, total <= TimeInterval((ChatStudyTime.minutes.upperBound) * 60) else {
            throw StudyCoachRefusal("Kalan süre 1 dakika ile 12 saat arasında olmalı; TUS ekranından düzelt.")
        }
        let ids = LongTimerCheck.recordIDs(open.sessionID.rawValue)
        guard !projection.records.contains(where: { ids.contains($0.id.rawValue) }) else {
            throw StudyCoachRefusal("Bu oturumun süresi zaten yazılmış.")
        }
        var next = self
        try next.appendStudy(PilotStudyEvent(operation: UUID(), mutation: .discard(session: open.sessionID.rawValue, clock: clock)))
        for (index, share) in shares.enumerated() {
            var seconds: [StudyPhase: TimeInterval] = [:]
            if let phase = binding.phase {
                seconds[phase.domain] = StudyDayShare.total(share.value)
            } else {

                seconds = share.value.filter { $0.value > 0 }
            }
            let record = try StudyWorkRecord(id: RecordID(ids[index]), day: share.key, sourceID: RecordID(binding.source),
                                             topicID: binding.topic.map { RecordID($0) }, pages: nil, secondsByPhase: seconds,
                                             questions: nil, note: ChatStudyTime.markedNote(LongTimerCheck.note))
            try next.appendStudy(PilotStudyEvent(operation: ids[index], mutation: .save(record: PilotStudyRecord(record), fromTimer: false)))
        }
        self = next
        return (open.startedAt, end, Int((total / 60).rounded()))
    }
}

extension PilotStudyWorkspace {



    public func finishTimerEarlierPreview(at end: Date, session: UUID? = nil, clock: PilotStudyClock,
                                          in zone: TimeZone) throws -> [(day: LocalDay, minutes: Int)] {
        var copy = self
        guard let open = StudyCoachEdit.openSession(try journal.projection()) else { throw StudyCoachRefusal("Açık bir TUS sayacı yok.") }
        _ = try copy.finishTimerEarlier(at: end, session: session, clock: clock, in: zone)
        let ids = LongTimerCheck.recordIDs(open.sessionID.rawValue)
        return try copy.journal.projection().records.filter { ids.contains($0.id.rawValue) }.sorted { $0.day < $1.day }
            .map { ($0.day, Int((StudyDayShare.total($0.secondsByPhase) / 60).rounded())) }
    }
}

extension LongTimerCheck {

    public static let note = "Sayaç açık kalmış, bitişi kendisi söyledi"
}

extension LongTimerCheck {



    public static func recordIDs(_ session: UUID) -> [UUID] {
        var u = session.uuid
        u.15 ^= 0x5A
        return [ChatStudyTime.chatStudyID(session), ChatStudyTime.chatStudyID(UUID(uuid: u))]
    }





    public static func first(minute: Int, after start: Date, in zone: TimeZone) -> Date? {
        guard (0..<1440).contains(minute) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var parts = calendar.dateComponents([.year, .month, .day], from: start)
        parts.hour = minute / 60; parts.minute = minute % 60; parts.second = 0
        guard let same = calendar.date(from: parts) else { return nil }
        if same > start { return same }
        return calendar.date(byAdding: .day, value: 1, to: same)
    }
}
