import Foundation
#if canImport(SharedKernel)
import SharedKernel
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
#if canImport(StudyDomain)
import StudyDomain
#endif
#if canImport(SyncContracts)
import SyncContracts
#endif




@MainActor
struct CoachCommandRunner {
    let today: TodayScreenModel
    let life: LifePilotScreenModel


    var coach: CoachScreenModel? = nil
    var profile: ProfileScreenModel? = nil
    var link: ClaudeLink? = nil

    var open: ((String) -> Bool)? = nil

    var sync: DeviceSync? = nil




    var backup: (() -> String?)? = nil

    var restorePrevious: ((OwnerModule) -> String?)? = nil


    var study: StudyPilotScreenModel? = nil



    var goalBooks: (() -> [(id: UUID, title: String, fills: Bool)]?)? = nil



    var keptOn: ((LocalDay) -> [Range<Int>]?)? = nil



    var fromAfar = false


    var periodResults: (() -> CoachPilotState.PeriodResults?)? = nil

    static let noBackupText = "Önce kayıtların yedeği alınmalı; burada alınamıyor. Elle yap."






    func runLine(_ c: CoachCommand, card: CoachActionCard, item: Int) async -> String? {
        if Self.waitsForServer(c) {
            guard let backup else { return Self.noBackupText }
            if let why = backup() { return why }
            return await runStrongAwaited(c)
        }





        let bound = Self.writtenTargetKinds.contains(c.kind)
        guard CoachBoundLine.held({ bound ? stamp(c) : nil }, through: { today.refreshClock(); life.refreshClock() }) else {
            return CoachBoundLine.movedText
        }



        guard let cardDay = today.day, cardDay.description == card.day, life.day == cardDay else {
            return CoachActionCard.dayChangedReason
        }
        today.onlyOn = cardDay
        life.onlyOn = cardDay
        defer { today.onlyOn = nil; life.onlyOn = nil }
        return CoachOperation.with(card, item: item) {
            if c.kind == .removeFixedBlock {
                guard card.items.indices.contains(item) else { return "Kartın hedefi okunamadı." }

                return receipt { runSettings(c, fixedExpected: card.items[item].expected, requireFixedTarget: true) }
            }
            if c.kind == .attributePastReview {
                guard card.items.indices.contains(item), card.items[item].command == c else { return "Kartın hedefi okunamadı." }
                return receipt { runStudy(c, pastExpected: card.items[item].expected) }
            }
            if CoachCommand.schoolStudyKinds.contains(c.kind) {
                guard card.items.indices.contains(item), card.items[item].command == c else { return "Kartın hedefi okunamadı." }
                return receipt { runSchoolStudy(c, expected: card.items[item].expected) }
            }
            return run(c)
        }
    }





    func finishDone(_ c: CoachCommand, _ task: CoachPilotState.TaskRecord, wasDone: Bool) -> String? {
        let id = RecordID(task.id)
        if let minutes = c.minutes {
            return today.markDoneSaid(id, minutes: minutes) ? nil : (today.message ?? "Kaydedilemedi.")
        }
        guard let s = CoachCommand.minute(c.start), let e = CoachCommand.minute(c.end),
              CoachCommand.planningMinute(s) < CoachCommand.planningMinute(e) else { return "Saatler anlaşılamadı." }
        let start = CoachCommand.planningMinute(s), end = CoachCommand.planningMinute(e)
        if wasDone { return today.correctDone(id, start: start, end: end) ? nil : (today.message ?? "Kaydedilemedi.") }
        return today.markDone(id, start: start, end: end) ? nil : (today.message ?? "Kaydedilemedi.")
    }



    static func waitsForServer(_ c: CoachCommand) -> Bool {
        c.kind == .wipeServer || c.kind == .syncFirstStart
    }



    static let writtenTargetKinds: Set<CoachCommand.Kind> = [.editEvent, .removeEvent, .logExercise, .setHabit, .closePeriod]


    static func needsTarget(_ c: CoachCommand) -> Bool {
        if CoachCommand.schoolStudyKinds.contains(c.kind) { return true }
        switch c.kind {
        case .syncResolve, .syncFirstStart, .studyTimer, .editStudyRecord, .attributePastReview, .completeReview, .forgetNote, .removeFixedBlock: return true



        case .setFillTarget: return true



        case .editReminder, .completeReminder, .removeReminder, .removeGoal: return true



        case .habitDone: return c.bool("done") == false




        case .editEvent, .removeEvent, .logExercise, .setHabit, .closePeriod: return true
        default: return false
        }
    }



