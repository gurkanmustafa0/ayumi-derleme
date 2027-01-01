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



extension CoachCommandRunner {
    func runLater(_ c: CoachCommand) -> String? {
        switch c.kind {
        case .undoDone:
            guard let title = c.cleanTitle else { return "Eksik bilgi." }
            let done = today.tasks.filter { today.completedTaskIDs.contains($0.id) }
            switch Self.one(done, named: title, { $0.title }, where: "Bugün bitenlerde") {
            case .success(let task): return todayDid { today.unmarkDone(RecordID(task.id)) }
            case .failure(let f): return f.text
            }
        case .habitDone:
            guard let title = c.cleanTitle else { return "Eksik bilgi." }
            switch Self.one(today.habitsToday + today.flexHabitsToday, named: title, { $0.item.task.title },
                            where: "Alışkanlıklarda") {
            case .success(let habit):

                if let minutes = c.minutes {
                    return todayDid { today.logHabit(habit.item.id, minutes: minutes) }
                }
                if c.bool("done") == false {

                    if !today.canUndoHabit(habit.item.id), let last = habit.logs.last {
                        return todayDid { today.removeHabitLog(last.id) }
                    }
                    guard habit.done else { return "\"\(title)\" zaten işaretli değil." }
                    guard today.canUndoHabit(habit.item.id) else {
                        return "Bu işareti uygulama kayıttan koydu; kaydın kendisini düzelt."
                    }
                    return todayDid { today.undoHabitDone(habit.item.id) }
                }

                if habit.item.weekly != nil {
                    guard !habit.done else { return "\"\(title)\" için bugün zaten giriş var; ayrıca eklenecekse dakikasını söyle." }
                    return todayDid { today.logHabit(habit.item.id, minutes: habit.item.task.minutes) }
                }
                guard !habit.done else { return "\"\(title)\" bugün zaten yapıldı." }
                return todayDid { today.markHabitDone(habit.item.id) }
            case .failure(let f): return f.text
            }
        case .carryOver, .dismissLeftovers:
            let offer = today.unfinishedOffer
            guard !offer.isEmpty else { return "Önceki günlerden kalan iş yok." }
            var ids = Set<UUID>()
            if c.bool("all") == true {
                ids = Set(offer.map(\.task.id))
            } else {
                for title in c.strings("titles") ?? [] {
                    switch Self.one(offer, named: title, { $0.task.title }, where: "Önceki günlerden kalanlarda") {
                    case .success(let found): ids.insert(found.task.id)
                    case .failure(let f): return f.text
                    }
                }
            }
            guard !ids.isEmpty else { return "Eksik bilgi." }
            return c.kind == .carryOver ? todayDid { today.carryOver(ids) } : todayDid { today.dismissLeftovers(ids) }
        case .replan:

            today.previewRequested = true
            _ = open?("bugun")
            return nil
        case .undoPlan:
            guard today.canUndo else { return "Geri alınacak kabul edilmiş bir plan yok." }
            return todayDid { today.undo() }
        case .editMeal:
            guard let title = c.cleanTitle, let day = life.day else { return "Eksik bilgi." }
            switch Self.one(life.meals(on: day), named: title, { $0.title }, where: "Bugünkü öğünlerde") {
            case .success(let meal):
                life.message = nil
                let ok = life.saveMeal(id: meal.id, title: c.string("newTitle") ?? meal.title,
                                       protein: c.number("protein") ?? meal.proteinGrams,
                                       kcal: c.number("kcal") ?? meal.kilocalories,
                                       carbs: c.number("carbs") ?? meal.carbsGrams, fat: c.number("fat") ?? meal.fatGrams,
                                       estimate: meal.isEstimate)
                return ok ? nil : (life.message ?? "Kaydedilemedi.")
            case .failure(let f): return f.text
            }
        case .addRecipeMeal, .removeRecipe:
            guard let title = c.cleanTitle else { return "Eksik bilgi." }
            switch Self.one(life.recipes, named: title, { $0.name }, where: "Tariflerimde") {
            case .success(let recipe):
                if c.kind == .removeRecipe { return lifeDid { life.removeRecipe(recipe.id) } }
                life.message = nil
                return life.addRecipeMeal(recipe, portions: c.number("portions") ?? 1) ? nil : (life.message ?? "Kaydedilemedi.")
            case .failure(let f): return f.text
            }
        case .saveRecipe:
            guard let title = c.cleanTitle else { return "Eksik bilgi." }

            let existing = life.recipes.first { Self.same($0.name, title) }
            let recipe = LifePilotState.RecipeRecord(id: existing?.id ?? UUID(), name: existing?.name ?? title,
                                                     kilocalories: c.number("kcal") ?? existing?.kilocalories,
                                                     proteinGrams: c.number("protein") ?? existing?.proteinGrams,
                                                     carbsGrams: c.number("carbs") ?? existing?.carbsGrams,
                                                     fatGrams: c.number("fat") ?? existing?.fatGrams,
                                                     note: c.string("note") ?? existing?.note, portionGrams: existing?.portionGrams)
            life.message = nil
            return life.saveRecipe(recipe) ? nil : (life.message ?? "Kaydedilemedi.")
        case .removeMeasurement:
            guard let day = CoachCommand.day(c.date) else { return "Eksik bilgi." }
            let metric: LifePilotState.Metric = c.string("metric") == "bel" ? .waist : .weight
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = life.timeZone
            guard let start = try? day.start(in: life.timeZone) else { return "Tarih anlaşılamadı." }
            let onDay = life.measurements(metric).filter { calendar.isDate($0.takenAt, inSameDayAs: start) }
            guard let last = onDay.max(by: { $0.takenAt < $1.takenAt }) else {
                return "O gün \(metric == .weight ? "kilo" : "bel") ölçümü yok."
            }
            return lifeDid { life.removeMeasurement(last.id) }
        case .logMeasure:
            let metrics: [String: LifePilotState.Metric] = ["bel": .waist, "boyun": .neck, "kalca": .hip, "sagkol": .rightArm, "solkol": .leftArm, "gogus": .chest]
            guard let metric = c.string("metric").flatMap({ metrics[$0] }), let cm = c.amount else { return "Eksik bilgi." }

            var taken: Date?
            if c.date != nil {
                guard let written = CoachCommand.day(c.date) else { return "Tarih anlaşılamadı." }
                switch LifePilotState.measureDay(written: written, now: Date(), zone: life.timeZone) {
                case .now: break
                case .earlier(let start): taken = start
                case .future: return "Gelecek bir güne ölçüm yazılmaz."
                }
            }
            life.message = nil
            switch life.addMeasurement(metric, value: cm, condition: nil, confirmed: false, takenAt: taken) {
            case .saved: return nil
            case .needsConfirmation: return "Önceki ölçümden çok farklı; Yaşam'dan elle onaylayarak kaydet."
            case .failed: return life.message ?? "Kaydedilemedi."
            }
        case .setNutritionTargets:
            var values: [String: Int] = [:], clearing: Set<String> = []
            for key in ["kcal", "protein", "carbs", "fat"] {
                if let n = c.number(key) { values[key] = Int(n) } else if c.string(key) == CoachCommand.clearWord { clearing.insert(key) }
            }
            guard let state = life.state, let targets = state.nutritionTargets(setting: values, clearing: clearing) else { return "Hedef değerlerini kontrol et." }
            guard targets != state.nutritionTargets else { return "Hedefler zaten böyle." }
            return lifeDid { life.setNutritionTargets(targets) }
        case .logExercise:
            guard let title = c.cleanTitle else { return "Eksik bilgi." }
            guard let workout = life.todayWorkout else { return "Bugün antrenman yapıldı sayılmamış; önce onu kaydet." }
            var sets: [LifePilotState.SetRecord]?
            if c.string("sets") != CoachCommand.clearWord {
                guard let read = CoachCommand.exerciseSets(c.string("sets")) else { return "Setler anlaşılamadı." }
                sets = read.map { LifePilotState.SetRecord(reps: $0.reps, kg: $0.kg) }
            }
            do {
                let list = try LifePilotState.exercises(workout.exercises, setting: title, sets: sets)
                guard list != workout.exercises else { return "Hareket zaten böyle kayıtlı." }
                return lifeDid { _ = life.setExercises(list) }
            } catch LifePilotError.unknownRecord {
                return "Bugünkü antrenmanda \"\(title)\" yok."
            } catch {
                return "Bir antrenmanda en çok \(LifePilotState.maximumExercises) hareket, harekette en çok \(LifePilotState.maximumSets) set olur."
            }
        case .startPeriod:
            guard today.goalBook.period == nil else { return "Açık bir dönem var; önce o bitmeli." }

            func noon(_ text: String?) -> Date? { CoachCommand.day(text).flatMap { try? $0.start(in: .current) }.map { $0.addingTimeInterval(12 * 3600) } }
            return todayDid { today.startPeriod(goals: [], start: noon(c.date), end: noon(c.string("until"))) }
        case .closePeriod:
            guard let period = today.goalBook.period, let day = today.day else { return "Açık dönem yok." }
            guard period.isOver(on: day) else { return "Dönem henüz bitmedi; son günü geçince kapanır." }
            guard let results = periodResults?() else { return "Dönem sonuçları şu an hesaplanamadı; Hedefler'den kapat." }
            return todayDid { today.closePeriod(note: c.text, results: results) }
        case .setHabit:
            guard let title = c.cleanTitle else { return "Eksik bilgi." }
            switch Self.one(today.routine.items, named: title, { $0.task.title }, where: "Kendiliğinden eklenen işlerde") {
            case .failure(let f): return f.text
            case .success(let item):
                var fields: [String: String] = [:]
                for key in CoachCommand.habitFields { if let v = c.string(key) { fields[key] = v } }
                let habit: DailyRoutine.Habit?
                do {
                    habit = try DailyRoutine.Habit.written(item.habit, fields: fields, minimumMinutes: c.int("minimumMinutes"), clear: CoachCommand.clearWord)
                } catch {
                    return "Ayrıntılar kaydedilemiyor: yazılar çok uzun ya da en küçük hâlin süresi yok."
                }
                guard habit != item.habit else { return "Ayrıntılar zaten böyle." }
                today.message = nil
                return today.saveHabit(habit, for: item.id) ? nil : (today.message ?? "Kaydedilemedi.")
            }
        case .setTheme:
            let book = today.state?.theme ?? ThemeBook()
            guard let next = book.written(mode: c.string("mode"), light: c.string("light"), dark: c.string("dark"),
                                          at: Date().timeIntervalSinceReferenceDate) else {
                return "Bu adla tema yok. Olanlar: " + book.themeNames.joined(separator: ", ")
            }
            guard next != book else { return "Görünüm zaten böyle." }
            return today.saveTheme(next)
        case .importSchedule:


            guard let rows = c.string("rows").flatMap(ScheduleImport.rows(json:)), !rows.isEmpty else { return "Çizelge satırları okunamadı." }
            guard life.state != nil else { return "Yaşam verisi açılamadı." }
            life.scheduleRows = .init(rows: rows)
            return nil
        case .editReminder:
            guard let title = c.cleanTitle else { return "Eksik bilgi." }
            let open = (life.state?.reminders ?? []).filter { $0.completedDay == nil }
            switch Self.one(open, named: title, { $0.title }, where: "Açık hatırlatıcılarda") {
            case .success(let found):
                var r = found
                if let n = c.string("newTitle") { r.title = n }
                if let d = CoachCommand.day(c.date) {
                    r.dueDay = d.description

                    if r.anchorDay != nil { r.anchorDay = d.day }
                }
                if let s = c.start { r.dueTime = s }
                if let a = c.amount { r.amount = a }

                if let p = r.plannedDay, let due = r.dueDay, p > due || r.fromDay.map({ p < $0 }) ?? (p != due) { r.plannedDay = nil; r.plannedStart = nil }


                if let plan = CoachCommand.day(c.string("planDate")) {
                    guard let state = life.state, let now = life.day else { return "Kayıtlar okunamadı." }
                    let start = CoachCommand.minute(c.string("planStart"))
                    switch state.planning(r, on: plan, start: start, today: now, nowMinute: life.nowMinute, kept: keptOn?(plan)) {
                    case .success(let planned): r = planned
                    case .failure(let why): return why.text
                    }
                }
                life.message = nil
                return life.saveReminder(r, original: found) ? nil : (life.message ?? "Kaydedilemedi.")
            case .failure(let f): return f.text
            }
        case .addPeriodGoal:
            guard let title = CoachCommand.cleanGoal(c.title) else { return "Eksik bilgi." }
            guard let period = today.goalBook.period else {
                return "Açık dönem yok; önce Bugün › Hedefler'den dönemi başlat."
            }
            guard period.goals.count < CoachPilotState.periodGoalLimit else {
                return "Bir dönemde en çok \(CoachPilotState.periodGoalLimit) hedef olur; önce birini kaldır."
            }
            guard !period.goals.contains(where: { Self.same($0.title, title) }) else {
                return "Bu dönemde \"\(title)\" hedefi zaten var."
            }
            let measure = c.string("measure").flatMap(CoachPilotState.GoalMeasure.init(rawValue:))
            if c.string("measure") != nil, measure == nil { return "Hedefin ölçüsü anlaşılamadı." }
            var bookID: UUID?
            if let measure, measure.namesBook {
                guard let name = c.string("book") else { return "Eksik bilgi." }
                guard let books = goalBooks?() else { return "TUS kitapları okunamadı; hedefi Bugün › Hedefler'den ekle." }
                switch Self.one(books, named: name, { $0.title }, where: "TUS kitaplarında") {
                case .success(let book):
                    if measure == .tusBookFillPercent, !book.fills { return "Soru kitabı doldurulmaz; konu kitabı seç." }
                    bookID = book.id
                case .failure(let f): return f.text
                }
            }
            let goal = CoachPilotState.PeriodGoal(title: title, measure: measure,
                                                  target: measure == nil ? nil : c.number("target"), bookID: bookID)
            today.message = nil
            return today.setPeriodGoals(period.goals + [goal]) ? nil : (today.message ?? "Kaydedilemedi.")
        case .removePeriodGoal:
            guard let title = CoachCommand.cleanGoal(c.title) else { return "Eksik bilgi." }
            guard let period = today.goalBook.period else { return "Açık dönem yok." }
            switch Self.one(period.goals, named: title, { $0.title }, where: "Dönem hedeflerinde") {
            case .success(let goal):
                today.message = nil
                return today.setPeriodGoals(period.goals.filter { $0.id != goal.id }) ? nil : (today.message ?? "Kaydedilemedi.")
            case .failure(let f): return f.text
            }
        default:
            return "Bu işlem bu sürümde yapılamıyor."
        }
    }
}
