import Foundation
import SharedKernel







public enum UnmarkedTasksNudge {
    public struct Message: Equatable, Sendable {
        public let title: String
        public let body: String
    }


    public static let minute = DailyNudges.eveningMinute - 60


    public static let priority = NotificationRank.unmarkedTasks

    public static let shownTitles = 3





    public static func text(openTitles: [String]) -> Message? {
        let titles = openTitles.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .map { $0.isEmpty ? "İş" : $0 }
        guard !titles.isEmpty else { return nil }
        var order: [String] = []
        var name: [String: String] = [:]
        var count: [String: Int] = [:]
        for t in titles {
            let key = CoachPilotState.titleKey(t)
            if count[key] == nil {
                order.append(key)
                name[key] = t
            }
            count[key, default: 0] += 1
        }
        let shown = order.prefix(shownTitles).map { key -> String in
            let n = count[key] ?? 1
            let title = name[key] ?? "İş"
            return n > 1 ? "\(title) ×\(n)" : title
        }
        var list = shown.joined(separator: ", ")
        let rest = order.dropFirst(shownTitles).reduce(0) { $0 + (count[$1] ?? 1) }
        if rest > 0 { list += " +\(rest)" }
        return Message(title: "İşaretlenmemiş iş var",
                       body: "Bugün işaretlenmemiş \(titles.count) iş var: \(list). Yaptıysan şimdi işaretle.")
    }






    public static func openTitles(tasks: [CoachPilotState.TaskRecord], completed: Set<UUID>,
                                  board: TodayBoard?) -> [String] {
        let items = board?.items ?? []
        return tasks.filter { task in
            guard !completed.contains(task.id) else { return false }
            let starts = items.filter { $0.taskID.rawValue == task.id }.map(\.range.start)
            guard let first = starts.min() else { return true }
            return first < minute
        }.map(\.title)
    }
}




public enum TaskOutcome: Equatable, Sendable {
    case done
    case notDone

    public static func forPastDay(taskID: UUID, completedTaskIDs: Set<UUID>) -> TaskOutcome {
        completedTaskIDs.contains(taskID) ? .done : .notDone
    }

    public var text: String {
        switch self {
        case .done: return "Yapıldı"
        case .notDone: return "Yapılmadı"
        }
    }


    public func label(on day: LocalDay) -> String {
        let months = ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"]
        return text + " · \(day.day) " + months[min(max(day.month, 1), 12) - 1]
    }
}

extension CoachPilotState {




    public func outcome(of taskID: UUID, on taskDay: LocalDay, today: LocalDay) -> TaskOutcome? {
        guard taskDay < today else { return nil }
        let completed = Set(days.values.flatMap { $0.completed.map(\.taskID) })
        return TaskOutcome.forPastDay(taskID: taskID, completedTaskIDs: completed)
    }
}
