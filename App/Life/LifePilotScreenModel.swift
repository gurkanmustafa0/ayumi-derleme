import Foundation
import Observation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif


struct PilotLifeSink: LifeStateSink {
    let store: PilotFileStore

    let gate: WriteGate

    func save(_ data: Data, schemaVersion: Int) throws {
        try gate.save { try store.save(data, module: .life, schemaVersion: schemaVersion) }
    }
}











@MainActor
@Observable
final class LifePilotScreenModel {
    private(set) var session: LifePilotSession?
    private(set) var loadProblem: String?
    var message: String?
    private(set) var now = Date()

    private let store: PilotFileStore

    init(store: PilotFileStore) {
        self.store = store
        load()
    }

    var timeZone: TimeZone { .current }


    var day: LocalDay? { try? LocalDay(planningDayContaining: now, in: timeZone) }





    var browsedDay: LocalDay?

    @ObservationIgnored var showToday: () -> Void = {}

    var screenDay: LocalDay? {
        guard let day else { return nil }
        guard let browsedDay, browsedDay < day else { return day }
        return browsedDay
    }
    var isPast: Bool { screenDay != day }

    func words(_ today: String, past: String) -> String { isPast ? past : today }

    var pastDayName: String? { isPast ? screenDay.flatMap { Self.dayName($0, "d MMMM EEEE") } : nil }

    static func dayName(_ day: LocalDay, _ format: String) -> String? {
        guard let date = try? day.start(in: .current) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR"); f.dateFormat = format
        return f.string(from: date)
    }


    var shownWorkout: LifePilotState.WorkoutRecord? { screenDay.flatMap { state?.workout(on: $0) } }
    var shownMeals: [LifePilotState.MealRecord] { screenDay.map { meals(on: $0) } ?? [] }
    var shownNutrition: DailyNutrition? { screenDay.flatMap { nutrition(on: $0) } }
    var shownProgress: NutritionProgress? { nutritionProgress(on: screenDay) }
    var shownWater: Int { screenDay.map { water(on: $0) } ?? 0 }
    var shownWeek: WeeklyWorkoutCount? { screenDay.flatMap { try? state?.weeklyWorkouts(containing: $0) } }
    func shownPractice(_ activity: LifePilotState.Activity) -> LifePilotState.PracticeRecord? { screenDay.flatMap { state?.practice(activity, on: $0) } }
    func shownPracticeWeek(_ activity: LifePilotState.Activity) -> LifePilotState.PracticeWeek? {
        screenDay.flatMap { try? state?.practiceWeek(activity, containing: $0) }
    }

    var shownSleep: LifePilotState.SleepRecord? { isPast ? screenDay.flatMap { state?.sleep(on: $0) } : sleepToday }
    var shownWeighed: Bool {
        guard isPast, let screenDay else { return weighedToday }
        return measurements(.weight).contains { (try? LocalDay(containing: $0.takenAt, in: timeZone)) == screenDay }
    }


    var dayDate: Date { day.flatMap { try? $0.start(in: timeZone) } ?? now }


    func refreshClock() {
        let next = Date()
        if Int64((next.timeIntervalSince1970 / 60).rounded(.down)) != Int64((now.timeIntervalSince1970 / 60).rounded(.down)) {
            now = next
        }
        if writeGate.isClosed { _ = confirmed() }
    }






    func matchesDisk() -> Bool {
        do {
            let stored = try store.load(.life, supportedSchema: LifePilotState.schemaVersion)
            let fresh = try stored.map { try LifePilotSession.decode($0.payload) } ?? LifePilotState()
            return state == fresh
        } catch { return false }
    }

    func confirmed() -> Bool {
        do {
            let stored = try store.load(.life, supportedSchema: LifePilotState.schemaVersion)
            let fresh = try stored.map { try LifePilotSession.decode($0.payload) } ?? LifePilotState()
            if fresh != state { load() }
            if state == fresh { writeGate.open() }
            return state == fresh
        } catch { return false }
    }



    @ObservationIgnored let writeGate = WriteGate()

    func load() {
        lastQuick = nil
        do {
            if let stored = try store.load(.life, supportedSchema: LifePilotState.schemaVersion) {
                session = LifePilotSession(state: try LifePilotSession.decode(stored.payload), sink: PilotLifeSink(store: store, gate: writeGate))
            } else {
                session = LifePilotSession(state: LifePilotState(), sink: PilotLifeSink(store: store, gate: writeGate))
            }
            loadProblem = nil
        } catch {
            session = nil
            loadProblem = "Yaşam verisi okunamadı. Hiçbir kayıt silinmedi. Veri ve yedek ekranından önceki kopyaya dönebilirsin."
        }
    }



    var state: LifePilotState? { session?.state }

    var week: WeeklyWorkoutCount? {
        guard let day, let state else { return nil }
        return try? state.weeklyWorkouts(containing: day)
    }

    struct TrainingCell: Identifiable, Equatable {
        let day: LocalDay
        let done: Bool
        let isToday: Bool
        let isFuture: Bool
        var minutes: Int = 0
        var id: String { day.description }
    }


    var trainingCalendar: [TrainingCell] {
        guard let today = day, let shown = screenDay, let state, let start = try? shown.startOfISOWeek.adding(days: -7) else { return [] }
        return (0..<14).compactMap { offset in
            guard let d = try? start.adding(days: offset) else { return nil }
            return TrainingCell(day: d, done: state.workout(on: d) != nil, isToday: d == shown, isFuture: d > today)
        }
    }

    var todayWorkout: LifePilotState.WorkoutRecord? {
        guard let day else { return nil }
        return state?.workout(on: day)
    }

    var todayMeals: [LifePilotState.MealRecord] {
        guard let day, let state else { return [] }
        return state.meals(on: day)
    }

    var todayNutrition: DailyNutrition? {
        guard let day, let state else { return nil }
        return try? state.nutrition(on: day)
    }

    func measurements(_ metric: LifePilotState.Metric) -> [LifePilotState.MeasurementRecord] {
        state?.measurements(metric) ?? []
    }

    var weightTrend: WeightTrendResult? {
        guard let day, let state else { return nil }
        return try? state.weightTrend(referenceDay: day)
    }

    func lastExercise(named name: String) -> LifePilotState.ExerciseRecord? {
        guard let day else { return nil }
        return state?.lastExercise(named: name, before: day)
    }





    private nonisolated static func newOperation() -> OperationID { CoachOperation.next() ?? OperationID(UUID()) }



    @ObservationIgnored var writes = WriteTally()


    @ObservationIgnored var onlyOn: LocalDay?



    struct ScheduleRows: Identifiable {
        let id = UUID()
        let rows: [ScheduleImport.Row]

        var notes: [String] = []
    }
    var scheduleRows: ScheduleRows?



