import Foundation
import SwiftUI
import Combine
import UIKit
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif
#if canImport(SyncContracts)
import SyncContracts
#endif




@main
@MainActor
struct MyappPilotApp: App {
    #if AYUMI_SHOTS

    private let wiped: Void = ShotRoute.wipeIfAsked()
    #endif
    private let store: PilotFileStore

    private let coachUndo: CoachUndo
    @State private var today: TodayScreenModel
    @State private var study: StudyPilotScreenModel
    @State private var life: LifePilotScreenModel
    #if AYUMI_SHOTS
    @State private var coach = ShotCoach.model()
    #else
    @State private var coach = CoachScreenModel()
    #endif
    @State private var profile: ProfileScreenModel

    @State private var link = ClaudeLink()

    @State private var deviceSync: DeviceSync
    @State private var notificationMemo = NotificationMemo()

    @State private var studyReadings: StudyReadings
    @State private var recoveryCache = RecoveryCache()
    @State private var selectedTab: PilotTab = .today

    @State private var sidebarColumns: NavigationSplitViewVisibility = .automatic

    @State private var sidebarBeside = false


    @State private var lastMainTab: PilotTab = .today

    @State private var showAppSettings = false
    @State private var showThoughts = false

    @State private var longTimerAsk: LongTimerAsk?

    @State private var longTimerTurn = 0
    #if AYUMI_SHOTS
    @State private var shotPage = false
    #endif
    @State private var settingsPath: [AppSettingsRoute] = []
    #if canImport(EventKit)

    @State private var calendarLink = CalendarLink()
    #endif

    @UIApplicationDelegateAdaptor(QuickActionAppDelegate.self) private var appDelegate
    @State private var quickActions = HomeQuickActions.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var leftAt: Date?

    init() {

        NotificationSwitch.restoreIfLost()

        let directory = URL.applicationSupportDirectory.appendingPathComponent("MyappPilot", isDirectory: true)
        let store = PilotFileStore(directory: directory)
        self.store = store
        let todayModel = TodayScreenModel(store: store)
        let sync = DeviceSync(store: store)



        todayModel.routineMayStart = { sync.clockMayMove }
        _today = State(initialValue: todayModel)
        let profileModel = ProfileScreenModel(store: store)
        _profile = State(initialValue: profileModel)
        _deviceSync = State(initialValue: sync)

        DataSafetyView.cleanUpExports()
        let studyModel = StudyPilotScreenModel(store: store)
        let lifeModel = LifePilotScreenModel(store: store)


















        todayModel.fixedDoneChanged = { block, done, day in
            guard done, !DayIntent.isAheadTaskID(block.id), CoachPilotState.isDrumsPractice(block.title) else { return }
            lifeModel.drumsFromFixedTick(max(block.end - block.start, 0), expectedDay: day)
        }





        let drumsTick = todayModel.fixedDoneChanged
        todayModel.fixedDoneChanged = { block, done, day in
            drumsTick(block, done, day)
            guard done, !DayIntent.isAheadTaskID(block.id), CoachPilotState.isTraining(block.title) else { return }
            lifeModel.workoutFromFixedTick(block.title, expectedDay: day)
        }


        todayModel.dayBrowsed = { [weak lifeModel] day in lifeModel?.browsedDay = day }
        lifeModel.showToday = { [weak todayModel] in todayModel?.historyDay = nil }
        lifeModel.workoutMarked = { [weak todayModel] day in
            todayModel?.markTrainingFromWorkout(expectedDay: day)
        }







        todayModel.aheadLifeDone = { done in lifeModel.recordAheadDone(done) }
        todayModel.aheadLifeUndone = { done in lifeModel.takeBackAheadDone(done) }


        todayModel.studyTimerRunning = {
            guard let w = studyModel.workspace, let p = try? w.journal.projection() else { return false }
            return StudyCoachEdit.openSession(p) != nil
        }



        todayModel.studyTimers = {
            guard let w = studyModel.workspace, let p = try? w.journal.projection() else { return [] }
            return p.coordinator.sessions.values.map { s -> (session: UUID, startedAt: Date, running: Bool,
                                                             names: [String], topic: String?) in
                let id: UUID = s.sessionID.rawValue
                return (id, s.startedAt, s.status == .running, w.journal.timerNames(id), w.journal.timerTopic(id))
            }
        }
        let readings = StudyReadings()




        lifeModel.externalRecorded = { day in
            (readings.activity(studyModel.workspace, on: day)?.savedRecordCount ?? 0) > 0
        }
        lifeModel.externalPoints = { day in
            let minutes = readings.reading(studyModel.workspace, on: day).minutes ?? 0
            return minutes >= 180 ? 2 : minutes >= 60 ? 1 : 0
        }
        lifeModel.externalTimeUnavailable = { day in
            readings.reading(studyModel.workspace, on: day) == .unavailable
        }

        lifeModel.eventsChanged = { [weak todayModel] dates in todayModel?.eventsChanged(dates) }
        todayModel.localReservations = { day in
            guard let state = lifeModel.state else { return [] }


            return state.reservations(on: day).map {
                CalendarBusy.Entry(title: $0.event.title, start: $0.start, end: $0.end, openEnded: $0.openEnded)
            } + state.jobReservations(on: day).map { CalendarBusy.Entry(title: $0.title, start: $0.start, end: $0.end, openEnded: false) }
        }
        todayModel.confirmEventSource = { lifeModel.confirmed() }
        todayModel.eventQuestions = { day, showTitles in
            lifeModel.events(inPlanningDay: day).compactMap { row -> String? in
                guard let minute = row.minute, row.event.needsTiming else { return nil }
                let label = showTitles ? row.title : "Etkinlik"
                return "\(TodayText.clock(minute % 1440)) \(label). Bitiş ve gidiş süresi bilinmiyor. İkisini sor. Bu saatten sonraki boşluk geçici olarak kapalı, etkinliği tekrar ekleme."
            }
        }
        todayModel.coachFacts = { [weak todayModel] day in
            var facts = CoachDayFacts()
            let gate = StudyTimeToday(reading: readings.reading(studyModel.workspace, on: day),
                                      activity: readings.activity(studyModel.workspace, on: day))
            facts.studiedMinutes = gate.exactMinutes
            facts.runs = readings.runs(studyModel.workspace, on: day)
            facts.nightRuns = readings.nightRuns(studyModel.workspace, before: day)
            guard let life = lifeModel.state else { return facts }
            facts.workoutDone = life.workout(on: day) != nil


            facts.includeRecordedMeals(life.meals(on: day).map(\.title))
            facts.drumsMinutes = life.practice(.drums, on: day)?.minutes ?? 0
            let week = (0..<7).compactMap { try? day.startOfISOWeek.adding(days: $0) }
            facts.weekWorkouts = week.filter { life.workout(on: $0) != nil }.count
            let configured = life.weeklyWorkoutTarget
            facts.weekTarget = min(configured, todayModel?.gymAccess(day) ?? configured)
            let names = life.recipes.map(\.name)
            facts.smoothie = names.first { TaskShaping.matchKey($0).contains("smoothie") }
            facts.snack = names.first { TaskShaping.matchKey($0).contains("protein bar") }
            return facts
        }
        todayModel.studyRuns = { readings.runs(studyModel.workspace, on: $0) ?? [] }

        todayModel.studyTickRecords = { day in
            guard !studyModel.hasUnsavedSession, let runs = readings.runs(studyModel.workspace, on: day) else { return nil }
            return (runs, readings.reading(studyModel.workspace, on: day).minutes ?? 0)
        }
        todayModel.saveStudyTick = { records, day, title in
            studyModel.clockEdit { ws in
                try ws.saveUnassignedTimes(records.map { (record: $0.id, minutes: $0.minutes) }, day: day, note: title)
            }
        }
        if let theme = todayModel.state?.theme { ThemeStore.shared.show(theme) }
        coachUndo = CoachUndo(store: store, documents: [
            CoachCommand.coachDocument: (module: .coach, schema: CoachPilotState.schemaVersion, reload: { todayModel.load() }),
            CoachCommand.lifeDocument: (module: .life, schema: LifePilotState.schemaVersion, reload: { lifeModel.load() }),
            CoachCommand.memoryDocument: (module: .memoryAI, schema: MemoryPilotState.schemaVersion,
                                          reload: { profileModel.load() }),
            CoachCommand.studyDocument: (module: .study, schema: PilotStudyWorkspace.schemaVersion,
                                         reload: { studyModel.load() })
        ], holds: [

            CoachCommand.studyDocument: { studyModel.formOpen ? CoachCommandRunner.formOpenText : nil }
        ])
        _studyReadings = State(initialValue: readings)
        _study = State(initialValue: studyModel)
        _life = State(initialValue: lifeModel)

        HealthLink.shared.life = lifeModel
    }


    private func openScreen(_ name: String) -> Bool {
        switch name {
        case "bugun": showToday()
        case "tus": selectedTab = .study
        case "yasam": selectedTab = .life
        case "koc": selectedTab = .coach
        case "toplamlar": selectedTab = .totals
        case "bildirimler": selectedTab = .notifications
        case "veri": selectedTab = .data
        case "ayarlar": selectedTab = .coach; coach.showSettingsRequested = true
        default: return false
        }
        return true
    }

    static func studyTimeText(_ reading: StudyTimeReading) -> String {
        switch reading {
        case .noRecords: return "Kayıt yok"
        case .noTime: return "Süre kaydı yok"
        case .unavailable: return "Süre doğrulanamadı"
        case .measured: return reading.minutes.map { $0 == 0 ? "0 dk" : TodayText.duration($0) } ?? "Süre doğrulanamadı"
        }
    }



    static func studyTodayText(_ reading: StudyTimeReading, _ gate: StudyTimeToday) -> String {
        let duration: (Int) -> String = { (m: Int) -> String in m == 0 ? "0 dk" : TodayText.duration(m) }
        if gate.isLowerBound, let text = gate.text(duration) { return text }
        return studyTimeText(reading)
    }


    private var tomorrowNotice: String? {
        guard let day = today.day, let tomorrow = try? day.adding(days: 1) else { return nil }

        let events = life.events(on: tomorrow).filter { ($0.minute ?? 24 * 60) >= LocalDay.planningRolloverMinutes }
        guard !events.isEmpty else { return nil }
        let parts = events.map { e in e.minute.map { "\(e.title) \(TodayText.clock($0))" } ?? e.title }
        return "Yarın: " + parts.joined(separator: " · ")
    }


