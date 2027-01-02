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
    private var nights: [LocalDay: [StudyRun]] = [:]
    private var stretched: ([LocalDay], [LocalDay: [Range<Int>]])?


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
        nights = [:]
        stretched = nil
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
            return Self.run(r, minutes: minutes)
        }
        runs[day] = .some(read)
        return read
    }

    private static func run(_ r: PilotStudyJournal.SavedRun, minutes: Int) -> StudyRun {
        StudyRun(session: r.session, minutes: minutes, ranges: r.ranges, night: r.night, book: r.book, topic: r.topic, bookTopics: r.bookTopics)
    }



    func nightRuns(_ workspace: PilotStudyWorkspace?, before day: LocalDay) -> [StudyRun] {
        use(workspace)
        if let known = nights[day] { return known }
        let read = ((try? workspace?.journal.nightRuns(before: day, in: .current)) ?? []).map { Self.run($0, minutes: $0.minutes) }
        nights[day] = read
        return read
    }



    func stretches(_ workspace: PilotStudyWorkspace?, on days: [LocalDay]) -> [LocalDay: [Range<Int>]]? {
        use(workspace)
        if let stretched, stretched.0 == days { return stretched.1 }
        let read = (try? workspace?.journal.savedRuns(on: days, in: .current))?.mapValues { $0.flatMap(\.ranges) }
        if let read { stretched = (days, read) }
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
            stage = StudyTUSStage.make(shelf, catalog: facts.catalog, fill: fill,
                                       laterTour: StudyTourProgress.make(facts, shelf: shelf, fill: fill))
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
        guard let total, let runs = try? workspace?.journal.savedRuns(on: day, in: timeZone) else { return nil }
        return CoachPilotState.ActivityRecorded.pieces(runs.map { ($0.seconds, $0.end, $0.session) }, total: total)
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


    var books: [[String]] = []







    static func read(day: LocalDay, life: LifePilotState?, tus: StudyTimeReading,
                     tusPieces: [CoachPilotState.ActivityRecorded.Piece]? = nil, tusHeld: Bool = false,
                     taskIDs: [UUID], books: [[String]] = []) -> RecordedWork {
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
        return RecordedWork(day: day, items: items, taskIDs: taskIDs, books: books)
    }
}