    func stamp(_ c: CoachCommand) -> String? {
        if CoachCommand.schoolStudyKinds.contains(c.kind) { return schoolStudyStamp(c) }
        switch c.kind {
        case .removeFixedBlock: return fixedRemovalStamp(c)
        case .editReminder, .completeReminder, .removeReminder, .removeGoal, .habitDone: return bridgeStamp(c)
        case .editEvent, .removeEvent, .logExercise, .setHabit, .closePeriod: return writtenStamp(c)
        case .forgetNote:
            guard let profile, let text = c.text,
                  case .success(let fact) = Self.one(profile.state?.facts ?? [], named: text, { $0.text }, where: "Tanışma notlarında")
            else { return nil }
            return profile.removalStamp(for: fact)
        case .syncResolve:
            guard let sync, let module = Self.syncModule(c.string("part")) else { return nil }
            return sync.cardStamp(resolve: module)
        case .syncFirstStart:
            return sync?.cardStampFirstStart()
        case .studyTimer:
            return study?.workspace?.coachTimerStamp()
        case .setFillTarget:
            guard let d = try? LocalDay(planningDayContaining: Date(), in: .current) else { return nil }
            return study?.workspace?.coachFillTargetStamp(book: c.string("book"), on: d)
        case .editStudyRecord:
            guard let d = CoachCommand.day(c.date) else { return nil }
            return study?.workspace?.coachRecordStamp(book: c.string("book") ?? "", day: d, chatOnly: c.minutes != nil)
        case .attributePastReview:
            guard let ws = study?.workspace, let d = CoachCommand.day(c.date), let moved = c.minutes,
                  let selection = try? ws.coachPastReviewSelection(book: c.string("book") ?? "", target: Self.reviewTarget(c),
                                                                  on: d, originalMinutes: c.int("sourceMinutes"), movedMinutes: moved)
            else { return nil }
            return selection.stamp
        case .completeReview:
            return study?.workspace?.coachReviewStamp(book: c.string("book") ?? "", target: Self.reviewTarget(c))
        default:
            return nil
        }
    }



    func staleTarget(_ c: CoachCommand, expected: String?) -> String? {
        guard Self.needsTarget(c) else { return nil }



        if Self.writtenTargetKinds.contains(c.kind) { today.refreshClock(); life.refreshClock() }
        if let expected, let now = stamp(c), now == expected { return nil }
        if c.kind == .attributePastReview {
            return "Hedef değişti ya da doğrulanamadı. Bu denemede yeni kayıt yazılmadı; önceki bir işlem varsa kayıtlarını kontrol et."
        }
        if CoachCommand.schoolStudyKinds.contains(c.kind) {
            return "Okul çalışmasının hedefi belirsiz, değişmiş ya da aynı kayıt zaten var. Bu denemede yeni kayıt yazılmadı. Kayıtları kontrol et."
        }
        if c.kind == .forgetNote {
            return "Not değişti veya doğrulanamadı. Silmedim. Güncel notları kontrol et."
        }
        if c.kind == .removeFixedBlock { return "Sabit zaman değişti ya da doğrulanamadı. Kaldırmadım. Yeniden kontrol et." }
        if [.editReminder, .completeReminder, .removeReminder, .removeGoal, .editEvent, .removeEvent, .logExercise, .setHabit, .closePeriod].contains(c.kind) {
            return "Bu kayıt kart yazıldığından beri değişti, silindi ya da doğrulanamadı. Hiçbir şey yazılmadı; güncel hâline bakıp yeniden iste."
        }
        if c.kind == .syncResolve || c.kind == .syncFirstStart {
            _ = open?("koc")
            return "Eşitleme sorusu kart yazıldığından beri değişti ya da doğrulanamadı; yapılmadı. Claude bağlantısı → Cihaz eşitleme'de iki tarafı görüp kendin seç."
        }
        return "TUS'ta bu satırın hedefi kart yazıldığından beri değişti ya da okunamadı; yapılmadı. İstersen koça yeniden sor."
    }






    func run(_ c: CoachCommand) -> String? { receipt { runUnchecked(c) } }