    static func shortDay(_ stored: String) -> String {
        let months: [String] = ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"]
        let p = stored.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return stored }
        return "\(p[2]) \(months[p[1] - 1])"
    }




    private static func weekDays(_ day: LocalDay) -> (this: [LocalDay], last: [LocalDay]) {
        let this = (0..<day.isoWeekday).compactMap { try? day.startOfISOWeek.adding(days: $0) }
        return (this, this.compactMap { try? $0.adding(days: -7) })
    }


    private func studyReading(_ day: LocalDay) -> StudyTimeReading {
        studyReadings.reading(study.workspace, on: day)
    }



    private func studyToday(_ day: LocalDay) -> StudyTimeToday {
        StudyTimeToday(reading: studyReading(day), activity: studyReadings.activity(study.workspace, on: day))
    }

    private func studyTotal(_ days: [LocalDay]) -> StudyTimeReading {
        StudyTimeReading.total(days.map { studyReading($0) })
    }

    private func workouts(_ days: [LocalDay]) -> Int {
        days.filter { life.state?.workout(on: $0) != nil }.count
    }


    private func workoutText(_ days: [LocalDay]) -> String {
        guard let first = days.first, let configured = life.state?.weeklyWorkoutTarget else { return "Kayıt yok" }
        let capacity = min(configured, today.gymAccess(first) ?? configured)
        let target = today.state?.workoutDayTarget(capacity, weekOf: first) ?? capacity
        return CoachPilotState.workoutWeekText(done: workouts(days), target: target)
    }




    private var goalsContext: GoalsContext {
        let stage = life.day.flatMap { studyReadings.stage(study.workspace, on: $0) }
        let books = life.day.flatMap { studyReadings.books(study.workspace, on: $0) }
        return GoalsContext(stage: stage, books: books, data: { from, through in periodData(from: from, through: through) })
    }




    private func bookPercent(asOf day: LocalDay) -> [UUID: Int]? {
        guard let workspace = study.workspace, let facts = try? StudyBookFacts.read(workspace, on: day) else { return nil }
        return StudyBookShelf.firstPassPercent(facts)
    }




    private func bookFillPercent(asOf day: LocalDay) -> [UUID: Int]? {
        guard let workspace = study.workspace, let facts = try? StudyBookFacts.read(workspace, on: day) else { return nil }
        let percents: [UUID: Int] = StudyFillProgress.fillPercent(facts)
        return percents
    }




    private func periodData(from: LocalDay, through: LocalDay) -> PeriodData {
        let count = max(0, through.days(since: from) + 1)
        let days = (0..<count).compactMap { try? from.adding(days: $0) }
        var tus: [LocalDay: Int]? = [:]
        for d in days {
            let reading = studyReading(d)
            if reading == .unavailable { tus = nil; break }
            if let minutes = reading.minutes { tus?[d] = minutes }
        }
        let books: [UUID: Int]? = bookPercent(asOf: through)
        let fills: [UUID: Int]? = bookFillPercent(asOf: through)
        guard let state = life.state else {
            return PeriodData(tusMinutes: tus, workoutDays: nil, drumsMinutes: nil, weighIns: nil, bookPercent: books,
                              bookFillPercent: fills)
        }
        var drums: [LocalDay: Int] = [:]
        for d in days { if let p = state.practice(.drums, on: d), p.minutes > 0 { drums[d] = p.minutes } }
        let weighIns = state.measurements(.weight).compactMap { m -> PeriodData.WeighIn? in
            let zone = TimeZone(identifier: m.timeZone) ?? life.timeZone
            guard let d = try? LocalDay(planningDayContaining: m.takenAt, in: zone), d >= from, d <= through else {
                return nil
            }
            return PeriodData.WeighIn(day: d, at: m.takenAt, kg: m.value, fatPercent: m.fatPercent, fatKg: m.fatKg)
        }
        return PeriodData(tusMinutes: tus, workoutDays: Set(days.filter { state.workout(on: $0) != nil }),
                          weeklyWorkoutTarget: state.weeklyWorkoutTarget, drumsMinutes: drums, weighIns: weighIns,
                          bookPercent: books, bookFillPercent: fills)
    }

    private func greenDays(_ days: [LocalDay]) -> Int {
        days.filter { life.color(on: $0) == .good }.count
    }



    private func studyTimedMinutes(_ day: LocalDay) -> Int? {
        studyReading(day).minutes
    }


    private func perDay(_ days: [LocalDay], _ value: (LocalDay) -> Int?) -> [Int?] { days.map(value) }

    private var weeklyReport: WeeklyReport? {
        guard let day = life.day, let state = life.state else { return nil }
        let (this, last) = Self.weekDays(day)


        let partWeek = this.count < 7
        let wholeLast = (0..<7).compactMap { try? day.startOfISOWeek.adding(days: $0 - 7) }
        func row(_ title: String, _ symbol: String, _ kind: WeeklyComparison.Kind,
                 _ value: (LocalDay) -> Int?, _ text: @escaping (Int) -> String) -> WeeklyReport.Row {
            let c = WeeklyComparison.make(this: perDay(this, value), last: perDay(last, value), kind: kind)
            let note: String?
            if kind == .events {
                note = "Yalnız kaydedilen günler; kaydı olmayan gün bilinmiyor"
            } else {
                note = c.value != nil && c.recordedDays < c.days ? "\(c.recordedDays)/\(c.days) gün kayıtlı" : nil
            }
            return WeeklyReport.Row(title: title, systemImage: symbol, value: c.value.map(text) ?? "Kayıt yok",
                                    previous: c.previous.map(text) ?? "kayıt yok", better: c.better, note: note,
                                    previousWhole: partWeek && kind != .average
                                        ? WeeklyComparison.make(this: perDay(wholeLast, value), last: [], kind: kind).value.map(text) : nil,
                                    partWeek: partWeek)
        }
        let duration: (Int) -> String = { $0 > 0 ? TodayText.duration($0) : "0" }


        let done: (Bool) -> Int? = { $0 ? 1 : nil }
        let currentTUS = studyTotal(this), previousTUS = studyTotal(last)
        let wholeTUS = partWeek ? Self.studyTimeText(studyTotal(wholeLast)) : nil
        let tusRow: WeeklyReport.Row
        if currentTUS == .unavailable || previousTUS == .unavailable {
            tusRow = WeeklyReport.Row(title: "TUS", systemImage: "books.vertical",
                value: Self.studyTimeText(currentTUS), previous: Self.studyTimeText(previousTUS),
                better: nil, note: "Doğrulanamayan süre karşılaştırmaya alınmadı",
                previousWhole: wholeTUS, partWeek: partWeek)
        } else {
            let comparison = WeeklyComparison.make(this: perDay(this, studyTimedMinutes),
                last: perDay(last, studyTimedMinutes), kind: .total)
            tusRow = WeeklyReport.Row(title: "TUS", systemImage: "books.vertical",
                value: comparison.value.map(duration) ?? Self.studyTimeText(currentTUS),
                previous: comparison.previous.map(duration) ?? Self.studyTimeText(previousTUS),
                better: comparison.better, note: comparison.value != nil && comparison.recordedDays < comparison.days
                    ? "\(comparison.recordedDays)/\(comparison.days) gün kayıtlı" : nil,
                previousWhole: wholeTUS, partWeek: partWeek)
        }
        var rows = [
            tusRow,
            WeeklyReport.Row(title: "Spor", systemImage: "figure.strengthtraining.traditional",
                             value: workoutText(this), previous: workoutText(last), better: nil,
                             note: state.weeklyWorkoutTarget <= 7 ? "İki haftada da aynı günlere kadar olan kayıtlar gösterilir. İzin günleri haftalık hedeften düşebilir." : "İki hafta için de güncel antrenman hedefi kullanılır.",
                             previousWhole: partWeek ? workoutText(wholeLast) : nil, partWeek: partWeek),
            row("Bateri", "music.note", .events, { d in
                done(state.practice(.drums, on: d).map { $0.done || $0.minutes > 0 } ?? false) }) { "\($0) gün" },
            row("Yeşil gün", "flame.fill", .count, { d in
                self.life.color(on: d).map { $0 == .good ? 1 : 0 } }) { "\($0) gün" }
        ]
        rows.append(row("Protein (ort.)", "fork.knife", .average, { d in
            (try? state.nutrition(on: d))?.protein.recorded.map { Int($0.rounded()) } }) { "\($0) g" })
        rows.append(row("Su (ort.)", "drop.fill", .average, { d in
            let ml = state.water(on: d); return ml > 0 ? ml : nil }) { LifePilotScreenModel.litres($0) })

        if let top = today.topPostponeReason(on: this) {
            let before = today.topPostponeReason(on: last)
            rows.append(WeeklyReport.Row(title: "Erteleme sebebi", systemImage: "moon.zzz",
                                         value: "\(top.reason.title) · \(top.count)",
                                         previous: before.map { "\($0.reason.title) · \($0.count)" }, better: nil, partWeek: partWeek))
        }

        var notes: [String] = []
        if let share = studyReadings.questionShare(study.workspace, days: Set(this)),
           let line = WeeklyNotes.studyBalance(totalMinutes: share.total, questionMinutes: share.questions) {
            notes.append(line)
        }
        if let line = state.sleepWarning(endingOn: day) { notes.append(line) }


        let elapsed = today.day.map { planningDay in this.filter { $0 < planningDay } } ?? []
        let goals = today.studyGoals(days: 8)
        let sample = elapsed.map { d in
            let activity = studyReadings.activity(study.workspace, on: d)
            return WeeklyCoachEvidence.Sample(planned: goals[d.description] ?? 0, actual: studyTimedMinutes(d),
                savedRecordCount: activity?.savedRecordCount, timedRecordCount: activity?.timedRecordCount)
        }
        if let evidence = WeeklyCoachEvidence.summarize(sample) {
            let delta = evidence.difference
            let differenceLine = delta == 0 ? "Fark yok" :
                "\(TodayText.duration(abs(delta))) \(delta < 0 ? "daha az" : "daha fazla") ölçülen çalışma"
            notes.append("TUS · \(evidence.covered)/\(evidence.possible) geçmiş gün tüm kayıtlarında ölçülmüş süre var: hedef \(TodayText.duration(evidence.planned)), ölçülen \(TodayText.duration(evidence.actual)). \(differenceLine).")
            if delta != 0 {
                notes.append("Önümüzdeki hafta hedefi ve iş bloklarını yeniden gözden geçirelim mi? Eksik süreyi zaman kaybı saymıyorum.")
            }
        } else {
            notes.append("TUS süre farkı için henüz yeterli karşılaştırılabilir geçmiş gün yok.")
        }
        if let planningDay = today.day, let coachState = today.state {
            let closedDays = Self.weekDays(planningDay).0.filter { $0 < planningDay }
            let timing = coachState.routineTimingEvidence(on: closedDays)


            let priorDays = closedDays.compactMap { try? $0.adding(days: -7) }
            let priorTiming = coachState.routineTimingEvidence(on: priorDays)
            for evidence in timing {
                let planned = Int(evidence.averagePlannedMinutes.rounded())
                let actual = Int(evidence.averageActualMinutes.rounded())
                notes.append("\(evidence.title) · \(evidence.sampleCount) doğrulanmış kayıt, \(evidence.distinctDayCount) gün: plan ort. \(planned) dk, gerçekleşen ort. \(actual) dk.")
                if let suggestion = evidence.suggestionMinutes {
                    notes.append("\(evidence.title) · Bu ölçülen günlerde toplam \(evidence.measuredDifferenceMinutes) dk, ort. \(suggestion) dk planı aştın. Bu farkın nedenini kayıtlar tek başına göstermiyor. Hangi aşamada planlanandan fazla süre geçti, birlikte inceleyelim; bu farkı kayıp zaman diye etiketlemiyorum.")
                    notes.append("Gelecek planlarda yaklaşık \(actual) dk ayırmayı değerlendirelim. Onaysız plan değişmez.")
                } else if evidence.learnedDurationMinutes == nil {
                    notes.append("Bu iş için 3 farklı ölçüm günü olmadan düzenli alışkanlık sonucu çıkarmıyorum.")
                }
                if let current = evidence.learnedDurationMinutes,
                   let previous = priorTiming.first(where: { $0.identity == evidence.identity })?.learnedDurationMinutes {
                    let delta = current - previous
                    if delta != 0 {
                        notes.append("\(evidence.title) · Geçen haftanın aynı tamamlanmış günlerindeki ölçüm ortalamasına göre \(abs(delta)) dk \(delta > 0 ? "daha uzun" : "daha kısa"); tek başına sebep veya verimlilik göstergesi değil.")
                    }
                }
            }
            if timing.isEmpty {
                notes.append("Spor, yemek ve ulaşım için süre farkı çıkarmaya yeterli doğrulanmış plan/gerçekleşen kayıt yok.")
            }
        } else {
            notes.append("Zamanlama karşılaştırması için plan verisi doğrulanamadı.")
        }
        var report = WeeklyReport(rows: rows, notes: notes)
        let lines = report.lines + notes
        report.review = {
            coach.preparedPrompt = CoachPreparedPrompt.weeklyReview(reportLines: lines)
            selectedTab = .coach
        }
        return report
    }





    private var allTime: AllTimeTotals? {
        guard let day = life.day else { return nil }
        var entries: [AllTimeTotals.Entry] = []
        var unreadable: [AllTimeTotals.Area] = []
        if study.loadProblem != nil {
            unreadable.append(AllTimeTotals.Area.tus)
        } else if let ws = study.workspace {
            if let seconds = studyReadings.savedSeconds(ws) {
                for item in seconds {
                    let limit: Double = Double(AllTimeTotals.maximumSecondsPerDay)
                    let whole: Int = item.value.isFinite && item.value <= limit ? Int(item.value) : Int.max
                    entries.append(AllTimeTotals.Entry(area: AllTimeTotals.Area.tus, day: item.key, seconds: whole))
                }
            } else {
                unreadable.append(AllTimeTotals.Area.tus)
            }
        }
        if life.loadProblem != nil {
            unreadable.append(AllTimeTotals.Area.drums)
            unreadable.append(AllTimeTotals.Area.english)
            unreadable.append(AllTimeTotals.Area.sport)
            unreadable.append(AllTimeTotals.Area.water)
        } else if let state = life.state {
            for p in state.practices {
                guard let d = Self.localDay(p.day) else { continue }
                let area: AllTimeTotals.Area = p.activity == LifePilotState.Activity.drums ? AllTimeTotals.Area.drums : AllTimeTotals.Area.english
                let doneCount: Int = p.done ? 1 : 0
                entries.append(AllTimeTotals.Entry(area: area, day: d, minutes: p.minutes, amount: doneCount))
            }
            for w in state.workouts {
                guard let d = Self.localDay(w.day) else { continue }
                entries.append(AllTimeTotals.Entry(area: AllTimeTotals.Area.sport, day: d, amount: 1))
            }
            for w in state.water {
                guard let d = Self.localDay(w.day) else { continue }
                entries.append(AllTimeTotals.Entry(area: AllTimeTotals.Area.water, day: d, amount: w.ml))
            }
        }
        return AllTimeTotals.make(entries, today: day, unreadable: unreadable)
    }


    static func localDay(_ stored: String) -> LocalDay? {
        let p: [Int] = stored.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return try? LocalDay(year: p[0], month: p[1], day: p[2])
    }





    private func neglected(on day: LocalDay) -> [NeglectedGoals.Finding] {
        let state = life.state
        func latest(_ stored: [String]) -> LocalDay? {
            stored.compactMap { Self.localDay($0) }.filter { $0 <= day }.max()
        }
        func practiced(_ a: LifePilotState.Activity) -> LocalDay? {
            latest((state?.practices ?? []).filter { $0.activity == a && ($0.done || $0.minutes > 0) }.map(\.day))
        }
        let areas: [NeglectedGoals.Area] = [
            NeglectedGoals.Area(name: "TUS", lastDone: lastStudyDay(before: day), afterDays: 2),
            NeglectedGoals.Area(name: "Spor", lastDone: latest((state?.workouts ?? []).map(\.day)), afterDays: 4),
            NeglectedGoals.Area(name: "Bateri", lastDone: practiced(.drums), afterDays: 5),
            NeglectedGoals.Area(name: "İngilizce", lastDone: practiced(.english), afterDays: 5)
        ]
        let coach = today.state
        return NeglectedGoals.find(areas, today: day) { coach?.isAway($0) ?? false }
    }



    private func lastStudyDay(before day: LocalDay) -> LocalDay? {
        studyReadings.lastRecordDay(study.workspace, upTo: day)
    }




    private var lastCoachInput: Date? {
        CoachOwnerInteraction.latest(in: coach.chats, outbox: coach.outbox, through: Date())
    }



    private func illnessPause(on day: LocalDay, now: Date) -> Bool {
        CoachOwnerInteraction.pausesStudy(on: day, now: now, zone: .current, chats: coach.chats, outbox: coach.outbox)
    }

    private func checkIns(day: LocalDay, now: Date) -> [DailyNudges.Nudge] {
        guard UIDevice.current.userInterfaceIdiom == .phone, DailyNotifier.followUpOn,
              let state = today.state, today.day == day, !state.isAway(day),
              !state.hasRefused(.study, on: day), state.planForm(on: day).showsTimes,
              let board = today.board(), study.syncHoldReason == nil, studyReading(day) != .unavailable,
              !coach.isRehearsal, !coach.readOnlySession, today.localConflict == nil else { return [] }
        let carried = Set(state.carriedStudy(on: day).map(\.id))
        let lessons = board.items.filter {
            today.isStudyTask($0.taskID) && !today.leftTheList($0.taskID) && !carried.contains($0.taskID.rawValue)
        }
        let progress = activeStudyTimer != nil || lastStudyDay(before: day) == day ||
            lessons.contains { $0.state == .done }
        var busy = today.calendarBusy.entries.map { $0.start..<$0.end }
        busy += state.fixedBlocks(on: day).filter { $0.start < $0.end }.map { $0.start..<$0.end }
        busy += board.items.filter { !today.isStudyTask($0.taskID) }.map { $0.range.start..<$0.range.end }
        return DailyNudges.followUps(on: day, now: now, timeZone: .current,
                                    firstStart: lessons.map { $0.range.start }.min(), hasProgress: progress,
                                    lastResponse: lastCoachInput, busy: busy)
    }

    private func syncDailyNotifications(askPermission: Bool) {



        OpenWorkNotifier.attach(today)
        Task { await OpenWorkNotifier.refresh() }
        guard let day = life.day else { return }



        guard DailyNotifier.hereOn else {
            if !askPermission && notificationMemo.signature == "off-here" { return }
            notificationMemo.signature = "off-here"
            Task { await DailyNotifier.replaceAll([], askPermission: false) }
            return
        }
        let (this, _) = Self.weekDays(day)
        let tusText = Self.studyTodayText(studyReading(day), studyToday(day))
        var todayParts: [String] = ["TUS " + tusText]
        todayParts.append(life.state?.workout(on: day) != nil ? "spor ✓" : "spor —")
        if (life.state?.practice(.drums, on: day)).map({ $0.done || $0.minutes > 0 }) == true { todayParts.append("bateri ✓") }
        let weekText = "TUS \(Self.studyTimeText(studyTotal(this))) · spor \(workoutText(this)) · \(greenDays(this)) yeşil gün"






        let sameDay = (try? LocalDay(containing: Date(), in: .current)) == day
        let details = DailyNotifier.detailsOn && sameDay




        let routine = today.state?.routine
        let now = Date()
        EveningPrep.source = {
            guard let next = DailyNudges.eveningPrepDay(now: now, timeZone: .current),
                  let note = HabitText.eveningPrep(routine, tomorrow: next) else { return nil }
            return note.title + ": " + note.body
        }
        let paused = illnessPause(on: day, now: now)
        let nudges = DailyNudges.plan(now: now, timeZone: .current, name: TodayScreenModel.ownerName,
                                      todaySummary: details ? todayParts.joined(separator: " · ") : nil,
                                      weekSummary: details ? weekText : nil,
                                      lastStudyDay: lastStudyDay(before: day),
                                      eveningFeedback: details ? life.feedbackFacts.map { facts in
                                          var f = facts
                                          if let cap = today.gymAccess(day) { f.weeklyTarget = min(f.weeklyTarget, cap) }
                                          f.sleepWarning = life.state?.sleepWarning(endingOn: day)

                                          f.health = HealthLink.shared.eveningHealth(now: now, timeZone: .current)
                                          return DayFeedback.evening(f)
                                      } : nil,
                                      eveningPrep: EveningPrep.line(),
                                      nightQuiz: DailyNotifier.nightQuizOn && lastStudyDay(before: day) == day,
                                      declinedStudy: { [coach = today.state] in
                                          ($0 == day && paused) || coach?.hasRefused(.study, on: $0) == true
                                      },
                                      isAway: { [coach = today.state] in coach?.isAway($0) ?? false })
        var requests = nudges.map { DailyNotifier.Request(id: $0.id, title: $0.title, body: $0.body, fire: $0.fire) }




        if DailyNotifier.nightQuizOn, lastStudyDay(before: day) == day {
            let quizID = DailyNudges.nightQuizPrefix + day.description

            let fixed = activeStudyTimer != nil ? nil : requests.first { $0.id == quizID }?.fire
            requests.removeAll { $0.id.hasPrefix(DailyNudges.nightQuizPrefix) }
            let studyTasks = today.day == day ? today.tasks.filter { $0.module == "study" } : []
            let over = DailyNudges.studyIsOver(hasPlan: today.day == day && today.acceptedPlan != nil, studyTasks: studyTasks.count,
                                               studyDone: studyTasks.filter { today.completedTaskIDs.contains($0.id) }.count,
                                               timerOpen: activeStudyTimer != nil, studiedToday: true)
            let key = "notify.nightQuiz.over." + day.description

            let since = DailyNudges.nightQuizOverSince(
                stored: (UserDefaults.standard.object(forKey: key) as? Double).map { Date(timeIntervalSince1970: $0) }, over: over, now: now)
            if let since { UserDefaults.standard.set(since.timeIntervalSince1970, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
            if let note = DailyNudges.nightQuizNote(day: day, fixed: fixed, overSince: since, now: now) {
                requests.append(DailyNotifier.Request(id: note.id, title: note.title, body: note.body, fire: note.fire))
            }
        }
        requests += reviewRequests(from: day)
        let followUps = paused ? [] : checkIns(day: day, now: now)
        let answered = lastCoachInput.map { input in
            (try? LocalDay(containing: input, in: .current)) == day &&
                Calendar.current.component(.hour, from: input) >= 14
        } ?? false
        let followUpDay = DailyNotifier.followUpOn && UIDevice.current.userInterfaceIdiom == .phone &&
            (!followUps.isEmpty || answered || activeStudyTimer != nil)
        if followUpDay || today.state?.hasRefused(.study, on: day) == true {
            requests.removeAll { $0.id == "study-gap-\(day)" }
        }
        if !followUps.isEmpty {
            requests += followUps.map { DailyNotifier.Request(id: $0.id, title: $0.title, body: $0.body, fire: $0.fire) }
        }
        if DailyNotifier.motivationOn {
            requests += DailyNudges.motivation(now: now, timeZone: .current, skip: { [state = today.state] date in
                (date == day && paused) || state?.isAway(date) == true || state?.hasRefused(.study, on: date) == true
            })
                .filter { !followUpDay || $0.id != "motivation-\(day)" }
                .map { DailyNotifier.Request(id: $0.id, title: $0.title, body: $0.body, fire: $0.fire) }
        }


        let signature = requests.map { "\($0.id)|\($0.title)|\($0.body)|\($0.fire.timeIntervalSince1970)" }.joined(separator: "\n")
        if !askPermission && signature == notificationMemo.signature { return }
        notificationMemo.signature = signature
        Task { await DailyNotifier.replaceAll(requests, askPermission: askPermission) }
    }





    private func reviewRequests(from day: LocalDay) -> [DailyNotifier.Request] {
        guard let workspace = study.workspace, let notebook = try? workspace.notebook(),
              let facts = try? StudyBookFacts.read(workspace, on: day) else { return [] }
        let catalog = workspace.journal.catalog
        let progress = StudyFillProgress.make(facts)
        func name(_ subject: PilotReviewSubject) -> String? {
            switch subject {
            case .topic(let id): return catalog.topics.first { $0.id == id }?.title
            case .source(let id): return catalog.sources.first { $0.id == id }?.title
            case .wrong: return nil
            case let .pages(id, first, last):
                return catalog.sources.first { $0.id == id }.map { TUSReview.pagesTitle($0.title, first, last) }
            }
        }
        var result: [DailyNotifier.Request] = []
        for offset in 0..<7 {
            guard let d = try? day.adding(days: offset), let queue = try? notebook.queue(on: d),
                  let start = try? d.start(in: .current) else { continue }
            let split = StudyDueReviews.split(queue, facts: facts, progress: progress)
            let late: [StudyReviewEntry] = offset == 0 ? split.overdue : []
            let ids = Set((late + split.today).map { $0.id.rawValue })
            let due = notebook.scheduled.filter { ids.contains($0.id) }
            guard !due.isEmpty else { continue }
            let names = due.compactMap { name($0.subject) }.prefix(3).joined(separator: ", ")
            let lateText = late.isEmpty ? "" : "\(late.count) geciken · "
            result.append(.init(id: "review-\(d)", title: "Bugün \(due.count) TUS tekrarı var 🔁",
                                body: lateText + (names.isEmpty ? "Tekrar listene bak." : names),
                                fire: start.addingTimeInterval(8 * 3600)))
        }
        return result
    }



    private var widgetSnapshot: WidgetSnapshot? {
        guard today.loadProblem == nil, study.loadProblem == nil, study.syncHoldReason == nil,
              let day = today.day, let state = today.state, study.workspace != nil else { return nil }
        let reading = studyReading(day)
        guard reading != .unavailable else { return nil }
        let minutes: Int?
        switch reading {
        case .noRecords: minutes = 0
        case .noTime: minutes = nil
        case .measured:
            if let activity = studyReadings.activity(study.workspace, on: day),
               activity.savedRecordCount == activity.timedRecordCount {
                minutes = reading.minutes
            } else { minutes = nil }
        case .unavailable: return nil
        }

        let goal = today.dailyStudyGoal.minutes ?? 0
        var upcoming: [WidgetSnapshot.Item]?
        var done: Int?
        var total: Int?
        if !state.record(for: day).accepted.isEmpty {
            guard let board = today.board(), let plan = today.acceptedPlan else { return nil }
            let rows = TodayView.rows(board)
            let counts = WidgetSnapshot.counts(placed: rows.map(\.id), done: rows.filter(\.isDone).map(\.id),
                                               overflow: plan.overflow.map(\.taskID))
            done = counts.done; total = counts.total
            let input = state.record(for: day).accepted.last?.input
            upcoming = board.items.filter { !today.mealIDs.contains($0.taskID.rawValue) && [TodayItemState.now, .inProgress, .upcoming].contains($0.state) }
                .sorted { $0.range.start < $1.range.start }
                .prefix(6).map { item in
                    let id = item.taskID.rawValue
                    let task = today.tasks.first { $0.id == id } ?? input?.tasks.first { $0.id == id }
                    return WidgetSnapshot.Item(kind: task?.module == "study" ? .study : .other,
                                               start: item.range.start, end: item.range.end)
                }
        }
        return WidgetSnapshot(day: day.description, tusMinutes: minutes,
                              tusGoal: goal > 0 ? goal : nil, upcoming: upcoming,
                              tasksDone: done, tasksTotal: total)
    }



    private var rings: [DayRing] {
        guard let day = life.day else { return [] }
        let gate = studyToday(day)
        let goal = today.dailyStudyGoal.minutes ?? 0
        let studied = Self.studyTodayText(studyReading(day), gate)

        let studyListed: Int = today.tasks.filter { $0.module == "study" }.reduce(0) { $0 + $1.minutes }
        let studyPlanned: Int = goal > 0 ? goal : studyListed


        let tusShare: Double? = studyPlanned > 0 ? gate.goalShare(goal: studyPlanned) : nil
        let tus = DayRing(slot: .tus, title: "TUS", value: studyPlanned > 0 ? "\(studied) / \(TodayText.duration(studyPlanned))" : studied,
                          share: tusShare, action: { selectedTab = .study })
        let fixed: [CoachPilotState.BlockRecord] = today.state.map { $0.weeklyFixed(on: day) + $0.record(for: day).fixed } ?? []


        let drumsTasks: Int = today.tasks.filter { CoachPilotState.isDrumsPractice($0.title) }.reduce(0) { $0 + $1.minutes }
        let drumsBlocks: Int = fixed.filter { CoachPilotState.isDrumsPractice($0.title) }.reduce(0) { $0 + $1.end - $1.start }
        let drumsPlanned: Int = drumsTasks + drumsBlocks


        let ticked = today.completedTaskIDs
        let marks: [String: String] = today.state?.record(for: day).fixedMarks ?? [:]
        func went(_ b: CoachPilotState.BlockRecord) -> Bool { marks[b.id.uuidString] == CoachPilotState.FixedMark.done.rawValue }
        let drumsTicked: Int = today.tasks.filter { CoachPilotState.isDrumsPractice($0.title) && ticked.contains($0.id) }.reduce(0) { $0 + $1.minutes }
        let drumsWent: Int = fixed.filter { CoachPilotState.isDrumsPractice($0.title) && went($0) }.reduce(0) { $0 + $1.end - $1.start }
        let drumsReal: Int = life.practice(.drums)?.minutes ?? 0
        let drumsMinutes: Int = max(drumsReal, drumsTicked + drumsWent)
        var drumsText = "Bugün yok"
        let drumsShare: Double? = DayShare.share(done: drumsMinutes, planned: drumsPlanned)
        if drumsPlanned > 0 {

            drumsText = drumsMinutes > drumsReal ? "Tikli" : "\(drumsReal) / \(drumsPlanned) dk"
        } else if drumsMinutes > 0 {
            drumsText = TodayText.duration(drumsMinutes)
        }
        let drums = DayRing(slot: .drums, title: "Bateri", value: drumsText, share: drumsShare, action: { openLife(.drums) })
        let trained = life.state?.workout(on: day) != nil
            || today.tasks.contains { CoachPilotState.isTraining($0.title) && ticked.contains($0.id) }
            || fixed.contains { CoachPilotState.isTraining($0.title) && went($0) }
        let planned = today.tasks.contains { CoachPilotState.isTraining($0.title) } || fixed.contains { CoachPilotState.isTraining($0.title) }
        let sportText: String = trained ? "Yapıldı" : planned ? "Bugün planda" : "Bugün yok"
        let sportShare: Double? = trained ? 1 : planned ? 0 : nil
        let sport = DayRing(slot: .sport, title: "Antrenman", value: sportText, share: sportShare, action: { openLife(.workout) })
        return [tus, drums, sport]
    }



    private func dayShare(_ rings: [DayRing]) -> Double? {
        let rest = today.tasks.filter { $0.module != "study" && !CoachPilotState.isDrumsPractice($0.title) && !CoachPilotState.isTraining($0.title) }
        let done = today.completedTaskIDs
        let doneRest: Int = rest.filter { done.contains($0.id) }.count
        return DayShare.day(rings.map(\.share) + [DayShare.share(done: doneRest, planned: rest.count)])
    }

    private func openLife(_ page: LifePage) {
        openLife([page])
    }

    private func openLife(_ pages: [LifePage]) {
        guard selectedTab != .life else { life.path = pages; return }

        life.path = []
        life.pageRequests.ask(pages)
        selectedTab = .life
    }


    private func schoolAcademicLine(_ day: LocalDay) -> String? {
        guard let state = today.state, state.schoolStudyMinutes(on: day) > 0 else { return nil }
        let tus = studyReading(day) == .noRecords ? 0 : studyToday(day).exactMinutes
        let totals = state.academicStudyTotals(on: day, recordedTUSMinutes: tus)
        let prefix = deviceSync.enabled && (!deviceSync.waiting.isEmpty || !deviceSync.quarantined.isEmpty) ? "Bu cihazda kayıtlı: " : ""
        let school = prefix + "Okul çalışması: " + TodayText.duration(totals.schoolMinutes)
        if let combined = totals.combinedRecordedMinutes {
            return school + " · TUS + okul kaydedilen toplam: " + TodayText.duration(combined)
        }
        return school + " · TUS + okul toplamı henüz doğrulanamadı"
    }

    private func schoolStudyLines(_ day: LocalDay) -> [String] {
        guard let summary = schoolAcademicLine(day), let state = today.state else { return [] }
        let rows = (state.schoolStudy?.entries ?? []).filter { $0.day == day.description }
        return [summary] + rows.map { "   \($0.title) · \(TodayText.duration($0.minutes))" }
    }

    private var schoolCoachLines: [String] {
        guard let day = today.day, let state = today.state else { return ["Okul çalışması kaydı okunamadı."] }
        var lines = [schoolAcademicLine(day) ?? "Bugün kayıtlı okul çalışması yok (çalışmadığı anlamına gelmez)."]
        let first = (try? day.adding(days: -13)) ?? day
        let rows = (state.schoolStudy?.entries ?? []).filter { $0.day >= first.description && $0.day <= day.description }
            .sorted { a, b in a.day == b.day ? a.id.uuidString < b.id.uuidString : a.day > b.day }
        lines += rows.prefix(30).map { "Okul kaydı \($0.day): \($0.title) · \(TodayText.duration($0.minutes))" }
        if rows.count > 30 { lines.append("Önceki 14 günde \(rows.count - 30) okul kaydı daha var; ayrıntısı gönderilmedi.") }
        return lines
    }



    private var coachHighlightLines: [String] {
        guard let day = life.day else { return [] }
        let gate = studyToday(day)
        let goal = today.dailyStudyGoal.minutes ?? 0
        let studied = Self.studyTodayText(studyReading(day), gate)
        var lines: [String] = ["TUS bugün: " + (goal > 0 ? "\(studied) / \(TodayText.duration(goal))" : studied)]
        let pending = deviceSync.enabled && (!deviceSync.waiting.isEmpty || !deviceSync.quarantined.isEmpty)
        let measured = studyReading(day) == .noRecords ? nil : gate.exactMinutes
        if let line = CoachBriefing.progressLine(measured: measured, goal: today.day == day ? goal : nil, pendingSync: pending) {
            lines.append(line)
        }
        if let state = life.state {
            lines.append(state.workout(on: day) != nil ? "Bugünkü antrenman kaydedildi." : "Bugün antrenman kaydı yok.")
        }


        if today.day == day, let coachState = today.state, let habits = HabitText.coachLines(coachState, weekOf: day) {
            lines.append(habits)
        }
        if let a = studyReadings.activity(study.workspace, on: day) {
            if a.unsavedFinishedCount > 0 { lines.append("TUS oturumu: kaydedilmeyi bekliyor") }
            else if a.confirmationNeededCount > 0 { lines.append("TUS oturumu: süre onayı bekliyor") }
            else if a.openTimerCount > 0 { lines.append("TUS oturumu: açık") }
            if a.reviewsDueToday > 0 || a.overdueReviews > 0 {
                lines.append("TUS tekrarı: \(a.reviewsDueToday) bugün, \(a.overdueReviews) geciken"
                             + (a.heldReviews > 0 ? ", \(a.heldReviews) doldurma bitince" : ""))
            }
        }
        lines.append("TUS bu hafta: " + Self.studyTimeText(studyTotal(Self.weekDays(day).this)))
        if let left = TUSExam.daysLeft(from: day), left > 0 { lines.append("TUS'a kalan: " + (TUSExam.isExact ? "" : "~") + "\(left) gün") }
        lines.append("Su bugün: " + LifePilotScreenModel.litres(life.waterToday))
        let drums = life.practice(.drums)
        lines.append("Bateri bugün: " + (drums.map { $0.minutes > 0 ? TodayText.duration($0.minutes) : ($0.done ? "yapıldı" : "—") } ?? "henüz yok"))
        let gaps = neglected(on: day)
        if !gaps.isEmpty { lines.append("Bir süredir yok: " + NeglectedGoals.line(gaps)) }
        if life.state != nil { lines.append("Spor bu hafta: " + workoutText(Self.weekDays(day).this)) }
        if life.goodStreak > 1 { lines.append("Yeşil gün serisi: \(life.goodStreak) gün") }
        if let next = life.upcomingEvents.first { lines.append("Yaklaşan · \(Self.shortDay(next.day)): \(next.title)") }
        lines += waitingJobLines(day)
        lines += dayFactLines(day)
        return lines
    }







    private func keptRanges(on day: LocalDay) -> [Range<Int>]? {
        guard let state = today.state, let lifeState = life.state else { return nil }
        guard let his = hisCalendar(on: day) else { return nil }
        guard var kept = try? state.keptRanges(on: day) else { return nil }
        kept += his.map { $0.start..<$0.end }
        kept += lifeState.reservations(on: day).map { $0.start..<$0.end }
        if day == today.day { kept += (today.board()?.items ?? []).filter { $0.state != .done }.map { $0.range.start..<$0.range.end } }
        return kept
    }










    private func hisCalendar(on day: LocalDay) -> [CalendarBusy.Entry]? {
        #if canImport(EventKit)
        guard calendarLink.reading else { return [] }
        guard let events = calendarLink.freshEvents(on: day) else { return nil }
        return CalendarBusy.allTimed(events: events, day: day, timeZone: today.timeZone)
        #else
        return []
        #endif
    }





    private func scheduleOutside(on day: LocalDay) -> [ScheduleImport.Kept]? {
        guard let state = today.state else { return nil }
        guard let his = hisCalendar(on: day) else { return nil }


        var kept = his.compactMap { ScheduleImport.Kept(title: $0.title.isEmpty ? "Apple Takvim" : $0.title, start: $0.start, end: $0.end) }
        kept += state.fixedBlocks(on: day).compactMap { ScheduleImport.Kept(title: $0.title, start: $0.start, end: $0.end) }
        return kept
    }


    private var readsHisCalendar: Bool {
        #if canImport(EventKit)
        return calendarLink.reading
        #else
        return false
        #endif
    }




    private func waitingJobLines(_ day: LocalDay) -> [String] {
        guard let state = life.state else { return [] }
        let jobs = state.waitingJobs
        var lines = jobs.prefix(12).compactMap {
            state.waitingLine($0, today: day, nowMinute: today.nowMinute, kept: { keptRanges(on: $0) })
        }
        if jobs.count > 12 { lines.append("Bekleyen \(jobs.count - 12) iş daha var (Yaşam → Hatırlatıcılar'da hepsi durur).") }
        if !lines.isEmpty, !readsHisCalendar {
            lines.append("Bekleyen işlerde boş yer yalnız Ayumi'deki kayıtlara göre söylendi: Apple Takvim bağlı değil, oradaki işleri bilinmiyor.")
        }
        return lines
    }



    private func dayFactLines(_ day: LocalDay) -> [String] {
        guard let record = today.state?.record(for: day) else { return [] }
        var lines: [String] = []
        if let woke = record.woke { lines.append("Bugün kalkış (kendi söyledi): " + TodayText.clock(woke)) }
        if let out = record.outing {
            let back = out.latest == out.earliest ? TodayText.clock(out.latest) : TodayText.clock(out.earliest) + "–" + TodayText.clock(out.latest) + " arası, kesin değil"
            lines.append("Bugün dışarıda (\(out.kind.title)): " + TodayText.clock(out.start) + " çıkış, dönüş " + back)
        }
        if let form = record.form { lines.append("Plan biçimi: " + form) }
        if let refused = record.refused, !refused.isEmpty { lines.append("Bugün kesin istemediği: " + refused.joined(separator: ", ") + " (üsteleme)") }
        return lines
    }



    private func refreshAll() async {
        today.refreshClock(); life.refreshClock()
        refreshCalendar()
        await syncDevices()
        await syncClaude(force: true)
        await HealthLink.shared.refresh()
    }


    static func owner(of kind: CoachSuggestion.Kind) -> OwnerModule {
        switch kind {
        case .tus: return .study
        case .sport, .drums, .reading: return .life
        case .rest, .other: return .coach
        }
    }



    private func coachChart(_ request: CoachVisual.Request) -> CoachVisual.Chart? {


        guard let day = today.day ?? life.day,
              !deviceSync.enabled || (deviceSync.waiting.isEmpty && deviceSync.quarantined.isEmpty) else { return nil }
        let back = request.record == .studyDaily ? request.count : request.count * 7
        var reading: [LocalDay: Int] = [:]
        if request.record != .sportWeekly {
            for offset in 0..<back {
                guard let d = try? day.adding(days: -offset), studyReading(d) != .noRecords,
                      let minutes = studyToday(d).exactMinutes else { continue }
                reading[d] = minutes
            }
        }

        let studied = reading
        let goals: [String: Int] = today.studyGoals(days: back + 1)
        let done: Set<LocalDay> = Set((life.state?.workouts ?? []).compactMap { Self.localDay($0.day) })
        let records = CoachVisual.Records(studied: { studied[$0] }, goal: { goals[$0.description] }, workout: { done.contains($0) },
                                          firstWorkout: done.min())
        return CoachVisual.chart(request, today: day, records: records)
    }




    private var coachDayBook: CoachLook.Source? {



        guard let state = today.state, let day = today.day,
              !deviceSync.enabled || (deviceSync.waiting.isEmpty && deviceSync.quarantined.isEmpty) else { return nil }
        var book = CoachDayBook(state: state, today: day)
        book.daysUnreadable = today.localConflict != nil || !today.matchesDisk()





        if study.loadProblem != nil {
            book.books = .unreadable
        } else if let workspace = study.workspace {
            if study.matchesDisk(), let facts = try? StudyBookFacts.read(workspace, on: day), let notes = try? workspace.notebook().wrongNotes {
                func entries(_ rows: [StudyBookLook]) -> [CoachLook.Entry] { rows.map { CoachLook.Entry(title: $0.title, lines: $0.lines) } }
                book.books = .read(entries(facts.lookBooks()))
                book.reviews = entries(facts.lookReviews())
                book.wrongs = entries(facts.lookWrongs(notes))
                book.studyDays = facts.lookDays()
            } else {
                book.books = .unreadable
            }
        }
        if life.state != nil, life.loadProblem == nil, life.matchesDisk() {
            book.life = life.state
        } else {
            book.lifeUnreadable = life.state != nil || life.loadProblem != nil
        }
        return book
    }


    private var coachContext: CoachContext { coachContext(codes: false) }


    private func coachContext(codes: Bool, now: Date = Date()) -> CoachContext {
        var plan: [String] = []
        if let board = today.board() {
            let meals = today.mealIDs
            plan = board.items.map { item in
                "\(meals.contains(item.taskID.rawValue) ? "saatsiz (acıkınca)" : TodayText.clock(item.range.start)) \(today.title(item.taskID)) (\(TodayText.duration(item.range.end - item.range.start)))"
            }
            plan += board.done.map { "Bitti: \(today.title($0.taskID))" }
        }


        plan += today.taskListLines(codes: codes)

        plan += today.fixedLines



        plan += today.calendarLines(showTitles: calendarTitlesToCoach)


        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "tr_TR")
        formatter.dateFormat = "d MMMM yyyy EEEE"
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "tr_TR")
        clock.dateFormat = "HH:mm"
        let planDay = (try? LocalDay(planningDayContaining: now, in: .current)).flatMap { try? $0.start(in: .current) } ?? now
        var date = "Plan günü \(formatter.string(from: planDay)), saat \(clock.string(from: now))"
        if Calendar.current.startOfDay(for: now) != planDay {
            date += " (gece yarısını geçti; gün 05:00'e kadar bu plan gününe sayılır)"
        }






        var highlights: [String] = coachHighlightLines


        if !codes { highlights += schoolCoachLines }
        highlights += life.nutritionGoalLines
        highlights += life.sleepLines
        highlights += today.notesLines
        if var facts = life.feedbackFacts {
            if let day = today.day, let cap = today.gymAccess(day) { facts.weeklyTarget = min(facts.weeklyTarget, cap) }
            highlights.append(DayFeedback.sport(facts, todayStillOpen: true))
        }
        highlights += coachGoalLines
        highlights += coachHealthLines
        let report = weeklyReport
        let rows = report?.rows ?? []
        var weekLines: [String] = rows.map { row in
            if let beside = row.besideLine { return "\(row.title): \(row.value) (\(beside))" }
            return "\(row.title): \(row.value)"
        }
        if !deviceSync.enabled || (deviceSync.waiting.isEmpty && deviceSync.quarantined.isEmpty) {


            if let planningDay = today.day, let state = today.state {
                let days = Self.weekDays(planningDay).this.filter { $0 < planningDay }
                let goals = today.studyGoals(days: 15)
                func row(_ d: LocalDay) -> WeeklyReview.Day {
                    WeeklyReview.Day(day: d, closed: true, away: state.isAway(d),
                                     studied: studyReading(d) == .noRecords ? nil : studyToday(d).exactMinutes,
                                     goal: goals[d.description])
                }
                let pairs = days.compactMap { d -> (WeeklyReview.Day, WeeklyReview.Day)? in
                    guard let before = try? d.adding(days: -7) else { return nil }
                    return (row(d), row(before))
                }
                weekLines += WeeklyReview.coachComparison(pairs)
                if let trend = weekTrend { weekLines.append(WeekTrend.coachLine(trend)) }
            }
        }


        let ahead: [String] = today.aheadCoachLines
        return CoachContext(
            dateLine: date,
            planLines: plan,
            highlightLines: highlights,
            weekLines: weekLines,
            profileLines: codes ? [] : profile.coachLines,
            recipeLines: life.recipeLines,
            studyLines: coachStudyLines,
            tusLines: coachTUSLines,
            aheadLines: ahead)
    }


    private var goalBooks: () -> [(id: UUID, title: String, fills: Bool)]? {
        { goalsContext.books?.map { (id: $0.id, title: $0.title, fills: $0.fills) } }
    }


    private var coachLineRunner: CoachLineRunner {
        let runner = CoachCommandRunner(today: today, life: life, coach: coach, profile: profile, link: link,
                                        open: openScreen, sync: deviceSync,
                                        backup: { CoachStrongBackup.make(store) },
                                        restorePrevious: restorePreviousCopy, study: study, goalBooks: goalBooks, keptOn: { keptRanges(on: $0) },
                                        periodResults: {
                                            guard let period = today.goalBook.period, let day = today.day else { return nil }
                                            return GoalsFormat.results(period, today: day, context: goalsContext)
                                        })
        return CoachLineRunner(run: { command, card, item in await runner.runLine(command, card: card, item: item) },
                               stamp: { runner.stamp($0) }, stale: { runner.staleTarget($0, expected: $1) })
    }



    private var recoveryPlan: RecoveryPlan? {
        guard let day = today.day, let state = today.state, state.recovery(on: day) == nil else { return nil }
        return madeRecovery(day, state, asked: false)
    }


    private func madeRecovery(_ day: LocalDay, _ state: CoachPilotState, asked: Bool) -> RecoveryPlan? {
        guard let workspace = study.workspace else { return nil }
        let hour = today.nowMinute / 30
        return recoveryCache.read(workspace, state, day, hour, asked) { makeRecoveryPlan(workspace, day, state, asked: asked) }
    }

    private func makeRecoveryPlan(_ workspace: PilotStudyWorkspace, _ day: LocalDay, _ state: CoachPilotState, asked: Bool) -> RecoveryPlan? {
        guard !state.isAway(day), let seconds = studyReadings.savedSeconds(workspace),
              let last = (try? StudyBacklog.lastRealDay(workspace, upTo: day)) ?? studyReadings.lastRecordDay(workspace, upTo: day) else { return nil }
        var missed = last >= day ? 0 : max(state.daysNotAway(since: last, through: day) - 1, 0)
        guard let late = try? StudyBacklog.items(workspace, on: day) else { return nil }

        if missed < RecoveryPlan.threshold, !late.isEmpty, let before = (try? StudyBacklog.dayBeforeGap(workspace, on: day, gap: RecoveryPlan.threshold)) ?? nil,
           !(state.memory?.recoveries ?? []).contains(where: { $0.day > before.description }),
           let back = (try? StudyBacklog.lastRealDay(workspace, upTo: day)) ?? nil {
            let gap = max(state.daysNotAway(since: before, through: back) - 1, 0)
            if gap >= RecoveryPlan.threshold { missed = gap }
        }
        guard asked || missed >= RecoveryPlan.threshold,
              let due = try? StudyBacklog.due(workspace, after: day), let facts = try? StudyBookFacts.read(workspace, on: day) else { return nil }
        let usual = StudyBacklog.usualMinutes(seconds, upTo: last)
        let normal = min(max(usual ?? 240, 60), 600)
        let book = StudyBookShelf.make(facts).main.flatMap { b in facts.catalog.sources.first { $0.id == b.id.rawValue }?.title }
        let now = today.nowMinute
        let days: [RecoveryPlan.Day] = (0..<21).compactMap { n in
            guard let d = try? day.adding(days: n) else { return nil }
            let r = state.record(for: d)

            let fixed = state.fixedBlocks(on: d).reduce(0) { $0 + max($1.end - $1.start, 0) }
            let done = Set(r.completed.map(\.taskID))
            let planned = r.tasks.filter { $0.module == "study" && !done.contains($0.id) }.reduce(0) { $0 + $1.minutes }
            var room = fixed >= 300 ? min(normal, 240) : normal
            if n == 0 { room = min(room, RecoveryPlan.roomToday(nowMinute: now)) }
            return .init(day: d, room: room, due: due[d] ?? 0, planned: planned, away: state.isAway(d))
        }
        let jobs = state.unfinished(before: day).map(\.task).filter { $0.module != "study" }.map { RecoveryPlan.Job(id: $0.id, title: $0.title, minutes: $0.minutes) }
        var input = RecoveryPlan.Input(missed: missed, reviews: late.map { .init(id: $0.id, title: $0.title, minutes: $0.minutes) },
                                       cards: workspace.cardDaySummary(on: day)?.dayMinutes ?? 0, book: book, normal: normal, isGuess: usual == nil,
                                       jobs: jobs, days: days)
        input.gentle = state.wantsGentleRecovery
        return RecoveryPlan.make(input)
    }





    private var learningDays: [CoachLearning.Day]? {
        guard let day = today.day, let state = today.state, study.workspace != nil else { return nil }
        let days: [LocalDay] = (1...CoachLearning.window).compactMap { try? day.adding(days: -$0) }
        guard let runs = studyReadings.stretches(study.workspace, on: days) else { return nil }
        let goals = today.studyGoals(days: CoachLearning.window + 1)
        return days.map { d in
            let gate = studyToday(d)

            let known: Int? = studyReadings.activity(study.workspace, on: d)?.savedRecordCount ?? 0 > 0 ? gate.exactMinutes : nil
            return state.learningDay(d, studied: known, runs: runs[d] ?? [], goal: goals[d.description])
        }
    }





    private var togetherLines: [String] {
        guard let day = today.day, let coach = today.state, coach.learnsFromRecords, let state = life.state,
              !deviceSync.enabled || (deviceSync.waiting.isEmpty && deviceSync.quarantined.isEmpty),
              let last = try? day.adding(days: -1) else { return [] }
        var days: [LocalDay: PlanCorrelation.Day] = [:]
        for back in 0...PlanCorrelation.coachWindow {


            guard let d = try? last.adding(days: -back), !coach.isAway(d) else { continue }
            let night = state.sleep(on: d)
            days[d] = coach.correlationDay(d, sleepMinutes: night?.minutes, bedMinute: night?.bed, workoutRecorded: state.workout(on: d) != nil,
                                           drumsMinutes: state.practice(.drums, on: d)?.minutes, mealMinute: state.ownerMealMinute(on: d))
        }

        return PlanCorrelation.coachLines(through: last, days: days, timedMeals: days.keys.reduce(0) { $0 + state.timedMealCount(through: $1, days: 1) })
            + state.mealTimeLines(on: day)
    }


    private var newLessonCount: Int {
        guard let state = today.state, let now = learnedNow else { return 0 }
        return state.learned(now).filter { $0.state != .accepted }.count
    }



    private var weekTrend: WeekTrend.Finding? {
        guard let day = today.day, let state = today.state, study.workspace != nil,
              !deviceSync.enabled || (deviceSync.waiting.isEmpty && deviceSync.quarantined.isEmpty) else { return nil }
        let goals = today.studyGoals(days: WeekTrend.span * 7 + 8)
        let weeks = WeekTrend.closedWeeks(before: day,
            studied: { studyReading($0) == .noRecords ? nil : studyToday($0).exactMinutes },
            goal: { goals[$0.description] }, away: { state.isAway($0) })
        return WeekTrend.read(weeks)
    }

    private var learnedNow: CoachLearning.Result? {
        guard let day = today.day, let state = today.state else { return nil }
        guard state.learnsFromRecords else { return CoachLearning.Result() }

        guard !deviceSync.enabled || (deviceSync.waiting.isEmpty && deviceSync.quarantined.isEmpty), let days = learningDays else { return nil }
        return CoachLearning.read(days, recoveries: state.finishedRecoveries(before: day) { studyReading($0).minutes })
    }


    private func recoveryCard(asked: Bool) -> RecoveryCard? {
        guard let day = today.day, let state = today.state else { return nil }
        let running = state.recovery(on: day)
        let fell = running.map { state.recoveryFell($0, on: day) { studyReading($0).minutes } } ?? false
        let plan = running == nil ? madeRecovery(day, state, asked: asked) : nil
        guard running != nil || plan != nil || asked else { return nil }
        return RecoveryCard(plan: plan, running: running, state: state, fell: fell, asked: asked, today: day,
                            apply: { today.applyRecovery($0) }, undo: { today.undoRecovery($0, fell: fell) })
    }





    private var coachTUSLines: [String] {
        guard let workspace = study.workspace, let day = try? LocalDay(planningDayContaining: Date(), in: .current) else {
            return []
        }


        let dayMinutes: Int? = TUSGoal.today(planned: today.plannedStudyMinutes)





        let gate = studyToday(day)
        let studied: Int? = gate.exactMinutes
        let cardMinutes = workspace.cardDaySummary(on: day)?.dayMinutes
        var plan: StudyDayPlan?
        if let studied, let cardMinutes,
           let capacity = StudyDayPlan.todayCapacity(dayMinutes: dayMinutes, studied: studied, cardMinutes: cardMinutes),
           let facts = try? StudyBookFacts.read(workspace, on: day) {
            let settings = StudyDayPlan.Settings(
                reviewMinutes: TUSAgenda.setting(TUSAgenda.reviewMinutesKey, 20, TUSAgenda.reviewChoices),
                blockPages: TUSAgenda.setting(TUSAgenda.blockPagesKey, 20, TUSAgenda.pageChoices),
                blockMinutes: TUSAgenda.setting(TUSAgenda.blockMinutesKey, 60, TUSAgenda.blockMinuteChoices),
                useMeasuredPace: UserDefaults.standard.bool(forKey: "tus.dayPlan.useMeasuredPace"))
            plan = StudyDayPlan.make(facts, shelf: StudyBookShelf.make(facts), capacity: capacity, settings: settings)
        }


        var lines = StudyCoachLines.lines(workspace, on: day, plan: plan, studied: gate,
                                          goalMinutes: today.dailyStudyGoal.minutes ?? 0)


        if let kind = today.studyDay {
            lines.append("Gün türü: " + kind.title + " (" + kind.referenceText + "; hedef değil)")
        }
        if dayMinutes == nil, let proposal = today.morningStudyProposal {

            lines.append("Bugünün TUS planı: bugün için süre henüz onaylanmadı; önceden \(TodayText.duration(proposal)) girdi (öneri, hedef değil). Sıfırdan sorma; bu süreyle devam edip etmeyeceğini sor.")
        } else if dayMinutes == nil {
            lines.append("Bugünün TUS planı: bugün için süre belirlenmedi; süreli plan çıkarılmadı. Onayı olmadan süre koyma; günün koşullarına göre bir süre önerip onayını sor ya da sabah planında süre seçmesini söyle.")
        } else if gate.isLowerBound {
            lines.append("Bugünün TUS planı: bugünkü kayıtların bazısının süresi yok; kalan süre bilinmediği için plan çıkarılmadı, kesin bir kalan süre önerme.")
        } else if studied == nil || cardMinutes == nil {
            lines.append("Bugünün TUS planı: bugünkü süre ya da kart özeti doğrulanamadı; plan çıkarılmadı.")
        }
        if let plan = recoveryPlan { lines.append(plan.coachLine) }
        return lines
    }




    private func datedStanding(_ goal: CoachPilotState.LongTermGoal, due: LocalDay, on day: LocalDay) -> CoachPilotState.DatedGoalStanding {
        var progress: StudyGoalProgress?
        if goal.reviews == true, let workspace = study.workspace, let facts = try? StudyBookFacts.read(workspace, on: day) {

            progress = StudyGoalProgress.review(facts: facts, book: goal.bookID)
        } else if let book = goal.bookID, let workspace = study.workspace, let facts = try? StudyBookFacts.read(workspace, on: day) {
            progress = goal.fills == true ? StudyGoalProgress.fill(facts: facts, book: book)
                : StudyGoalProgress.make(facts: facts, shelf: StudyBookShelf.make(facts), book: book)
        }
        return .make(left: progress?.pagesLeft, pace: progress?.pagesPerDay, samples: progress?.paceDays ?? 0, today: day, due: due)
    }



    private func datedMinutesLeft(_ goal: CoachPilotState.LongTermGoal, on day: LocalDay) -> Double? {
        guard goal.fills != true, let workspace = study.workspace, let facts = try? StudyBookFacts.read(workspace, on: day) else { return nil }
        if goal.reviews == true { return StudyGoalProgress.review(facts: facts, book: goal.bookID).minutesLeft }
        guard let book = goal.bookID else { return nil }
        return StudyGoalProgress.make(facts: facts, shelf: StudyBookShelf.make(facts), book: book).minutesLeft
    }





    private func immovable(on day: LocalDay) -> [Range<Int>]? {
        guard let state = today.state, let lifeState = life.state, let his = hisCalendar(on: day) else { return nil }

        return his.map { $0.start..<$0.end } + state.fixedBlocks(on: day).filter { $0.start < $0.end }.map { $0.start..<$0.end }
            + lifeState.heldRanges(on: day) + state.lockedOtherWork(on: day)
    }

    private func datedRoom(due: LocalDay, on day: LocalDay) -> CoachPilotState.GoalRoom? {
        var read: [LocalDay: [Range<Int>]?] = [:]
        return .make(today: day, nowMinute: life.nowMinute, due: due) { d in
            if let seen = read[d] { return seen }
            let kept = immovable(on: d); read[d] = kept; return kept
        }
    }




    private func lateGoal(_ day: LocalDay) -> CoachCheckIn.LateGoal? {
        var behind: [CoachCheckIn.LateGoal] = []
        for g in today.goalBook.longTerm {
            guard let due = g.dueDay else { continue }
            let standing = datedStanding(g, due: due, on: day)
            let room = datedRoom(due: due, on: day), minutes = datedMinutesLeft(g, on: day)
            if standing.isLate(room: room, minutesNeeded: minutes),
               let line = standing.line(unit: g.fills == true ? "bölüm" : "s.", room: room, minutesNeeded: minutes) {
                behind.append(.init(goal: g.id, due: due, title: g.title, wish: g.wish == true, standing: line))
            }
        }
        return CoachCheckIn.LateGoal.first(behind)
    }




    private var coachGoalLines: [String] {
        var lines: [String] = []
        let book = today.goalBook
        let day = today.day
        for g in book.longTerm {


            if let due = g.dueDay, let day {
                guard let line = datedStanding(g, due: due, on: day).line(unit: g.fills == true ? "bölüm" : "s.", room: datedRoom(due: due, on: day),
                                                                         minutesNeeded: datedMinutesLeft(g, on: day)) else { continue }
                lines.append("Günü belli hedef" + (g.wish == true ? " (söz değil, dilek)" : "")
                             + (g.reviews == true ? (g.bookID == nil ? " (bütün TUS kitaplarının tekrar edilen sayfalarıyla ölçülür)" : " (kitabın tekrar edilen sayfalarıyla ölçülür)") : "")
                             + ": " + GoalText.longTerm(g)
                             + " (" + GoalText.daysLeft(due, today: day) + "): " + line)
                continue
            }
            let left = day.flatMap { GoalText.timeLeft(g.month, today: $0) }
            lines.append("Uzun dönem hedef: " + GoalText.longTerm(g) + (left.map { " (\($0))" } ?? ""))
        }
        let context = goalsContext
        if let period = book.period, let day {
            let results = GoalsFormat.results(period, today: day, context: context)
            let over = period.isOver(on: day)
            lines.append(over ? "Dönem bitti (\(GoalsFormat.span(period))); sonuçları Hedefler ekranında kapatılmayı bekliyor"
                              : "Dönem: gün \(period.dayNumber(on: day) ?? 1)/\(period.length) (\(GoalsFormat.span(period)))")
            for g in period.goals {
                let r = results.result(for: g.id)
                var line = "Dönem hedefi: \(g.title) [\(GoalsFormat.name(g.measure))]"
                if let progress = GoalText.progress(g, r) { line += " — \(progress)" }
                line += " — " + GoalText.verdict(g, r, final: over)
                lines.append(line)
            }
        }
        lines += today.state?.lessonLines ?? []
        lines += today.state?.observationLines(learnedNow) ?? []
        lines += togetherLines
        lines += today.state?.thoughtLines ?? []
        lines += life.state?.pieceLines ?? []
        if let stage = context.stage {
            lines.append("TUS aşaması: " + stage.line + (stage.mainLine.map { " · \($0)" } ?? ""))
            let books = stage.books.prefix(40).map { b in
                b.title + " " + (b.finished ? "bitti" : (b.percent.map { "%\($0)" } ?? "sayfa sayısı yok"))
            }
            if !books.isEmpty { lines.append("TUS kitapları ilk tur: " + books.joined(separator: ", ")) }
        }
        return lines
    }




    private var coachHealthLines: [String] {
        HealthLink.shared.todayText(on: life.day).map { ["Sağlık (yalnız okunur): \($0)"] } ?? []
    }



    private var coachStudyLines: [String] {
        guard let catalog = study.workspace?.journal.catalog else { return [] }
        return catalog.sources.prefix(40).map { source in
            let chapters = catalog.topics.filter { $0.sourceID == source.id && $0.parentID == nil }.map(\.title)
            return source.title + (chapters.isEmpty ? "" : ": " + chapters.prefix(40).joined(separator: ", "))
        }
    }

    private var calendarTitlesToCoach: Bool {
        #if canImport(EventKit)
        return calendarLink.showTitlesToCoach
        #else
        return false
        #endif
    }



    private func refreshCalendar() {

        life.keptOn = { keptRanges(on: $0) }
        #if canImport(EventKit)
        today.laterEvents = { [weak link = calendarLink] in link?.busyEvents(on: $0) ?? [] }
        calendarLink.onEvents = { today.setCalendarEvents($0) }
        calendarLink.refresh()
        #endif
    }





    private static var appVersion: String? {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String, let build = info?["CFBundleVersion"] as? String else { return nil }
        return "Ayumi \(version) (\(build))"
    }

    private func claudeSummary(_ share: ClaudeLink.Share, day: LocalDay, now: Date) -> (text: String, openTasks: [String])? {


        let studyLines: [String]? = share.contains(.study)
            ? (study.workspace.map { StudyRecentLines.lines(workspace: $0, endingOn: day) } ?? []) : nil
        let events: [String]? = share.contains(.calendar)
            ? life.upcomingEvents.prefix(10).map { e in
                e.minute.map { "\(e.day) \(String(format: "%02d:%02d", $0 / 60, $0 % 60)) \(e.title)" } ?? "\(e.day) \(e.title)"
            } : nil
        let text = ClaudeBridge.summaryText(context: coachContext(codes: true, now: now), plan: share.contains(.plan), study: studyLines,
                                            notes: share.contains(.notes) ? profile.currentCoachLines() : nil, calendar: events, version: Self.appVersion)
        return (text, share.contains(.plan) ? today.openTaskTitles : [])
    }





    private func coachChangedNotificationSettings(_ keys: [String]) {
        guard keys.contains(where: CoachCommand.notificationKeys.contains) else { return }
        let flipped = keys.contains(NotificationSwitch.key)
        if flipped { _ = NotificationSwitch.bump() }
        if NotificationSwitch.isOn {
            resyncAllNotifications(askPermission: flipped)
        } else if flipped {
            Task { await NotificationCoordinator.shared.rebuild() }
        }
    }

    private func resyncAllNotifications(askPermission: Bool) {
        syncDailyNotifications(askPermission: askPermission)
        today.syncPlanNotifications(askPermission: askPermission)
        life.syncEventNotifications(askPermission: askPermission)
    }






    private var recordedWork: RecordedWork? {
        guard let day = today.day else { return nil }
        return RecordedWork.read(day: day, life: life.state, tus: studyReading(day),
                                 tusPieces: studyReadings.studyPieces(study.workspace, on: day, timeZone: today.timeZone),
                                 tusHeld: study.syncHoldReason != nil, taskIDs: today.tasks.map(\.id),
                                 books: (studyReadings.runs(study.workspace, on: day) ?? []).map { $0.book + [$0.topic ?? ""] })
    }




    private func tickPlan(_ work: RecordedWork?, takeBack: Bool = false) {
        guard let work else { return }
        today.applyRecordedWork(work.items, for: work.day, takeBack: takeBack)

        if study.syncHoldReason == nil { today.refreshNight() }
    }

    private func replanNotifications() {
        syncDailyNotifications(askPermission: false)
        today.syncPlanNotifications(askPermission: false)
        life.syncEventNotifications(askPermission: false)
    }








    private func runQuickActions() {
        let taken = quickActions.takeAll()
        guard !taken.actions.isEmpty || taken.expired > 0 else { return }
        var tab: PilotTab?
        var outcome = QuickActionBatchOutcome()
        for action in taken.actions {
            let done = runQuickAction(action)
            outcome.record(done.result)
            if let next = done.tab { tab = next }
        }
        outcome.recordExpired(taken.expired)
        if let message = outcome.message {
            life.message = message
            tab = .life
        }
        if let tab {
            if tab == .today { showToday() } else { selectedTab = tab }
        }
    }


    private func openStudyEntry() {
        if life.isPast { study.requestedRecord = true }
        selectedTab = .study
    }




    private func showToday() {
        today.historyDay = nil
        selectedTab = .today
    }


    private typealias QuickActionDone = (tab: PilotTab?, result: QuickActionBatchOutcome.Result)

    private static let quickNotSaved = "Kaydedilemedi. Hiçbir şey değişmedi."

    private func runQuickAction(_ taken: PendingActionQueue.Taken) -> QuickActionDone {
        let action = taken.action
        if action.hasPrefix(HomeQuickActions.nightQuizPrefix) {
            openNightQuiz(String(action.dropFirst(HomeQuickActions.nightQuizPrefix.count)))
            return (.study, .done)
        }
        if let request = ShortcutRequest(action: action) {
            return runShortcut(request, taken)
        }
        if action == ShortcutRequest.openThoughts { showThoughts = true; return (.today, .done) }
        guard action == HomeQuickActions.water500 else { return (nil, .done) }
        return runQuickWater(500, taken)
    }





    private func runShortcut(_ request: ShortcutRequest, _ taken: PendingActionQueue.Taken) -> QuickActionDone {
        switch request {
        case .addWater(let ml):
            return runQuickWater(ml, taken)
        case .logWeight:
            guard let kg = request.kilograms else { return (nil, .done) }
            life.refreshClock()
            guard let current = life.day else { return (.life, .failed("Tarih okunamadı.")) }
            guard PendingActionQueue.writeDay(taken, current: current, takesDay: false) == .current else {
                return (.life, .failed(PendingActionQueue.dayChangedLine))
            }
            switch life.quickWeight(kg, confirmed: false) {
            case .saved: return (.today, .done)
            case .needsConfirmation: return (.life, .failed(ShortcutRequest.weightNeedsCheck(kg)))
            case .failed: return (.life, .failed(life.message ?? Self.quickNotSaved))
            }
        case .openToday: return (.today, .done)
        case .openStudy: return (.study, .done)
        case .thought(let text):

            guard today.addThought(text, on: taken.planningDay) else {
                ThoughtsView.keepUnsaved(text, on: taken.planningDay)
                showThoughts = true
                return (.today, .done)
            }
            showThoughts = true
            return (.today, .done)
        }
    }



    private func runQuickWater(_ ml: Int, _ taken: PendingActionQueue.Taken) -> QuickActionDone {
        life.refreshClock()
        guard let current = life.day else { return (.life, .failed("Tarih okunamadı.")) }
        switch PendingActionQueue.writeDay(taken, current: current, takesDay: true) {
        case .current:
            if life.quickWater(ml) { return (.today, .done) }
            return (.life, .failed(life.message ?? Self.quickNotSaved))
        case .earlier(let day):
            guard life.addWater(ml, on: day) else { return (.life, .failed(life.message ?? Self.quickNotSaved)) }
            return (.life, .noted(PendingActionQueue.waterOnEarlierDayLine(ml, day: day)))
        case .refused:
            return (.life, .failed(PendingActionQueue.dayChangedLine))
        }
    }





    private func openNightQuiz(_ dayText: String) {
        let p = dayText.split(separator: "-").compactMap { Int($0) }
        study.promptDay = (p.count == 3 ? try? LocalDay(year: p[0], month: p[1], day: p[2]) : nil) ?? life.day
        selectedTab = .study
    }



    private func restorePreviousCopy(_ module: OwnerModule) -> String? {
        guard let validate = PilotDocumentRules.validators[module],
              let schema = PilotDocumentRules.supportedSchema[module] else { return "Bu bölüm geri döndürülemiyor." }
        if module == .study, let why = study.syncHoldReason { return why + " Önce kaydet ya da vazgeç." }
        do {
            try store.restorePreviousGeneration(module, supportedSchema: schema, validate: validate)
            reload(module)
            return nil
        } catch PilotStoreError.noPreviousGeneration {
            return "Bu bölüm için önceki kopya yok."
        } catch PilotStoreError.unsupportedSchema {
            return "Önceki kopya uygulamanın daha yeni bir sürümünden; hiçbir şey değişmedi."
        } catch {
            return "Önceki kopyaya dönülemedi; hiçbir şey değişmedi."
        }
    }



    private func reload(_ module: OwnerModule) {
        switch module {
        case .coach: today.load()
        case .study: study.load()
        case .life: life.load()
        case .memoryAI: profile.load()
        }
        replanNotifications()
    }


    private func syncDevices() async {
        deviceSync.credentials = {


            guard link.isPaired, let server = link.server, let key = LinkVault.key() else { return nil }
            return (server, key, link.pairingStamp)
        }

        deviceSync.onModuleChanged = { module in if let owner = module.document { reload(owner) } }

        deviceSync.documents.holdIncoming = { [weak coach, weak study] module in
            if let coach, !coach.runningCards.isEmpty {
                return "Koç işlemi sürüyor. Eşitleme işlem bitince devam edecek."
            }
            return module == .study ? study?.syncHoldReason : nil
        }
        deviceSync.documents.chat = ChatSyncHooks(read: { coach.chatSyncRead() },
                                                  join: { coach.joinSyncedChats($0, preferringOther: $1,
                                                                                setAside: { deviceSync.setAsideChats($0) }) })
        deviceSync.isHeld = { link.uploadsHeld }
        deviceSync.holdBridgeUploads = { if $0 { link.uploadsHeld = true } else { link.releaseUploadHold() } }
        deviceSync.onRealStart = { link.realDataStarted() }




        deviceSync.currentTimer = { liveStudyTimer() }
        await deviceSync.liveRound()
        await deviceSync.run()
        today.refreshClock(); life.refreshClock()
    }



    private func liveStudyTimer() -> LiveTimer? {
        guard let w = study.workspace, let p = try? w.journal.projection(),
              let timer = StudyCoachEdit.openSession(p), timer.status != .finished else { return nil }
        let now = Date()
        guard let snap = try? timer.snapshot(at: now, evidence: PilotStudyClockSource.evidence()) else { return nil }
        var title = "TUS"
        for event in w.journal.events {
            if case let .start(session, source, topic, _, _) = event.mutation, session == timer.sessionID.rawValue {
                let catalog = w.journal.catalog
                title = catalog.sources.first { $0.id == source }?.title ?? "TUS"
                if let topic, let last = catalog.topicPath(topic)?.last { title += " · " + last }
                break
            }
        }
        return LiveTimer(device: DeviceSync.deviceName, deviceID: DeviceSync.liveDeviceID, title: title,
                         running: timer.status == .running, seconds: snap.totalSeconds, at: now,
                         session: timer.sessionID.rawValue)
    }


    private func syncClaude(force: Bool = false) async {


        today.refreshClock(); life.refreshClock()
        link.summary = { claudeSummary($0, day: $1, now: $2) }
        link.screenDay = { today.day }
        link.summaryBasis = { deviceSync.summaryBasis }



        link.run = { CoachCommandRunner(today: today, life: life, study: study, goalBooks: goalBooks, keptOn: { keptRanges(on: $0) }, fromAfar: true).run($0) }

        link.stamp = { CoachCommandRunner(today: today, life: life, study: study, goalBooks: goalBooks).bridgeStamp($0) }









        link.proposeDay = { intent, day in
            today.propose(intent, madeAt: Date(), ownerText: "", expectedDay: day,
                          replacingEarlierPlan: true, fromClaude: true)
        }
        link.gptLines = { fields in
            let c = coachContext(codes: false)
            return HelperShare.make(fields, plan: today.sharedPlanLines, highlights: c.highlightLines,
                                    meals: life.day.map { life.meals(on: $0) }?.map { ($0.title, $0.kilocalories, $0.proteinGrams) } ?? [])
        }
        Task { await link.loadGpt() }
        link.confirmDay = { today.confirm($0) }
        link.dayMessage = { today.message }
        link.isPlanInForce = { today.isPlanInForce($0, on: $1) }
        link.undoPlan = { today.undoPlan(revision: $0, expectedDay: $1) }

        link.aheadDay = { today.aheadDayFromClaude(requestID: $0) }


        #if canImport(EventKit)




        let calendar = calendarLink
        link.undoAhead = { request, command in
            let original: AheadPlan.ClaudeOriginal? = command.flatMap(CoachCommandRunner.aheadOriginal)
            return today.undoAheadFromClaude(requestID: request, original: original) { id, day in
                FutureDayCalendar.lineState(id, on: day, map: calendar.written) { calendar.aheadLookup($0) }
            }
        }
        #else
        link.undoAhead = { request, command in
            today.undoAheadFromClaude(requestID: request, original: command.flatMap(CoachCommandRunner.aheadOriginal)) { _, _ in
                .cannotVerify
            }
        }
        #endif
        link.markWired()
        guard link.isPaired else { return }
        await link.sync(force: force)
    }



    private var rootSheets: some View {
        ZStack {
            Color.clear.sheet(isPresented: $study.finishOpen) { StudyFinishSheet(study: study).tint(Theme.accent) }
            Color.clear.sheet(isPresented: $showThoughts) { thoughtsSheet }
            Color.clear.sheet(item: $life.scheduleRows) {
                ScheduleDraftSheet(model: life, rows: $0.rows, notes: $0.notes, outside: { scheduleOutside(on: $0) })
            }
            Color.clear.sheet(item: $longTimerAsk) { ask in
                LongTimerSheet(ask: ask, study: study, onContinue: continueLongTimer, onFinishNow: finishLongTimer)
                    .tint(Theme.accent)
            }
            .task(id: longTimerKey) { await watchLongTimer() }
            .onChange(of: deviceSync.otherAnswers) { _, answers in



                guard let timer = activeStudyTimer, let net = answers[timer.sessionID.rawValue] else { return }
                let session = timer.sessionID.rawValue
                guard net > (LongTimerMemory.continuedAt(session) ?? 0) else { return }
                LongTimerMemory.setContinued(session, at: net)
                if longTimerAsk?.id == session, longTimerAsk?.proposed == nil { longTimerAsk = nil }
                longTimerTurn += 1
            }
            .task(id: study.stopProposal) {



                guard let proposal = study.stopProposal else { return }
                while !Task.isCancelled {
                    guard let timer = activeStudyTimer, timer.sessionID.rawValue == proposal.session else {
                        study.stopProposal = nil
                        return
                    }
                    if !study.finishOpen, !showThoughts, longTimerAsk == nil {
                        longTimerAsk = LongTimerAsk(id: proposal.session, startedAt: timer.startedAt,
                                                    proposed: LongTimerCheck.first(minute: proposal.minute, after: timer.startedAt, in: .current))
                        study.stopProposal = nil
                        return
                    }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
            }
            #if AYUMI_SHOTS
            Color.clear.sheet(isPresented: $shotPage) { shotPageView }
            #endif
        }
    }



    private var longTimerKey: String {
        guard let timer = activeStudyTimer else { return "none" }
        return [timer.sessionID.rawValue.uuidString, timer.status == .running ? "running" : "still",
                String(timer.lastTransitionAt.timeIntervalSinceReferenceDate), String(longTimerTurn),
                scenePhase == .active ? "front" : "back"].joined(separator: "|")
    }





    private func watchLongTimer() async {
        guard let timer = activeStudyTimer, timer.status == .running else {
            longTimerAsk = nil
            await NotificationCoordinator.shared.update(source: "timer", items: [], askPermission: false)
            await NotificationCoordinator.shared.clearDelivered(source: "timer")
            return
        }
        let session = timer.sessionID.rawValue
        if let shown = longTimerAsk, shown.id != session { longTimerAsk = nil }
        let continued = LongTimerMemory.continuedAt(session)
        let now = Date()
        let due = LongTimerCheck.asks(timer, at: now, evidence: PilotStudyClockSource.evidence(), continuedAt: continued)


        let fire = LongTimerCheck.fire(timer, at: now, evidence: PilotStudyClockSource.evidence(), continuedAt: continued)
            ?? (due && scenePhase != .active ? now.addingTimeInterval(5) : nil)
        var items: [NotificationCoordinator.Item] = []
        if let fire {
            items = [.init(key: "long-" + session.uuidString + "-" + String(Int(LongTimerCheck.due(continuedAt: continued))),
                           title: "Sayaç 3 saattir açık",
                           body: "Hâlâ çalışıyor musun, yoksa açık mı kaldı? Cevap verene kadar saymaya devam eder.",
                           fire: fire, priority: NotificationRank.longTimer)]
        }
        await NotificationCoordinator.shared.update(source: "timer", items: items, askPermission: false)
        if !due, let fire {
            try? await Task.sleep(nanoseconds: UInt64(max(1, fire.timeIntervalSince(now))) * 1_000_000_000)
        }


        while !Task.isCancelled, scenePhase == .active {
            guard let open = activeStudyTimer, open.sessionID.rawValue == session, open.status == .running,
                  LongTimerCheck.asks(open, at: Date(), evidence: PilotStudyClockSource.evidence(),
                                      continuedAt: LongTimerMemory.continuedAt(session)) else { return }
            if !study.finishOpen, !showThoughts {
                longTimerAsk = LongTimerAsk(id: session, startedAt: open.startedAt)
                return
            }
            try? await Task.sleep(nanoseconds: 15_000_000_000)
        }
    }



    private func continueLongTimer(_ session: UUID) {
        guard let timer = activeStudyTimer, timer.sessionID.rawValue == session, timer.status == .running,
              let net = LongTimerCheck.net(timer, at: Date(), evidence: PilotStudyClockSource.evidence()) else { return }
        LongTimerMemory.setContinued(session, at: net)
        longTimerTurn += 1


        deviceSync.noteContinued(session: session, at: net)
        Task { await NotificationCoordinator.shared.clearDelivered(source: "timer") }
    }




    private func finishLongTimer(_ session: UUID) {
        Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard let timer = study.openTimer, timer.sessionID.rawValue == session, timer.status == .running else { return }
            study.finish()
        }
    }

    private var thoughtDoubles: Int {
        guard let day = today.day, let state = today.state, state.memory?.thoughts != nil else { return 0 }
        return state.thoughtDoubles(today: day, ThoughtsView.outputs(life, study)).count
    }

    private var thoughtsSheet: some View {
        ThoughtsView(today: today, life: life, study: study, askCoach: { prepareCoachDraft($0) }).tint(Theme.accent)
    }





    private var rootShell: some View {
        AdaptiveShell {



                TabView(selection: $selectedTab) {
                    ForEach(PilotTab.main, id: \.self) { tab in
                        swipeableScreen(tab)
                            .softAppear()
                            .tag(tab)
                            .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    }
                }
                .onChange(of: selectedTab, initial: true) { _, tab in openSettingsTabAsSheet(tab) }
        } regular: {

                NavigationSplitView(columnVisibility: $sidebarColumns) {
                    List(selection: Binding<PilotTab?>(get: { selectedTab },
                                                       set: { if let t = $0 { selectedTab = t } })) {
                        Section {
                            ForEach(PilotTab.main, id: \.self) { tab in
                                Label(tab.title, systemImage: tab.symbol).tag(tab)
                            }
                        }
                        Section("Ayarlar") {
                            Label(PilotTab.notifications.title, systemImage: PilotTab.notifications.symbol)
                                .tag(PilotTab.notifications)
                            Label(PilotTab.data.title, systemImage: PilotTab.data.symbol).tag(PilotTab.data)


                            Button { openAppSettings(at: nil) } label: {
                                Label("Tüm ayarlar", systemImage: "slider.horizontal.3")
                            }
                            .foregroundStyle(Theme.text)
                        }
                    }
                    .navigationTitle("Ayumi")
                    .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 280)
                } detail: {
                    swipeableScreen(selectedTab).softAppear()
                        .environment(\.sidebarAction, SidebarAction { withAnimation { sidebarColumns = .all } })
                }




                .background(GeometryReader { geo in
                    Color.clear.onChange(of: geo.size.width > geo.size.height, initial: true) { _, wide in
                        sidebarBeside = wide
                        sidebarColumns = wide ? .all : .detailOnly
                    }
                }



                .ignoresSafeArea())
                .onChange(of: selectedTab) { _, _ in
                    if !sidebarBeside { sidebarColumns = .detailOnly }
                }
        }
    }


    private var rootWithSheets: some View {
        rootShell

        .environment(\.waitingApprovals, link.awaitingApproval.count)
        .environment(\.appSettings, AppSettingsAction(isPresented: showAppSettings, open: { route in
            openAppSettings(at: route)
        }))
        .sheet(isPresented: $showAppSettings, onDismiss: { settingsPath = [] }) {
            AppSettingsSheet(path: $settingsPath,
                             planSettings: { AnyView(CoachSettingsView(model: today)) },
                             notifications: { AnyView(notificationsScreen) },
                             data: { AnyView(dataScreen) },
                             saveTheme: { today.saveTheme($0) },
                             coachSettings: { AnyView(CoachSettingsSheet(model: coach, link: link)) })
        }
        .tint(Theme.accent)
        .preferredColorScheme(Theme.scheme)

        .fullScreenCover(isPresented: $study.focusOpen, onDismiss: {
            if study.finishAfterFocus { study.finishAfterFocus = false; study.finishOpen = true }
        }) { StudyFocusView(study: study).tint(Theme.accent) }
        .background(rootSheets)
    }


    private var rootWithLinks: some View {
        rootWithSheets
        .onChange(of: today.state?.theme) { _, theme in if let theme { ThemeStore.shared.show(theme) } }
        .environment(deviceSync)
        #if canImport(EventKit)

        .environment(calendarLink)
        .modifier(CalendarAdoptionAlert(link: calendarLink))
        #endif
        .environment(\.locale, Locale(identifier: "tr_TR"))
        #if AYUMI_SHOTS
        .task { openShot() }
        #endif
        .task {
            today.gymAccess = { [weak coach] day in
                coach?.chats.gymAccess(in: day, now: Date(), zone: .current)
            }
            syncDailyNotifications(askPermission: false)
        }
        .task { refreshCalendar() }
    }


    private var rootWithRecords: some View {
        rootWithLinks



        .onChange(of: selectedTab) { _, tab in
            if PilotTab.main.contains(tab) { lastMainTab = tab }
            if tab != .life { life.pageRequests.cancel() }
        }
        .onChange(of: recordedWork, initial: true) { _, work in
            tickPlan(work)


            syncDailyNotifications(askPermission: false)
        }




        .onChange(of: lastCoachInput) { _, _ in
            syncDailyNotifications(askPermission: false)
        }
        .onChange(of: activeStudyTimer != nil) { _, _ in
            syncDailyNotifications(askPermission: false)
        }
        .onChange(of: widgetSnapshot, initial: true) { _, snapshot in WidgetBridge.publish(snapshot) }
    }


    private var rootWithMessages: some View {
        rootWithRecords
        .onOpenURL { url in
            if StudyFocusRunner.shared.handle(url) {


                if !showAppSettings { study.clockProblem = StudyFocusRunner.shared.problem }
                return
            }
            if url == WidgetSnapshot.route { showToday() }
            #if MYAPP_WIDGET && canImport(ActivityKit)
            if url == TUSLiveActivityAttributes.route { selectedTab = .study }
            #endif
        }
        .onReceive(NotificationCenter.default.publisher(for: .coachSettingsChanged)) { note in
            coachChangedNotificationSettings(note.userInfo?["keys"] as? [String] ?? [])
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            WidgetBridge.invalidate()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            WidgetBridge.publish(widgetSnapshot)
        }
    }

    var body: some Scene {
        WindowGroup {
            rootWithMessages
                .onChange(of: life.workTakenBack) { _, _ in tickPlan(recordedWork, takeBack: true) }
                .task { HomeQuickActions.install() }
                .onChange(of: quickActions.revision, initial: true) { _, _ in runQuickActions() }
                .task { await syncClaude(force: true) }
                .task { await syncDevices(); await HealthLink.shared.refresh() }
                .task { await runClock() }
                .onChange(of: scenePhase) { _, phase in scenePhaseChanged(phase) }
                .task { if scenePhase == .active { TUSLiveActivityBridge.refresh(study.openTimer) } }
        }
    }

    private func runClock() async {


        var tick = 0
        while !Task.isCancelled {




            try? await Task.sleep(nanoseconds: 15_000_000_000)

            guard !Task.isCancelled else { break }
            today.refreshClock(); life.refreshClock()
            today.followStudyTimer()
            tick += 1
            if tick % 20 == 0 {
                syncDailyNotifications(askPermission: false); refreshCalendar()
                if scenePhase == .active { WidgetBridge.publish(widgetSnapshot) }
            }
            if tick % 4 == 0 { tickPlan(recordedWork) }


            await syncDevices()
            if tick % 4 == 0 { await syncClaude() }
        }
    }

    private func scenePhaseChanged(_ phase: ScenePhase) {
        if phase == .active {


            if let leftAt, Date().timeIntervalSince(leftAt) > 30 * 60 { today.historyDay = nil }
            leftAt = nil
            TUSLiveActivityBridge.refresh(study.openTimer)
            if study.workspace != nil { StudyFocusRunner.shared.cameToFront(isRunning: study.openTimer?.status == .running) }
            deviceSync.cameToFront()
            today.refreshClock(); life.refreshClock()
            today.followStudyTimer()
            refreshCalendar()
            tickPlan(recordedWork)

            replanNotifications()


            WidgetBridge.publish(widgetSnapshot)
            Task { await syncDevices(); await syncClaude(); await HealthLink.shared.refresh() }
        } else if phase == .background {
            leftAt = Date()

            syncDailyNotifications(askPermission: false)
            Task { await syncDevices() }
        }
    }



    private func prepareCoachDraft(_ prompt: String) {
        if let pending = coach.preparedPrompt, !pending.isEmpty {
            coach.preparedPrompt = pending + "\n" + prompt
        } else {
            coach.preparedPrompt = prompt
        }
        selectedTab = .coach
    }



    private var progressReport: WeeklyReport? {
        guard var report = weeklyReport else { return nil }
        report.review = nil
        return report
    }


    private func awayNote(_ day: LocalDay) -> String? {
        guard let stretch = today.state?.away(on: day) else { return nil }
        let note = stretch.note?.trimmingCharacters(in: .whitespaces) ?? ""
        return note.isEmpty ? "İzin günü" : note
    }




    private func weeklyEvaluation(lastWeek: Bool) -> WeeklyEvaluation.Result? {
        guard let planningDay = today.day ?? life.day, let state = life.state, today.state != nil else { return nil }
        let thisStart: LocalDay = planningDay.startOfISOWeek
        let startDay: LocalDay? = lastWeek ? (try? thisStart.adding(days: -7)) : Optional(thisStart)
        guard let start = startDay else { return nil }
        let count: Int = lastWeek ? 7 : planningDay.isoWeekday
        let goals: [String: Int] = today.studyGoals(days: 15)
        var days: [WeeklyEvaluation.Day] = []
        for offset in 0..<count {
            guard let d = try? start.adding(days: offset) else { continue }
            days.append(evaluationDay(d, planningDay: planningDay, goals: goals, state: state))
        }
        let unsettled: Bool = deviceSync.enabled && (!deviceSync.waiting.isEmpty || !deviceSync.quarantined.isEmpty)
        let capacity = min(state.weeklyWorkoutTarget, today.gymAccess(start) ?? state.weeklyWorkoutTarget)
        let target = today.state?.workoutDayTarget(capacity, weekOf: start) ?? capacity
        return WeeklyEvaluation.make(days: days, weeklyWorkoutTarget: target, syncUnsettled: unsettled)
    }


    private func weeklyReviewSections(lastWeek: Bool) -> [WeeklyReview.Section] {
        guard let base = weeklyEvaluation(lastWeek: lastWeek), let day = today.day ?? life.day, let state = life.state else { return [] }
        let goals: [String: Int] = today.studyGoals(days: 22)
        let shift = lastWeek ? 7 : 0, count = lastWeek ? 7 : day.isoWeekday
        func week(_ back: Int) -> [WeeklyReview.Day] {
            guard let start = try? day.startOfISOWeek.adding(days: -back) else { return [] }
            return (0..<count).compactMap { n in (try? start.adding(days: n)).map { reviewDay($0, planningDay: day, goals: goals, state: state) } }
        }
        let unsettled: Bool = deviceSync.enabled && (!deviceSync.waiting.isEmpty || !deviceSync.quarantined.isEmpty)
        return WeeklyReview.make(this: week(shift), last: week(shift + 7), base: base, proteinTarget: state.proteinTarget, newLessons: newLessonCount, syncUnsettled: unsettled)
    }



    private func weeklyDigest(lastWeek: Bool) -> WeeklyReview.Digest? {
        guard let base = weeklyEvaluation(lastWeek: lastWeek), let day = today.day ?? life.day, let state = life.state else { return nil }
        let goals: [String: Int] = today.studyGoals(days: 22)
        let shift = lastWeek ? 7 : 0, count = lastWeek ? 7 : day.isoWeekday
        func week(_ back: Int) -> [WeeklyReview.Day] {
            guard let start = try? day.startOfISOWeek.adding(days: -back) else { return [] }
            return (0..<count).compactMap { n in (try? start.adding(days: n)).map { reviewDay($0, planningDay: day, goals: goals, state: state) } }
        }
        let unsettled: Bool = deviceSync.enabled && (!deviceSync.waiting.isEmpty || !deviceSync.quarantined.isEmpty)
        guard let start = try? day.startOfISOWeek.adding(days: -shift) else { return nil }
        let capacity = min(state.weeklyWorkoutTarget, today.gymAccess(start) ?? state.weeklyWorkoutTarget)
        let target = today.state?.workoutDayTarget(capacity, weekOf: start) ?? capacity
        return WeeklyReview.digest(this: week(shift), last: week(shift + 7), base: base, workoutTarget: target, proteinTarget: state.proteinTarget, syncUnsettled: unsettled, weekOver: lastWeek)
    }

    private func reviewDay(_ d: LocalDay, planningDay: LocalDay, goals: [String: Int], state: LifePilotState) -> WeeklyReview.Day {
        let gate = studyToday(d), has = (studyReadings.activity(study.workspace, on: d)?.savedRecordCount ?? 0) > 0
        let own = today.state?.learningDay(d, studied: has ? gate.exactMinutes : nil, runs: [], goal: goals[d.description])
        let work = own?.work ?? [], habits = today.state?.habits(on: d) ?? [], water = state.water(on: d)
        let protein: Double? = (try? state.nutrition(on: d))?.protein.recorded
        return WeeklyReview.Day(day: d, closed: d < planningDay, away: own?.away ?? false, kind: own?.kind, studied: own?.studied, goal: own?.goal,
                                planned: work.reduce(0) { $0 + $1.minutes }, done: work.filter(\.done).reduce(0) { $0 + $1.minutes }, undone: own?.undone ?? 0,
                                workout: state.workout(on: d) != nil, drums: state.practice(.drums, on: d)?.minutes, sleep: state.sleep(on: d)?.minutes,
                                protein: protein.map { Int($0.rounded()) }, water: water > 0 ? water : nil,
                                habitsDue: habits.count, habitsDone: habits.filter(\.done).count, reasons: own?.reasons ?? [:])
    }



    private var simulationView: TUSSimulationView {
        let day = today.day ?? life.day
        let away = Set((0..<700).compactMap { n in day.flatMap { try? $0.adding(days: n) } }.filter { today.state?.isAway($0) ?? false })
        let book = day.flatMap { d in study.workspace.flatMap { try? StudyBookFacts.read($0, on: d) } }
        let facts = book.flatMap { b in TUSExam.day.flatMap { StudySimulation.facts(b, exam: $0, away: away) } }
        let learned = learnedNow?.lessons ?? []
        func minutes(_ kind: CoachLearning.DayKind) -> Int? { today.state?.lesson("study." + kind.rawValue)?.value ?? learned.first { $0.id == "study." + kind.rawValue }?.value }

        let confirmed = today.state?.lesson("study.ward")?.value != nil || today.state?.lesson("study.free")?.value != nil
        let ward = minutes(.ward), free = minutes(.free)


        let studied = Set((studyReadings.savedSeconds(study.workspace) ?? [:]).filter { $0.value > 0 }.keys)
        let gone = Set((1...56).compactMap { n in day.flatMap { try? $0.adding(days: -n) } }.filter { today.state?.isAway($0) ?? false })
        let rhythm = day.flatMap { StudySimulation.rhythm(studied, today: $0, away: gone) }
        return TUSSimulationView(facts: facts, ward: ward, free: free, rhythm: rhythm, confirmed: confirmed, examText: TUSExam.label,
                                 openBook: { study.requestedBook = $0; selectedTab = .study })
    }

    private func evaluationDay(_ d: LocalDay, planningDay: LocalDay, goals: [String: Int],
                               state: LifePilotState) -> WeeklyEvaluation.Day {
        let reading: StudyTimeReading = studyReading(d)
        let activity = studyReadings.activity(study.workspace, on: d)
        let saved: Int = activity?.savedRecordCount ?? 0
        let complete: Bool = saved > 0 && activity?.timedRecordCount == saved
        let goal: Int? = goals[d.description].flatMap { $0 > 0 ? $0 : nil }
        let drums: Bool = state.practice(.drums, on: d).map { $0.done || $0.minutes > 0 } ?? false
        return WeeklyEvaluation.Day(day: d, closed: d < planningDay, away: today.state?.isAway(d) ?? false,
                                    uncertain: reading == .unavailable, tusMinutes: reading.minutes,
                                    tusComplete: complete, tusGoal: goal,
                                    workout: state.workout(on: d) != nil, drums: drums)
    }



    private func askCoach(_ text: String) {
        coach.sendPreparedNow = true
        coach.preparedPrompt = text
        selectedTab = .coach
    }




    @ViewBuilder
    private func swipeableScreen(_ tab: PilotTab) -> some View {
        if PilotTab.main.contains(tab) {



            VStack(spacing: 0) {
                if tab != .study && tab != .today { activeStudyStrip.mainPageSwipeExcluded() }
                screen(tab)
            }
            .background(MainPageSwipeCapture(enabled: selectedTab == tab) { offset in
                guard selectedTab == tab else { return }
                switchMainTab(from: tab, by: offset)
            }.accessibilityHidden(true))
        } else {
            VStack(spacing: 0) { activeStudyStrip; screen(tab) }
        }
    }



    private var activeStudyTimer: StudyTimer? {
        studyReadings.activeTimer(study.workspace)
    }

    @ViewBuilder
    private var activeStudyStrip: some View {
        if let timer = activeStudyTimer {
            Button { selectedTab = .study } label: {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let snapshot = try? timer.snapshot(at: context.date, evidence: PilotStudyClockSource.evidence())
                    HStack(spacing: 10) {
                        Image(systemName: timer.status == .paused ? "pause.circle" : "timer")
                        Text(timer.status == .paused ? "TUS · Duraklatıldı" : "TUS · Çalışma sürüyor")
                            .font(.subheadline.weight(.semibold))
                        Spacer(minLength: 4)
                        if let snapshot, let total = Int(exactly: snapshot.totalSeconds.rounded(.down)), total >= 0 {
                            Text(String(format: "%02d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60))
                                .monospacedDigit()
                            if snapshot.pendingSegment != nil {
                                Image(systemName: "exclamationmark.triangle")
                                    .accessibilityLabel("Belirsiz süre var")
                            }
                        } else { Text("Süre doğrulanamadı").font(.caption) }
                        Image(systemName: "chevron.right")
                    }
                    .foregroundStyle(Theme.currentAccent)
                    .frame(minHeight: 44)
                    .padding(.horizontal, 12)
                    .background(Theme.current, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12).padding(.vertical, 4)
            .accessibilityHint("TUS kronometresine dön")
        }
    }





    private func openSettingsTabAsSheet(_ tab: PilotTab) {
        guard let route = tab.settingsRoute else { return }
        openAppSettings(at: route)
        selectedTab = lastMainTab
    }

    private func openAppSettings(at route: AppSettingsRoute?) {
        settingsPath = route.map { [$0] } ?? []
        showAppSettings = true
    }

    private func switchMainTab(from tab: PilotTab, by offset: Int) {
        guard let index = PilotTab.main.firstIndex(of: tab),
              PilotTab.main.indices.contains(index + offset) else { return }
        selectedTab = PilotTab.main[index + offset]
    }




    private var drumsRoutineGoal: Int? {
        guard let day = today.day, day == life.day, today.state != nil,
              today.loadProblem == nil, life.loadProblem == nil else { return nil }
        let matches = today.tasks.filter {
            $0.routine == true && $0.module == "life" &&
                TodayScreenModel.matchKey($0.title) == TodayScreenModel.matchKey("Bateri")
        }
        return matches.count == 1 ? matches.first?.minutes : nil
    }




    private func studyStartChoice(_ title: String) -> TodayStudyStart {
        guard let workspace = study.workspace else { return .goToTUS }
        let day = try? LocalDay(planningDayContaining: Date(), in: .current)
        let topics = workspace.journal.catalog.topics
        let books: [TodayStudyStart.Book] = workspace.journal.catalog.sources.map { source in
            let own: [TodayStudyStart.Topic] = topics.filter { $0.sourceID == source.id }
                .map { TodayStudyStart.Topic(id: $0.id, title: $0.title) }
            let fillFirst: Bool = day.flatMap { workspace.fillingPhase(for: RecordID(source.id), on: $0) } != nil
            return TodayStudyStart.Book(id: source.id, names: [source.title, source.course], topics: own, fillFirst: fillFirst)
        }
        let open: TodayStudyStart.OpenSession? = study.openSessionBook.map { TodayStudyStart.OpenSession(book: $0.id, title: $0.title) }
        return TodayStudyStart.decide(taskTitle: title, open: open, books: books)
    }



    private func startStudy(_ action: TodayStudyStart) -> String? {
        guard case .start(let book, let phase, let topic) = action else { return nil }
        var mapped: PilotStudyPhase? = nil
        if let phase {
            guard let p = PilotStudyPhase(rawValue: phase.rawValue) else { return "Bu çalışma türü TUS'ta yok; TUS'tan seç." }
            mapped = p
        }
        return study.startTimer(source: book, phase: mapped, topic: topic)
    }

    @ViewBuilder
    private func screen(_ tab: PilotTab) -> some View {
        switch tab {
        case .today:
            TodayView(model: today, study: study, rings: rings, dayShare: dayShare(rings),
                      schoolAcademicLine: today.day.flatMap { schoolAcademicLine($0) },
                      eventModel: life, submitPlan: { text, id, date in
                          guard today.planningDay(of: Date()) == date else { return "Plan günü değişti. Metni kontrol et." }
                          guard coach.gate.isOpen else {
                              return "Koç kapalı. Saatli satırları çevrimdışı önizleyebilir veya Koç ayarlarını kontrol edebilirsin."
                          }
                          coach.updateQueuePath(.checking)
                          guard coach.submit(text, id: id, planDay: date) else {
                              return coach.outboxProblem ?? "Plan sıraya alınamadı. Metnin burada duruyor. Koç kuyruğunu kontrol et."
                          }
                          return nil
                      }, openPlanChat: { selectedTab = .coach },
                      notice: tomorrowNotice,
                      dayEvents: today.day.map { life.events(inPlanningDay: $0) } ?? [],
                      enableNotifications: { resyncAllNotifications(askPermission: true) },
                      openStudy: { selectedTab = .study },
                      openArea: { slot in
                          switch slot {
                          case .sport: openLife(.workout)
                          case .drums: openLife(.drums)
                          case .food: openLife(.food)
                          case .sleep: openLife(.sleep)
                          default: selectedTab = .study
                          }
                      },
                      openCalendar: { selectedTab = .totals }, openThoughts: { showThoughts = true }, thoughtDoubles: thoughtDoubles,
                      refresh: { await refreshAll() },
                      studyStart: { title in studyStartChoice(title) },
                      startStudy: { action in startStudy(action) })

                .quickAdd(life: life, openStudy: { openStudyEntry() }, hidden: !life.isPast)
        case .study:
            studyTab
        case .life:
            LifePilotView(model: life, drumsRoutineGoal: drumsRoutineGoal,
                          setDrumsGoal: { today.setDrumsGoal($0) }, refresh: { await refreshAll() },
                          prepareCalendarCoachPrompt: { prepareCoachDraft($0) })
                .quickAdd(life: life, openStudy: { openStudyEntry() }, askCoach: { askCoach($0) })
        case .coach:
            CoachView(model: coach, profile: profile, context: { coachContext }, chartRecords: { coachChart($0) }, accept: { s, id, madeAt in
                today.addSuggestion(title: s.title, minutes: s.minutes, module: Self.owner(of: s.kind),
                                    origin: id, madeAt: madeAt)
            }, addMeal: { meal, id in
                life.saveCoachMeal(id: id, title: meal.title, kcal: meal.kcal, protein: meal.protein, carbs: meal.carbs,
                                   fat: meal.fat, recipe: meal.recipe, portions: meal.portions)
            }, recipeMealLine: { life.state?.recipeMealLine(recipe: $0.recipe, portions: $0.portions) },
            proposeDay: { today.propose($0, madeAt: $1, ownerText: $2, writtenByCoach: true) },
            wakeProposal: { today.wakeProposal($0, receivedAt: $1, ownerText: $2) }, confirmWake: { today.confirmWake($0) },
            confirmDay: { today.confirm($0) },
               dayMessage: { today.message }, learn: { profile.learn($0, from: $1, id: $2, at: $3) }, forget: { profile.remove($0) },
               runner: coachLineRunner, undo: coachUndo, link: link, openSchedule: { pages in
                   guard let day = life.day else { return false }
                   let read = ScheduleText.read(pages: pages, today: day)
                   if !read.rows.isEmpty { life.scheduleRows = .init(rows: read.rows, notes: read.notes) }
                   return !read.rows.isEmpty
               },
               weeklyReport: { weeklyReport }, weeklySections: { weeklyReviewSections(lastWeek: $0) }, recovery: { recoveryCard(asked: $0) }, learned: { AnyView(LearnedView(model: today) { learnedNow }) },
               newLessons: { newLessonCount }, brief: { coachBrief }, checkIn: { coachCheckIn }, learnedSent: { today.state.map { ($0.lessonLines + $0.observationLines(learnedNow) + togetherLines).joined(separator: "\n") } },
               learnedWithdrawn: { today.localConflict != nil ? nil : today.state.map { $0.withdrawnLearning ?? CoachScreenModel.noWithdrawal } },
               look: { coachDayBook }, eventQuestion: {
                   guard let day = today.day, let entry = life.events(inPlanningDay: day).first(where: { $0.event.needsTiming })
                   else { return AnyView(EmptyView()) }
                   return AnyView(VStack(alignment: .leading, spacing: 2) {
                       Text(entry.title + " · " + entry.event.hoursText).font(.subheadline)
                       EventTimeButton(model: life, event: entry.event)
                   }.id(entry.id))
               })
            .onChange(of: profile.coachLines) { old, new in coach.profileChanged(from: old, to: new) }
        case .totals:



            ProgressScreen(life: life, plans: today, tusText: { Self.studyTimeText(studyReading($0)) },
                           awayNote: { awayNote($0) }, report: progressReport,
                           digest: { weeklyDigest(lastWeek: $0) },
                           simulation: { AnyView(simulationView) },
                           prepareCoachPrompt: { prepareCoachDraft($0) },
                           goalsCard: AnyView(GoalsCard(model: today, context: goalsContext)), allTime: allTime,
                           readings: progressReadings,
                           studyLines: { d in
                               guard let journal = study.workspace?.journal, let p = try? journal.projection() else { return [] }
                               return StudyRecentLines.dayLines(records: p.records, catalog: journal.catalog, on: d)
                           }, schoolLines: { schoolStudyLines($0) }, refresh: { await refreshAll() })
        case .notifications:
            NavigationStack { notificationsScreen }
        case .data:
            NavigationStack { dataScreen }
        }
    }

    private var progressReadings: ProgressReadings? {
        guard let day = today.day ?? life.day, let state = life.state else { return nil }
        return ProgressReadings(today: day, studyMinutes: { studyTimedMinutes($0) },
                                drumsMinutes: { d in state.practice(.drums, on: d).flatMap { $0.minutes > 0 ? $0.minutes : nil } },
                                workout: { state.workout(on: $0) != nil },
                                sleepMinutes: { state.sleep(on: $0)?.minutes },
                                correlation: { d in
            let night = state.sleep(on: d)
            return today.state?.correlationDay(d, sleepMinutes: night?.minutes, bedMinute: night?.bed,
                                               workoutRecorded: state.workout(on: d) != nil,
                                               drumsMinutes: state.practice(.drums, on: d)?.minutes,
                                               mealMinute: state.ownerMealMinute(on: d)) ?? PlanCorrelation.Day()
        })
    }

    #if AYUMI_SHOTS
    private func openShot() {
        ShotRoute.seed(today: today, study: study, life: life)
        let name = ShotRoute.name
        if name.hasPrefix("tus") { selectedTab = .study }
        else if name.hasPrefix("yasam") { openLife(ShotRoute.lifePath) }
        else if name.hasPrefix("ilerleme") { selectedTab = .totals }
        else if name.hasPrefix("koc") { coach.showShot(); selectedTab = .coach }
        else if name == "tema" { openAppSettings(at: .appearance) }
        else if name == "odak-ayar" { openAppSettings(at: .focus) }
        else if name == "ayarlar" { openAppSettings(at: nil) }
        else if name.hasPrefix("aklima") { showThoughts = true }
        else if name.hasPrefix("sayfa-") { shotPage = true }
    }


    @ViewBuilder private var shotPageView: some View {
        NavigationStack {
            switch ShotRoute.name {
            case "sayfa-simulasyon": simulationView.navigationTitle("TUS simülasyonu")
            case "sayfa-ogrendiklerim": LearnedView(model: today) { learnedNow }
            case "sayfa-tarifler": RecipesSheet(model: life)
            case "sayfa-tarif": RecipeEditSheet(model: life, draft: life.recipes.first.map { RecipeDraft($0) } ?? RecipeDraft())
            default: if let p = life.state?.pieces.first { DrumPiecePage(model: life, id: p.id) }
            }
        }
    }
    #endif


    private var coachBrief: (day: String, brief: CoachBriefing.Brief)? {
        guard let day = today.day, let state = today.state, today.awayToday == nil else { return nil }
        let facts = today.coachFacts(day)
        let board = today.board()
        let items = board?.items ?? []
        let timed = state.planForm(on: day).showsTimes

        let night = Set(state.carriedStudy(on: day).map(\.id))
        let study = items.filter { today.isStudyTask($0.taskID) && ($0.state == .done || !night.contains($0.taskID.rawValue)) }
        let byNow = study.reduce(0) { $0 + max(0, min($1.range.end, today.nowMinute) - $1.range.start) }
        let meals = today.mealIDs
        let open = items.filter { $0.state != .done && !today.leftTheList($0.taskID) && !meals.contains($0.taskID.rawValue) }
        let made = CoachBriefing.make(.init(
            nowMinute: today.nowMinute, goal: today.dailyStudyGoal.minutes, studied: facts.studiedMinutes,
            plannedByNow: timed && board != nil ? byNow : nil, workoutDone: facts.workoutDone,
            weekWorkouts: facts.weekWorkouts, weekTarget: state.workoutDayTarget(facts.weekTarget, weekOf: day),
            drumsMinutes: life.state == nil ? nil : facts.drumsMinutes,
            openTitles: open.filter { $0.range.end <= today.nowMinute }.map { today.dashboardTitle($0.taskID) },
            fixedLines: today.fixedLines,
            next: open.first { $0.range.end > today.nowMinute }.map { today.dashboardTitle($0.taskID) },
            isoWeekday: day.isoWeekday, refusedSport: state.hasRefused(.workout, on: day),
            unavailableLater: DayDraft.unavailableWorkoutDays(after: day, in: state)))
        return (day.description, made)
    }

    static let checkInKey = "coach.checkIn.on", checkInLogKey = "coach.checkIn.sent"



    private static var checkInLog: [CoachCheckIn.Sent]? {


        guard UserDefaults.standard.object(forKey: checkInLogKey) != nil else { return [] }
        guard let data = UserDefaults.standard.data(forKey: checkInLogKey) else { return nil }
        return try? JSONDecoder().decode([CoachCheckIn.Sent].self, from: data)
    }









    private func checkInDue(minute: Int, stamp: Date, log: [CoachCheckIn.Sent]) -> (day: LocalDay, due: CoachCheckIn.Due)? {
        let defaults = UserDefaults.standard
        guard UIDevice.current.userInterfaceIdiom == .phone, defaults.object(forKey: Self.checkInKey) as? Bool ?? true,
              let day = today.day, let state = today.state, today.awayToday == nil, today.localConflict == nil,
              !state.hasRefused(.study, on: day),
              !deviceSync.enabled || (deviceSync.waiting.isEmpty && deviceSync.quarantined.isEmpty),
              study.syncHoldReason == nil, studyReading(day) != .unavailable, activeStudyTimer == nil,
              !illnessPause(on: day, now: stamp) else { return nil }






        guard let hisTimes = CoachCheckIn.calendarRanges(hisCalendar(on: day)) else { return nil }
        if NotificationCoordinator.quietHours?.contains(minuteOfDay: minute % 1440) == true { return nil }
        let board = today.board()



        let local: [Range<Int>]? = life.state.map { $0.heldRanges(on: day) }
        let fixed: [Range<Int>] = state.fixedBlocks(on: day).filter { $0.start < $0.end }.map { $0.start..<$0.end }
        let work: [Range<Int>] = (board?.items ?? []).filter { !today.isStudyTask($0.taskID) && $0.state != .done }
            .map { $0.range.start..<$0.range.end }
        guard let busy = CoachCheckIn.keptTimes(calendar: hisTimes, local: local, fixed: fixed, work: work),
              CoachCheckIn.isFree(minute, of: busy) else { return nil }
        let night = Set(state.carriedStudy(on: day).map(\.id))
        let lessons = (board?.items ?? []).filter { today.isStudyTask($0.taskID) && ($0.state == .done || !night.contains($0.taskID.rawValue)) }
        let byNow = lessons.reduce(0) { $0 + max(0, min($1.range.end, minute) - $1.range.start) }
        let later = lessons.filter { $0.state != .done }.reduce(0) { $0 + max(0, $1.range.end - max($1.range.start, minute)) }

        let lastEnd = studyReadings.stretches(study.workspace, on: [day])?[day]?.map(\.upperBound).filter { $0 <= minute }.max()

        let since = lastEnd.map { end in lessons.filter { $0.state != .done }.reduce(0) { $0 + max(0, min($1.range.end, minute) - max($1.range.start, end)) } }
        let timed = state.planForm(on: day).showsTimes && board != nil

        let rang = CoachCheckIn.justRang(minute, followUpOn: DailyNotifier.followUpOn)
        guard let due = CoachCheckIn.due(.init(
            nowMinute: minute, goal: today.dailyStudyGoal.minutes, studied: today.coachFacts(day).studiedMinutes,
            plannedByNow: !rang && timed ? byNow : nil, trend: weekTrend, lastStudyEnd: lastEnd, plannedLater: timed ? later : nil,
            plannedSinceLastStudy: !rang && timed ? since : nil, lateGoal: lateGoal(day)),
                                         day: day, sent: log) else { return nil }
        return (day, due)
    }








    private var coachCheckIn: CoachScreenModel.CheckIn? {
        guard let log = Self.checkInLog, let (day, due) = checkInDue(minute: today.nowMinute, stamp: Date(), log: log) else { return nil }
        let minute = today.nowMinute, defaults = UserDefaults.standard


        let token = UUID().uuidString
        return .init(id: due.id, noticed: due.noticed) {











            let stamp = Date()
            guard let now = Self.checkInLog, let at = CoachCheckIn.moment(stamp, in: .current),
                  at.day == day, (0...5).contains(at.minute - minute),
                  NotificationCoordinator.quietHours?.contains(minuteOfDay: at.minute % 1440) != true,
                  !now.contains(where: { $0.token == token }),
                  CoachCheckIn.mayReserve(due.id, day: day, minute: at.minute, sent: now),
                  CoachCheckIn.sameOffer(due, on: day, as: checkInDue(minute: at.minute, stamp: stamp, log: now)),
                  let data = try? JSONEncoder().encode(CoachCheckIn.adding(.init(day: day.description, minute: at.minute, id: due.id, token: token), to: now)) else { return false }
            defaults.set(data, forKey: Self.checkInLogKey)
            return true
        } back: {

            guard let now = Self.checkInLog, let rest = CoachCheckIn.removing(token: token, from: now),
                  let data = try? JSONEncoder().encode(rest) else { return }
            defaults.set(data, forKey: Self.checkInLogKey)
        }
    }


    private var notificationsScreen: some View {
        NotificationSettingsView { resyncAllNotifications(askPermission: true) }
    }

    private var dataScreen: some View {
        DataSafetyView(store: store,
            supportedSchema: PilotDocumentRules.supportedSchema,
            validators: PilotDocumentRules.validators,
            onDataChanged: { reload($0) },
            holdReason: { $0 == .study ? study.syncHoldReason : nil })
    }

    @ViewBuilder
    private var studyTab: some View {
        if let workspace = study.workspace {
            let shownGeneration = study.generation
            StudyPilotView(workspace: workspace, study: study, persist: { expected, updated in
                try study.save(expected: expected, candidate: updated, shownGeneration: shownGeneration)
            }, incoming: link.contentsDeliveries.map { (id: $0.id, book: $0.book, text: $0.text) },
               onIncomingHandled: { link.finishDelivery($0) },
               incomingDecks: link.cardDeliveries,
               onUnsavedInput: { study.formOpen = $0 },
               refresh: { await refreshAll() })
            .id(shownGeneration)
            .environment(\.browsedDay, life.isPast ? life.screenDay : nil)
            .environment(\.plannedStudyMinutes, today.plannedStudyMinutes)
            .environment(\.unplacedStudyMinutes, today.unplacedStudyMinutes)
            .environment(\.studyGoalsByDay, today.studyGoals(days: 14))
        } else {
            NavigationStack {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(Theme.warning)
                        .accessibilityHidden(true)
                    Text(study.loadProblem ?? "TUS kayıtları okunamadı.")
                        .multilineTextAlignment(.center)
                    Button("Diskteki kopyayı yeniden oku") { study.load() }
                        .buttonStyle(ThemePrimaryButtonStyle())
                    Text("Ayarlar › Veri ve yedek bölümünden geçerli bir yedek geri yüklenebilir.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
                .padding()
                .navigationTitle("TUS")

                .toolbar { ToolbarItem(placement: .topBarTrailing) { AppSettingsButton() } }
            }
        }
    }
}

private enum PilotTab: Hashable, CaseIterable {
    case today, study, life, coach, totals, notifications, data



    static let main: [PilotTab] = [.today, .study, .life, .totals, .coach]


    var settingsRoute: AppSettingsRoute? {
        switch self {
        case .notifications: return .notifications
        case .data: return .data
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .today: return "Bugün"
        case .study: return "TUS"
        case .life: return "Yaşam"
        case .coach: return "Koç"
        case .totals: return "İlerleme"
        case .notifications: return "Bildirimler"
        case .data: return "Veri ve yedek"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "sun.max"
        case .study: return "books.vertical"
        case .life: return "heart.text.square"
        case .coach: return "bubble.left.and.text.bubble.right"
        case .totals: return "chart.bar.xaxis"
        case .notifications: return "bell.badge"
        case .data: return "externaldrive"
        }
    }
}



private struct SoftAppear: ViewModifier {
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion || shown ? 1 : 0)
            .onAppear {
                if reduceMotion { shown = true }
                else { withAnimation(.easeOut(duration: 0.16)) { shown = true } }
            }
            .onDisappear { shown = false }
    }
}

private extension View {
    func softAppear() -> some View { modifier(SoftAppear()) }
}


private struct AdaptiveShell<Compact: View, Regular: View>: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ViewBuilder let compact: () -> Compact
    @ViewBuilder let regular: () -> Regular

    var body: some View {
        #if AYUMI_SHOTS
        let _ = ShotRoute.note("kabuk \(sizeClass == .compact ? "dar" : sizeClass == nil ? "bilinmiyor" : "geniş")")
        #endif
        if sizeClass == .compact { compact() } else { regular() }
    }
}
