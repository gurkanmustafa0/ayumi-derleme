import Foundation
import Observation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif


struct PilotCoachSink: CoachStateSink {
    let store: PilotFileStore

    let gate: WriteGate

    func save(_ data: Data, schemaVersion: Int) throws {
        try gate.save { try store.save(data, module: .coach, schemaVersion: schemaVersion) }
    }
}




@MainActor
@Observable
final class TodayScreenModel {
    private(set) var session: CoachPilotSession?

    private(set) var loadProblem: String?
    var message: String?
    private(set) var now = Date()





    var historyDay: LocalDay? = nil { didSet { if historyDay != oldValue { dayBrowsed(historyDay) } } }

    @ObservationIgnored var dayBrowsed: (LocalDay?) -> Void = { _ in }

    private let store: PilotFileStore

    init(store: PilotFileStore) {
        self.store = store
        deferredDay = UserDefaults.standard.string(forKey: Self.deferredKey)
        legacyVault = Self.openLegacyRoutine()
        load()
    }




    static let ownerName = "Kişi"

    var greeting: String {
        TodayText.greeting(hour: nowMinute / 60, name: Self.ownerName)
    }



    private(set) var quoteStep = UserDefaults.standard.integer(forKey: TodayScreenModel.quoteKey)
    private static let quoteKey = "today.quoteStep"

    var dailyLine: String? {
        TodayText.line(step: quoteStep &+ Int(now.timeIntervalSince1970 / 1800))
    }

    func nextQuote() {
        quoteStep = quoteStep &+ 1
        UserDefaults.standard.set(quoteStep, forKey: Self.quoteKey)
    }



    var timeZone: TimeZone { .current }



    var day: LocalDay? { planningDay(for: now)?.day }


    var nowMinute: Int { minute(of: now) }




    func minute(of date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return m < MinuteRange.rolloverMinute ? m + 24 * 60 : m
    }


    func date(atMinute minute: Int) -> Date {
        guard let start = dayStart else { return now }
        return start.addingTimeInterval(TimeInterval(minute * 60))
    }

    private var dayStart: Date? { planningDay(for: now)?.start }



    var dayDate: Date { dayStart ?? now }

    private func planningDay(for date: Date) -> (day: LocalDay, start: Date)? {
        guard let day = try? LocalDay(planningDayContaining: date, in: timeZone),
              let start = try? day.start(in: timeZone) else { return nil }
        return (day, start)
    }





    func refreshClock() {
        let next = Date()
        if Self.minuteStamp(next) != Self.minuteStamp(now) { now = next }


        if writeGate.isClosed { _ = confirmed() }
        applyRoutineIfNewDay()
    }