    @discardableResult
    func addSchedule(rows: [ScheduleImport.Row], chosen: [UUID: String], outside: (LocalDay) -> [ScheduleImport.Kept]?) -> Bool {
        let operation = Self.newOperation()
        guard let before = state else { return false }
        guard perform({ state, _ in try state.addSchedule(rows: rows, chosen: chosen, outside: outside, operationID: operation) }) else { return false }



        if let state {
            let dates = ScheduleImport.touchedDays(before: before, after: state)
            eventPlanWarning = dates.isEmpty ? nil : eventsChanged(dates)
        }
        syncEventNotifications(askPermission: false)
        return true
    }

    @discardableResult
    private func perform(_ change: (inout LifePilotState, LocalDay) throws -> Bool) -> Bool {
        let tally = writes
        CoachOperation.outside { refreshClock() }
        writes = tally
        if writeGate.isClosed, !confirmed() { message = WriteTally.blockedText; writes.unavailable += 1; return false }
        guard var session, let day else { writes.unavailable += 1; message = "Tarih okunamadı."; return false }
        if let onlyOn, onlyOn != day { message = WriteTally.dayTurnedText; writes.unavailable += 1; return false }
        let before = session.state
        do {
            let changed = try session.apply { try change(&$0, day) }
            if changed { writes.changed += 1 } else { writes.unchanged += 1 }
            self.session = session
            message = nil


            lastQuick = nil
            return true
        } catch LifePilotError.saveFailed(_) {
            failedSave(before: before)
        } catch let error as LifePilotError {
            message = Self.text(error)
        } catch {
            message = "Kaydedilemedi. Hiçbir şey değişmedi."
        }
        return false
    }


    @discardableResult
    private func perform(on target: LocalDay?, _ change: (inout LifePilotState, LocalDay) throws -> Bool) -> Bool {
        perform { s, today in
            let d = target ?? today
            guard d <= today else { throw LifePilotError.invalidInput("futureDay") }
            return try change(&s, d)
        }
    }

    private func isPast(_ target: LocalDay?) -> Bool { target.map { t in day.map { t < $0 } ?? false } ?? false }


    private func pastMark(_ target: LocalDay?) -> String {
        guard isPast(target), let target, let name = Self.dayName(target, "d MMMM") else { return "" }
        return " · " + name
    }




    func failedSave(before: LifePilotState?) {
        let end = WriteTally.FailedSave(readable: confirmed(), sameAsBefore: state == before)
        if end.isUncertain { writes.uncertain += 1 }
        message = end.text
    }






    @discardableResult
    func drumsFromFixedTick(_ minutes: Int, expectedDay: LocalDay) -> Bool {
        perform { s, day in
            guard day == expectedDay, minutes > 0, (s.practice(.drums, on: day)?.minutes ?? 0) == 0 else { return false }
            return try s.setPracticeMinutes(minutes, .drums, on: day, operationID: Self.newOperation())
        }
    }



    enum CustomAmountError: Error { case stale }
    @discardableResult
    func saveCustomAmount(_ amount: Int, correction: Bool, water: Bool, on target: LocalDay? = nil,
                          expectedDay: LocalDay, expectedWater: Int,
                          expectedPractice: LifePilotState.PracticeRecord?) -> Bool {
        guard amount >= (correction ? 0 : 1), amount <= (water ? 10000 : 1440) else {
            message = "Miktar geçersiz."
            return false
        }
        var stale = false
        let saved = perform(on: target) { state, day in
            guard day == expectedDay,
                  (water ? state.water(on: day) == expectedWater :
                    state.practice(.drums, on: day) == expectedPractice) else {
                stale = true
                throw CustomAmountError.stale
            }
            if water {
                let delta = correction ? amount - expectedWater : amount
                if delta == 0 { return false }
                return try state.changeWater(by: delta, on: day, operationID: Self.newOperation())
            }
            if correction {
                return try state.setPracticeMinutes(amount, .drums, on: day, operationID: Self.newOperation())
            }
            return try state.addPracticeMinutes(amount, .drums, on: day, operationID: Self.newOperation())
        }
        if stale { message = "Gün veya kayıt değişti. Formu kapatıp yeniden aç." }
        if saved, !isPast(target), correction, !water, amount < (expectedPractice?.minutes ?? 0) { workTakenBack &+= 1 }
        return saved
    }

    @discardableResult
    func markWorkoutDone(on target: LocalDay? = nil) -> Bool {
        let saved = perform(on: target) { s, day in try s.markWorkoutDone(on: day, operationID: Self.newOperation()) }

        if saved, !isPast(target), let day, todayWorkout != nil { workoutMarked(day) }
        return saved
    }




    @ObservationIgnored var workoutMarked: (LocalDay) -> Void = { _ in }






    @discardableResult
    func workoutFromFixedTick(_ title: String, expectedDay: LocalDay) -> Bool {
        perform { s, day in
            guard day == expectedDay,
                  CoachPilotState.recordsWorkout(fixedTitle: title, done: true, workoutRecorded: s.workout(on: day) != nil)
            else { return false }
            return try s.markWorkoutDone(on: day, operationID: Self.newOperation())
        }
    }

    func undoWorkout(on target: LocalDay? = nil) {
        if perform(on: target, { s, day in try s.undoWorkout(on: day, operationID: Self.newOperation()) }) { if !isPast(target) { workTakenBack &+= 1 } }
    }








    func recordAheadDone(_ done: AheadPlan.LifeDone) -> String? {
        var kept: String?
        let saved = perform { s, day in
            guard day == done.day else {
                kept = "Gün değişti; süre Yaşam'a yazılmadı."
                return false
            }
            switch done.record {
            case .workout:
                if try s.recordConfirmedWorkout(on: day, id: done.taskID,
                                                operationID: Self.newOperation()) { return true }
                if let w = s.workout(on: day), w.id != done.taskID {
                    kept = "Yaşam'da bugünün antrenmanı zaten kayıtlı; ikinci kez yazılmadı."
                }
            case .drums:
                guard let minutes = done.minutes else { return false }
                if try s.recordConfirmedDrums(minutes: minutes, on: day, id: done.taskID,
                                              operationID: Self.newOperation()) { return true }
                if let p = s.practice(.drums, on: day), p.id != done.taskID {
                    kept = "Yaşam'da bugün bateri zaten kayıtlı (\(p.minutes) dk); eklenmedi, gerekirse orada düzelt."
                }
            }
            return false
        }

        if saved, kept == nil, done.record == .workout, todayWorkout?.id == done.taskID { workoutMarked(done.day) }
        return saved ? kept : (message ?? kept)
    }



