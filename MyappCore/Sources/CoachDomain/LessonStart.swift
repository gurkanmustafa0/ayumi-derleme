import Foundation
import SharedKernel







enum LessonChain {

    static let shortestPiece = 20







    static func place(_ parts: [Int], from start: Int, taken: [MinuteRange], bound: MinuteRange,
                      gap: Int) -> [[MinuteRange]]? {
        guard !parts.isEmpty, parts.allSatisfy({ $0 > 0 }), bound.start <= start, start < bound.end else { return nil }
        var cursor = start
        var first = true
        var out: [[MinuteRange]] = []
        for part in parts {
            var left = part
            var pieces: [MinuteRange] = []
            while left > 0 {
                if let inside = taken.first(where: { $0.start <= cursor && cursor < $0.end }) {
                    if first { return nil }
                    cursor = inside.end + gap
                    continue
                }
                guard cursor < bound.end else { return nil }
                let next = taken.filter { $0.start >= cursor }.min { $0.start < $1.start }


                let limit = min(bound.end, next.map { $0.start - gap } ?? bound.end)
                let room = limit - cursor
                if room >= left {
                    pieces.append(MinuteRange(checkedStart: cursor, end: cursor + left))
                    cursor += left + gap
                    left = 0
                    break
                }
                let cut = min(room, left - shortestPiece)
                if cut >= shortestPiece {
                    pieces.append(MinuteRange(checkedStart: cursor, end: cursor + cut))
                    left -= cut
                } else if first {
                    return nil
                }
                guard let next else { return nil }
                cursor = next.end + gap
                first = false
            }
            first = false
            out.append(pieces)
        }
        return out
    }

    static func text(_ pieces: [MinuteRange]) -> String {
        pieces.map { "\(TodayText.clock($0.start))–\(TodayText.clock($0.end))" }.joined(separator: ", ")
    }









    static func pieceID(_ origin: UUID, _ n: Int) -> UUID {
        var u = origin.uuid
        (u.4, u.5, u.6) = (0xC4, 0x1A, UInt8(truncatingIfNeeded: n))
        return UUID(uuid: u)
    }


    static func key(_ id: UUID) -> UUID { pieceID(id, 0) }


    static func nextPiece(of id: UUID, avoiding used: Set<UUID>) -> UUID {
        for n in 1...255 where !used.contains(pieceID(id, n)) { return pieceID(id, n) }
        return UUID()
    }




    static let genericWords: Set<String> = ["tus", "calisma", "ders", "dersi", "tekrar", "soru", "sorular", "kitap",
                                            "kitabi", "not", "notu", "notlari", "konu", "video", "test", "okuma"]



    static func links(_ title: String, to names: [String]) -> Bool {
        let t = TaskShaping.words(title)
        func inside(_ a: [String], _ b: [String]) -> Bool {
            guard !a.isEmpty, a.count <= b.count, a.contains(where: { !genericWords.contains($0) }) else { return false }
            return (0...(b.count - a.count)).contains { Array(b[$0..<($0 + a.count)]) == a }
        }
        return names.contains { name in
            let n = TaskShaping.words(name)
            return inside(t, n) || inside(n, t)
        }
    }






    static func links(_ title: String, book: [String], topic: String?) -> Bool {
        if links(title, to: book) { return true }
        guard let topic, links(title, to: [topic]) else { return false }
        return !book.contains { TaskShaping.words($0).contains { !genericWords.contains($0) } }
    }
}


public enum LessonFollow: Equatable, Sendable {
    case unchanged

    case moved


    case offer(LessonOffer)

    case blocked(String)
}

public struct LessonOffer: Equatable, Sendable {
    public let session: UUID
    public let taskID: UUID
    public let title: String
    public let lessonStart: Int
    public let timerStart: Int
    public var text: String {
        "\(TodayText.clock(lessonStart)) \(title) dersini şimdi (\(TodayText.clock(timerStart))) başlat?"
    }
}

extension CoachPilotState {


    public static let lessonStartWindow = 60