    private func receipt(_ line: () -> String?) -> String? {
        today.writes = WriteTally()
        life.writes = WriteTally()

        let pinned = today.onlyOn != nil
        if !pinned { today.onlyOn = today.day; life.onlyOn = life.day }
        defer { if !pinned { today.onlyOn = nil; life.onlyOn = nil } }
        let said = line()


        if today.writes.uncertain + life.writes.uncertain > 0 || said.map(WriteTally.uncertainTexts.contains) == true {
            return said.flatMap { WriteTally.uncertainTexts.contains($0) ? $0 : nil } ?? WriteTally.unknownEndText
        }
        guard said == nil, today.writes.changed + life.writes.changed == 0 else { return said }
        if today.writes.unavailable + life.writes.unavailable > 0 { return WriteTally.unavailableText }
        if today.writes.unchanged + life.writes.unchanged > 0 { return WriteTally.unchangedText }
        return nil
    }

    private func runUnchecked(_ c: CoachCommand) -> String? {



        if c.tier == .bPlus {
            guard let backup else { return Self.noBackupText }
            if let why = backup() { return why }
            return runStrong(c)
        }
        switch c.kind {
        case .addTask:
            guard let title = c.cleanTitle, let minutes = c.minutes else { return "Eksik bilgi." }


            let module: OwnerModule? = c.area == "tus" ? .study : (c.area == "yasam" ? .life : nil)
            let ok = today.addTask(title: title, minutes: minutes, tier: .normal, module: module)
            return ok ? nil : (today.message ?? "Listeye eklenemedi.")
        case .removeTask:
            guard let title = c.cleanTitle else { return "Eksik bilgi." }
            let pick = today.sameNameRemoval(named: title)


            if pick.noneOpen {


                let fixed = today.openFixed(named: title)
                if !fixed.isEmpty {
                    for f in fixed { if let why = today.removeFixedToday(f) { return why } }
                    return nil
                }
                return "Bugünkü listede açık \"\(title)\" yok."
            }



            if let why = pick.refusal(title) { return why }
            guard today.removeTasks(pick.remove.map { RecordID($0.id) }) else { return today.message ?? "Listeden çıkarılamadı." }
            return pick.keptNote.map(CoachLineResult.done)
        case .doneTask:
            guard let title = c.cleanTitle else { return "Eksik bilgi." }



            let correcting = c.correctsDone
            let found = correcting ? [] : today.openTasks(named: title)
            if !correcting, found.isEmpty {
                let fixed = today.openFixed(named: title)
                if fixed.count == 1, let f = fixed.first {
                    return today.markFixed(RecordID(f.block.id), .done) ? nil : (today.message ?? "Kaydedilemedi.")
                }
                if fixed.count > 1 { return "Bugün birden çok \"\(title)\" sabit saati var; elle seç." }
            }
            let pick = c.doneTaskTarget(open: found, done: correcting ? today.doneTasks(named: title) : [])
            guard let task = pick.task else { return pick.refusal }
            return finishDone(c, task, wasDone: correcting)
        case .addWater:
            guard let ml = c.amount else { return "Eksik bilgi." }
            return life.changeWater(by: Int(ml)) ? nil : (life.message ?? "Kaydedilemedi.")
        case .sleep:
            guard let bed = CoachCommand.minute(c.start), let wake = CoachCommand.minute(c.end) else { return "Saatler anlaşılamadı." }
            return life.setSleep(bed: bed, wake: wake) ? nil : (life.message ?? "Kaydedilemedi.")
        case .practice:
            guard let minutes = c.minutes else { return "Eksik bilgi." }
            return life.addPractice(minutes, c.area == "bateri" ? .drums : .english) ? nil : (life.message ?? "Kaydedilemedi.")
        case .workoutDone:
            return life.markWorkoutDone() ? nil : (life.message ?? "Kaydedilemedi.")
        case .addEvent:
            guard let title = c.cleanTitle, let day = CoachCommand.day(c.date) else { return "Eksik bilgi." }
            var event = LifePilotState.EventRecord(day: day, title: title)
            guard event.applyHours(start: CoachCommand.minute(c.start), end: CoachCommand.minute(c.end),
                                   overnight: false, travel: c.minutes ?? 0) else { return "Etkinlik saatlerini kontrol et." }


            if c.string("unit") != nil || c.string("remind") != nil {
                var change = LifePilotState.EventRecord.Change()
                change.unit = c.string("unit"); change.every = c.int("every"); change.until = CoachCommand.day(c.string("until"))
                change.remind = c.string("remind"); change.remindAt = c.string("remindAt")
                do { event = try event.changed(change) } catch let r as LifePilotState.EventRecord.Refusal { return r.text } catch { return "Takvime eklenemedi." }
            }
            guard life.saveCalendarEdit(event, on: day, original: nil) else { return life.message ?? "Takvime eklenemedi." }
            if let warning = life.eventPlanWarning { today.message = warning; life.eventPlanWarning = nil }
            return nil
        case .morningPlan:
            let n = today.notesToday
            let ok = today.setMorning(obstacle: c.title ?? n.obstacle, ifThen: c.cleanNote ?? n.ifThen)
            return ok ? nil : (today.message ?? "Kaydedilemedi.")
        case .closeDay:

            let n = today.notesToday
            let ok = today.closeDay(firstTomorrow: c.cleanNote ?? n.firstTomorrow, note: n.closingNote)
            return ok ? nil : (today.message ?? "Kaydedilemedi.")
        case .dayPlan:


            return "Gün planı önce önizlemede onaylanmalı."
        case .aheadTask:


            guard let a = Self.aheadOriginal(c), let request = c.requestID else { return "Eksik bilgi." }
            let outcome = today.addAheadFromClaude(kind: a.kind, title: a.title, minutes: a.minutes, start: a.start,
                                                   on: a.day, requestID: request)
            switch outcome {
            case .added: return nil
            case .alreadyThere: return CoachLineResult.done(AheadPlan.claudeAlreadyThere)
            case .refused(let why): return why
            }
        default:
            return runMore(c)
        }
    }