    func takeBackAheadDone(_ done: AheadPlan.LifeDone) {
        var removed = false
        perform { s, day in
            guard day == done.day else { return false }
            switch done.record {
            case .workout:
                removed = try s.takeBackConfirmedWorkout(id: done.taskID, on: day, operationID: Self.newOperation())
            case .drums:
                guard let minutes = done.minutes else { return false }
                removed = try s.takeBackConfirmedDrums(id: done.taskID, minutes: minutes, on: day,
                                                       operationID: Self.newOperation())
            }
            return removed
        }
        if removed { workTakenBack &+= 1 }
    }




    private(set) var workTakenBack = 0

    func setWeeklyTarget(_ target: Int) {
        perform { s, _ in try s.setWeeklyTarget(target, operationID: Self.newOperation()) }
    }





    var historyDays: [LocalDay] {
        guard let today = day else { return [] }
        return (0..<14).compactMap { try? today.adding(days: -$0) }
    }
    func meals(on d: LocalDay) -> [LifePilotState.MealRecord] { state?.meals(on: d) ?? [] }
    func nutrition(on d: LocalDay) -> DailyNutrition? { try? state?.nutrition(on: d) }
    func water(on d: LocalDay) -> Int { state?.water(on: d) ?? 0 }

    var waterToday: Int {
        guard let day, let state else { return 0 }
        return state.water(on: day)
    }