    public static let lessonStartFreshness = 10



    public static func lessonStartOperation(_ session: UUID) -> OperationID {
        var u = session.uuid
        (u.0, u.1, u.2, u.3) = (0x1E, 0x55, 0x0A, 0x57)
        return OperationID(UUID(uuid: u))
    }



















    public mutating func followStudyTimer(session: UUID, timerStart: Int, timerNames: [String] = [],
                                          timerTopic: String? = nil, otherTimerStarts: [Int], nowMinute: Int, on day: LocalDay,
                                          calendar: CalendarBusy = .none, confirmed offer: LessonOffer? = nil) throws -> LessonFollow {


        if let offer {
            guard offer.session == session, offer.timerStart == timerStart,
                  lessonOfferStands(offer, nowMinute: nowMinute, on: day) else {
                return .blocked(Self.staleOfferNote)
            }
        }
        let confirmed: UUID? = offer?.taskID

        let revisionID = RevisionID(Self.pieceID(session, 0))
        let operation = Self.lessonStartOperation(session)
        let fresh = confirmed == nil ? Self.lessonStartFreshness : Self.lessonStartWindow
        guard !appliedOperations.contains(operation.rawValue),
              (0...fresh).contains(nowMinute - timerStart),
              !otherTimerStarts.contains(where: { (timerStart - Self.lessonStartWindow..<timerStart).contains($0) }),
              let last = record(for: day).accepted.last, let plan = try acceptedPlan(for: day) else { return .unchanged }
        let r = record(for: day)
        let done = Set(r.completed.map(\.taskID))
        let tasks = Dictionary(r.tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let study = plan.items.filter { item in
            !done.contains(item.taskID.rawValue) && tasks[item.taskID.rawValue]?.module == Codes.module(.study)
        }

        let locked = study.filter { $0.origin == .locked }
        let lessons = Dictionary(grouping: locked) { LessonChain.key($0.taskID.rawValue) }
            .values.map { $0.sorted { $0.range.start < $1.range.start } }
        let near = lessons.filter { pieces in
            let s = pieces[0].range.start
            return s != timerStart && abs(s - timerStart) <= Self.lessonStartWindow
        }.sorted { $0[0].range.start < $1[0].range.start }
        func title(_ pieces: [PlannedItem]) -> String { tasks[pieces[0].taskID.rawValue]?.title ?? "" }
        let lesson: [PlannedItem], named: Bool
        if let confirmed {
            guard let chosen = near.first(where: { $0[0].taskID.rawValue == confirmed }) else { return .unchanged }
            (lesson, named) = (chosen, true)
        } else {
            let linked = near.filter { LessonChain.links(title($0), book: timerNames, topic: timerTopic) }
            if linked.count == 1 {
                (lesson, named) = (linked[0], true)
            } else if linked.isEmpty, near.count == 1 {
                (lesson, named) = (near[0], false)
            } else {
                return .unchanged
            }
        }
        let lessonIDs = Set(lesson.map(\.taskID))

        guard !study.contains(where: { !lessonIDs.contains($0.taskID) && $0.range.start <= timerStart
                                       && timerStart < $0.range.end }) else { return .unchanged }

        guard !lesson.contains(where: { $0.range.end <= timerStart }) else { return .unchanged }

        var input = shownInput(last.input, on: day)
        input.completed = r.completed
        input.locks.removeAll { lessonIDs.contains(RecordID($0.taskID)) }
        let window = try MinuteRange(start: input.windowStart, end: input.windowEnd)



        var fixedNow = fixedBlocks(on: day) + calendar.blocks(in: window)
        fixedNow += input.fixed.filter { b in CalendarBusy.isCalendarBlock(b.id) && !fixedNow.contains { $0.id == b.id } }
        input.fixed = fixedNow
        let name = title(lesson), clock = TodayText.clock(timerStart)
        let blocked = LessonFollow.blocked("\"\(name)\" sayacın başladığı saate (\(clock)) taşınmadı: o saatte sabit saat ya da takvim etkinliği var, ya da ders gün içine sığmıyor. Plan olduğu gibi kaldı.")
        let end = min(window.end, input.studyLatestEnd ?? window.end)
        guard timerStart < end else { return named ? blocked : .unchanged }
        var taken = input.fixed.compactMap { try? MinuteRange(start: $0.start, end: $0.end) }
        taken += input.completed.filter { $0.auto == nil }.compactMap { try? MinuteRange(start: $0.start, end: $0.end) }
        taken += input.locks.compactMap { try? MinuteRange(start: $0.start, end: $0.end) }
        guard let placed = LessonChain.place(lesson.map(\.range.duration), from: timerStart, taken: taken,
                                             bound: MinuteRange(checkedStart: window.start, end: end),
                                             gap: input.gapMinutes ?? Self.planBreakMinutes)
        else { return named ? blocked : .unchanged }
        guard named else {
            return .offer(LessonOffer(session: session, taskID: lesson[0].taskID.rawValue, title: name,
                                      lessonStart: lesson[0].range.start, timerStart: timerStart))
        }


        var listTasks = r.tasks, planTasks = input.tasks
        var used = Set(r.tasks.map(\.id))
        var locks: [TimedRecord] = []
        for (item, pieces) in zip(lesson, placed) {
            guard let task = tasks[item.taskID.rawValue] else { return .unchanged }
            for (i, piece) in pieces.enumerated() {
                var t = task
                if i > 0 {
                    t.id = LessonChain.nextPiece(of: task.id, avoiding: used)
                    used.insert(t.id)
                    t.createdAt = min(max(nowMinute, 0), MinuteRange.maxEnd)
                }
                t.minutes = piece.duration
                func put(_ list: inout [TaskRecord]) {
                    if let at = list.firstIndex(where: { $0.id == t.id }) { list[at] = t } else { list.append(t) }
                }
                put(&listTasks); put(&planTasks)
                locks.append(TimedRecord(taskID: t.id, start: piece.start, end: piece.end))
            }
        }
        input.tasks = planTasks
        input.locks += locks

        input.notBefore = max(input.notBefore, min(max(nowMinute, 0), timerStart))
        var trial = self
        let changed = trial.change(day, operation) { r in
            r.tasks = listTasks
            r.locks = r.locks.filter { !lessonIDs.contains(RecordID($0.taskID)) } + locks
            r.accepted.append(AcceptedRecord(revisionID: revisionID.rawValue, input: input, carried: r.accepted.last?.carried))
        }

        guard changed, let moved = try trial.acceptedPlan(for: day),
              locks.allSatisfy({ lock in moved.items.contains {
                  $0.taskID.rawValue == lock.taskID && $0.origin == .locked && $0.range.start == lock.start } })
        else { return blocked }
        self = trial
        return .moved
    }





    public func lessonOfferStands(_ offer: LessonOffer, nowMinute: Int, on day: LocalDay) -> Bool {
        guard (0...Self.lessonStartWindow).contains(nowMinute - offer.timerStart),
              !appliedOperations.contains(Self.lessonStartOperation(offer.session).rawValue),
              let plan = try? acceptedPlan(for: day) else { return false }
        let r = record(for: day)
        guard !r.completed.contains(where: { $0.taskID == offer.taskID }),
              r.tasks.first(where: { $0.id == offer.taskID })?.title == offer.title else { return false }
        return plan.items.contains {
            $0.taskID.rawValue == offer.taskID && $0.origin == .locked && $0.range.start == offer.lessonStart
        }
    }


    public static let staleOfferNote = "Ders önerisi eskidi: ders o arada değişti, taşımadım. Gerekirse Bugün'de Düzenle ile taşı."



    static func pieceID(_ session: UUID, _ n: Int) -> UUID {
        var u = session.uuid
        (u.0, u.1, u.2, u.3, u.4, u.5) = (0x1E, 0x55, 0x0B, 0x57, 0x0B, UInt8(truncatingIfNeeded: n))
        return UUID(uuid: u)
    }
}
