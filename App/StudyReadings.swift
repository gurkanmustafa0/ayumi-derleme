import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
















@MainActor
final class StudyReadings {
    private var source: PilotStudyWorkspace?
    private var hasSource = false
    private var readings: [LocalDay: StudyTimeReading] = [:]
    private var activities: [LocalDay: StudyDailyActivity?] = [:]

    private var recordDays: [LocalDay]??

    private var secondsByDay: [LocalDay: Double]??

    private var stages: [LocalDay: StudyTUSStage?] = [:]

    private var bookChoices: [LocalDay: [GoalsBookChoice]?] = [:]

    private var shares: [Set<LocalDay>: (total: Int, questions: Int)?] = [:]

    private var pieces: [LocalDay: [CoachPilotState.ActivityRecorded.Piece]?] = [:]

    private var active: StudyTimer??
    private var runs: [LocalDay: [StudyRun]?] = [:]


    private func use(_ workspace: PilotStudyWorkspace?) {
        if hasSource && workspace == source {


            source = workspace
            return
        }
        source = workspace
        hasSource = true
        readings = [:]
        activities = [:]
        pieces = [:]
        recordDays = nil
        secondsByDay = nil
        stages = [:]
        bookChoices = [:]
        shares = [:]
        active = nil
        runs = [:]
    }



    func runs(_ workspace: PilotStudyWorkspace?, on day: LocalDay) -> [StudyRun]? {
        use(workspace)
        if let known = runs[day] { return known }

        let parts = Self.readPieces(workspace, on: day, timeZone: .current, total: reading(workspace, on: day).minutes)
            .map { (pieces: [CoachPilotState.ActivityRecorded.Piece]) -> [UUID?: Int] in
                Dictionary(pieces.map { ($0.session, $0.minutes) }, uniquingKeysWith: +)
            }
        let read = (try? workspace?.journal.savedRuns(on: day, in: .current))?.map { (r: PilotStudyJournal.SavedRun) -> StudyRun in
            let minutes: Int = parts.map { $0[r.session] ?? 0 } ?? r.minutes
            return StudyRun(session: r.session, minutes: minutes, ranges: r.ranges, night: r.night, book: r.book, topic: r.topic,
                            bookTopics: r.bookTopics)
        }
        runs[day] = .some(read)
        return read
    }




    func activeTimer(_ workspace: PilotStudyWorkspace?) -> StudyTimer? {
        use(workspace)
        if let active { return active }
        var value: StudyTimer?
        if let projection = try? workspace?.journal.projection() {
            let saved = Set(projection.records.map(\.id))
            if let id = projection.coordinator.activeSessionID,
               let timer = projection.coordinator.sessions[id],
               !saved.contains(timer.sessionID), timer.status != .finished {
                value = timer
            } else {
                let pending = projection.coordinator.sessions.values.filter {
                    !saved.contains($0.sessionID) && $0.status != .finished
                }
                if pending.count == 1 { value = pending.first }
            }
        }
        active = .some(value)
        return value
    }



    func stage(_ workspace: PilotStudyWorkspace?, on day: LocalDay) -> StudyTUSStage? {
        use(workspace)
        if stages[day] == nil { readShelf(workspace, on: day) }
        return stages[day] ?? nil
    }



    func books(_ workspace: PilotStudyWorkspace?, on day: LocalDay) -> [GoalsBookChoice]? {
        use(workspace)
        if bookChoices[day] == nil { readShelf(workspace, on: day) }
        return bookChoices[day] ?? nil
    }


    private func readShelf(_ workspace: PilotStudyWorkspace?, on day: LocalDay) {
        var stage: StudyTUSStage?
        var books: [GoalsBookChoice]?
        if let workspace, let facts = try? StudyBookFacts.read(workspace, on: day) {
            let shelf = StudyBookShelf.make(facts)
            let fill: StudyFillProgress = StudyFillProgress.make(facts)
            stage = StudyTUSStage.make(shelf, catalog: facts.catalog, fill: fill)
            books = shelf.books.map { (b: StudyBookShelf.Book) -> GoalsBookChoice in



                let filling: StudyFillProgress.Book? = fill.book(b.id)
                let title: String = facts.catalog.sources.first { $0.id == b.id.rawValue }?.title ?? "Kitap"
                return GoalsBookChoice(id: b.id.rawValue, title: title, percent: b.isFinished ? 100 : b.percent,
                                       fillPercent: filling?.fillPercent, fills: filling?.kind != .questions)
            }
        }
        stages[day] = .some(stage)
        bookChoices[day] = .some(books)
    }


    func reading(_ workspace: PilotStudyWorkspace?, on day: LocalDay) -> StudyTimeReading {
        use(workspace)
        if let known = readings[day] { return known }
        let value = StudyTimeReading.read(from: workspace, on: day)
        readings[day] = value
        return value
    }