    static func litres(_ ml: Int) -> String {
        let value = Double(ml) / 1000
        return value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "tr_TR"))) + " L"
    }

    @discardableResult
    func changeWater(by delta: Int, on target: LocalDay? = nil) -> Bool {
        perform(on: target) { s, day in try s.changeWater(by: delta, on: day, operationID: Self.newOperation()) }
    }

    func setWaterTarget(_ target: Int) {
        perform { s, _ in try s.setWaterTarget(target, operationID: Self.newOperation()) }
    }

    func setProteinTarget(_ grams: Int?) {
        perform { s, _ in try s.setProteinTarget(grams, operationID: Self.newOperation()) }
    }


    func weightSeries(days: Int = 60) -> [(date: Date, value: Double)] {
        measurementSeries(.weight, days: days)
    }


    func fatSeries(days: Int = 60) -> [(date: Date, percent: Double, kg: Double)] {
        guard let day, let state else { return [] }
        return state.fatSeries(days: days, endingOn: day, timeZone: timeZone)
    }


    static func fatText(_ m: LifePilotState.MeasurementRecord) -> String? {
        guard let p = m.fatPercent, let kg = m.fatKg else { return nil }
        return "Yağ %\(LifeNumber.format(p)) · \(LifeNumber.format(kg)) kg"
    }

    func measurementSeries(_ metric: LifePilotState.Metric, days: Int = 60) -> [(date: Date, value: Double)] {
        guard let day, let state else { return [] }
        return state.series(metric, days: days, endingOn: day, timeZone: timeZone)
    }

    @discardableResult
    func setExercises(_ exercises: [LifePilotState.ExerciseRecord], on target: LocalDay? = nil) -> Bool {
        perform(on: target) { s, day in try s.setExercises(exercises, on: day, operationID: Self.newOperation()) }
    }

    @discardableResult
    func saveMeal(id: UUID?, title: String, protein: Double?, kcal: Double?, carbs: Double? = nil, fat: Double? = nil,
                  estimate: Bool, byHand: Bool = false, ownTime: Int?? = nil, on past: LocalDay? = nil) -> Bool {
        perform { s, day in

            if let past, past > day { throw LifePilotError.invalidInput("mealDay") }
            var meal = LifePilotState.MealRecord(id: id ?? UUID(), day: past ?? day, title: title, proteinGrams: protein,
                                                 kilocalories: kcal, carbsGrams: carbs, fatGrams: fat, isEstimate: estimate)

            if let ownTime { meal.eatenMinute = ownTime; meal.timeByOwner = true }
            return try s.saveMeal(meal, operationID: Self.newOperation(), loggedAt: byHand && !isPast(past) ? nowMinute : nil)
        }
    }


    var nowMinute: Int { minute(of: Date()) }

    func minute(of date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return m < LocalDay.planningRolloverMinutes ? m + 24 * 60 : m
    }

    func date(atMinute minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(bySettingHour: (minute / 60) % 24, minute: minute % 60, second: 0, of: Date()) ?? Date()
    }



    @discardableResult
    func saveCoachMeal(id: UUID, title: String, kcal: Double, protein: Double, carbs: Double?, fat: Double?,
                       recipe: String?, portions: Double?) -> Bool {
        perform { s, day in
            let meal = s.proposedMeal(title: title, kcal: kcal, protein: protein, carbs: carbs, fat: fat,
                                      recipe: recipe, portions: portions, day: day, id: id)
            return try s.saveMeal(meal, operationID: Self.newOperation())
        }
    }




    var nutritionProgress: NutritionProgress? {
        nutritionProgress(on: day)
    }
    func nutritionProgress(on d: LocalDay?) -> NutritionProgress? {
        guard let d, let state, let p = try? state.nutritionProgress(on: d), !p.items.isEmpty else { return nil }
        return p
    }

    @discardableResult
    func setNutritionTargets(_ targets: LifePilotState.NutritionTargets) -> Bool {
        perform { s, _ in try s.setNutritionTargets(targets, operationID: Self.newOperation()) }
    }

    var recipes: [LifePilotState.RecipeRecord] { state?.sortedRecipes ?? [] }


    var recipeLines: [String] { state?.recipeLines ?? [] }


    var nutritionGoalLines: [String] {
        guard let p = nutritionProgress, let line = p.coachLines.first else { return [] }
        return [line] + p.coachLines.dropFirst()
    }

    @discardableResult
    func saveRecipe(_ recipe: LifePilotState.RecipeRecord) -> Bool {
        perform { s, _ in try s.saveRecipe(recipe, operationID: Self.newOperation()) }
    }

    func removeRecipe(_ id: UUID) {
        perform { s, _ in try s.removeRecipe(id, operationID: Self.newOperation()) }
    }


    @discardableResult
    func addRecipeMeal(_ recipe: LifePilotState.RecipeRecord, portions: Double, on target: LocalDay? = nil) -> Bool {
        let id = UUID()
        guard let d = day,
              perform(on: target, { s, day in try s.addMeal(fromRecipe: recipe.id, portions: portions, on: day, mealID: id,
                                                operationID: Self.newOperation(), loggedAt: isPast(target) ? nil : nowMinute) })
        else { return false }
        let title = (try? LifePilotState.recipeMeal(recipe, portions: portions, day: d).title) ?? recipe.name
        return remember("\(title) eklendi" + pastMark(target), d) { $0.removeMeal(id) }
    }


    @discardableResult
    func addRecipeMeal(_ recipe: LifePilotState.RecipeRecord, grams: Double, on target: LocalDay? = nil) -> Bool {
        let id = UUID()
        guard let d = day,
              perform(on: target, { s, day in try s.addMeal(fromRecipe: recipe.id, grams: grams, on: day, mealID: id, operationID: Self.newOperation(), loggedAt: isPast(target) ? nil : nowMinute) })
        else { return false }
        return remember("\(recipe.name) \(Int(grams.rounded())) g eklendi" + pastMark(target), d) { $0.removeMeal(id) }
    }



    @discardableResult
    func savePiece(_ piece: LifePilotState.DrumPiece) -> Bool {
        perform { s, _ in try s.savePiece(piece, operationID: Self.newOperation()) }
    }

    @discardableResult
    func markPiece(_ id: UUID, bpm: Int, on target: LocalDay? = nil) -> Bool {
        perform(on: target) { s, day in try s.markPiece(id, bpm: bpm, on: day, operationID: Self.newOperation()) }
    }

    func removePieceMark(_ mark: UUID, of id: UUID) { perform { s, _ in try s.removePieceMark(mark, of: id, operationID: Self.newOperation()) } }
    func removePiece(_ id: UUID) { perform { s, _ in try s.removePiece(id, operationID: Self.newOperation()) } }

    func removeMeal(_ id: UUID) {
        perform { s, _ in try s.removeMeal(id, operationID: Self.newOperation()) }
    }

    func markNutritionComplete(on target: LocalDay? = nil) {
        perform(on: target) { s, day in try s.markNutritionComplete(day, operationID: Self.newOperation()) }
    }

    func clearNutritionMark(on target: LocalDay? = nil) {
        perform(on: target) { s, day in try s.clearNutritionMark(day, operationID: Self.newOperation()) }
    }

    enum MeasurementResult { case saved, needsConfirmation, failed }


    func addMeasurement(_ metric: LifePilotState.Metric, value: Double, condition: LifePilotState.Condition?,
                        confirmed: Bool, takenAt chosen: Date? = nil, fat: Double? = nil,
                        fatUnit: LifePilotState.FatUnit = .percent) -> MeasurementResult {
        addMeasurements([.init(metric, value)], condition: condition, confirmed: confirmed, takenAt: chosen,
                        fat: metric == .weight ? fat : nil, fatUnit: fatUnit)
    }


    func addMeasurements(_ entries: [LifePilotState.MeasurementEntry], condition: LifePilotState.Condition?,
                         confirmed: Bool, takenAt chosen: Date? = nil, fat: Double? = nil,
                         fatUnit: LifePilotState.FatUnit = .percent) -> MeasurementResult {
        refreshClock()

        if writeGate.isClosed, !self.confirmed() { message = WriteTally.blockedText; writes.unavailable += 1; return .failed }
        guard var session else { return .failed }
        let before = session.state

        let zone = timeZone

        let current = Date()
        var takenAt = current
        if let chosen {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone

            if !calendar.isDate(chosen, inSameDayAs: current), let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: chosen) {
                takenAt = min(noon, current)
            }
        }
        do {
            try session.apply {
                try $0.addMeasurements(entries, takenAt: takenAt, timeZone: zone, condition: condition,
                                       confirmedOutOfRange: confirmed, fat: fat, fatUnit: fatUnit, operationID: Self.newOperation())
            }
            self.session = session
            message = nil
            return .saved
        } catch LifePilotError.invalidInput("needsConfirmation") {
            return .needsConfirmation
        } catch LifePilotError.saveFailed(_) {
            failedSave(before: before)
        } catch let error as LifePilotError {
            message = Self.text(error)
        } catch {
            message = "Kaydedilemedi. Hiçbir şey değişmedi."
        }
        return .failed
    }

    func removeMeasurement(_ id: UUID) {
        perform { s, _ in try s.removeMeasurement(id, operationID: Self.newOperation()) }
    }



    func practice(_ activity: LifePilotState.Activity) -> LifePilotState.PracticeRecord? {
        guard let day else { return nil }
        return state?.practice(activity, on: day)
    }


    func practiceCalendar(_ activity: LifePilotState.Activity) -> [TrainingCell] {
        guard let today = day, let shown = screenDay, let state, let start = try? shown.startOfISOWeek.adding(days: -7) else { return [] }
        return (0..<14).compactMap { offset in
            guard let d = try? start.adding(days: offset) else { return nil }
            let record = state.practice(activity, on: d)
            return TrainingCell(day: d, done: record.map { $0.minutes > 0 || $0.done } ?? false,
                                isToday: d == shown, isFuture: d > today, minutes: record?.minutes ?? 0)
        }
    }

    func practiceWeek(_ activity: LifePilotState.Activity) -> LifePilotState.PracticeWeek? {
        guard let day, let state else { return nil }
        return try? state.practiceWeek(activity, containing: day)
    }

    @discardableResult
    func addPractice(_ minutes: Int, _ activity: LifePilotState.Activity, on target: LocalDay? = nil) -> Bool {
        perform(on: target) { s, day in try s.addPracticeMinutes(minutes, activity, on: day, operationID: Self.newOperation()) }
    }

    @discardableResult
    func setPracticeMinutes(_ minutes: Int, _ activity: LifePilotState.Activity, on target: LocalDay? = nil) -> Bool {
        let before = (target ?? day).flatMap { state?.practice(activity, on: $0) }?.minutes ?? 0
        let saved = perform(on: target) { s, day in try s.setPracticeMinutes(minutes, activity, on: day, operationID: Self.newOperation()) }
        if saved, !isPast(target), minutes < before { workTakenBack &+= 1 }
        return saved
    }






    struct QuickUndo: Identifiable {
        let id = UUID()
        let text: String
        let day: LocalDay
        let at = Date()
        let undo: @MainActor (LifePilotScreenModel) -> Void

        static let window: TimeInterval = 10
        var isFresh: Bool { Date().timeIntervalSince(at) < Self.window }
    }
    var lastQuick: QuickUndo?

    var path: [LifePage] = []

    var pageRequests = PageRequests<LifePage>()

    private(set) var quickSaves = 0


    struct MealTemplate: Hashable, Identifiable {
        let title: String
        let protein: Double?
        let kcal: Double?
        var carbs: Double? = nil
        var fat: Double? = nil
        let estimate: Bool
        var id: String { "\(title)|\(protein ?? -1)|\(kcal ?? -1)|\(carbs ?? -1)|\(fat ?? -1)|\(estimate)" }

        var label: String {
            var parts = [title]
            if let p = protein { parts.append(LifeNumber.format(p, digits: 0) + " g protein") }
            else if let k = kcal { parts.append(LifeNumber.format(k, digits: 0) + " kcal") }
            return parts.joined(separator: " · ")
        }
    }



    func recentMeals(limit: Int = 8) -> [MealTemplate] {
        var count: [MealTemplate: Int] = [:]
        var order: [MealTemplate] = []
        for d in historyDays {
            for m in meals(on: d) {
                let title = m.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty, m.proteinGrams != nil || m.kilocalories != nil else { continue }
                let t = MealTemplate(title: title, protein: m.proteinGrams, kcal: m.kilocalories,
                                     carbs: m.carbsGrams, fat: m.fatGrams, estimate: m.isEstimate)
                if count[t] == nil { order.append(t) }
                count[t, default: 0] += 1
            }
        }
        let ranked = order.enumerated().sorted { a, b in
            let ca = count[a.element] ?? 0, cb = count[b.element] ?? 0
            return ca != cb ? ca > cb : a.offset < b.offset
        }
        return Array(ranked.map(\.element).prefix(limit))
    }

    var lastWeight: LifePilotState.MeasurementRecord? { measurements(.weight).first }

    var weighedToday: Bool {
        guard let w = lastWeight else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.isDate(w.takenAt, inSameDayAs: now)
    }

    private func remember(_ text: String, _ day: LocalDay,
                          undo: @escaping @MainActor (LifePilotScreenModel) -> Void) -> Bool {
        lastQuick = QuickUndo(text: text, day: day, undo: undo)
        quickSaves &+= 1
        return true
    }

    func undoQuick() {
        guard let q = lastQuick else { return }
        lastQuick = nil
        guard q.isFresh else { message = "Geri alma süresi geçti; düzeltmeyi kartın kendisinden yap."; return }
        refreshClock()
        guard day == q.day else { message = "Gün değişti; geri almayı kartın kendisinden yap."; return }
        q.undo(self)
    }

    @discardableResult
    func quickWater(_ ml: Int) -> Bool {
        guard let d = day, changeWater(by: ml) else { return false }
        return remember("+\(ml) ml su eklendi", d) { $0.changeWater(by: -ml) }
    }




    @discardableResult
    func addWater(_ ml: Int, on target: LocalDay) -> Bool {
        perform { s, _ in try s.changeWater(by: ml, on: target, operationID: Self.newOperation()) }
    }

    @discardableResult
    func quickMeal(_ t: MealTemplate, on target: LocalDay? = nil) -> Bool {
        let id = UUID()
        guard let d = day, saveMeal(id: id, title: t.title, protein: t.protein, kcal: t.kcal, carbs: t.carbs, fat: t.fat,
                                    estimate: t.estimate, byHand: true, on: target)
        else { return false }
        return remember("\(t.title) eklendi" + pastMark(target), d) { $0.removeMeal(id) }
    }

    @discardableResult
    func quickWorkout(on target: LocalDay? = nil) -> Bool {
        guard let d = day, state?.workout(on: target ?? d) == nil, markWorkoutDone(on: target) else { return false }
        return remember("Antrenman kaydedildi" + pastMark(target), d) { m in

            guard let w = m.state?.workout(on: target ?? d), w.exercises.isEmpty else {
                m.message = "Antrenmana hareket eklenmiş; geri almayı Spor kartından yap."
                return
            }
            m.undoWorkout(on: target)
        }
    }

    @discardableResult
    func quickPractice(_ minutes: Int, _ activity: LifePilotState.Activity, on target: LocalDay? = nil) -> Bool {
        guard let d = day else { return false }
        let at = target ?? d
        let before = state?.practice(activity, on: at)?.minutes ?? 0
        guard addPractice(minutes, activity, on: target) else { return false }
        let name = activity == .drums ? "Bateri" : "İngilizce"
        return remember("\(name) +\(minutes) dk eklendi" + pastMark(target), d) { m in
            guard m.state?.practice(activity, on: at)?.minutes == before + minutes else {
                m.message = "\(name) dakikası bu arada değişti; düzeltmeyi kartından yap."
                return
            }
            m.setPracticeMinutes(before, activity, on: target)
        }
    }




    @discardableResult
    func quickTap(_ tap: QuickTap, on target: LocalDay? = nil) -> Bool {
        refreshClock()
        guard let today = day else { message = "Tarih okunamadı."; return false }
        let d = target ?? today
        guard perform(on: target, { s, _ in try s.recordQuickTap(tap, on: d, operationID: Self.newOperation()) }) else { return false }
        let after: Int = tap == .water ? water(on: d) : (state?.practice(.drums, on: d)?.minutes ?? 0)
        let text: String = tap == .water ? "+\(tap.amount) ml su eklendi" : "Bateri +\(tap.amount) dk eklendi"
        return remember(text + pastMark(target), today) { $0.undoTap(tap, on: d, totalAfterTap: after) }
    }



    private func undoTap(_ tap: QuickTap, on d: LocalDay, totalAfterTap: Int) {
        if tap == .drums, state?.practice(.drums, on: d)?.minutes != totalAfterTap {
            message = "Bateri dakikası bu arada değişti; düzeltmeyi kartından yap."
            return
        }
        let saved = perform { s, _ in
            try s.undoQuickTap(tap, on: d, totalAfterTap: totalAfterTap, operationID: Self.newOperation())
        }
        if saved, tap == .drums, !isPast(d) { workTakenBack &+= 1 }
    }




    func quickOrder(_ available: [QuickRecordKind]) -> [QuickRecordKind] {
        var done = Set<QuickRecordKind>()
        if shownWorkout != nil { done.insert(.workout) }
        if shownSleep != nil { done.insert(.sleep) }
        if shownWeighed { done.insert(.weight) }
        guard let d = day, let state else { return QuickRecordOrder.ordered(available, usageDays: [:], doneToday: done) }
        let usage = state.quickUsageDays(endingOn: d, timeZone: timeZone)
        return QuickRecordOrder.ordered(available, usageDays: usage, doneToday: done)
    }


    var bodyReading: BodyReading? { state?.latestBodyReading }


    var measurementHistory: [MeasurementHistoryEntry] { state?.measurementHistory ?? [] }



    static func quickWeightCondition(_ date: Date = Date()) -> LifePilotState.Condition {
        let hour = Calendar.current.component(.hour, from: date)
        return hour < 12 ? .morning : hour >= 17 ? .evening : .other
    }

    static func quickWeightWhen(_ date: Date = Date()) -> String {
        switch quickWeightCondition(date) {
        case .morning: return "Şimdi kaydedersen sabah ölçümü olur."
        case .evening: return "Şimdi kaydedersen akşam ölçümü olur."
        default: return "Şimdi kaydedersen gün içi ölçüm olur."
        }
    }



    func quickWeight(_ value: Double, confirmed: Bool, fat: Double? = nil,
                     fatUnit: LifePilotState.FatUnit = .percent, on target: LocalDay? = nil) -> MeasurementResult {
        let before = Set(measurements(.weight).map(\.id))
        guard let d = day else { return .failed }

        let past: Date? = isPast(target) ? target.flatMap { try? $0.start(in: timeZone) } : nil
        let result = addMeasurement(.weight, value: value, condition: past == nil ? Self.quickWeightCondition() : .morning,
                                    confirmed: confirmed, takenAt: past,
                                    fat: fat, fatUnit: fatUnit)
        if result == .saved, let added = measurements(.weight).first(where: { !before.contains($0.id) }) {
            _ = remember("Kilo \(LifeNumber.format(value)) kg kaydedildi" + pastMark(target), d) { $0.removeMeasurement(added.id) }
        }
        return result
    }





    func importHealth(_ samples: HealthImport.Samples, imported: Set<String>, options: HealthImport.Options,
                      now: Date) -> HealthImportResult {
        if writeGate.isClosed, !confirmed() { return .unavailable }
        guard var session else { return .unavailable }


        defer { if writeGate.isClosed { _ = confirmed() } }
        let result = session.importHealth(samples, imported: imported, options: options,
                                          now: now, timeZone: timeZone)
        if case .added = result {
            self.session = session
            lastQuick = nil
        }
        return result
    }






    var sleepToday: LifePilotState.SleepRecord? {
        guard let state, let today = calendarDay(of: now) else { return nil }
        if let night = state.sleep(on: today) { return night }
        guard minuteOfDay(now) < MinuteRange.rolloverMinute, let yesterday = try? today.adding(days: -1) else { return nil }
        return state.sleep(on: yesterday)
    }






    func sleepDay(wake: Int, at date: Date) -> LocalDay? {
        guard let today = calendarDay(of: date) else { return nil }
        return wake <= minuteOfDay(date) ? today : try? today.adding(days: -1)
    }

    private func calendarDay(of date: Date) -> LocalDay? { try? LocalDay(containing: date, in: timeZone) }

    private func minuteOfDay(_ date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    var sleepNote: String? {
        guard let day else { return nil }
        return state?.sleepNote(endingOn: day)
    }



    var recentNights: [(day: LocalDay, night: LifePilotState.SleepRecord)] {
        guard let state, let today = calendarDay(of: now) else { return [] }
        return (0..<7).compactMap { back in
            guard let d = try? today.adding(days: -back), let night = state.sleep(on: d) else { return nil }
            return (d, night)
        }
    }


    var lastSleep: LifePilotState.SleepRecord? {
        state?.sleep.max { $0.day < $1.day }
    }

    @discardableResult
    func setSleep(bed: Int, wake: Int, on target: LocalDay? = nil) -> Bool {
        refreshClock()
        guard let night = isPast(target) ? target : sleepDay(wake: wake, at: now) else { message = "Tarih okunamadı."; return false }
        return perform { s, _ in try s.setSleep(bed: bed, wake: wake, on: night, operationID: Self.newOperation()) }
    }


    func clearSleep() {
        guard let shown = sleepToday, let today = calendarDay(of: now) else { return }
        let night = [today, try? today.adding(days: -1)].compactMap { $0 }.first { $0.description == shown.day }
        guard let night else { return }
        perform { s, _ in try s.clearSleep(on: night, operationID: Self.newOperation()) }
    }


    var feedbackFacts: DayFeedback.Facts? {
        guard let day, let state, let week else { return nil }
        let nutrition = todayNutrition
        return DayFeedback.Facts(
            workoutsThisWeek: week.completed, weeklyTarget: week.target,
            workedOutToday: state.workout(on: day) != nil, daysLeftAfterToday: 7 - day.isoWeekday,
            mealsLogged: state.meals(on: day).count,
            proteinGrams: nutrition?.protein.recorded, proteinTarget: state.proteinTarget,
            kilocalories: nutrition?.kilocalories.recorded,
            waterMl: state.water(on: day), waterTarget: state.waterTarget,
            sleepMinutes: state.sleep(on: day)?.minutes)
    }


    var sleepLines: [String] {
        guard let day, let state else { return [] }
        return state.recentSleep(days: 7, endingOn: day).map { r in
            let h = r.minutes / 60, m = r.minutes % 60
            return "Uyku \(r.day): \(Self.clock(r.bed))–\(Self.clock(r.wake)) (\(h) sa \(m) dk)"
        }
    }

    static func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }

    func setPracticeDone(_ done: Bool, _ activity: LifePilotState.Activity) {
        let saved = perform { s, day in try s.setPracticeDone(done, activity, on: day, operationID: Self.newOperation()) }
        if saved, !done { workTakenBack &+= 1 }
    }

    func clearPractice(_ activity: LifePilotState.Activity, on target: LocalDay? = nil) {
        let saved = perform(on: target) { s, day in
            _ = try s.setPracticeDone(false, activity, on: day, operationID: Self.newOperation())
            return try s.setPracticeMinutes(0, activity, on: day, operationID: Self.newOperation())
        }
        if saved, !isPast(target) { workTakenBack &+= 1 }
    }

    var openReminders: [LifePilotState.ReminderRecord] { state?.openReminders ?? [] }

    func isOverdue(_ r: LifePilotState.ReminderRecord) -> Bool {
        guard let day else { return false }

        guard let due = r.dueDay else { return false }
        return due < day.description
    }

    func isDueSoon(_ r: LifePilotState.ReminderRecord) -> Bool {
        guard let day, let soon = try? day.adding(days: 7) else { return false }
        guard let due = r.dueDay else { return false }
        return due >= day.description && due <= soon.description
    }



    @ObservationIgnored var keptOn: (LocalDay) -> [Range<Int>]? = { _ in nil }

    @discardableResult
    func saveReminder(_ reminder: LifePilotState.ReminderRecord, again: Bool = false,
                      original: LifePilotState.ReminderRecord? = nil) -> Bool {
        let operation = Self.newOperation(), kept = keptOn





        let saved = perform { s, day in
            if again { return try s.saveReminder(reminder, again: true, operationID: operation) }



            return try s.saveReminder(reminder, from: original, today: day, nowMinute: self.minute(of: self.now), kept: kept, operationID: operation)
        }
        if saved { syncReminderNotifications(askPermission: true) }
        return saved
    }

    func completeReminder(_ id: UUID) {
        if perform({ s, day in try s.completeReminder(id, on: day, operationID: Self.newOperation()) }) {
            syncReminderNotifications(askPermission: false)
        }
    }

    func removeReminder(_ id: UUID) {
        if perform({ s, _ in try s.removeReminder(id, operationID: Self.newOperation()) }) {
            syncReminderNotifications(askPermission: false)
        }
    }





    var externalPoints: ((LocalDay) -> Int)?

    var externalRecorded: ((LocalDay) -> Bool)?

    var externalTimeUnavailable: ((LocalDay) -> Bool)?
    func studyTimeUnavailable(on day: LocalDay) -> Bool { externalTimeUnavailable?(day) ?? false }

    func color(on day: LocalDay) -> LifePilotState.DayColor? {
        guard let today = self.day, let state else { return nil }
        if studyTimeUnavailable(on: day) { return state.manualColor(on: day) }
        return state.color(on: day, today: today, externalPoints: externalPoints?(day) ?? 0,
                           externalRecorded: externalRecorded?(day) ?? false)
    }


    func calendarCoachPrompt(on day: LocalDay) -> String? {
        guard let today = self.day, let state else { return nil }
        let points: Int? = studyTimeUnavailable(on: day) ? nil : externalPoints?(day)
        return state.calendarCoachPrompt(on: day, today: today, externalPoints: points,
                                         externalRecorded: externalRecorded?(day) ?? false)
    }

    func signals(on day: LocalDay) -> LifePilotState.DaySignals? {
        guard !studyTimeUnavailable(on: day) else { return nil }
        return state?.signals(on: day, externalPoints: externalPoints?(day) ?? 0)
    }

    var goodStreak: Int {
        guard let day, let state else { return 0 }

        if studyTimeUnavailable(on: day) { return 0 }
        var count = (state.manualColor(on: day) ?? state.signals(on: day, externalPoints: externalPoints?(day) ?? 0).color) == .good ? 1 : 0
        var previous = try? day.adding(days: -1)
        while let d = previous, count < 400 {
            guard !studyTimeUnavailable(on: d) else { return 0 }
            guard color(on: d) == .good else { break }
            count += 1
            previous = try? d.adding(days: -1)
        }
        return count
    }

    func setDayColor(_ color: LifePilotState.DayColor?, on day: LocalDay) {
        perform { s, _ in try s.setDayColor(color, on: day, operationID: Self.newOperation()) }
    }

    func events(on day: LocalDay) -> [LifePilotState.EventRecord] { state?.events(on: day) ?? [] }



    func storedEvents(named title: String, on day: LocalDay) -> [LifePilotState.EventRecord]? {
        guard let state else { return nil }
        let key = TaskShaping.matchKey(title)
        return state.events(on: day).filter { TaskShaping.matchKey($0.title) == key }
            .compactMap { row in state.events.first(where: { $0.id == row.id }) }
    }

    func events(inPlanningDay day: LocalDay) -> [LifePilotState.PlanningDayEvent] { state?.events(inPlanningDay: day) ?? [] }

    var upcomingEvents: [LifePilotState.EventRecord] {
        guard let day, let state else { return [] }
        return state.upcomingEvents(from: day)
    }

    @ObservationIgnored var eventsChanged: ([LocalDay]) -> String? = { _ in nil }
    var eventPlanWarning: String?



    private func updateEventPlans(before: LifePilotState, date: LocalDay) {
        guard let state else { return }


        var near: [LocalDay] = (-2...1).compactMap { try? date.adding(days: $0) }
        if let today = self.day { near += (-1...1).compactMap { try? today.adding(days: $0) }.filter { !near.contains($0) } }
        let dates = near.filter { day in
            before.reservations(on: day) != state.reservations(on: day)
        }
        eventPlanWarning = dates.isEmpty ? nil : eventsChanged(dates)
    }

    @discardableResult
    func saveCalendarEdit(_ event: LifePilotState.EventRecord, on day: LocalDay,
                          original: LifePilotState.EventRecord?) -> Bool {
        guard confirmed(), let before = state, event.day == day.description,
              before.events.first(where: { $0.id == event.id }) == original else {
            message = "Etkinlik başka bir yerde değişti. Güncel kaydı açıp tekrar dene."
            return false
        }
        guard saveEvent(event) else { return false }
        updateEventPlans(before: before, date: day)
        return true
    }

    @discardableResult
    func saveEvent(_ event: LifePilotState.EventRecord) -> Bool {
        let saved = perform { s, _ in try s.saveEvent(event, operationID: Self.newOperation()) }
        if saved { syncEventNotifications(askPermission: event.reminder != .none) }
        return saved
    }








    @discardableResult
    func removeEvent(_ id: UUID, wholeSeries: Bool = false, shown: LifePilotState.EventRecord? = nil) -> Bool {
        guard let original = state?.events.first(where: { $0.id == id }), confirmed(),
              let before = state, before.events.first(where: { $0.id == id }) == original else {
            eventPlanWarning = "Etkinlik değişmiş. Güncel kaydı kontrol et."
            return false
        }
        if let shown, shown != original {
            message = Self.changedElsewhere
            return false
        }
        guard !original.isRepeating || wholeSeries else {
            message = "“\(original.title)” yineleyen bir etkinlik. Tek bir gününü ya da hepsini silmek için takvimde etkinliği aç."
            eventPlanWarning = message
            return false
        }
        guard perform({ s, _ in try s.removeEvent(id, operationID: Self.newOperation()) }) else { return false }
        if let date = original.localDay { updateEventPlans(before: before, date: date) }
        syncEventNotifications(askPermission: false)
        return true
    }

    static let changedElsewhere = "Etkinlik başka bir yerde değişti. Hiçbir şey silinmedi; güncel kaydı açıp tekrar dene."



    @discardableResult
    func skipEvent(_ id: UUID, on day: LocalDay, shown: LifePilotState.EventRecord) -> Bool {
        guard confirmed(), let before = state else { return false }
        guard before.events.first(where: { $0.id == id }) == shown else {
            message = Self.changedElsewhere
            return false
        }
        guard perform({ s, _ in try s.skipEvent(id, on: day, operationID: Self.newOperation()) }) else {
            if message == nil { message = "Bu gün silinemedi. Etkinliği yeniden aç." }
            return false
        }
        updateEventPlans(before: before, date: day)
        syncEventNotifications(askPermission: false)
        return true
    }



    static let seriesRemindersAhead = 8
    static let eventRemindersAhead = 36



    func syncEventNotifications(askPermission: Bool) {



        let now = Date()
        let coming: [(fire: Date, row: LifePilotState.EventRecord)] = (state?.events ?? []).flatMap { stored in
            LifePilotState.upcomingReminders(for: stored, timeZone: timeZone, now: now, limit: Self.seriesRemindersAhead)
        }.sorted { $0.fire < $1.fire }
        let requests: [LifeNotifier.Request] = coming.prefix(Self.eventRemindersAhead).map { next in
            let fire: Date = next.fire, e: LifePilotState.EventRecord = next.row
            let time = e.minute.map { String(format: " · %02d:%02d", $0 / 60, $0 % 60) } ?? ""
            let lead: String
            var when: String = ""
            switch e.reminder {
            case .hourBefore: lead = "1 saat sonra: "
            case .morning: lead = "Bugün: "
            case .weekBefore: lead = "1 hafta sonra: "
            case .custom: lead = ""; when = " · " + MyappPilotApp.shortDay(e.day)
            case .eveningBefore, .none: lead = "Yarın: "
            }

            return LifeNotifier.Request(id: LifeNotifier.prefix + e.id.uuidString + (e.isRepeating ? "@" + e.day : ""),
                                        title: lead + e.title, body: "Unutma" + when + time, fire: fire)
        }
        Task { await LifeNotifier.replaceAll(requests, askPermission: askPermission) }
        syncReminderNotifications(askPermission: askPermission)
    }



    func syncReminderNotifications(askPermission: Bool) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let now = Date()
        let requests = (state?.openReminders ?? []).compactMap { r -> LifeNotifier.Request? in

            let parts = (r.dueDay ?? "").split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            var hour = 9, minute = 0
            if let t = r.dueTime {
                let hm = t.split(separator: ":").compactMap { Int($0) }
                if hm.count == 2 { hour = hm[0]; minute = hm[1] }
            }
            var c = DateComponents(); c.year = parts[0]; c.month = parts[1]; c.day = parts[2]; c.hour = hour; c.minute = minute
            guard let fire = calendar.date(from: c), fire > now else { return nil }
            return LifeNotifier.Request(id: LifeNotifier.reminderPrefix + r.id.uuidString, title: r.title,
                                        body: r.dueTime == nil ? "Bugün" : "Bugün · " + (r.dueTime ?? ""), fire: fire)
        }
        Task { await LifeNotifier.replaceReminders(requests, askPermission: askPermission) }
    }

    static func text(_ error: LifePilotError) -> String {
        switch error {

        case .saveFailed: return WriteTally.unknownEndText
        case .noWorkout: return "Bugün için kayıtlı antrenman yok."
        case .unknownRecord: return "Kayıt bulunamadı; ekran yenilendi."
        case .invalidRecord: return "Kayıt bozuk görünüyor. Hiçbir şey değişmedi."
        case .invalidInput(let what):
            switch what {
            case "scheduleChanged": return "Takvim ya da çizelge bu taslak açıkken değişti. Hiçbir şey yazılmadı; taslak yenilendi, yeniden bakıp seç."
            case let place where place.hasPrefix("reminderPlace:"):
                return "Konduğu yer tutmuyor: " + place.dropFirst("reminderPlace:".count) + " Hiçbir şey yazılmadı; yerini kaldırıp kaydedebilir ya da süreyi değiştirebilirsin."
            case "reminderChanged": return "Bu hatırlatıcı açıldığından beri değişti ya da silindi. Hiçbir şey yazılmadı; listeden güncel hâlini aç."
            case "tooManyExercises": return "En fazla \(LifePilotState.maximumExercises) hareket eklenebilir."
            case "sets": return "Her harekette 1–\(LifePilotState.maximumSets) set olmalı."
            case "reps": return "Tekrar sayısı 1–200 arasında olmalı."
            case "kg": return "Ağırlık 0–500 kg arasında olmalı."
            case "emptyText", "exerciseName": return "Hareket adı boş olamaz."
            case "textTooLong": return "Ad en fazla \(LifePilotState.maximumTextLength) karakter olabilir."
            case "meal":
                return "Besin değerleri boş kalabilir; girilirse 0 ile en fazla \(Int(MealLog.maximumKilocalories)) kcal, "
                    + "\(Int(MealLog.maximumProteinGrams)) g protein, \(Int(MealLog.maximumCarbsGrams)) g karbonhidrat, "
                    + "\(Int(MealLog.maximumFatGrams)) g yağ arasında olmalı."
            case "nutritionTargets": return "Hedefler: kalori 800–6000, protein 20–400 g, karbonhidrat 10–1000 g, yağ 10–400 g."
            case "recipeNameEmpty": return "Tarife bir ad ver."
            case "recipeName": return "Tarif adı en fazla \(LifePilotState.maximumTextLength) karakter olabilir."
            case "recipeNote": return "Tarif notu en fazla \(LifePilotState.maximumRecipeNoteLength) karakter olabilir."
            case "recipeValues":
                return "Tarif değerleri boş kalabilir; girilirse 1 porsiyon 0 ile en fazla \(Int(MealLog.maximumKilocalories)) kcal, "
                    + "\(Int(MealLog.maximumProteinGrams)) g protein, \(Int(MealLog.maximumCarbsGrams)) g karbonhidrat, "
                    + "\(Int(MealLog.maximumFatGrams)) g yağ arasında olmalı."
            case "recipeDuplicate": return "Bu adla bir tarif zaten var."
            case "tooManyRecipes": return "En fazla \(LifePilotState.maximumRecipes) tarif saklanabilir."
            case "recipeGrams": return "Gram bu tarif için uygun değil; 1 porsiyonun gramını ve yazdığın sayıyı kontrol et."
            case "piece": return "Bölüm adı en fazla \(LifePilotState.maximumTextLength), notlar en fazla \(LifePilotState.maximumPieceNote) karakter olabilir."
            case "pieceName": return "Parçaya bir ad ver (en fazla \(LifePilotState.maximumTextLength) karakter)."
            case "pieceDuplicate": return "Bu parça ve bölüm zaten listede."
            case "tooManyPieces": return "En fazla \(LifePilotState.maximumPieces) parça saklanabilir; bitenlerden sil."
            case "bpm": return "Tempo 30–300 BPM arasında olmalı."
            case "tooManyMarks": return "Bu parçada çok kayıt var; eskilerden sil."
            case "portions": return "Porsiyon geçersiz."
            case "noMeals": return "Önce bugünün öğünlerini ekle."
            case "measurement": return "Ölçüm sıfırdan büyük bir sayı olmalı."
            case "fat": return "Yağ yüzde olarak 3–60 arasında, kg olarak kilodan az olmalı."
            case "target": return "Haftalık hedef 1–14 arasında olmalı."
            case "practiceMinutes": return "Günlük süre 0–600 dakika arasında olmalı."
            case "reminderTitle": return "Hatırlatıcıya bir ad yaz."
            case "reminderRepeat": return "Tekrar seçimi geçersiz."
            case "amount": return "Tutar sıfır veya üstü bir sayı olmalı."
            case "eventTitle": return "Etkinliğe bir ad ver."
            case "eventTime": return "Saat geçersiz."
            case "sleep": return "Uyku 1 ile 16 saat arasında olmalı; yatış ve kalkış saatini kontrol et."
            default: return "Girilen değeri kontrol et."
            }
        }
    }
}


enum LifeNumber {
    static func parse(_ text: String) -> Double?? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if t.isEmpty { return .some(nil) }
        guard let v = Double(t), v.isFinite else { return nil }
        return .some(v)
    }

    static func format(_ value: Double, digits: Int = 1) -> String {
        value.formatted(.number.precision(.fractionLength(0...digits)).locale(Locale(identifier: "tr_TR")))
    }
}