    nonisolated static func aheadOriginal(_ c: CoachCommand) -> AheadPlan.ClaudeOriginal? {
        guard c.kind == .aheadTask, let kind = AheadPlan.Kind(wire: c.string("type") ?? ""),
              let day = CoachCommand.day(c.date) else { return nil }
        let start: Int? = CoachCommand.minute(c.start).map(CoachCommand.planningMinute)
        return AheadPlan.ClaudeOriginal(kind: kind, title: c.cleanTitle, minutes: c.minutes, start: start, day: day)
    }

    static func same(_ a: String, _ b: String) -> Bool { TaskShaping.matchKey(a) == TaskShaping.matchKey(b) }


    static func one<T>(_ list: [T], named title: String, _ name: (T) -> String, where place: String) -> Result<T, Failure> {
        let found = list.filter { same(name($0), title) }
        guard found.count == 1, let first = found.first else {
            return .failure(Failure(text: found.isEmpty ? "\(place) \"\(title)\" yok."
                                                        : "\(place) \(found.count) tane \"\(title)\" var; elle seç."))
        }
        return .success(first)
    }

    struct Failure: Error { let text: String }




    func todayDid(_ change: () -> Void) -> String? {
        today.message = nil
        let before = today.writes
        change()
        return today.writes.since(before).lineResult(message: today.message)
    }

    func lifeDid(_ change: () -> Void) -> String? {
        life.message = nil
        let before = life.writes
        change()
        return life.writes.since(before).lineResult(message: life.message)
    }