    func activity(_ workspace: PilotStudyWorkspace?, on day: LocalDay) -> StudyDailyActivity? {
        use(workspace)
        if let known = activities[day] { return known }
        let value = workspace.flatMap { try? StudyDailyActivity.read(from: $0, on: day) }
        activities[day] = .some(value)
        return value
    }





    func studyPieces(_ workspace: PilotStudyWorkspace?, on day: LocalDay,
                     timeZone: TimeZone) -> [CoachPilotState.ActivityRecorded.Piece]? {
        use(workspace)
        if let known = pieces[day] { return known }
        let value = Self.readPieces(workspace, on: day, timeZone: timeZone, total: reading(workspace, on: day).minutes)
        pieces[day] = .some(value)
        return value
    }

    private static func readPieces(_ workspace: PilotStudyWorkspace?, on day: LocalDay, timeZone: TimeZone,
                                   total: Int?) -> [CoachPilotState.ActivityRecorded.Piece]? {
        guard let total, let projection = try? workspace?.journal.projection(),
              let start = try? day.start(in: timeZone) else { return nil }
        var result: [(seconds: Double, at: Int?, session: UUID)] = []
        for record in projection.records where record.day == day {
            guard let seconds = record.totalSeconds, seconds > 0 else { continue }
            let at = projection.coordinator.sessions[record.id].map { timer -> Int in
                let minute = Int((timer.lastTransitionAt.timeIntervalSince(start) / 60).rounded(.down))
                return min(max(minute, 0), MinuteRange.maxEnd)
            }
            result.append((seconds, at, workspace?.journal.sessionOfRecord(record.id.rawValue) ?? record.id.rawValue))
        }
        result.sort { ($0.at ?? Int.max) < ($1.at ?? Int.max) }
        return zip(result, CoachPilotState.ActivityRecorded.wholeMinutes(result.map(\.seconds), total: total))
            .map { .init(minutes: $1, at: $0.at, session: $0.session) }
    }



    func lastRecordDay(_ workspace: PilotStudyWorkspace?, upTo day: LocalDay) -> LocalDay? {
        use(workspace)
        if recordDays == nil {
            let days = workspace.flatMap { try? $0.journal.projection() }.map { Set($0.records.map(\.day)).sorted() }
            recordDays = .some(days)
        }
        guard case .some(.some(let days)) = recordDays else { return nil }
        return days.last { $0 <= day }
    }



    func questionShare(_ workspace: PilotStudyWorkspace?, days: Set<LocalDay>) -> (total: Int, questions: Int)? {
        use(workspace)
        if let known = shares[days] { return known }
        let value = workspace.flatMap { try? $0.journal.projection() }
            .map { StudyPhaseShare.minutes(records: $0.records, days: days) }
        shares[days] = .some(value)
        return value
    }



    func savedSeconds(_ workspace: PilotStudyWorkspace?) -> [LocalDay: Double]? {
        use(workspace)
        if secondsByDay == nil {
            let value = workspace.flatMap { try? $0.journal.projection() }.map { projection -> [LocalDay: Double] in
                var seconds: [LocalDay: Double] = [:]
                for record in projection.records {
                    guard let s = record.totalSeconds, s > 0 else { continue }
                    seconds[record.day] = (seconds[record.day] ?? 0) + s
                }
                return seconds
            }
            secondsByDay = .some(value)
        }
        guard case .some(let value) = secondsByDay else { return nil }
        return value
    }
}







struct RecordedWork: Equatable {
    let day: LocalDay
    let items: [CoachPilotState.ActivityRecorded]


    let taskIDs: [UUID]







    static func read(day: LocalDay, life: LifePilotState?, tus: StudyTimeReading,
                     tusPieces: [CoachPilotState.ActivityRecorded.Piece]? = nil, tusHeld: Bool = false,
                     taskIDs: [UUID]) -> RecordedWork {
        var items: [CoachPilotState.ActivityRecorded] = []
        if let life {
            let sport: CoachPilotState.ActivityRecorded = life.workout(on: day) != nil
                ? .done(.sport) : .init(kind: .sport, minutes: 0)
            items.append(sport)
            let practices: [(LifePilotState.Activity, CoachPilotState.ActivityKind)] = [(.drums, .drums), (.english, .english)]
            for (activity, kind) in practices {
                let recorded: CoachPilotState.ActivityRecorded
                if let record = life.practice(activity, on: day) {
                    recorded = record.done ? .done(kind) : .init(kind: kind, minutes: record.minutes)
                } else {
                    recorded = .init(kind: kind, minutes: 0)
                }
                items.append(recorded)
            }
        }
        if tus != .unavailable, !tusHeld {
            items.append(tusPieces.map { .init(kind: .study, pieces: $0) } ?? .init(kind: .study, minutes: tus.minutes ?? 0))
        }
        return RecordedWork(day: day, items: items, taskIDs: taskIDs)
    }
}