    nonisolated static func minuteStamp(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 / 60).rounded(.down))
    }






    func confirmed() -> Bool {
        do {
            let stored = try store.load(.coach, supportedSchema: CoachPilotState.schemaVersion)
            let fresh = try stored.map { try CoachPilotSession.decode($0.payload) } ?? CoachPilotState()
            if fresh != state { load() }

            if state == fresh { writeGate.open() }
            return state == fresh
        } catch { return false }
    }



    func matchesDisk() -> Bool {
        do {
            let stored = try store.load(.coach, supportedSchema: CoachPilotState.schemaVersion)
            let fresh = try stored.map { try CoachPilotSession.decode($0.payload) } ?? CoachPilotState()
            return state == fresh
        } catch { return false }
    }



    @ObservationIgnored let writeGate = WriteGate()

    func load() {
        do {
            if let stored = try store.load(.coach, supportedSchema: CoachPilotState.schemaVersion) {
                let state = try CoachPilotSession.decode(stored.payload)
                session = CoachPilotSession(state: state, sink: PilotCoachSink(store: store, gate: writeGate))
            } else {
                session = CoachPilotSession(state: CoachPilotState(), sink: PilotCoachSink(store: store, gate: writeGate))
            }
            loadProblem = nil


            routineDay = nil
        } catch {
            session = nil
            loadProblem = "Plan verisi okunamadı. Hiçbir kayıt silinmedi. Ayarlar'dan önceki kopyaya dönebilir veya yedekten geri yükleyebilirsin."
        }
    }



    var state: CoachPilotState? { session?.state }

    var dayType: DayType {
        guard let day, let state, let value = try? state.dayType(for: day) else { return .normal }
        return value
    }

    var level: PlanLevel {
        guard let day, let state, let value = try? state.level(for: day) else { return .b }
        return value
    }

    var tasks: [CoachPilotState.TaskRecord] {
        guard let day, let state else { return [] }
        return state.record(for: day).tasks
    }



    var tasksByImportance: [CoachPilotState.TaskRecord] {
        tasks.enumerated().sorted { a, b in
            a.element.priority != b.element.priority ? a.element.priority > b.element.priority : a.offset < b.offset
        }.map(\.element)
    }


    private var bottomPriority: Int {
        tasks.map(\.priority).min().map { max($0 - 1, -10_000) } ?? 10
    }


    @discardableResult
    func reorderTasks(_ ids: [UUID]) -> Bool {
        perform { s, day in s.reorderTasks(ids, on: day, operationID: Self.newOperation()) }
    }

    func board(activeTaskID: RecordID? = nil) -> TodayBoard? {
        guard let day, let state else { return nil }
        return try? state.board(for: day, nowMinute: nowMinute, activeTaskID: activeTaskID)
    }

    var acceptedPlan: DailyPlan? {
        guard let day, let state else { return nil }
        return try? state.shownPlan(for: day)
    }

    var canUndo: Bool {
        guard let day, let state else { return false }
        return !state.record(for: day).accepted.isEmpty
    }

    func title(_ id: RecordID) -> String {
        guard let day, let state else { return "İş" }
        return state.title(of: id, on: day) ?? "İş"
    }



    func setDay(type: DayType, level: PlanLevel?) {
        perform { s, day in s.setDayType(type, level: level, on: day, operationID: Self.newOperation()) }
    }


    @discardableResult


    func addTask(title: String, minutes: Int, priority: Int? = nil, tier: TaskTier, module: OwnerModule? = nil) -> Bool {
        let records = taskRecords(title: title, minutes: minutes, priority: priority, tier: tier, module: module)
        return perform { s, day in
            var changed = false
            for r in records { changed = try s.addTask(r, on: day, operationID: Self.newOperation()) || changed }
            return changed
        }
    }

    func addSuggestion(title: String, minutes: Int, module: OwnerModule, origin: UUID, madeAt: Date) -> Bool {
        let records = taskRecords(title: title, minutes: minutes, tier: .normal, module: module, origin: origin)
        return perform { state, day in
            guard (try? LocalDay(planningDayContaining: madeAt, in: .current)) == day else {
                throw CoachPilotError.dayChanged
            }
            return try state.addSuggestedTasks(records, on: day, origin: origin)
        }
    }

    private func taskRecords(title: String, minutes: Int, priority: Int? = nil, tier: TaskTier, module: OwnerModule? = nil, origin: UUID = UUID()) -> [CoachPilotState.TaskRecord] {


        let priority = priority ?? bottomPriority

        let (name, untimed) = UntimedWork.split(title)
        let module = module ?? TaskShaping.module(forTitle: name)
        let parts = module == .study && !untimed ? TaskShaping.blocks(for: minutes) : [minutes]


        let ids = WorkCode.partIDs(parts.count, origin: origin)



        let added = nowMinute
        return parts.enumerated().map { i, m in
            CoachPilotState.TaskRecord(id: ids[i], title: name, minutes: m, priority: priority, tier: tier, module: module,
                                       createdAt: added, untimed: untimed ? true : nil)
        }
    }


    func leftTheList(_ id: RecordID) -> Bool {
        guard let day, let input = state?.record(for: day).accepted.last?.input,
              input.tasks.contains(where: { $0.id == id.rawValue }) else { return false }
        return !tasks.contains { $0.id == id.rawValue }
    }


    func setDrumsGoal(_ minutes: Int) -> String? {
        let key = Self.matchKey("Bateri")
        message = nil
        if let i = routine.items.firstIndex(where: { Self.matchKey($0.task.title) == key }) {
            var next = routine
            next.items[i].task.minutes = minutes
            return saveRoutine(next) ? nil : (message ?? "Hedef kaydedilemedi.")
        }
        return addRoutine(title: "Bateri", minutes: minutes, priority: 5, tier: .normal, weekdays: DailyRoutine.everyDay, module: .life)
            ? nil : (message ?? "Hedef kaydedilemedi.")
    }


    func saveTheme(_ book: ThemeBook) -> String? {
        guard book != state?.theme else { return nil }
        message = nil
        let saved = perform { s, _ in try s.setTheme(book, operationID: Self.newOperation()) }
        return saved ? nil : (message ?? "Tema kaydedilemedi.")
    }

    @discardableResult
    func removeTask(_ id: RecordID) -> Bool {




        guard let markDay = day else { return false }
        let isRoutineCopy = routine.isRoutineTask(id.rawValue, on: markDay)
        return perform { s, today in
            guard today == markDay else { throw CoachPilotError.dayChanged }
            return s.removeTask(id, on: today, skippingRoutineCopy: isRoutineCopy, operationID: Self.newOperation())
        }
    }




    @discardableResult
    func removeTasks(_ ids: [RecordID]) -> Bool {
        guard let markDay = day, !ids.isEmpty else { return false }
        let copies = Set(ids.map(\.rawValue).filter { routine.isRoutineTask($0, on: markDay) })
        return perform { s, today in
            guard today == markDay else { throw CoachPilotError.dayChanged }
            return s.removeTasks(ids, on: today, routineCopies: copies, operationID: Self.newOperation())
        }
    }







    var routine: DailyRoutine {
        if let stored = state?.routine { return stored }
        return legacyVault.isLocked ? DailyRoutine() : legacyVault.routine
    }

    private var routineDay: LocalDay?

    private var applyingRoutine = false


    static let routineKey = LegacyRoutineMove.routineKey




    private var legacyVault = RoutineVault.open(nil)


    var routineVault: RoutineVault {
        if let stored = state?.routine { return RoutineVault.open(nil).saved(stored) }
        return legacyVault
    }
    var routineWarning: String? { routineVault.warning }

    private static func openLegacyRoutine() -> RoutineVault {
        LegacyRoutineMove.open(.standard)
    }








    private func migrateLegacyRoutine() {
        guard let session, let today = day else { return }
        let outcome = LegacyRoutineMove.run(.standard, vault: legacyVault, documentRoutine: session.state.routine,
                                            documentSkipped: session.state.routineSkipped, now: Date()) { device, marks in
            applyingRoutine = true
            defer { applyingRoutine = false }
            return perform { s, _ in
                s.adoptDeviceRoutine(device, skipped: marks, on: today, operationID: Self.newOperation())
            }
        }
        switch outcome {
        case .setAside: message = "Cihazdaki eski rutin kopyası kayıttakinden farklıydı; silinmedi, kenara alındı."
        case .unreadableMarks: message = "Eski \"bugün yok\" notları okunamadı; olduğu gibi duruyor, rutin taşınmadı."
        case .nothingToDo, .cleaned, .moved, .notSaved, .locked: break
        }
        if outcome.clearsVault { legacyVault = RoutineVault.open(nil) }
    }




    @discardableResult
    private func saveRoutine(_ next: DailyRoutine) -> Bool {
        guard !routineVault.isLocked else {
            message = routineVault.warning ?? "Kendiliğinden eklenen iş kaydedilemedi."
            return false
        }
        migrateLegacyRoutine()
        guard state?.routine != nil else {
            message = "Kendiliğinden eklenen iş kaydedilemedi; birazdan tekrar dene."
            return false
        }
        var change: CoachPilotState.RoutineChange?
        let saved = perform { s, today in
            change = try s.setRoutine(next, today: today, operationID: Self.newOperation())
            return change != nil
        }
        guard saved, let change, !change.removedTomorrow.isEmpty else { return saved }
        var names: [String] = []
        for t in change.removedTomorrow where !names.contains(t.title) { names.append(t.title) }
        message = "Önceden yazılmış günlerin listesinden de çıktı: \(names.joined(separator: ", "))."
            + (change.tomorrowPlanStale ? " O günün planı artık güncel değil; günü gelince Bugün'den yenile." : "")
        syncPlanNotifications(askPermission: false)
        return saved
    }

    private func skipped(on day: LocalDay) -> Set<UUID> {
        state?.skippedCopies(on: day) ?? []
    }

    func isRoutineTask(_ id: UUID) -> Bool {
        guard let day else { return false }
        return routine.isRoutineTask(id, on: day)
    }




    @discardableResult
    func addRoutine(title: String, minutes: Int, priority: Int, tier: TaskTier, weekdays: [Int],
                    module: OwnerModule? = nil, monthDay: Int? = nil, weekly: Int? = nil) -> Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            message = "İşin adı boş olamaz."
            return false
        }
        guard (1...(24 * 60)).contains(minutes) else {
            message = "Süre 1 dakika ile 24 saat arasında olmalı."
            return false
        }
        let task = CoachPilotState.TaskRecord(id: UUID(), title: name, minutes: minutes, priority: priority,
                                              tier: tier, module: module ?? TaskShaping.module(forTitle: name))
        let item = DailyRoutine.Item(task: task, weekdays: weekdays, monthDay: monthDay, weekly: weekly)
        guard !item.weekdays.isEmpty || item.monthDay != nil || item.weekly != nil else {
            message = "En az bir gün seç."
            return false
        }
        guard !routineVault.isLocked else {
            message = routineVault.warning
            return false
        }
        guard routine.items.count < CoachPilotState.routineItemLimit else {
            message = "Kendiliğinden eklenen iş sayısı sınıra geldi; birini kaldır."
            return false
        }
        migrateLegacyRoutine()
        guard state?.routine != nil else {
            message = "Kendiliğinden eklenen iş kaydedilemedi; birazdan tekrar dene."
            return false
        }
        var next = routine
        next.items.append(item)



        let added = nowMinute
        let copies = (day.map { DailyRoutine(items: [item]).due(on: $0, skip: Set(tasks.map(\.id))) } ?? []).map { c in
            var t = c
            t.createdAt = added
            return t
        }
        let today = day
        let saved = perform { s, d in
            guard d == today || today == nil else { return false }
            var changed = try s.setRoutine(next, operationID: Self.newOperation())

            changed = try s.addRoutineCopies(copies, on: d, operationID: Self.newOperation()) || changed
            return changed
        }
        if !saved, message == nil { message = "Kendiliğinden eklenen iş kaydedilemedi. Tekrar dene." }
        return saved
    }





    @discardableResult
    func removeRoutine(_ id: UUID) -> Bool {
        var next = routine
        next.items.removeAll { $0.id == id }
        return saveRoutine(next)
    }



    @ObservationIgnored var routineMayStart: () -> Bool = { true }

    private func applyRoutineIfNewDay() {
        guard let day, day != routineDay, !applyingRoutine, routineMayStart() else { return }
        migrateLegacyRoutine()


        guard session?.state.routine != nil || legacyVault.isLocked else { return }
        applyOwnerDefaults()
        applyRoutine()
    }





    private func applyRoutine() {
        guard !routineVault.isLocked else { return }
        guard let day, session != nil, !routine.items.isEmpty else {
            if session != nil { routineDay = day }
            return
        }
        applyingRoutine = true
        defer { applyingRoutine = false }
        let skip = skipped(on: day).union(tasks.map(\.id))
        let due = state.map { $0.withoutDrumsCopies(routine.due(on: day, skip: skip), on: day) } ?? routine.due(on: day, skip: skip)


        var failed = false
        if !due.isEmpty {
            let added = perform { s, d in
                guard d == day else { return false }
                return try s.addRoutineCopies(due, on: d, operationID: Self.newOperation())
            }
            failed = !added
        }
        if failed {
            routineDay = nil
            message = "Kendiliğinden eklenen işlerden biri kaydedilemedi; birazdan yeniden denenecek."
        } else {
            routineDay = day
        }
    }




    var habitsToday: [CoachPilotState.HabitDay] {
        guard let day, let state else { return [] }
        return state.habits(on: day)
    }


    var flexHabitsToday: [CoachPilotState.HabitDay] {
        guard let day, let state else { return [] }
        return state.flexibleHabits(on: day)
    }



    @discardableResult
    func logHabit(_ id: UUID, minutes: Int) -> Bool {
        guard CoachPilotState.habitLogMinutes.contains(minutes) else {
            message = "Süre 1 dakika ile 12 saat arasında olmalı."
            return false
        }



        return perform { s, day in
            let operation = Self.newOperation()
            return try s.logHabit(id, minutes: minutes, on: day, id: operation.rawValue, operationID: operation)
        }
    }


    @discardableResult
    func removeHabitLog(_ id: UUID) -> Bool {
        perform { s, day in s.removeHabitLog(id, on: day, operationID: Self.newOperation()) }
    }

    var isBadDay: Bool {
        guard let day, let state else { return false }
        return state.isBadDay(day)
    }


    var hasMinimums: Bool {
        habitsToday.contains { $0.item.habit?.minimum != nil }
    }





    func toggleBadDay() {
        let on = isBadDay
        let changed = perform { s, day in
            on ? s.endBadDay(on: day, operationID: Self.newOperation())
               : s.startBadDay(on: day, operationID: Self.newOperation())
        }
        if changed, hasAcceptedPlan, listChanges != nil { previewRequested = true }
        syncPlanNotifications(askPermission: false)
    }



    var previewRequested = false

    private var hasAcceptedPlan: Bool {
        guard let day, let state else { return false }
        return !state.record(for: day).accepted.isEmpty
    }


    func markHabitDone(_ id: UUID) {
        let now = nowMinute
        perform { s, day in s.markHabitDone(id, on: day, nowMinute: now, operationID: Self.newOperation()) }
        syncPlanNotifications(askPermission: false)
    }

    func canUndoHabit(_ id: UUID) -> Bool {
        guard let day, let state else { return false }
        return state.canUndoHabit(id, on: day)
    }




    func undoHabitDone(_ id: UUID) {
        perform { s, day in s.undoHabitDone(id, on: day, operationID: Self.newOperation()) }
        syncPlanNotifications(askPermission: false)
    }


    @discardableResult
    func saveHabit(_ habit: DailyRoutine.Habit?, for itemID: UUID) -> Bool {
        guard !routineVault.isLocked else {
            message = routineVault.warning
            return false
        }
        do { _ = try habit?.cleaned() } catch {
            message = "Yazılar en çok \(DailyRoutine.Habit.textLimit) harf olabilir (“sonra” yazısı \(DailyRoutine.Habit.anchorLimit)); alt sınırın bir süresi olmalı."
            return false
        }
        migrateLegacyRoutine()
        guard state?.routine != nil else {
            message = "Kaydedilemedi; birazdan tekrar dene."
            return false
        }

        perform { s, day in try s.setHabit(habit, for: itemID, on: day, operationID: Self.newOperation()) }
        syncPlanNotifications(askPermission: false)
        return message == nil
    }



    var goalBook: CoachPilotState.GoalBook {
        state?.goals ?? CoachPilotState.GoalBook()
    }

    @discardableResult
    func setLongTermGoals(_ goals: [CoachPilotState.LongTermGoal], expecting: [CoachPilotState.LongTermGoal]? = nil) -> Bool {
        let operation = Self.newOperation()
        perform { s, _ in try s.setLongTermGoals(goals, expecting: expecting, operationID: operation) }
        return message == nil
    }

    @discardableResult
    func startPeriod(goals: [CoachPilotState.PeriodGoal], start: Date? = nil, end: Date? = nil) -> Bool {
        let tz = TimeZone.current
        let first = start.flatMap { try? LocalDay(containing: $0, in: tz) }
        let last = end.flatMap { try? LocalDay(containing: $0, in: tz) }
        perform { s, day in try s.startPeriod(on: first ?? day, end: last, goals: goals, operationID: Self.newOperation()) }
        return message == nil
    }




    func fixedMark(_ id: RecordID) -> CoachPilotState.FixedMark? {
        guard let state, let day else { return nil }
        return state.fixedMark(id.rawValue, on: day)
    }







    @discardableResult
    func confirmEarlyFixed(_ asked: CoachPilotState.BlockRecord, askedOn: LocalDay) -> Bool {


        guard confirmed() else {
            message = "Kayıt okunamadı, işaretlenmedi. Tekrar dene."
            return false
        }




        return markFixed(RecordID(asked.id), .done, shownOn: askedOn) { s, today in
            s.fixedMark(asked.id, on: today) == nil
                && (s.settings.everyDay.filter { $0.isOn(today) } + s.record(for: today).fixed).contains(asked)
        }
    }

    @discardableResult
    func markFixed(_ id: RecordID, _ mark: CoachPilotState.FixedMark?, shownOn: LocalDay? = nil,
                   onlyIf still: ((CoachPilotState, LocalDay) -> Bool)? = nil) -> Bool {



        guard let shownDay = shownOn ?? day else { return false }
        let wasDone = fixedMark(id) == .done
        let block = fixedBlock(id)?.block


        var written = false
        let saved = perform { s, today in
            guard today == shownDay else { throw CoachPilotError.dayChanged }
            if let still, !still(s, today) { throw CoachPilotError.invalidRecord("earlyTick") }
            written = try s.markFixed(id.rawValue, mark, shownDay: shownDay, on: today, operationID: Self.newOperation())
            return written
        } && written
        if saved, wasDone != (mark == .done), let block { fixedDoneChanged(block, mark == .done, shownDay) }
        if saved { syncPlanNotifications(askPermission: false) }
        return saved
    }





    @discardableResult
    func markTrainingFromWorkout(expectedDay: LocalDay) -> Bool {
        guard let day, day == expectedDay, state?.trainingBlockToMark(on: day) != nil else { return false }
        let shown = message
        let saved = perform { s, d in
            guard d == expectedDay else { return false }
            return s.markTrainingFromWorkout(on: d, operationID: Self.newOperation())
        }

        message = saved ? shown : "Yaşam'daki spor Bugün'deki antrenmana işlenemedi; elle işaretle."
        if saved { syncPlanNotifications(askPermission: false) }
        return saved
    }



    var startProblem: String?
    @ObservationIgnored var studyTimerRunning: () -> Bool = { false }



    @ObservationIgnored var fixedDoneChanged: (CoachPilotState.BlockRecord, Bool, LocalDay) -> Void = { _, _, _ in }


    @ObservationIgnored var studyTimers: () -> [(session: UUID, startedAt: Date, running: Bool, names: [String],
                                                 topic: String?)] = { [] }


    private(set) var lessonOffer: LessonOffer?
    @ObservationIgnored private var refusedOffers = Set<UUID>()
    @ObservationIgnored private var lessonNoteShown: UUID?






    func followStudyTimer() { followStudyTimer(confirmed: nil) }


    func acceptLessonOffer() {
        guard let offer = lessonOffer else { return }
        lessonOffer = nil
        followStudyTimer(confirmed: offer)
    }

    func refuseLessonOffer() {
        guard let offer = lessonOffer else { return }
        refusedOffers.insert(offer.session)
        lessonOffer = nil
    }

    private func followStudyTimer(confirmed: LessonOffer?) {
        guard var session, let day else { lessonOffer = nil; return }
        let timers = studyTimers().filter { planningDay(of: $0.startedAt) == day }
        guard let open = timers.filter({ $0.running }).max(by: { $0.startedAt < $1.startedAt }),
              confirmed == nil || confirmed?.session == open.session else { lessonOffer = nil; return }
        let start = minute(of: open.startedAt), now = nowMinute
        if lessonOffer?.session != open.session { lessonOffer = nil }


        if let shown = lessonOffer, !session.state.lessonOfferStands(shown, nowMinute: now, on: day) {
            lessonOffer = nil
        }
        guard confirmed != nil || (0...CoachPilotState.lessonStartFreshness).contains(now - start) else { return }
        let others = timers.filter { $0.session != open.session }.map { minute(of: $0.startedAt) }
        let calendar = calendarBusy
        var result = LessonFollow.unchanged
        do {
            try session.apply {
                result = try $0.followStudyTimer(session: open.session, timerStart: start, timerNames: open.names,
                                                 timerTopic: open.topic, otherTimerStarts: others, nowMinute: now, on: day,
                                                 calendar: calendar, confirmed: confirmed)
                return result == .moved
            }
        } catch {



            if writeGate.isClosed { _ = self.confirmed() }
            return
        }
        switch result {
        case .moved:
            lessonOffer = nil
            self.session = session
            syncPlanNotifications(askPermission: false)
        case .offer(let offer):
            if !refusedOffers.contains(offer.session) { lessonOffer = offer }
        case .blocked(let note):
            lessonOffer = nil

            if lessonNoteShown != open.session || confirmed != nil { message = note }
            lessonNoteShown = open.session
        case .unchanged:

            lessonOffer = nil
        }
    }


    func fixedBlock(_ id: RecordID) -> (block: CoachPilotState.BlockRecord, everyDay: Bool)? {
        guard let day, let state else { return nil }
        if let b = state.record(for: day).fixed.first(where: { $0.id == id.rawValue }) { return (b, false) }
        if let b = state.settings.everyDay.first(where: { $0.id == id.rawValue }) { return (b, true) }
        return nil
    }



    @discardableResult
    func saveFixed(_ block: CoachPilotState.BlockRecord, everyDay: Bool) -> Bool {
        if everyDay {
            guard var s = state?.settings, let i = s.everyDay.firstIndex(where: { $0.id == block.id }) else { return false }
            s.everyDay[i] = block
            perform { st, _ in try st.updateSettings(s, operationID: Self.newOperation()) }
        } else {
            perform { st, day in try st.addFixedBlock(block, on: day, operationID: Self.newOperation()) }
        }
        syncPlanNotifications(askPermission: false)
        return message == nil
    }




    @discardableResult
    func makeFixedWeekly(_ block: CoachPilotState.BlockRecord, from markDay: LocalDay) -> Bool {
        guard var s = state?.settings else { return false }
        var weekly = block
        weekly.weekdays = [markDay.isoWeekday]
        s.everyDay.removeAll { $0.id == block.id }
        s.everyDay.append(weekly)
        perform { st, today in

            guard today == markDay, st.record(for: today).fixed.contains(where: { $0.id == block.id }) else {
                throw CoachPilotError.dayChanged
            }


            let saved = try st.updateSettings(s, operationID: Self.newOperation())
            _ = st.removeFixedBlock(block.id, on: today, operationID: Self.newOperation())
            return saved
        }
        syncPlanNotifications(askPermission: false)
        return message == nil
    }

    @discardableResult
    func removeFixed(_ id: UUID, everyDay: Bool) -> Bool {
        if everyDay {
            guard var s = state?.settings else { return false }
            s.everyDay.removeAll { $0.id == id }
            perform { st, _ in try st.updateSettings(s, operationID: Self.newOperation()) }
        } else {
            perform { st, day in st.removeFixedBlock(id, on: day, operationID: Self.newOperation()) }
        }
        syncPlanNotifications(askPermission: false)
        return message == nil
    }


    @discardableResult
    func correctDone(_ id: RecordID, start: Int, end: Int) -> Bool {
        written { s, day in try s.correctDone(id, start: start, end: end, on: day, operationID: Self.newOperation()) }
    }




    func written(_ change: @escaping (inout CoachPilotState, LocalDay) throws -> Bool) -> Bool {
        let before = writes
        guard perform(change) else { return false }
        guard writes.changed > before.changed else {
            message = "Kayıt değişmedi: iş zaten bu durumdaydı ya da artık listede değil. Listeyi kontrol et."
            return false
        }
        return true
    }



    var awayToday: CoachPilotState.AwayDays? { day.flatMap { state?.away(on: $0) } }
    var awayList: [CoachPilotState.AwayDays] { state?.away ?? [] }

    @discardableResult
    func markAway(start: Date, end: Date, note: String) -> Bool {
        let tz = TimeZone.current
        guard let first = try? LocalDay(containing: start, in: tz), let last = try? LocalDay(containing: end, in: tz),
              last >= first, CoachPilotState.awayLengths.contains(last.days(since: first) + 1) else {
            message = "Tatil 1 ile 90 gün arası olabilir."; return false
        }
        perform { s, _ in try s.markAway(start: first, end: last, note: note, operationID: Self.newOperation()) }
        syncPlanNotifications(askPermission: false)
        return message == nil
    }

    func unmarkAway(_ id: UUID) {
        perform { s, _ in try s.unmarkAway(id: id, operationID: Self.newOperation()) }
        syncPlanNotifications(askPermission: false)
    }


    @discardableResult
    func setPeriodDays(start: Date, end: Date) -> Bool {
        let tz = TimeZone.current
        guard let first = try? LocalDay(containing: start, in: tz), let last = try? LocalDay(containing: end, in: tz),
              CoachPilotState.periodLengths.contains(last.days(since: first) + 1) else {
            message = "Dönem en az 7 gün, en çok 1 yıl olabilir."; return false
        }
        perform { s, _ in try s.setPeriodDays(start: first, end: last, operationID: Self.newOperation()) }
        return message == nil
    }

    @discardableResult
    func setPeriodGoals(_ goals: [CoachPilotState.PeriodGoal]) -> Bool {
        perform { s, _ in try s.setPeriodGoals(goals, operationID: Self.newOperation()) }
        return message == nil
    }


    @discardableResult
    func closePeriod(note: String?, results: CoachPilotState.PeriodResults) -> Bool {
        perform { s, day in try s.closePeriod(note: note, results: results, on: day, operationID: Self.newOperation()) }
        return message == nil
    }

    var fixedBlocks: [CoachPilotState.BlockRecord] {
        guard let day, let state else { return [] }
        return state.record(for: day).fixed
    }



    func saveSettings(_ settings: CoachPilotState.Settings, todayFixed: [CoachPilotState.BlockRecord]) {
        perform { s, day in try s.updateSettings(settings, todayFixed: todayFixed, on: day, operationID: Self.newOperation()) }
        syncPlanNotifications(askPermission: false)
    }



    var listChanges: CoachPilotState.ListChanges? {

        guard carriedEnd == nil else { return nil }
        guard let day, let state, let c = state.listChanges(for: day, calendar: calendarBusy), !c.isEmpty else { return nil }
        return c
    }


    static func listChangeLine(_ c: CoachPilotState.ListChanges) -> String {
        var parts: [String] = []
        if !c.added.isEmpty {
            let names = c.added.prefix(3).map(\.title).joined(separator: ", ")
            parts.append("\(c.added.count) yeni iş (\(names)\(c.added.count > 3 ? "…" : ""))")
        }
        if c.removed > 0 { parts.append("\(c.removed) iş listeden çıktı") }
        if c.changed > 0 { parts.append("\(c.changed) değişiklik") }
        var text = parts.isEmpty ? "" : parts.joined(separator: ", ") + " plana henüz yerleşmedi."
        if c.calendarClashes > 0 {
            let line = "Takvimdeki yeni bir etkinlik planlı \(c.calendarClashes) işin saatine denk geliyor."
            text = text.isEmpty ? line : text + " " + line
        }
        return text
    }





    private(set) var calendarEvents: [CalendarEvent] = []


    @ObservationIgnored private var deferredCalendar: [CalendarEvent]?

    func setCalendarEvents(_ events: [CalendarEvent]) {
        if previewOpen {
            deferredCalendar = events
            return
        }
        if events != calendarEvents { calendarEvents = events }
    }


    var calendarBusy: CalendarBusy {
        guard let day else { return .none }
        return calendarBusy(on: day)
    }



    @ObservationIgnored var laterEvents: ((LocalDay) -> [CalendarEvent])?

    func calendarBusy(after day: LocalDay) -> CalendarBusy {
        (try? day.adding(days: 1)).map { calendarBusy(on: $0) } ?? .none
    }

    @ObservationIgnored var localReservations: (LocalDay) -> [CalendarBusy.Entry] = { _ in [] }
    @ObservationIgnored var confirmEventSource: () -> Bool = { true }
    @ObservationIgnored var eventQuestions: (LocalDay, Bool) -> [String] = { _, _ in [] }

    var appleCalendar: CalendarBusy {
        guard let day else { return .none }
        return appleCalendar(on: day)
    }

    func calendarBusy(on day: LocalDay) -> CalendarBusy {
        appleCalendar(on: day).reserving(localReservations(day))
    }

    func appleCalendar(on day: LocalDay) -> CalendarBusy {
        if let today = self.day, let tomorrow = try? today.adding(days: 1), day > tomorrow {
            return CalendarBusy(events: laterEvents?(day) ?? [], day: day, timeZone: timeZone)
        }
        guard !calendarEvents.isEmpty else { return .none }
        return CalendarBusy(events: calendarEvents, day: day, timeZone: timeZone)
    }



    func calendarLines(showTitles: Bool) -> [String] {
        let busy = calendarBusy
        guard !busy.isEmpty, let s = state?.settings,
              let window = try? MinuteRange(start: s.windowStart, end: s.windowEnd) else { return [] }
        let questions = day.map { eventQuestions($0, showTitles) } ?? []
        return questions + busy.coachLines(in: window, showTitles: showTitles)
    }


    var calendarPlanItems: [CalendarWriteItem] {
        guard let day, let state else { return [] }
        return state.calendarItems(on: day, timeZone: timeZone)
    }


    func calendarItem(for item: TodayItem) -> CalendarWriteItem? {
        guard let day, let state else { return nil }
        return state.calendarItem(taskID: item.taskID, range: item.range, on: day, timeZone: timeZone)
    }

    var unfinishedOffer: [CoachPilotState.CarryCandidate] {
        guard let day, let state else { return [] }
        return state.unfinished(before: day)
    }

    func carryOver(_ ids: Set<UUID>) {
        let added = nowMinute
        perform { s, day in s.carryOver(ids, to: day, nowMinute: added, operationID: Self.newOperation()) }
    }



    func dismissLeftovers(_ ids: Set<UUID>) {
        perform { s, day in s.dismissLeftovers(ids, on: day, operationID: Self.newOperation()) }
    }











    @discardableResult
    func applyRecordedWork(_ recorded: [CoachPilotState.ActivityRecorded], for workDay: LocalDay,
                           takeBack: Bool = false) -> Bool {
        if previewOpen {
            deferredWork = (recorded, workDay, takeBack || (deferredWork?.takeBack ?? false))
            return false
        }
        refreshClock()
        guard let day, day == workDay, let state else { return false }
        let now = nowMinute
        func back(_ r: CoachPilotState.ActivityRecorded) -> Bool { takeBack && r.kind != .study }


        let tus = recorded.contains { $0.kind == .study }
        let facts = tus ? coachFacts(day) : nil
        guard recorded.contains(where: {
            !state.activityChange($0, on: day, nowMinute: now, facts: facts).isEmpty(takeBack: back($0))
        }) || facts.map({ !state.nightTicks($0, on: day, nowMinute: now).isEmpty }) == true else { return false }
        let shown = message
        let saved = perform { s, d in
            guard d == workDay else { return false }
            var changed = facts.map { s.applyNightTicks($0, on: d, nowMinute: now, operationID: Self.newOperation()) } ?? false
            for r in recorded {
                changed = s.applyActivity(r, on: d, nowMinute: now, takeBack: back(r), facts: facts,
                                          operationID: Self.newOperation()) || changed
            }
            return changed
        }

        message = saved ? shown : "Yaptığın iş plana işlenemedi; bir sonraki kayıtta yeniden denenecek."
        if saved { syncPlanNotifications(askPermission: false) }
        return saved
    }


    func linkTimer(_ session: UUID, to id: RecordID) {
        let shown = message
        if perform({ s, d in s.linkTimer(session, to: id.rawValue, on: d, operationID: Self.newOperation()) }) { message = shown }
    }




    func refreshNight() {
        guard !previewOpen, let day, let state, state.record(for: day).studyNight != nil else { return }
        let facts = coachFacts(day)
        var trial = state
        guard trial.refreshNight(facts, on: day, operationID: Self.newOperation()) else { return }
        let shown = message
        perform { s, d in d == day && s.refreshNight(facts, on: d, operationID: Self.newOperation()) }
        message = shown
    }



    @ObservationIgnored var previewOpen = false {
        didSet {
            guard oldValue, !previewOpen else { return }
            if let events = deferredCalendar {
                deferredCalendar = nil
                setCalendarEvents(events)
            }
            guard let work = deferredWork else { return }
            deferredWork = nil
            applyRecordedWork(work.recorded, for: work.day, takeBack: work.takeBack)
            if work.recorded.contains(where: { $0.kind == .study }) { refreshNight() }
        }
    }
    @ObservationIgnored private var deferredWork: (recorded: [CoachPilotState.ActivityRecorded], day: LocalDay,
                                                   takeBack: Bool)?



    func unmarkDone(_ id: RecordID) {


        var back: AheadPlan.LifeDone?
        let undone = perform { s, day in
            back = s.aheadLifeTakeBack(id.rawValue, on: day, today: day)
            return s.unmarkDone(id, on: day, operationID: Self.newOperation())
        }
        if undone, let back { aheadLifeUndone(back) }
        syncPlanNotifications(askPermission: false)
    }


    var autoTickedIDs: Set<UUID> {
        guard let day, let state else { return [] }
        return state.autoTicked(on: day)
    }


    struct ShownPreview {
        let day: LocalDay
        let input: CoachPilotState.InputRecord
        let plan: DailyPlan
        let diff: PlanDiff?
    }

    func makePreview() -> ShownPreview? {
        refreshClock()
        guard let day, let state, let input = try? state.previewInput(for: day, nowMinute: nowMinute, calendar: calendarBusy),
              let built = try? state.preview(of: input, on: day) else { return nil }
        return ShownPreview(day: day, input: input, plan: built.plan, diff: built.diff)
    }





    func eventsChanged(_ dates: [LocalDay]) -> String? {
        refreshClock()
        guard let today = day, confirmed(), confirmEventSource() else {
            return "Etkinlik değişti. Güncel plan okunamadığı için saatler yenilenemedi."
        }
        let affected = dates.filter { $0 >= today }
        guard !affected.isEmpty else { return nil }
        let running = studyTimerRunning()
        let now = nowMinute
        let calendars = affected.map { ($0, calendarBusy(on: $0)) }
        var warnings: [String] = []
        let ok = perform { state, current in
            guard today == current else { throw CoachPilotError.dayChanged }
            var changed = false
            for (target, busy) in calendars {
                let result = try state.replanForEvent(on: target,
                    nowMinute: target == today ? now : CoachPilotState.aheadNowMinute,
                    calendar: busy, timerRunning: running && target == today,
                    operationID: Self.newOperation(), revisionID: RevisionID(UUID()))
                switch result {
                case .unchanged: break
                case .decision(let reason): warnings.append(TodayText.recordDay(target.description) + " · " + reason)
                case .changed(let count):
                    changed = true
                    if count > 0 { warnings.append("\(TodayText.recordDay(target.description)) · \(count) iş sığmadı. Listede korudum.") }
                }
            }
            return changed
        }
        guard ok else { return "Etkinlik değişti ama plan güncellenemedi. Bugün ekranından planı kontrol et." }
        syncPlanNotifications(askPermission: false)
        return warnings.isEmpty ? nil : warnings.joined(separator: "\n")
    }

    var localConflict: String? {
        guard let day, let state else { return nil }
        let busy = calendarBusy
        guard !busy.reservations.isEmpty,
              let input = try? state.previewInput(for: day, nowMinute: nowMinute, calendar: busy) else { return nil }
        return busy.reservationConflict(in: input, fixed: state.fixedBlocks(on: day).filter { state.fixedMark($0.id, on: day) == nil })
    }

    func accept(_ shown: ShownPreview) -> Bool {
        guard confirmEventSource() else { message = "Etkinlikler okunamadı. Planı yeniden aç."; return false }
        if let conflict = localConflict { message = conflict; return false }


        let busy = calendarBusy
        perform { s, today in
            try s.accept(shown.input, shownOn: shown.day, today: today,
                         operationID: Self.newOperation(), revisionID: RevisionID(UUID()), calendar: busy)
        }
        let saved = message == nil
        if saved { syncPlanNotifications(askPermission: true) }
        return saved
    }





    struct DayProposal: Identifiable {
        let id = UUID()
        let day: LocalDay
        var draft: DayDraft
        let input: CoachPilotState.InputRecord
        let plan: DailyPlan
        let diff: PlanDiff?
        let titles: [UUID: String]
        let studyIDs: Set<UUID>
        var morningRoutineChoices: [MorningRoutineTimingChoice] = []



        var ahead = false


        var routineCopies: [CoachPilotState.TaskRecord] = []


        var fittedStudy: Int? = nil

        var question: String? = nil

        var form: PlanForm { draft.patch?.form ?? .timed }
        let routineOperation = OperationID(UUID())
        let draftOperation = OperationID(UUID())
        let acceptOperation = OperationID(UUID())
        let revision = RevisionID(UUID())

        func title(_ id: RecordID) -> String { titles[id.rawValue] ?? "İş" }
        var studyMinutes: Int {
            plan.items.filter { studyIDs.contains($0.taskID.rawValue) }.reduce(0) { $0 + $1.range.duration }
        }


        var shortfallLine: String? {
            guard let fittedStudy else { return nil }
            return TodayText.studyShortfall(goal: draft.studyGoal, fitted: fittedStudy, ahead: ahead)
        }
    }


    func planningDay(of date: Date) -> LocalDay? { planningDay(for: date)?.day }















    func propose(_ intent: DayIntent, madeAt: Date, ownerText: String, expectedDay: LocalDay? = nil,
                 replacingEarlierPlan: Bool = false, fromClaude: Bool = false,
                 writtenByCoach: Bool = false) -> DayProposal? {
        refreshClock()
        guard let day, let state else { message = "Plan şu an hazırlanamıyor."; return nil }
        let said: LocalDay?
        do {
            said = try intent.laterDay(saidOn: planningDay(of: madeAt) ?? day,
                                       ownerText: fromClaude ? "" : ownerText)
        } catch {
            message = intent.unresolvedDateWarning(today: day)
            return nil
        }
        if let expectedDay, !intent.matchesCommandDay(expectedDay) {
            message = "Plan ile komut farklı günleri gösteriyor. Plan uygulanmadı."
            return nil
        }
        let expectedDay = expectedDay ?? said
        if let expectedDay, expectedDay != day {
            if let warning = CoachPilotState.planDateWarning(for: expectedDay, today: day) {
                message = warning
                return nil
            }
            do {
                let proposal = try buildAhead(intent, day: expectedDay, state: state, ownerText: ownerText,
                                              replacingEarlierPlan: replacingEarlierPlan,
                                              fromClaude: fromClaude, writtenByCoach: writtenByCoach)
                message = nil
                return proposal
            } catch is DayIntent.Problem {
                message = "Koçun anladığı gün okunamadı (saat ya da süre hatalı). Gününü bir daha yazar mısın?"
            } catch {
                message = "O günün planı hazırlanamadı. Bir daha gönderir misin?"
            }
            return nil
        }
        guard planningDay(of: madeAt) == day else {
            message = "Bu plan önceki günün konuşmasından; bugün için koça yeniden yaz."
            return nil
        }
        do {
            let proposal = try buildProposal(intent, day: day, state: state, ownerText: ownerText,
                                             replacingEarlierPlan: replacingEarlierPlan,
                                             fromClaude: fromClaude, writtenByCoach: writtenByCoach)
            message = nil
            return proposal
        } catch is DayIntent.Problem {
            message = "Koçun anladığı gün okunamadı (saat ya da süre hatalı). Gününü bir daha yazar mısın?"
        } catch {
            message = "Plan hazırlanamadı. Gününü bir daha yazar mısın?"
        }
        return nil
    }


    struct WrittenReservationConflict: Error { let reason: String }

    func previewWritten(_ text: String, for date: LocalDay) throws -> DayProposal? {
        refreshClock()
        guard day == date, let state else { return nil }
        let intent = try WrittenPlan.parse(text, nowMinute: nowMinute)
        let busy = calendarBusy
        let draft = try intent.draft(on: date, in: state, nowMinute: nowMinute, ownerText: text,
                                     studyTimerRunning: studyTimerRunning(), calendar: busy)
        guard draft.unmet.isEmpty, draft.blockingConflict == nil, draft.removingBlocks.isEmpty,
              draft.skippingFixed.isEmpty, draft.replacing.isEmpty, draft.dropping.isEmpty else { return nil }
        let shown = try state.previewing(draft, on: date, nowMinute: nowMinute, calendar: busy)
        let active = state.fixedBlocks(on: date).filter { state.fixedMark($0.id, on: date) == nil }
        if let reason = busy.reservationConflict(in: shown.input, fixed: active) {
            throw WrittenReservationConflict(reason: reason)
        }
        guard shown.plan.conflicts.isEmpty else { return nil }
        let names = Dictionary(shown.input.tasks.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        let study = Set(shown.input.tasks.filter { $0.module == "study" }.map(\.id))
        for task in intent.tasks {
            guard let start = task.start, let minute = try? DayIntent.minute(start),
                  shown.plan.items.contains(where: { item in
                      let id = item.taskID.rawValue
                      return study.contains(id) && names[id] == task.title && item.range.start == minute
                          && item.range.duration == task.minutes
                  }) else { return nil }
        }
        for block in intent.fixed {
            let start = try DayIntent.minute(block.start), end = try DayIntent.minute(block.end)
            guard shown.input.fixed.contains(where: { $0.title == block.title && $0.start == start && $0.end == end }),
                  !busy.entries.contains(where: { $0.start < end && start < $0.end }),
                  !state.fixedBlocks(on: date).contains(where: { $0.start < end && start < $0.end
                      && !($0.start == start && $0.end == end && $0.title == block.title) }) else { return nil }
        }
        return DayProposal(day: date, draft: draft, input: shown.input, plan: shown.plan,
                           diff: shown.diff, titles: names, studyIDs: study)
    }






    func previewDay(_ intent: DayIntent, madeAt: Date, ownerText: String,
                    morningRoutineChoices: [MorningRoutineTimingChoice] = []) -> DayProposal? {
        guard let day, let state, planningDay(of: madeAt) == day else { return nil }
        let later: LocalDay?
        do { later = try intent.laterDay(saidOn: day, ownerText: ownerText) } catch { return nil }
        if let later {
            return CoachPilotState.canPlanAhead(later, today: day)
                ? try? buildAhead(intent, day: later, state: state, ownerText: ownerText) : nil
        }
        return try? buildProposal(intent, day: day, state: state, ownerText: ownerText,
                                  morningRoutineChoices: morningRoutineChoices)
    }



    @ObservationIgnored var gymAccess: (LocalDay) -> Int? = { _ in nil }
    @ObservationIgnored var coachFacts: (LocalDay) -> CoachDayFacts = { _ in CoachDayFacts() }

    private func buildProposal(_ intent: DayIntent, day: LocalDay, state: CoachPilotState,
                               ownerText: String, morningRoutineChoices: [MorningRoutineTimingChoice] = [],
                               replacingEarlierPlan: Bool = false, fromClaude: Bool = false,
                               writtenByCoach: Bool = false) throws -> DayProposal {
        let timer = studyTimerRunning()


        var question: String?
        var initial: DayDraft
        if fromClaude {


            let facts = coachFacts(day)
            let remote = try intent.remoteDay(on: day, in: state, nowMinute: nowMinute, facts: facts,
                                              studyTimerRunning: timer, replacingEarlierPlan: replacingEarlierPlan,
                                              calendar: calendarBusy, nextCalendar: calendarBusy(after: day))
            initial = remote.draft
            question = remote.question
            if remote.placedByApp {

                let night = state.nightStudy(facts, on: day)
                initial.studyParts = state.claudeStudyParts(initial, facts: facts, on: day)
                if night > 0, initial.tasks.contains(where: { $0.module == "study" }) {
                    initial.notes.append("05:00'ten sonra süren \(TodayText.duration(night)) gece çalışması bunun dışında; geceden sayıldı.")
                }
            }
        } else {
            let coached = try intent.coachedDay(on: day, in: state, nowMinute: nowMinute, ownerText: ownerText,
                                                facts: coachFacts(day), studyTimerRunning: timer, calendar: calendarBusy,
                                                nextCalendar: calendarBusy(after: day), writtenByCoach: writtenByCoach)
            initial = coached.draft
            question = coached.question
        }


        let timed = try initial.isReturned ? initial
            : state.morningRoutineTimingDraft(initial, choices: morningRoutineChoices, on: day, nowMinute: nowMinute)

        let draft = try initial.isReturned ? initial
            : state.stretched(timed, on: day, nowMinute: nowMinute, calendar: calendarBusy,
                                  nextCalendar: calendarBusy(after: day))
        let shown = try state.previewing(draft, on: day, nowMinute: nowMinute, calendar: calendarBusy)
        let all = state.record(for: day).tasks + draft.tasks
        var titles: [UUID: String] = [:]
        for t in all { titles[t.id] = t.title }
        let study = Set(all.filter { $0.module == "study" }.map(\.id))

        let fitted = fromClaude ? state.fittedStudyMinutes(draft, on: day, plan: shown.plan) : nil
        var proposal = DayProposal(day: day, draft: draft, input: shown.input, plan: shown.plan, diff: shown.diff,
                                   titles: titles, studyIDs: study, morningRoutineChoices: morningRoutineChoices,
                                   fittedStudy: fitted)
        if let conflict = calendarBusy.reservationConflict(in: shown.input, fixed: state.fixedBlocks(on: day).filter {
            state.fixedMark($0.id, on: day) == nil && !draft.removingBlocks.contains($0.id) && !draft.skippingFixed.contains($0.id)
        }) {
            proposal.draft.blockingConflict = conflict
            question = conflict
        }
        proposal.question = question
        return proposal
    }





    private func buildAhead(_ intent: DayIntent, day: LocalDay, state: CoachPilotState,
                            ownerText: String, replacingEarlierPlan: Bool = false,
                            fromClaude: Bool = false, writtenByCoach: Bool = false) throws -> DayProposal {
        let start = CoachPilotState.aheadNowMinute
        let copies = aheadRoutineCopies(on: day, state: state)
        var base = state
        try base.withAheadCopies(copies, on: day, operationID: OperationID(UUID()))


        let busy = calendarBusy(on: day)
        let made: DayDraft
        var question: String?
        var placedByApp = false
        if fromClaude {
            let remote = try intent.remoteDay(on: day, in: base, nowMinute: start, facts: coachFacts(day),
                                              replacingEarlierPlan: replacingEarlierPlan, calendar: busy,
                                              nextCalendar: calendarBusy(after: day), planningAhead: true)
            made = remote.draft
            question = remote.question
            placedByApp = remote.placedByApp
        } else {
            let coached = try intent.coachedDay(on: day, in: base, nowMinute: start, ownerText: ownerText, facts: coachFacts(day),
                                                calendar: busy, nextCalendar: calendarBusy(after: day), planningAhead: true,
                                                writtenByCoach: writtenByCoach)
            made = coached.draft
            question = coached.aheadQuestion
        }
        var given = made

        if placedByApp { given.studyParts = base.claudeStudyParts(made, facts: coachFacts(day), on: day) }

        let draft = try given.isReturned ? given
            : base.stretched(given, on: day, nowMinute: start, calendar: busy, nextCalendar: calendarBusy(after: day))
        let shown = try base.previewing(draft, on: day, nowMinute: start, calendar: busy)
        let all = base.record(for: day).tasks + draft.tasks
        var titles: [UUID: String] = [:]
        for t in all { titles[t.id] = t.title }
        let study = Set(all.filter { $0.module == "study" }.map(\.id))
        let fitted = fromClaude ? base.fittedStudyMinutes(draft, on: day, plan: shown.plan) : nil
        var checked = draft
        if let conflict = busy.reservationConflict(in: shown.input, fixed: base.fixedBlocks(on: day).filter {
            base.fixedMark($0.id, on: day) == nil && !draft.removingBlocks.contains($0.id) && !draft.skippingFixed.contains($0.id)
        }) {
            checked.blockingConflict = conflict
            question = conflict
        }
        return DayProposal(day: day, draft: checked, input: shown.input, plan: shown.plan, diff: shown.diff,
                           titles: titles, studyIDs: study, ahead: true, routineCopies: copies,
                           fittedStudy: fitted, question: question)
    }




    private func aheadRoutineCopies(on day: LocalDay, state: CoachPilotState) -> [CoachPilotState.TaskRecord] {
        guard !routineVault.isLocked else { return [] }
        let skip = state.skippedCopies(on: day).union(state.record(for: day).tasks.map(\.id))
        return state.withoutDrumsCopies(routine.due(on: day, skip: skip), on: day)
    }


    func confirm(_ p: DayProposal) -> Bool {
        guard confirmEventSource() else { message = "Etkinlikler okunamadı. Planı yeniden aç."; return false }
        if let conflict = p.draft.blockingConflict { message = conflict; return false }
        if p.ahead { return confirmAhead(p) }

        let busy = calendarBusy


        let timer = studyTimerRunning()
        let saved = perform { s, today in
            if !p.morningRoutineChoices.isEmpty {

                if !s.appliedOperations.contains(p.draftOperation.rawValue)
                    || !s.appliedOperations.contains(p.acceptOperation.rawValue) {
                    _ = try s.validatedMorningRoutineTimingChoices(p.morningRoutineChoices, on: today,
                                                                   nowMinute: self.minute(of: Date()))
                }
            }
            return try s.confirm(p.draft, shown: p.input, shownOn: p.day, today: today,
                          draftOperation: p.draftOperation, acceptOperation: p.acceptOperation,
                          revisionID: p.revision, calendar: busy, nextCalendar: self.calendarBusy(after: today), studyTimerRunning: timer,
                          nowMinute: self.minute(of: Date()))
        }
        if saved { syncPlanNotifications(askPermission: true) }
        return saved
    }





    private func confirmAhead(_ p: DayProposal) -> Bool {
        let busy = calendarBusy(on: p.day)
        let saved = perform { s, today in
            try s.confirmAhead(p.draft, shown: p.input, for: p.day, today: today, routineCopies: p.routineCopies,
                               routineOperation: p.routineOperation, draftOperation: p.draftOperation,
                               acceptOperation: p.acceptOperation, revisionID: p.revision, calendar: busy,
                               nextCalendar: self.calendarBusy(after: p.day))
        }

        if saved { syncPlanNotifications(askPermission: true) }
        return saved
    }






    var plannedStudyMinutes: Int? {
        guard let day, let state else { return nil }
        return state.plannedStudyMinutes(on: day, runs: studyRuns(day))
    }



    var dailyStudyGoal: DailyStudyGoal {
        guard let day, let state else { return .notSet }
        return state.dailyStudyGoal(on: day, runs: studyRuns(day))
    }



    var morningStudyPrefill: Int? {
        guard let day, let state else { return nil }
        return state.morningStudyPrefill(on: day)
    }




    var morningStudyProposal: Int? {
        guard let day, let state else { return nil }
        return state.morningStudyProposal(on: day)
    }


    var aheadKnown: [AheadPlan.Row] {
        guard let day, let state else { return [] }
        return state.aheadKnown(on: day)
    }


    var aheadCoachLines: [String] {
        guard let day, let state else { return [] }
        return state.aheadCoachLines(on: day)
    }




    var unplacedStudyMinutes: Int {
        guard let day, let state else { return 0 }
        return state.study(on: day)?.unplaced ?? 0
    }






    func studyGoals(days: Int) -> [String: Int] {
        guard let day, let state else { return [:] }
        var goals: [String: Int] = [:]
        for back in 0..<max(0, days) {
            guard let d = try? day.adding(days: -back), state.hasOwnPlan(on: d),
                  let s = state.study(on: d, runs: studyRuns(d)) else { continue }
            goals[d.description] = (back == 0 ? s.todayGoal : s.pastGoal) + (state.record(for: d).studyBefore ?? 0)
        }
        return goals
    }




    var fixedLines: [String] {
        guard let day, let state else { return [] }
        let blocks = (state.weeklyFixed(on: day) + state.record(for: day).fixed).sorted { $0.start < $1.start }
        return blocks.map { b in
            var line = "Sabit: \(TodayText.clock(b.start))–\(TodayText.clock(b.end)) \(b.title)"
            switch state.fixedMark(b.id, on: day) {
            case .done?: line += " · yapıldı"
            case .skipped?: line += " · gitmedi, saat boş"
            case nil: break
            }
            return line
        }
    }



    var sharedPlanLines: [String] {
        guard let board = board() else { return taskListLines() + fixedLines }
        return board.items.map { "\(TodayText.clock($0.range.start)) \(title($0.taskID)) (\(TodayText.duration($0.range.end - $0.range.start)))" }
            + board.done.map { "Bitti: \(title($0.taskID))" } + taskListLines() + fixedLines
    }



    func taskListLines(codes: Bool = false) -> [String] {
        guard let day, let state else { return [] }
        return WorkCode.lines(state.record(for: day).tasks, done: completedTaskIDs,
                              shown: Set((board()?.done ?? []).map(\.taskID.rawValue)), codes: codes)
    }

    func undo() {
        let busy = calendarBusy
        let now = nowMinute
        perform { s, day in try s.undoAccept(on: day, operationID: Self.newOperation(), calendar: busy,
                                                nextCalendar: self.calendarBusy(after: day), nowMinute: now) }
        refreshNight()
        syncPlanNotifications(askPermission: false)
    }






    func isPlanInForce(_ revision: String, on planDay: LocalDay? = nil) -> Bool {

        guard let day, let state, let id = UUID(uuidString: revision) else { return false }
        return state.isPlanInForce(id, on: planDay ?? day)
    }





    func undoPlan(revision: String, expectedDay: LocalDay) -> String? {
        guard let id = UUID(uuidString: revision) else { return "Geri alınacak plan bulunamadı." }

        let busy = calendarBusy(on: expectedDay)
        let now = nowMinute
        let ok = perform { s, day in
            try s.undoAccept(revision: id, expectedDay: expectedDay, today: day,
                             operationID: Self.newOperation(), calendar: busy,
                             nextCalendar: self.calendarBusy(after: expectedDay), nowMinute: now)
        }
        refreshNight()
        syncPlanNotifications(askPermission: false)
        if ok { return nil }

        guard let day, day == expectedDay || CoachPilotState.canPlanAhead(expectedDay, today: day) else {
            return "Gün değişti; önceki günün planı geri alınmaz."
        }
        if !isPlanInForce(revision, on: expectedDay) { return "Plan o zamandan beri değişti; geri alınmadı." }
        return message ?? "Geri alınamadı."
    }


    @discardableResult
    func moveTask(_ id: RecordID, start: Int) -> Bool {
        let ok = perform { s, day in
            try s.moveTask(id, start: start, on: day, nowMinute: self.nowMinute, operationID: Self.newOperation(),
                           revisionID: RevisionID(UUID()))
        }
        syncPlanNotifications(askPermission: false)
        return ok
    }

    func setLocked(_ id: RecordID, _ locked: Bool) {
        perform { s, day in
            try s.setLocked(id, locked: locked, on: day, operationID: Self.newOperation(), revisionID: RevisionID(UUID()))
        }
    }



    @discardableResult
    func markDone(_ id: RecordID, start: Int, end: Int) -> Bool {
        markDoneTimed(id, start: start, end: end, actual: true)
    }

    private func markDoneTimed(_ id: RecordID, start: Int, end: Int, actual: Bool) -> Bool {
        let before = completedTaskIDs.contains(id.rawValue)
        let done = written { s, day in try s.markDone(id, start: start, end: end, on: day, operationID: Self.newOperation()) }
        if done { ticked(id, actual: actual ? end - start : nil, hint: end - start, again: before) }
        syncPlanNotifications(askPermission: false)
        return done
    }



    @discardableResult
    func markDoneSaid(_ id: RecordID, minutes: Int) -> Bool {
        let before = completedTaskIDs.contains(id.rawValue)
        let done = written { s, day in try s.markDoneSaid(id, minutes: minutes, on: day, operationID: Self.newOperation()) }
        if done { ticked(id, actual: minutes, hint: minutes, again: before) }
        syncPlanNotifications(askPermission: false)
        return done
    }




    @discardableResult
    func markDonePlanned(_ id: RecordID, minutes: Int) -> Bool {
        var ticked = false
        let done = perform { s, day in
            ticked = try s.tickDone(id, minutes: minutes, on: day, operationID: Self.newOperation())
            return ticked
        }

        if done, ticked { self.ticked(id, actual: nil, hint: minutes) }
        syncPlanNotifications(askPermission: false)
        return done
    }







    @ObservationIgnored var aheadLifeDone: (AheadPlan.LifeDone) -> String? = { _ in nil }


    @ObservationIgnored var aheadLifeUndone: (AheadPlan.LifeDone) -> Void = { _ in }





    struct AheadTimeAsk: Identifiable, Equatable {
        let id: UUID
        let title: String
        let hint: Int
        let day: LocalDay
        let record: AheadPlan.LifeRecord
    }
    var aheadTimeAsk: AheadTimeAsk?






    struct StudyTimeAsk: Identifiable, Equatable {

        var pieces: [Piece]
        var id: UUID { pieces[0].id }
        struct Piece: Equatable { let id: UUID; let minutes: Int }
        let title: String
        let day: LocalDay

        var minutes: Int
        let said: Bool

        let recorded: Int
    }

    var studyTimeAsk: StudyTimeAsk?
    @ObservationIgnored private var waitingStudyAsks: [StudyTimeAsk] = []



    @ObservationIgnored var studyTickRecords: (LocalDay) -> (runs: [StudyRun], minutes: Int)? = { _ in nil }

    @ObservationIgnored var studyRuns: (LocalDay) -> [StudyRun] = { _ in [] }

    @ObservationIgnored var saveStudyTick: (_ records: [(id: UUID, minutes: Int)], _ day: LocalDay, _ title: String) -> String? = { _, _, _ in "TUS verisi okunamadı." }




    private func ticked(_ id: RecordID, actual: Int?, hint: Int, again: Bool = false, fromSheet: Bool = false) {
        if !again { askStudyTime(id, said: actual, hint: hint, fromSheet: fromSheet) }
        aheadDone(id, actual: actual, hint: hint)
    }

    private func askStudyTime(_ id: RecordID, said: Int?, hint: Int, fromSheet: Bool) {
        guard let day, let state, let tus = studyTickRecords(day),
              state.studyTickAsks(id.rawValue, on: day, runs: tus.runs) else { return }
        let title = state.title(of: id, on: day) ?? "TUS"


        if ([studyTimeAsk].compactMap { $0 } + waitingStudyAsks).contains(where: { $0.day == day && $0.pieces.contains { $0.id == id.rawValue } }) { return }
        if let shown = studyTimeAsk, shown.day == day, shown.title == title, !shown.said, said == nil {
            studyTimeAsk?.minutes += hint
            studyTimeAsk?.pieces.append(.init(id: id.rawValue, minutes: hint))
            return
        }
        let ask = StudyTimeAsk(pieces: [.init(id: id.rawValue, minutes: hint)], title: title, day: day, minutes: said ?? hint, said: said != nil, recorded: tus.minutes)
        if studyTimeAsk == nil, waitingStudyAsks.isEmpty, !fromSheet { studyTimeAsk = ask; return }
        waitingStudyAsks.append(ask)
        if studyTimeAsk == nil { nextStudyAsk() }
    }


    private func nextStudyAsk() {
        guard !waitingStudyAsks.isEmpty else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            if studyTimeAsk == nil, !waitingStudyAsks.isEmpty { studyTimeAsk = waitingStudyAsks.removeFirst() }
        }
    }


    func answerStudyTime(_ ask: StudyTimeAsk, minutes: Int?, typed: Bool = false) {
        studyTimeAsk = nil
        defer { nextStudyAsk() }
        guard typed || minutes != nil else { return }
        guard let minutes, StudyTick.minuteRange.contains(minutes) else {
            message = "Süre yazılmadı: 1 ile 600 dakika arasında olmalı. TUS › Kayıtlar'dan ekleyebilirsin."
            return
        }







        guard confirmed() else {
            message = "Süre yazılmadı: liste şu an okunamıyor, işlerin durumu doğrulanamadı. Biraz sonra yeniden dene ya da TUS › Kayıtlar'dan ekle."
            return
        }
        let ids = ask.pieces.map(\.id)
        guard let state, let tus = studyTickRecords(ask.day), Set(ids).count == ids.count,
              ids.allSatisfy({ id in
                  state.record(for: ask.day).completed.contains(where: { $0.taskID == id })
                      && state.studyTickAsks(id, on: ask.day, runs: tus.runs)
              }) else {
            message = "Süre yazılmadı: soru sorulduktan sonra bu işlerden biri değişti (geri alındı, süresi başka yerden yazıldı ya da sayaç açık). İşi yeniden işaretleyip süresini ver ya da TUS › Kayıtlar'dan ekle."
            return
        }
        let records = StudyTick.divided(minutes, over: ask.pieces.map { ($0.id, $0.minutes) })
            .map { (id: StudyTick.recordID($0.id, on: ask.day), minutes: $0.minutes) }


        if let problem = saveStudyTick(records, ask.day, ask.title) { message = problem }
    }

    private func aheadDone(_ id: RecordID, actual: Int?, hint: Int) {
        guard let day, let state else { return }
        guard let kind = state.aheadLifeRecord(id.rawValue, on: day) else { return }

        if kind == .workout {
            recordAheadActual(id, minutes: nil, on: day)
            return
        }
        guard let actual else {
            aheadTimeAsk = AheadTimeAsk(id: id.rawValue, title: state.title(of: id, on: day) ?? kind.rawValue,
                                        hint: hint, day: day, record: kind)
            return
        }
        recordAheadActual(id, minutes: actual, on: day)
    }



    @discardableResult
    func confirmAheadTime(_ ask: AheadTimeAsk, minutes: Int) -> Bool {
        aheadTimeAsk = nil
        guard AheadPlan.actualMinuteRange.contains(minutes) else {
            message = "Süre 1 ile 600 dakika arasında olmalı."
            return false
        }
        let saved = perform { s, today in
            guard today == ask.day else { throw CoachPilotError.dayChanged }
            return try s.markDoneSaid(RecordID(ask.id), minutes: minutes, on: today, today: today,
                                      operationID: Self.newOperation())
        }
        guard saved else { return false }
        recordAheadActual(RecordID(ask.id), minutes: minutes, on: ask.day)
        syncPlanNotifications(askPermission: false)
        return true
    }

    private func recordAheadActual(_ id: RecordID, minutes: Int?, on shownDay: LocalDay) {
        guard let day, let state,
              let done = try? state.aheadLifeDone(id.rawValue, actualMinutes: minutes, on: shownDay, today: day)
        else { return }
        if let note = aheadLifeDone(done) { message = note }
    }


    @discardableResult
    func markDoneMeasured(_ item: TodayItem, start: Int, end: Int,
                          expectedDay: LocalDay, expectedRevision: UUID, expectedZoneID: String) -> Bool {
        let done = perform { s, day in
            guard day == expectedDay else { throw CoachPilotError.dayChanged }
            let actualNow = self.nowMinute
            guard self.timeZone.identifier == expectedZoneID,
                  CoachPilotState.supportsMeasuredTime(on: day, in: self.timeZone) else {
                throw CoachPilotError.invalidRecord("measurementZone")
            }
            guard end <= actualNow else { throw CoachPilotError.invalidRecord("measurement") }
            return try s.markDoneMeasured(item.taskID, start: start, end: end,
                expectedRevision: expectedRevision, expectedRange: item.range,
                nowMinute: actualNow, on: day, timeZone: self.timeZone, operationID: Self.newOperation())
        }

        if done { ticked(item.taskID, actual: end - start, hint: end - start, fromSheet: true) }
        syncPlanNotifications(askPermission: false)
        return done
    }


    @discardableResult
    func markDoneFromSheet(_ item: TodayItem, start: Int, end: Int,
                           expectedDay: LocalDay, expectedZoneID: String) -> Bool {
        let done = perform { s, day in
            guard day == expectedDay else { throw CoachPilotError.dayChanged }
            guard self.timeZone.identifier == expectedZoneID else { throw CoachPilotError.stalePreview }
            return try s.markDoneUnmeasuredFromSheet(item.taskID, start: start, end: end,
                on: day, operationID: Self.newOperation())
        }

        if done { ticked(item.taskID, actual: nil, hint: end - start, fromSheet: true) }
        syncPlanNotifications(askPermission: false)
        return done
    }



    var notesToday: CoachPilotState.DayNotes {
        guard let day, let state else { return .init() }
        return state.notes(for: day)
    }


    var notesLines: [String] {
        let n = notesToday
        var lines: [String] = []
        if let o = n.obstacle { lines.append("Bugünkü olası engel: \(o)") }
        if let p = n.ifThen { lines.append("Engel çıkarsa planı: \(p)") }
        if let f = firstFromYesterday { lines.append("Dün akşam yarın ilk iş dedi: \(f)") }
        if n.closed == true { lines.append("Bugünü kapattı" + (n.firstTomorrow.map { "; yarın ilk iş: \($0)" } ?? "")) }
        return lines
    }


    var firstFromYesterday: String? {
        guard let day, let state, let y = try? day.adding(days: -1) else { return nil }
        return state.notes(for: y).firstTomorrow
    }

    @discardableResult
    func setMorning(obstacle: String?, ifThen: String?) -> Bool {
        perform { s, day in try s.setMorning(obstacle: obstacle, ifThen: ifThen, on: day, operationID: Self.newOperation()) }
    }

    @discardableResult
    func closeDay(firstTomorrow: String?, note: String?) -> Bool {
        perform { s, day in try s.closeDay(firstTomorrow: firstTomorrow, note: note, on: day, operationID: Self.newOperation()) }
    }

    @discardableResult
    func reopenDay() -> Bool {
        perform { s, day in s.reopenDay(day, operationID: Self.newOperation()) }
    }


    var lockedTaskIDs: Set<UUID> {
        guard let day, let state else { return [] }
        return Set(state.record(for: day).locks.map(\.taskID))
    }


    var completedTaskIDs: Set<UUID> {
        guard let day, let state else { return [] }
        return Set(state.record(for: day).completed.map(\.taskID))
    }



    func openTasks(named title: String) -> [CoachPilotState.TaskRecord] {
        let done = completedTaskIDs
        return WorkCode.named(title, in: tasks).filter { !done.contains($0.id) }
    }


    func sameNameRemoval(named title: String) -> SameNameRemoval {
        SameNameRemoval(named: title, tasks: tasks, done: completedTaskIDs, locked: lockedTaskIDs)
    }



    func doneTasks(named title: String) -> [CoachPilotState.TaskRecord] {
        let done = completedTaskIDs
        return WorkCode.named(title, in: tasks).filter { done.contains($0.id) }
    }


    var saidMinutes: [UUID: Int] {
        guard let day, let state else { return [:] }
        return state.saidMinutes(on: day)
    }



    var openTaskTitles: [String] {
        let done = completedTaskIDs
        let fixed = openFixedToday.map(\.block.title).filter { f in
            !tasks.contains { Self.matchKey($0.title) == Self.matchKey(f) }
        }

        var coded = Set<String>()
        let open = tasks.filter { !done.contains($0.id) }
        return open.map(\.title) + fixed + open.map { "\($0.title) \(WorkCode.code($0.id))" }.filter { coded.insert($0).inserted }
    }


    var openFixedToday: [(block: CoachPilotState.BlockRecord, everyDay: Bool)] {
        guard let day, let state else { return [] }
        let own = Set(state.record(for: day).fixed.map(\.id))
        return state.fixedBlocks(on: day).filter { state.fixedMark($0.id, on: day) == nil }
            .map { ($0, !own.contains($0.id)) }
    }


    func openFixed(named title: String) -> [(block: CoachPilotState.BlockRecord, everyDay: Bool)] {
        let key = Self.matchKey(title)
        return openFixedToday.filter { Self.matchKey($0.block.title) == key }
    }




    func removeFixedToday(_ f: (block: CoachPilotState.BlockRecord, everyDay: Bool)) -> String? {
        let ok = f.everyDay ? markFixed(RecordID(f.block.id), .skipped) : removeFixed(f.block.id, everyDay: false)
        return ok ? nil : (message ?? "Sabit saat kaldırılamadı.")
    }


    static func matchKey(_ text: String) -> String { TaskShaping.matchKey(text) }


    func markDoneAsPlanned(_ item: TodayItem) {


        let now = nowMinute
        var ticked = false
        let done = perform { s, day in
            ticked = try s.markDoneAsPlanned(item.taskID, range: item.range, on: day, nowMinute: now, operationID: Self.newOperation())
            return ticked
        }

        if done, ticked { self.ticked(item.taskID, actual: nil, hint: item.range.duration) }
        syncPlanNotifications(askPermission: false)
    }



    private static let deferredKey = "today.overdue.deferredDay"
    private(set) var deferredDay: String?


    func shouldAskAboutPassed(_ board: TodayBoard) -> Bool {
        board.offerReplan && deferredDay != day?.description
    }



    func leavePassedForTomorrow() {
        deferredDay = day?.description
        UserDefaults.standard.set(deferredDay, forKey: Self.deferredKey)
    }




    func syncPlanNotifications(askPermission: Bool) {
        refreshClock()
        var requests: [PlanNotifier.Request] = []

        if let day, state?.planForm(on: day).showsTimes ?? true, let board = board() {



            for item in board.items where state?.ringsAtStart(item, on: day, nowMinute: nowMinute) == true {
                let nudge = TodayText.startNudge(title: title(item.taskID))
                requests.append(.init(id: "\(day.description)-\(item.taskID.rawValue.uuidString)",
                                      title: nudge.title, body: nudge.body,
                                      fire: date(atMinute: item.range.start)))
            }
        }



        if let day, let state, !state.isAway(day) {

            let due = FixedStartNudges.due(state.fixedBlocks(on: day), nowMinute: nowMinute, off: fixedNudgesOff) {
                state.fixedMark($0, on: day)
            }
            for block in due {
                let nudge = TodayText.startNudge(title: block.title)
                requests.append(.init(id: "\(day.description)-fixed-\(block.id.uuidString)",
                                      title: nudge.title, body: nudge.body, fire: date(atMinute: block.start)))
            }
        }



        if let day, let state, let next = CoachPilotState.nextDay(after: day), !state.isAway(next),
           let start = try? next.start(in: timeZone) {
            for t in state.aheadNotifications(on: next, fixedOff: fixedNudgesOff) {
                let nudge = TodayText.startNudge(title: t.title)
                requests.append(.init(id: t.key, title: nudge.title, body: nudge.body,
                                      fire: start.addingTimeInterval(TimeInterval(t.minute * 60))))
            }
        }
        Task { await PlanNotifier.replaceAll(requests, askPermission: askPermission) }
    }



    var fixedNudgesOff: Set<UUID> {
        FixedStartNudges.offIDs(UserDefaults.standard.stringArray(forKey: FixedStartNudges.defaultsKey))
    }

    func fixedNudgeOn(_ id: UUID) -> Bool { !fixedNudgesOff.contains(id) }



    func setFixedNudge(_ id: UUID, on: Bool) {
        let stored = UserDefaults.standard.stringArray(forKey: FixedStartNudges.defaultsKey)
        UserDefaults.standard.set(FixedStartNudges.setting(stored, id: id, on: on), forKey: FixedStartNudges.defaultsKey)
        syncPlanNotifications(askPermission: false)
    }




    var studyDay: StudyDayKind? {
        guard let day, let state else { return nil }
        return state.studyDayKind(on: day)
    }


    func setStudyDay(_ kind: StudyDayKind?) {
        perform { s, day in s.setStudyDay(kind, on: day, operationID: Self.newOperation()) }
    }



    private func applyOwnerDefaults() {
        guard let state, state.ownerDefaultsPending, !routineVault.isLocked else { return }
        applyingRoutine = true
        defer { applyingRoutine = false }
        let today = day
        perform { s, _ in s.applyOwnerDefaults(today: today, operationID: Self.newOperation()) }
    }


    var passedTaskIDs: [UUID] {
        board()?.timePassed.map(\.taskID.rawValue) ?? []
    }



    func leavePassedForTomorrow(reason: PostponeReason, taskIDs: [UUID]) {
        if !taskIDs.isEmpty {
            perform { s, day in s.notePostponed(taskIDs, reason: reason, on: day, operationID: Self.newOperation()) }
        }
        leavePassedForTomorrow()
    }


    func topPostponeReason(on days: [LocalDay]) -> (reason: PostponeReason, count: Int)? {
        state?.topPostponeReason(on: days)
    }



    func applyRecovery(_ plan: RecoveryPlan) -> Bool {
        let now = nowMinute
        let saved = perform { s, day in
            guard plan.made == day else { return false }
            return try s.applyRecovery(plan, today: day, nowMinute: now, operationID: Self.newOperation())
        }
        guard saved, let day, state?.recovery(on: day) != nil else { return false }
        syncPlanNotifications(askPermission: false)
        return true
    }

    func undoRecovery(_ id: UUID, fell: Bool) {
        perform { s, day in s.undoRecovery(id, fell: fell, today: day, operationID: Self.newOperation()) }
        syncPlanNotifications(askPermission: false)
    }



    @discardableResult
    func addThought(_ text: String, on asked: LocalDay? = nil) -> Bool {
        let id = UUID()
        return perform { s, day in s.addThought(text, id: id, on: asked ?? day, operationID: Self.newOperation()) } && state?.openThoughts.contains { $0.id == id } == true
    }


    @discardableResult
    func turnThought(_ id: UUID, _ turn: Thought.Turn?) -> Bool {
        perform { s, _ in s.editThought(id, turn: .some(turn), operationID: Self.newOperation()) }
        return state?.memory?.thoughts?.contains { $0.id == id && $0.turn == turn } == true
    }


    func turnThoughtIntoTask(_ id: UUID, title: String, minutes: Int, tomorrow: Bool) -> Bool {
        let records = tomorrow ? [] : taskRecords(title: title, minutes: minutes, tier: .normal, origin: id)
        guard let next = day.flatMap({ try? $0.adding(days: 1) }) else { return false }
        let busy = tomorrow ? calendarBusy(on: next) : .none
        let saved = perform { s, today in
            try s.turnThoughtIntoTask(id, operationID: Self.newOperation()) { s in
                guard tomorrow else {
                    var changed = false
                    for r in records { changed = try s.addTask(r, on: today, operationID: Self.newOperation()) || changed }
                    return changed
                }
                guard try today.adding(days: 1) == next else { return false }
                return try s.changeAhead(on: next, today: today, operationID: Self.newOperation(), calendar: busy) {
                    try $0.addAhead(.init(kind: .other, title: title, minutes: minutes), on: next, today: today, id: id, operationID: Self.newOperation())
                }
            }
        }
        let done = saved && state?.memory?.thoughts?.contains { $0.id == id && $0.turn == .task } == true
        if tomorrow { aheadSaved(next, done) }
        return done
    }


    func settleThought(_ id: UUID, keep: Thought.Turn?, words: String) -> Bool {
        let saved = perform { s, day in s.settleThought(id, keep: keep, words: words, today: day, operationID: Self.newOperation()) }
        return saved && state?.memory?.thoughts?.contains { $0.id == id && $0.kept == (keep?.rawValue ?? "all") } == true
    }

    func editThought(_ id: UUID, _ text: String) { perform { s, _ in s.editThought(id, text: text, operationID: Self.newOperation()) } }

    func removeThought(_ id: UUID, _ outputs: ThoughtOutputs) { perform { s, _ in s.removeThought(id, outputs, operationID: Self.newOperation()) } }



    func answerLesson(_ lesson: CoachLearning.Lesson, accepted: Bool, text: String? = nil, value: Int? = nil, keep: Bool = false) {
        perform { s, day in s.answerLesson(lesson, accepted: accepted, text: text, value: value, keep: keep, on: day, operationID: Self.newOperation()) }
    }

    func setLearnsFromRecords(_ on: Bool) {
        perform { s, _ in s.setLearnsFromRecords(on, operationID: Self.newOperation()) }
    }

    func deleteLesson(_ id: String) {
        perform { s, _ in s.deleteLesson(id, operationID: Self.newOperation()) }
    }




    func aheadRows(on day: LocalDay) -> [AheadPlan.Row] {
        state?.aheadRows(on: day) ?? []
    }

    func aheadItem(_ id: UUID, on day: LocalDay) -> AheadPlan.Item? {
        state?.aheadItem(id, on: day)
    }

    func aheadWarnings(_ item: AheadPlan.Item, on day: LocalDay, editing id: UUID?) -> [String] {
        state?.aheadWarnings(item, on: day, editing: id) ?? []
    }



    @discardableResult
    func addAhead(_ item: AheadPlan.Item, on target: LocalDay) -> Bool {
        let busy = calendarBusy(on: target)
        let saved = perform { s, today in
            try s.changeAhead(on: target, today: today, operationID: Self.newOperation(), calendar: busy) {
                try $0.addAhead(item, on: target, today: today, operationID: Self.newOperation())
            }
        }
        aheadSaved(target, saved)
        return saved
    }





    @discardableResult
    func updateAhead(_ id: UUID, to item: AheadPlan.Item, on target: LocalDay,
                     calendar: @escaping (UUID) -> AheadPlan.CalendarState) -> Bool {
        let busy = calendarBusy(on: target)
        let saved = perform { s, today in
            try s.changeAhead(on: target, today: today, operationID: Self.newOperation(), calendar: busy) {
                try $0.updateAhead(id, to: item, on: target, today: today, operationID: Self.newOperation(), calendar: calendar)
            }
        }
        aheadSaved(target, saved)
        return saved
    }

    @discardableResult
    func removeAhead(_ id: UUID, on target: LocalDay) -> Bool {
        let busy = calendarBusy(on: target)
        let saved = perform { s, today in
            try s.changeAhead(on: target, today: today, operationID: Self.newOperation(), calendar: busy) {
                try $0.removeAhead(id, on: target, today: today, operationID: Self.newOperation())
            }
        }
        aheadSaved(target, saved)
        return saved
    }






    enum ClaudeAheadOutcome: Equatable {
        case added, alreadyThere
        case refused(String)
    }

    func addAheadFromClaude(kind: AheadPlan.Kind, title: String?, minutes: Int?, start: Int?, on target: LocalDay,
                            requestID: UUID) -> ClaudeAheadOutcome {
        var added = false
        var problem: AheadPlan.Problem?
        let saved = perform { s, today in
            do {
                added = try s.addAheadFromClaude(kind: kind, title: title, minutes: minutes, start: start, on: target,
                                                 today: today, requestID: requestID, operationID: Self.newOperation())
            } catch let p as AheadPlan.Problem {
                problem = p
                throw p
            }
            return added
        }
        if let problem { return .refused(AheadPlan.claudeMessage(problem, kind: kind)) }
        guard saved else { return .refused(message ?? "Kaydedilemedi.") }
        aheadSaved(target, added)
        return added ? .added : .alreadyThere
    }



    func aheadDayFromClaude(requestID: UUID) -> LocalDay? {
        guard let day else { return nil }
        return state?.aheadDayFromClaude(requestID: requestID, today: day)
    }





    func undoAheadFromClaude(requestID: UUID, original: AheadPlan.ClaudeOriginal?,
                             calendar: @escaping (UUID, LocalDay) -> AheadPlan.CalendarState) -> String? {
        var removed = false
        var target: LocalDay?
        let saved = perform { s, today in
            target = s.aheadDayFromClaude(requestID: requestID, today: today)
            removed = try s.undoAheadFromClaude(requestID: requestID, original: original, today: today,
                                                operationID: Self.newOperation(), calendar: calendar)
            return removed
        }
        guard saved else { return message ?? "Kaldırılamadı." }
        guard removed, let target else { return "Bu plan artık yok." }
        aheadSaved(target, true)
        return nil
    }



    private func aheadSaved(_ target: LocalDay, _ saved: Bool) {
        guard saved, let day, let tomorrow = try? day.adding(days: 1), target == tomorrow else { return }
        syncPlanNotifications(askPermission: false)
    }

    @discardableResult







    func wakeProposal(_ intent: DayIntent, receivedAt: Date, ownerText: String) -> WakeRecordConfirmation? {
        guard let session, let today = day, planningDay(of: Date()) == today else { return nil }
        return session.wakeOffer(intent, ownerText: ownerText, receivedOn: planningDay(of: receivedAt), currentDay: today,
                                 currentMinute: nowMinute)
    }


    func wakeSeen() -> WakeSeen? {
        refreshClock()
        guard confirmed(), let session, let today = day else { return nil }
        return session.wakeSeen(currentDay: today)
    }




    func wakeEntry(_ minute: Int, seen: WakeSeen) -> CoachPilotSession.WakeEntry? {
        refreshClock()
        guard confirmed(), let session, let today = day else { return nil }
        return session.wakeEntry(seen: seen, minute: minute, currentDay: today, currentMinute: nowMinute)
    }


    enum WakeTap: Equatable {
        case outcome(WakeRecordOutcome)

        case notWritten

        case unknown

        case writtenThenChanged(now: Int?)
    }



    func wakeAttempt(_ shown: WakeRecordConfirmation, seen: [UUID]) -> WakeAttempt? {
        guard confirmed(), let state else { return nil }
        return state.wakeAttempt(shown, seen: seen)
    }


    func confirmWake(_ shown: WakeRecordConfirmation) -> WakeTap {
        refreshClock()
        guard confirmed(), var session, let today = day else { return .notWritten }
        let before = session.state.appliedOperations
        do {
            let outcome = try session.confirmWake(shown, currentDay: today, currentMinute: nowMinute)
            self.session = session
            return .outcome(outcome)
        } catch {




            switch wakeAttempt(shown, seen: before) {
            case nil, .unverified: return .unknown
            case .written: return .outcome(.alreadyRecorded)
            case .writtenThenChanged(let now): return .writtenThenChanged(now: now)
            case .notWritten: return .notWritten
            }
        }
    }




    @ObservationIgnored var writes = WriteTally()



    @ObservationIgnored var onlyOn: LocalDay?







    func failedSave(before: CoachPilotState?) {
        let end = WriteTally.FailedSave(readable: confirmed(), sameAsBefore: state == before)
        if end.isUncertain { writes.uncertain += 1 }
        message = end.text
    }

    func perform(_ change: @escaping (inout CoachPilotState, LocalDay) throws -> Bool) -> Bool {


        let tally = writes
        CoachOperation.outside { refreshClock() }
        writes = tally
        if writeGate.isClosed, !confirmed() { message = WriteTally.blockedText; writes.unavailable += 1; return false }
        guard var session, let day else { writes.unavailable += 1; return false }
        if let onlyOn, onlyOn != day { message = WriteTally.dayTurnedText; writes.unavailable += 1; return false }
        let before = session.state
        do {
            let typed = studyRuns(day).filter(\.ranges.isEmpty).compactMap(\.session)
            let changed = try session.apply { s in
                let before = Set(s.record(for: day).tasks.map(\.id))
                guard try change(&s, day) else { return false }
                s.noteTypedRecords(typed, before: before, on: day)
                return true
            }
            self.session = session
            message = nil
            if changed { writes.changed += 1 } else { writes.unchanged += 1 }
            return true
        } catch CoachPilotError.saveFailed(_) {
            failedSave(before: before)
        } catch CoachPilotError.invalidTask(let what) {
            message = what == "title" ? "İşin adı boş olamaz." : "Süre 1 dakika ile 24 saat arasında olmalı."
        } catch CoachPilotError.invalidRecord(let what) where what == "move" || what == "lock" {
            message = "Bu saate taşınamadı: başka bir işle, sabit zamanla ya da günün sınırıyla çakışıyor. Başka bir saat seç."
        } catch CoachPilotError.invalidRecord("earlyTick") {
            message = "İş bu arada değişti ya da işaretlendi, dokunulmadı. Listeyi kontrol et."
        } catch CoachPilotError.invalidRecord("suggestion") {
            message = "Bu öneri daha önce işlenmiş veya değiştirilmiş. Bugün listesini kontrol et."
        } catch CoachPilotError.invalidRecord(let what) where what == "capacity" {
            message = "Süreler Hafif ≤ Normal ≤ Dolu olmalı."
        } catch CoachPilotError.invalidRecord(let what) where what == "periodNote" {
            message = "Not en çok \(CoachPilotState.periodNoteLimit) harf olabilir."
        } catch CoachPilotError.invalidRecord(let what) where what == "goalsChanged" {
            message = "Hedefler bu form açıkken başka yerde değişti. Hiçbir şey yazılmadı; formu kapatıp yeniden aç."
        } catch CoachPilotError.invalidRecord(let what) where what == "goals" {
            message = "Hedef kaydedilemedi: adı boş olamaz, en çok 60 harf; uzun dönem en çok 3, dönem hedefi en çok 5."
        } catch CoachPilotError.invalidRecord(let what) where what == "timeRules" {
            message = "Saat tercihleri kaydedilemedi."
        } catch CoachPilotError.invalidRecord(let what) where what == "habit" {
            message = "Alışkanlık kaydedilemedi: yazılar çok uzun ya da alt sınırın süresi yok."
        } catch CoachPilotError.invalidRecord(let what) where what == "measurementZone" {
            message = "Saat dilimi değişti veya o gün saatler ileri/geri alındı. Gerçek süre doğrulanamaz; ölçmeden tamamla."
        } catch CoachPilotError.invalidRecord(let what) where what == "measurement" {
            message = "Gerçekleşen saatler bugünde ve bitmiş bir aralık olmalı."
        } catch CoachPilotError.invalidRecord(_) {
            message = "Başlangıç saati bitişten önce olmalı."
        } catch CoachPilotError.stalePreview {
            message = "Plan önizlemeden sonra değişti. Yeni önizleme hazırlandı; kontrol edip yeniden kabul et."
        } catch CoachPilotError.dayChanged {
            message = "Gün değişti. Yeni önizleme hazırlandı; kontrol edip yeniden kabul et."
        } catch CoachPilotError.undoConflicts {
            message = "Önceki plan artık uymuyor (yeni sabit saat, takvim etkinliği, yapılan iş, süre ya da yarına alınan iş değişti). Hiçbir şey geri alınmadı. Yeni önizleme yapıp onu kabul et."
        } catch CoachPilotError.undoUnknownMove {
            message = "Bu plan eski sürümde kaydedildi; yarına iş taşıyıp taşımadığı bilinmiyor. Yanlış geri almamak için hiçbir şey değiştirilmedi; planı elle düzenleyebilirsin."
        } catch CoachPilotError.nothingToUndo {
            message = "Geri alınacak plan yok."
        } catch let problem as AheadPlan.Problem {
            message = Self.aheadMessage(problem)
        } catch {
            message = "Bu işlem yapılamadı."
        }
        return false
    }

    nonisolated static func aheadMessage(_ problem: AheadPlan.Problem) -> String {
        switch problem {
        case .notFuture: return "Bugün ve geçmiş günler buradan değişmez; bugünü Bugün ekranında düzenle."
        case .tooFar: return "En çok \(AheadPlan.maxDaysAhead) gün sonrasına plan eklenebilir."
        case .title: return "İşin adı boş olamaz (en çok 80 harf)."
        case .minutes: return "Süre 5 dakika ile 12 saat arasında olmalı."
        case .time: return "Saat 05:00'ten sonra olmalı ve iş gece 05:00'e kadar bitmeli."
        case .notAhead: return "Bu kayıt önceden girilmiş bir plan değil; buradan değiştirilemez."
        case .editedSince: return AheadPlan.editedSinceMessage
        case .onCalendar: return AheadPlan.onCalendarMessage
        case .noOriginal: return AheadPlan.noOriginalMessage
        case .calendarUnverified: return AheadPlan.calendarUnverifiedMessage
        }
    }



    nonisolated static func newOperation() -> OperationID { CoachOperation.next() ?? OperationID(UUID()) }
}