    private func runMore(_ c: CoachCommand) -> String? {
        let activity: LifePilotState.Activity = c.area == "bateri" ? .drums : .english
        switch c.kind {
        case .lockTask:
            guard let title = c.cleanTitle, let locked = c.bool("locked") else { return "Eksik bilgi." }
            let found = today.tasks.filter { Self.same($0.title, title) }
            guard found.count == 1, let task = found.first else {
                return found.isEmpty ? "Bugünkü listede \"\(title)\" yok." : "Listede birden çok \"\(title)\" var; elle seç."
            }
            return todayDid { today.setLocked(RecordID(task.id), locked) }
        case .setDayType:
            let type: DayType = c.string("type") == "nobet" ? .shift : (c.string("type") == "yorgun" ? .lowEnergy : .normal)
            let level: PlanLevel? = c.string("level").flatMap { ["a": PlanLevel.a, "b": .b, "c": .c][$0] }
            return todayDid { today.setDay(type: type, level: level) }
        case .setStudyDay:
            let kind: StudyDayKind? = c.string("kind") == "ders" ? .classDay : (c.string("kind") == "serbest" ? .freeDay : nil)
            return todayDid { today.setStudyDay(kind) }
        case .postponePassed:
            let reasons: [String: PostponeReason] = ["yorgun": .tired, "zamanyok": .noTime, "unuttum": .forgot,
                                                     "istemedim": .unwilling, "diger": .other]
            let ids = today.passedTaskIDs
            guard !ids.isEmpty else { return "Saati geçmiş açık iş yok." }
            if let r = c.string("reason").flatMap({ reasons[$0] }) {

                today.message = nil
                today.leavePassedForTomorrow(reason: r, taskIDs: ids)
                return today.message
            }

            today.leavePassedForTomorrow()
            return nil
        case .addRoutine:
            let monthDay = c.int("ayin"), weekly = c.int("haftada")
            guard let title = c.cleanTitle, let minutes = c.minutes,
                  let days = monthDay != nil || weekly != nil ? [] : c.strings("days")?.compactMap({ Int($0) })
            else { return "Eksik bilgi." }
            let tier: TaskTier = c.string("tier") == "minimum" ? .minimum : (c.string("tier") == "ideal" ? .ideal : .normal)
            let module: OwnerModule? = c.area == "tus" ? .study : (c.area == "yasam" ? .life : nil)
            today.message = nil
            return today.addRoutine(title: title, minutes: minutes, priority: 5, tier: tier, weekdays: days, module: module,
                                    monthDay: monthDay, weekly: weekly)
                ? nil : (today.message ?? "Kaydedilemedi.")
        case .removeRoutine:
            guard let title = c.cleanTitle else { return "Eksik bilgi." }
            switch Self.one(today.routine.items, named: title, { $0.task.title }, where: "Kendiliğinden eklenen işlerde") {
            case .success(let item):

                today.message = nil
                return today.removeRoutine(item.id) ? nil : (today.message ?? "Kaydedilemedi.")
            case .failure(let f): return f.text
            }
        case .badDay:
            guard let on = c.bool("on") else { return "Eksik bilgi." }
            guard today.isBadDay != on else { return nil }
            return todayDid { today.toggleBadDay() }
        case .reopenDay:
            today.message = nil
            return today.reopenDay() ? nil : (today.message ?? "Gün açılamadı.")
        case .reorderTasks:
            guard let titles = c.strings("titles") else { return "Eksik bilgi." }
            var order: [UUID] = []
            for title in titles {
                let found = today.tasks.filter { Self.same($0.title, title) }
                guard !found.isEmpty else { return "Bugünkü listede \"\(title)\" yok." }
                order += found.map(\.id)
            }

            order += today.tasks.map(\.id).filter { !order.contains($0) }
            today.message = nil
            return today.reorderTasks(order) ? nil : (today.message ?? "Sıralanamadı.")
        case .undoWorkout:
            return lifeDid { life.undoWorkout() }
        case .setWorkoutTarget:
            guard let n = c.int("count") else { return "Eksik bilgi." }
            return lifeDid { life.setWeeklyTarget(n) }
        case .addMeal:
            guard let title = c.cleanTitle else { return "Eksik bilgi." }
            life.message = nil
            return life.saveMeal(id: nil, title: title, protein: c.number("protein"), kcal: c.number("kcal"),
                                 carbs: c.number("carbs"), fat: c.number("fat"), estimate: true, on: CoachCommand.day(c.date))
                ? nil : (life.message ?? "Kaydedilemedi.")
        case .removeMeal:
            guard let title = c.cleanTitle, let day = life.day else { return "Eksik bilgi." }
            switch Self.one(life.meals(on: day), named: title, { $0.title }, where: "Bugünkü öğünlerde") {
            case .success(let meal): return lifeDid { life.removeMeal(meal.id) }
            case .failure(let f): return f.text
            }
        case .nutritionComplete:
            return c.bool("done") == true ? lifeDid { life.markNutritionComplete() } : lifeDid { life.clearNutritionMark() }
        case .setWaterTarget:
            guard let ml = c.amount else { return "Eksik bilgi." }
            return lifeDid { life.setWaterTarget(Int(ml)) }
        case .setProteinTarget:
            return lifeDid { life.setProteinTarget(c.amount.map { Int($0) }) }
        case .logWeight:
            guard let kg = c.amount else { return "Eksik bilgi." }
            life.message = nil

            switch life.addMeasurement(.weight, value: kg, condition: nil, confirmed: false, fat: c.number("fat")) {
            case .saved: return nil
            case .needsConfirmation: return "Önceki tartıdan çok farklı; Yaşam'dan elle onaylayarak kaydet."
            case .failed: return life.message ?? "Kaydedilemedi."
            }
        case .clearSleep:
            return lifeDid { life.clearSleep() }
        case .clearPractice:
            return lifeDid { life.clearPractice(activity) }
        case .setPracticeMinutes:
            guard let m = c.minutes else { return "Eksik bilgi." }
            life.message = nil
            return life.setPracticeMinutes(m, activity) ? nil : (life.message ?? "Kaydedilemedi.")
        case .addReminder:

            let day = CoachCommand.day(c.date)
            guard let title = c.cleanTitle, day != nil || c.date == CoachCommand.undatedWord else { return "Eksik bilgi." }
            let areas: [String: LifePilotState.Area] = ["arac": .vehicle, "ev": .home, "butce": .budget,
                                                        "abonelik": .subscription, "diger": .other]
            let units: [String: LifePilotState.RepeatUnit] = ["gun": .day, "hafta": .week, "ay": .month, "yil": .year]
            let unit = c.string("unit").flatMap { units[$0] }
            var reminder = LifePilotState.ReminderRecord(area: c.string("category").flatMap { areas[$0] } ?? .other,
                                                          title: title, dueDay: day, amount: c.amount,
                                                          repeatEvery: unit == nil ? nil : c.int("every"), repeatUnit: unit,
                                                          dueTime: c.start)

            reminder.fromDay = CoachCommand.day(c.string("from"))?.description
            reminder.minutes = c.minutes
            reminder.priority = c.string("priority").flatMap { ["onemli": 1, "dusuk": 3][$0] }
            reminder.place = c.string("place")
            reminder.note = c.string("note")
            life.message = nil
            return life.saveReminder(reminder) ? nil : (life.message ?? "Kaydedilemedi.")
        case .completeReminder, .removeReminder:
            guard let title = c.cleanTitle else { return "Eksik bilgi." }
            let open = (life.state?.reminders ?? []).filter { $0.completedDay == nil }
            switch Self.one(open, named: title, { $0.title }, where: "Açık hatırlatıcılarda") {
            case .success(let r):
                return c.kind == .completeReminder ? lifeDid { life.completeReminder(r.id) } : lifeDid { life.removeReminder(r.id) }
            case .failure(let f): return f.text
            }
        case .setDayColor:
            guard let day = CoachCommand.day(c.date) else { return "Eksik bilgi." }
            let colors: [String: LifePilotState.DayColor] = ["iyi": .good, "orta": .okay, "kotu": .bad]
            return lifeDid { life.setDayColor(c.string("color").flatMap { colors[$0] }, on: day) }
        case .removeEvent:
            guard let title = c.cleanTitle, let day = CoachCommand.day(c.date) else { return "Eksik bilgi." }
            switch Self.one(life.events(on: day), named: title, { $0.title }, where: "O gün takvimde") {
            case .success(let e): return lifeDid { life.removeEvent(e.id) }
            case .failure(let f): return f.text
            }
        case .editEvent:
            guard let title = c.cleanTitle, let day = CoachCommand.day(c.date) else { return "Eksik bilgi." }
            switch Self.one(life.events(on: day), named: title, { $0.title }, where: "O gün takvimde") {
            case .failure(let f): return f.text
            case .success(let row):

                guard let stored = life.state?.events.first(where: { $0.id == row.id }), let own = stored.localDay else { return "Etkinlik okunamadı." }
                if let why = stored.scopeRefusal(wholeSeries: c.string("scope") == CoachCommand.wholeSeriesWord) { return why }
                var change = LifePilotState.EventRecord.Change()
                change.title = c.string("newTitle"); change.day = CoachCommand.day(c.string("newDate"))
                change.allDay = c.start == CoachCommand.noHourWord
                change.start = change.allDay ? nil : CoachCommand.minute(c.start)
                change.end = CoachCommand.minute(c.end); change.travel = c.minutes
                change.unit = c.string("unit"); change.every = c.int("every"); change.until = CoachCommand.day(c.string("until"))
                change.remind = c.string("remind"); change.remindAt = c.string("remindAt")
                let event: LifePilotState.EventRecord
                do { event = try stored.changed(change) } catch let r as LifePilotState.EventRecord.Refusal { return r.text } catch { return "Etkinlik düzeltilemedi." }
                guard event != stored else { return "Değişen bir şey yok." }
                return lifeDid {
                    if life.saveCalendarEdit(event, on: event.localDay ?? own, original: stored), let warning = life.eventPlanWarning {
                        today.message = warning
                        life.eventPlanWarning = nil
                    }
                }
            }
        case .addGoal:
            guard let title = CoachCommand.cleanGoal(c.title) else { return "Eksik bilgi." }
            var goals = today.goalBook.longTerm
            guard goals.count < CoachPilotState.longTermLimit else {
                return "En çok \(CoachPilotState.longTermLimit) uzun dönem hedef olur; önce birini kaldır."
            }
            guard !goals.contains(where: { Self.same($0.title, title) }) else { return "\"\(title)\" hedefi zaten var." }
            if let due = CoachCommand.day(c.date) {



                var bookID: UUID?
                if let name = c.string("book") {
                    guard let books = goalBooks?() else { return "TUS kitapları okunamadı; hedefi kitapsız ekle ya da sonra dene." }
                    switch Self.one(books, named: name, { $0.title }, where: "TUS kitaplarında") {
                    case .success(let book): bookID = book.id
                    case .failure(let f): return f.text
                    }
                }
                goals.append(CoachPilotState.LongTermGoal(title: title, month: String(due.description.prefix(7)), day: due.description,
                                                          bookID: bookID, wish: c.string("wish") == "evet" ? true : nil,
                                                          fills: bookID != nil && c.string("measure") == "doldurma" ? true : nil,
                                                          reviews: c.string("measure") == CoachCommand.reviewMeasure ? true : nil))
            } else {
                goals.append(CoachPilotState.LongTermGoal(title: title, month: c.string("month")))
            }
            today.message = nil
            return today.setLongTermGoals(goals) ? nil : (today.message ?? "Kaydedilemedi.")
        case .removeGoal:
            guard let title = c.title else { return "Eksik bilgi." }
            switch Self.one(today.goalBook.longTerm, named: title, { $0.title }, where: "Uzun dönem hedeflerde") {
            case .success(let goal):
                today.message = nil
                return today.setLongTermGoals(today.goalBook.longTerm.filter { $0.id != goal.id })
                    ? nil : (today.message ?? "Kaydedilemedi.")
            case .failure(let f): return f.text
            }
        case .rememberNote:
            guard let profile, let text = c.cleanNote else { return "Tanışma notları burada açık değil." }
            profile.message = nil
            return profile.add(text) ? nil : (profile.message ?? "Not eklenemedi (zaten var olabilir).")
        case .forgetNote:
            guard let profile, let text = c.text else { return "Tanışma notları burada açık değil." }
            switch Self.one(profile.state?.facts ?? [], named: text, { $0.text }, where: "Tanışma notlarında") {
            case .success(let fact):
                profile.message = nil
                return profile.remove(fact) ? nil : (profile.message ?? "Not silinemedi.")
            case .failure(let f): return f.text
            }
        case .newChat:
            guard let coach else { return "Koç burada açık değil." }

            Task { @MainActor in coach.newChat() }
            return nil
        case .setDefaultModel:
            guard let coach else { return "Koç burada açık değil." }
            coach.coachModel = c.string("model") == "opus" ? .opus : .sonnet
            return nil
        case .setAskBeforeSend:
            guard let coach, c.bool("on") == true else { return "Bunu yalnız sen elle değiştirirsin (Koç → Ayarlar)." }
            coach.askBeforeSend = true
            return nil
        case .setAutoRunSmall:
            guard let coach, c.bool("on") == false else { return "Bunu yalnız sen elle değiştirirsin (Koç → Ayarlar)." }
            coach.autoRunSmall = false
            return nil
        case .setBridgeAskEach:
            guard let link, c.bool("on") == true else { return "Bunu yalnız sen elle değiştirirsin (Koç → Ayarlar)." }
            link.askEach = true
            return nil
        case .openScreen:
            guard let open, let screen = c.string("screen") else { return "Ekran açılamadı." }
            return open(screen) ? nil : "Bu ekran bulunamadı."
        default:

            if CoachCommand.strongKinds.contains(c.kind) { return runStrong(c) }
            if CoachCommand.laterTodayLifeKinds.contains(c.kind) || CoachCommand.writtenGapKinds.contains(c.kind) { return runLater(c) }
            if CoachCommand.settingsKinds.contains(c.kind) { return runSettings(c) }
            if CoachCommand.studyKinds.contains(c.kind) { return runStudy(c) }
            return "Bu işlem bu sürümde yapılamıyor."
        }
    }
}
