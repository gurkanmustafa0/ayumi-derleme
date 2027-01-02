import Foundation
import SharedKernel





public enum StudyTick {

    public static let minuteRange = AheadPlan.actualMinuteRange


    static let mark: [UInt8] = [0xC4, 0xA7, 0x71, 0xCC]



    public static func recordID(_ task: UUID, on day: LocalDay) -> UUID {
        var u = task.uuid
        (u.0, u.1, u.2, u.3) = (mark[0], mark[1], mark[2], mark[3])
        let d = UInt32(truncatingIfNeeded: day.year * 10_000 + day.month * 100 + day.day)
        u.12 ^= UInt8(truncatingIfNeeded: d >> 24)
        u.13 ^= UInt8(truncatingIfNeeded: d >> 16)
        u.14 ^= UInt8(truncatingIfNeeded: d >> 8)
        u.15 ^= UInt8(truncatingIfNeeded: d)
        return UUID(uuid: u)
    }

    public static func isRecordID(_ id: UUID) -> Bool {
        let u = id.uuid
        return [u.0, u.1, u.2, u.3] == mark
    }
}

extension CoachPilotState {



    func studyLinks(on day: LocalDay) -> [String: UUID] {
        let r = record(for: day)
        var out = r.timerLinks ?? [:]
        for t in r.tasks + r.accepted.flatMap(\.input.tasks) where t.module == Codes.module(.study) {
            out[StudyTick.recordID(t.id, on: day).uuidString] = t.id
        }
        return out
    }



    private func answered(_ taskID: UUID, on day: LocalDay, runs: [StudyRun]) -> Int? {
        let id = StudyTick.recordID(taskID, on: day)
        return runs.first { $0.session == id }?.minutes
    }






    func doneStudyMinutes(_ t: TaskRecord, on day: LocalDay, runs: [StudyRun] = []) -> Int {
        let tick = record(for: day).completed.first { $0.taskID == t.id }
        return answered(t.id, on: day, runs: runs) ?? tick?.minutes ?? tick?.dayShare ?? t.minutes
    }






    public func studyTickAsks(_ taskID: UUID, on day: LocalDay, runs: [StudyRun]) -> Bool {
        let r = record(for: day)
        func isStudy(_ t: TaskRecord) -> Bool { isAheadStudy(t.id, on: day) || Self.activityKind(of: t) == .study }
        guard let t = r.tasks.first(where: { $0.id == taskID }), isStudy(t),
              answered(taskID, on: day, runs: runs) == nil else { return false }
        if runs.contains(where: { run in
            run.minutes > 0 && run.session.map { r.timerLinks?[$0.uuidString] == taskID } ?? false
        }) { return false }
        var left = runs.map(\.minutes), given: [UUID: Int] = [:]
        giveLinked(r.tasks.filter(isStudy), runs, on: day) { piece, i in
            let part = max(min(left[i], piece.minutes - (given[piece.id] ?? 0)), 0)
            left[i] -= part
            given[piece.id, default: 0] += part
        }
        return (given[taskID] ?? 0) == 0
    }
}

extension StudyTick {



    public static func divided(_ minutes: Int, over pieces: [(id: UUID, minutes: Int)]) -> [(id: UUID, minutes: Int)] {
        let whole = pieces.reduce(0) { $0 + max($1.minutes, 1) }
        var before = 0, given = 0
        return pieces.map { p -> (id: UUID, minutes: Int) in
            before += max(p.minutes, 1)
            let upTo = minutes * before / whole
            defer { given = upTo }
            return (p.id, upTo - given)
        }
    }
}
