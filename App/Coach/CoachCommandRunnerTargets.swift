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







extension CoachCommandRunner {
    func bridgeStamp(_ c: CoachCommand) -> String? {
        switch c.kind {
        case .removeTask, .doneTask:
            guard let title = c.cleanTitle else { return nil }



            if c.correctsDone {
                guard let day = today.day, let state = today.state else { return nil }
                let ticks = state.record(for: day).completed
                let found = today.doneTasks(named: title).map { task in
                    DoneMark(task: task, tick: ticks.first(where: { $0.taskID == task.id }))
                }
                return Self.stampOne("done", found)
            }
            let tasks = today.openTasks(named: title)
            if tasks.isEmpty, case let fixed = today.openFixed(named: title), !fixed.isEmpty {

                guard c.kind == .removeTask else { return Self.stampOne("fixed", fixed.map(\.block)) }
                return ClaudeBridge.fingerprint(fixed.map(\.block)).map { "fixed|" + $0 }
            }



            if c.kind == .removeTask, tasks.count > 1 {
                let pick = today.sameNameRemoval(named: title)
                let locked = tasks.map(\.id).filter { today.lockedTaskIDs.contains($0) }.sorted { $0.uuidString < $1.uuidString }
                return ClaudeBridge.fingerprint(SameNameTargets(remove: pick.remove, locked: locked)).map { "tasks|" + $0 }
            }
            return Self.stampOne("task", tasks)
        case .removeMeal, .editMeal:
            guard let title = c.cleanTitle, let day = life.day else { return nil }
            return Self.stampOne("meal", life.meals(on: day).filter { Self.same($0.title, title) })
        case .completeReminder, .editReminder, .removeReminder:
            guard let title = c.cleanTitle, let reminders = life.state?.reminders else { return nil }
            let open = reminders.filter { $0.completedDay == nil && Self.same($0.title, title) }
            return Self.stampOne("reminder", open)
        case .removeGoal:
            guard let title = c.title else { return nil }
            return Self.stampOne("goal", today.goalBook.longTerm.filter { Self.same($0.title, title) })
        case .removePeriodGoal:
            guard let title = CoachCommand.cleanGoal(c.title) else { return nil }
            guard let period = today.goalBook.period else { return ClaudeBridge.noTarget }
            let found = period.goals.filter { Self.same($0.title, title) }
            return Self.stampOne("period|" + period.id.uuidString, found)
        case .habitDone:
            guard let title = c.cleanTitle else { return nil }
            let found = (today.habitsToday + today.flexHabitsToday).filter { Self.same($0.item.task.title, title) }
            let marks = found.map { HabitMark(item: $0.item, done: $0.done, byRecord: $0.doneByRecord, logs: $0.logs.map(\.id)) }
            return Self.stampOne("habit", marks)
        case .addVideo, .setWatched, .setRemaining, .setBookVideo, .setFilled, .setQuestionCounts:
            guard let workspace = study?.workspace else { return nil }
            return workspace.coachFillStamp(book: c.string("book") ?? "", chapter: c.string("chapter"))
        case .completeReview:
            return study?.workspace?.coachReviewStamp(book: c.string("book") ?? "", target: Self.reviewTarget(c))
        case .editStudyRecord:

            guard let d = CoachCommand.day(c.date) else { return nil }
            return study?.workspace?.coachRecordStamp(book: c.string("book") ?? "", day: d, chatOnly: true)
        default:
            return nil
        }
    }








    func writtenStamp(_ c: CoachCommand) -> String? {
        switch c.kind {
        case .editEvent, .removeEvent:
            guard let title = c.cleanTitle, let day = CoachCommand.day(c.date), let state = life.state else { return nil }
            let rows = life.events(on: day).filter { Self.same($0.title, title) }

            return Self.stampOne("event", rows.compactMap { row in state.events.first(where: { $0.id == row.id }) })
        case .logExercise:
            guard life.state != nil else { return nil }
            guard let workout = life.todayWorkout else { return ClaudeBridge.noTarget }
            return Self.stampOne("workout", [workout])
        case .setHabit:
            guard let title = c.cleanTitle, today.state != nil else { return nil }
            return Self.stampOne("habit", today.routine.items.filter { Self.same($0.task.title, title) })
        case .closePeriod:
            guard today.state != nil else { return nil }
            guard let period = today.goalBook.period else { return ClaudeBridge.noTarget }
            return Self.stampOne("period", [period])
        default:
            return nil
        }
    }

    static func stampOne<T: Encodable>(_ tag: String, _ found: [T]) -> String? {
        guard found.count == 1, let one = found.first else {
            return found.isEmpty ? ClaudeBridge.noTarget : ClaudeBridge.manyTargets
        }
        return ClaudeBridge.fingerprint(one).map { tag + "|" + $0 }
    }
}


private struct DoneMark: Encodable {
    let task: CoachPilotState.TaskRecord
    let tick: CoachPilotState.TimedRecord?
}


private struct HabitMark: Encodable {
    let item: DailyRoutine.Item
    let done: Bool
    let byRecord: Bool
    let logs: [UUID]
}



private struct SameNameTargets: Encodable {
    let remove: [CoachPilotState.TaskRecord]
    let locked: [UUID]
}
