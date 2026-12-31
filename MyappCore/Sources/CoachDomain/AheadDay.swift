import Foundation
import SharedKernel




















extension CoachedDay {

    public var aheadQuestion: String? {
        question?.replacingOccurrences(of: " bugün ", with: " o gün ")
    }
}

extension AheadPlan {

    public enum LifeRecord: String, Sendable {
        case workout, drums
    }



    public struct LifeDone: Equatable, Sendable {
        public let taskID: UUID
        public let record: LifeRecord
        public let minutes: Int?
        public let day: LocalDay

        public init(taskID: UUID, record: LifeRecord, minutes: Int?, day: LocalDay) {
            self.taskID = taskID
            self.record = record
            self.minutes = minutes
            self.day = day
        }
    }


    public static let actualMinuteRange = 1...600
}

extension CoachPilotState {



    public func aheadKnown(on day: LocalDay) -> [AheadPlan.Row] {
        aheadRows(on: day).filter(\.editable)
    }




    public func morningStudyProposal(on day: LocalDay) -> Int? {
        let r = record(for: day)
        guard !hasOwnPlan(on: day) else { return nil }
        let done = Set(r.completed.map(\.taskID))
        let open = r.tasks.filter {
            DayIntent.isAheadTaskID($0.id) && $0.module == Codes.module(.study) && !done.contains($0.id)
        }
        let total = open.reduce(0) { $0 + $1.minutes }
        return total > 0 ? total : nil
    }




    public func aheadCoachLines(on day: LocalDay) -> [String] {
        let r = record(for: day)
        let done = Set(r.completed.map(\.taskID))
        let planned = hasOwnPlan(on: day)
        return aheadKnown(on: day).map { row in
            var line: String
            if row.fixed, let s = row.start {
                line = "Sabit \(TodayText.clock(s))–\(TodayText.clock(s + row.minutes)) \(row.title)"
                switch fixedMark(row.id, on: day) {
                case .done?: line += " · yapıldı"
                case .skipped?: line += " · gitmedi"
                case nil: break
                }
                return line
            }
            let when = row.start.map { " " + TodayText.clock($0) } ?? ""
            let length = "(\(TodayText.duration(row.minutes)))"
            if row.isStudy {
                line = planned
                    ? "TUS: \(row.title)\(when) \(length) · kabul ettiği planda"
                    : "TUS önerisi: \(row.title)\(when) \(length) · onaylanmadı, hedef değil"
            } else {
                line = "\(row.title)\(when) \(length)"
            }
            if done.contains(row.id) { line += " · yapıldı" }
            return line
        }
    }









    public func aheadLifeRecord(_ taskID: UUID, on day: LocalDay) -> AheadPlan.LifeRecord? {
        guard let kind = AheadPlan.taggedKind(taskID),
              let t = record(for: day).tasks.first(where: { $0.id == taskID }),
              t.module == Codes.module(.life) else { return nil }
        switch kind {
        case .sport: return .workout
        case .drums:
            if Self.isDrumsPractice(t.title) { return .drums }
            return TaskShaping.isDrums(t.title) ? nil : .drums
        case .internship, .appointment, .tus, .other: return nil
        }
    }



    public func isAheadStudy(_ taskID: UUID, on day: LocalDay) -> Bool {
        DayIntent.isAheadTaskID(taskID)
            && record(for: day).tasks.contains { $0.id == taskID && $0.module == Codes.module(.study) }
    }







    public func aheadLifeDone(_ taskID: UUID, actualMinutes: Int?, on day: LocalDay,
                              today: LocalDay) throws -> AheadPlan.LifeDone? {
        guard day <= today else { throw CoachPilotError.invalidRecord("notYet") }
        guard day == today, let kind = aheadLifeRecord(taskID, on: day),
              record(for: day).completed.contains(where: { $0.taskID == taskID }) else { return nil }
        if kind == .workout { return .init(taskID: taskID, record: .workout, minutes: nil, day: day) }
        guard let minutes = actualMinutes, AheadPlan.actualMinuteRange.contains(minutes) else { return nil }
        return .init(taskID: taskID, record: kind, minutes: minutes, day: day)
    }




    public func aheadLifeTakeBack(_ taskID: UUID, on day: LocalDay, today: LocalDay) -> AheadPlan.LifeDone? {
        guard day == today, let kind = aheadLifeRecord(taskID, on: day),
              let c = record(for: day).completed.first(where: { $0.taskID == taskID }) else { return nil }
        if kind == .workout { return .init(taskID: taskID, record: .workout, minutes: nil, day: day) }
        let minutes = c.minutes ?? (c.end - c.start)
        guard AheadPlan.actualMinuteRange.contains(minutes) else { return nil }
        return .init(taskID: taskID, record: kind, minutes: minutes, day: day)
    }
}

extension CoachPilotState {





    public func keptRanges(on day: LocalDay) throws -> [Range<Int>] {
        var kept = fixedBlocks(on: day).filter { $0.start < $0.end }.map { $0.start..<$0.end }
        let done = Set(record(for: day).completed.map(\.taskID))
        if let plan = try shownPlan(for: day) {
            kept += plan.items.filter { !done.contains($0.taskID.rawValue) }.map { $0.range.start..<$0.range.end }
        }
        kept += aheadRows(on: day).compactMap { row in
            guard !row.fixed, !done.contains(row.id), let start = row.start, row.minutes > 0 else { return nil }
            return start..<start + row.minutes
        }
        return kept
    }
}
