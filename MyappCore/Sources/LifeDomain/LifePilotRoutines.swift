import Foundation
import SharedKernel





extension LifePilotState {
    public static let practiceMinutesRange = 0...600
    public static let maximumAmount = 1_000_000_000.0
    public static let repeatChoices = [1, 3, 6, 12]



    public enum Activity: String, Codable, CaseIterable, Sendable {
        case drums, english
    }


    public struct PracticeRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var activity: Activity
        public var day: String
        public var minutes: Int
        public var done: Bool
    }

    public struct PracticeWeek: Equatable, Sendable {
        public let activity: Activity

        public let activeDays: Int
        public let minutes: Int
    }

    static func checkPractice(minutes: Int, done: Bool) throws {
        guard practiceMinutesRange.contains(minutes), minutes > 0 || done else {
            throw LifePilotError.invalidInput("practiceMinutes")
        }
    }

    public func practice(_ activity: Activity, on day: LocalDay) -> PracticeRecord? {
        practices.first { $0.activity == activity && $0.day == day.description }
    }

    public func practiceWeek(_ activity: Activity, containing day: LocalDay) throws -> PracticeWeek {
        let start = day.startOfISOWeek
        let days = try Set((0..<7).map { try start.adding(days: $0).description })
        let items = practices.filter { $0.activity == activity && days.contains($0.day) }
        return PracticeWeek(activity: activity, activeDays: items.count, minutes: items.reduce(0) { $0 + $1.minutes })
    }


    public mutating func addPracticeMinutes(_ minutes: Int, _ activity: Activity, on day: LocalDay,
                                            id: UUID = UUID(), operationID: OperationID) throws -> Bool {
        guard minutes > 0 else { throw LifePilotError.invalidInput("practiceMinutes") }
        return try updatePractice(activity, on: day, id: id, operationID: operationID) { $0.minutes += minutes }
    }


    public mutating func setPracticeMinutes(_ minutes: Int, _ activity: Activity, on day: LocalDay,
                                            id: UUID = UUID(), operationID: OperationID) throws -> Bool {
        try updatePractice(activity, on: day, id: id, operationID: operationID) { $0.minutes = minutes }
    }

    public mutating func setPracticeDone(_ done: Bool, _ activity: Activity, on day: LocalDay,
                                         id: UUID = UUID(), operationID: OperationID) throws -> Bool {
        try updatePractice(activity, on: day, id: id, operationID: operationID) { $0.done = done }
    }



    private mutating func updatePractice(_ activity: Activity, on day: LocalDay, id: UUID, operationID: OperationID,
                                         _ change: (inout PracticeRecord) -> Void) throws -> Bool {
        var record = practice(activity, on: day)
            ?? PracticeRecord(id: id, activity: activity, day: day.description, minutes: 0, done: false)
        change(&record)
        guard Self.practiceMinutesRange.contains(record.minutes) else { throw LifePilotError.invalidInput("practiceMinutes") }
        let keep = record.minutes > 0 || record.done
        return try once(operationID) { s in
            s.practices.removeAll { $0.activity == activity && $0.day == day.description }
            if keep { s.practices.append(record) }
        }
    }



    public enum Area: String, Codable, CaseIterable, Sendable {
        case vehicle, home, budget, subscription, other
    }


    public enum RepeatUnit: String, Codable, CaseIterable, Sendable {
        case day, week, month, year

        public var allowedEvery: ClosedRange<Int> {
            switch self {
            case .day: return 1...365
            case .week: return 1...104
            case .month: return 1...60
            case .year: return 1...10
            }
        }
    }

    public struct ReminderRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var area: Area
        public var title: String



        public var dueDay: String?


        public var repeatMonths: Int?

        public var amount: Double?

        public var completedDay: String?


        public var repeatEvery: Int?
        public var repeatUnit: RepeatUnit?



        public var anchorDay: Int?

        public var dueTime: String?


        public var endDay: String?




        public var fromDay: String?

        public var minutes: Int?

        public var priority: Int?
        public var place: String?
        public var note: String?

        public var plannedDay: String?

        public var plannedStart: String?

        public init(id: UUID = UUID(), area: Area, title: String, dueDay: LocalDay?, repeatMonths: Int? = nil,
                    amount: Double? = nil, repeatEvery: Int? = nil, repeatUnit: RepeatUnit? = nil,
                    anchorDay: Int? = nil, dueTime: String? = nil, endDay: LocalDay? = nil) {
            self.id = id
            self.area = area
            self.title = title
            self.dueDay = dueDay?.description
            self.repeatMonths = repeatMonths
            self.amount = amount
            completedDay = nil
            self.repeatEvery = repeatEvery
            self.repeatUnit = repeatUnit
            self.anchorDay = anchorDay
            self.dueTime = dueTime
            self.endDay = endDay?.description
        }

        public var isRepeating: Bool { repeatMonths != nil || repeatEvery != nil }



        public var window: ClosedRange<LocalDay>? {
            guard let from = fromDay.flatMap({ try? LifePilotState.day($0) }), let due = lastDay, from <= due else { return nil }
            return from...due
        }

        public var lastDay: LocalDay? { dueDay.flatMap { try? LifePilotState.day($0) } }




        public func days(from today: LocalDay) -> (range: ClosedRange<LocalDay>, open: Bool)? {
            guard let text = dueDay else {
                let first = max(today, fromDay.flatMap { try? LifePilotState.day($0) } ?? today)
                guard let last = try? first.adding(days: ReminderPlacement.scanDays - 1) else { return nil }
                return (first...last, true)
            }
            guard let due = try? LifePilotState.day(text) else { return nil }
            return (window ?? due...due, false)
        }

        public var planned: (day: LocalDay, start: Int?)? {
            guard let day = plannedDay.flatMap({ try? LifePilotState.day($0) }) else { return nil }
            let start = plannedStart.flatMap { t -> Int? in
                let p = t.split(separator: ":").compactMap { Int($0) }
                return p.count == 2 ? p[0] * 60 + p[1] : nil
            }
            return (day, start)
        }




        var periodInMonths: Double? {
            if let m = repeatMonths { return Double(m) }
            guard let n = repeatEvery, let unit = repeatUnit else { return nil }
            switch unit {
            case .day: return Double(n) / 30.4375
            case .week: return Double(n * 7) / 30.4375
            case .month: return Double(n)
            case .year: return Double(n * 12)
            }
        }


        func nextDue(after due: LocalDay) throws -> LocalDay {
            if let months = repeatMonths { return try LifePilotState.addingMonths(months, to: due) }
            guard let n = repeatEvery, let unit = repeatUnit else { throw LifePilotError.invalidInput("reminderRepeat") }
            switch unit {
            case .day: return try due.adding(days: n)
            case .week: return try due.adding(days: 7 * n)
            case .month: return try LifePilotState.addingMonths(n, to: due, anchorDay: anchorDay)
            case .year: return try LifePilotState.addingMonths(12 * n, to: due, anchorDay: anchorDay)
            }
        }
    }

    static func checkTime(_ text: String) -> Bool {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]) else { return false }
        return (0...23).contains(h) && (0...59).contains(m)
    }

    static func checkReminder(_ r: ReminderRecord) throws {
        guard try cleanText(r.title, allowEmpty: false) == r.title else { throw LifePilotError.invalidInput("reminderTitle") }
        let due = try r.dueDay.map(day)
        if due == nil {

            guard !r.isRepeating, r.dueTime == nil, r.endDay == nil, r.anchorDay == nil else { throw LifePilotError.invalidInput("reminderUndated") }
        }
        if let c = r.completedDay {
            _ = try day(c)
            guard !r.isRepeating else { throw LifePilotError.invalidInput("reminderRepeat") }
        }
        if let m = r.repeatMonths { guard repeatChoices.contains(m) else { throw LifePilotError.invalidInput("reminderRepeat") } }
        guard (r.repeatEvery == nil) == (r.repeatUnit == nil) else { throw LifePilotError.invalidInput("reminderRepeat") }
        if let n = r.repeatEvery, let unit = r.repeatUnit {
            guard r.repeatMonths == nil, unit.allowedEvery.contains(n) else { throw LifePilotError.invalidInput("reminderRepeat") }
        }
        if let a = r.anchorDay {
            guard r.repeatUnit == .month || r.repeatUnit == .year, (1...31).contains(a) else {
                throw LifePilotError.invalidInput("reminderAnchor")
            }
        }
        if let t = r.dueTime { guard checkTime(t) else { throw LifePilotError.invalidInput("reminderTime") } }
        if let e = r.endDay {
            let end = try day(e)
            guard r.isRepeating, let due, end >= due else { throw LifePilotError.invalidInput("reminderEnd") }
        }
        if let a = r.amount { guard a.isFinite, a >= 0, a <= maximumAmount else { throw LifePilotError.invalidInput("amount") } }

        var first = due
        if let f = r.fromDay {
            let from = try day(f)
            first = from
            guard !r.isRepeating, due.map({ from <= $0 }) ?? true else { throw LifePilotError.invalidInput("reminderWindow") }
        }
        if let m = r.minutes { guard reminderMinutes.contains(m) else { throw LifePilotError.invalidInput("reminderMinutes") } }
        if let p = r.priority { guard (1...3).contains(p) else { throw LifePilotError.invalidInput("reminderPriority") } }
        for (text, limit) in [(r.place, reminderPlaceLimit), (r.note, reminderNoteLimit)] {
            guard let text else { continue }
            guard try cleanText(text, allowEmpty: false) == text, text.count <= limit else { throw LifePilotError.invalidInput("reminderText") }
        }
        if let p = r.plannedDay {
            let planned = try day(p)
            guard !r.isRepeating, first.map({ planned >= $0 }) ?? true, due.map({ planned <= $0 }) ?? true else {
                throw LifePilotError.invalidInput("reminderPlanned")
            }
        }
        if let t = r.plannedStart { guard r.plannedDay != nil, checkTime(t) else { throw LifePilotError.invalidInput("reminderPlanned") } }
    }

    public static let reminderMinutes = 5...720, reminderPlaceLimit = 80, reminderNoteLimit = 300


    public var openReminders: [ReminderRecord] {
        reminders.filter { $0.completedDay == nil }
            .sorted { ($0.dueDay ?? "9", $0.dueTime ?? "", $0.title) < ($1.dueDay ?? "9", $1.dueTime ?? "", $1.title) }
    }



    public var monthlySubscriptionTotal: Double {
        reminders.filter { $0.area == .subscription && $0.completedDay == nil }
            .compactMap { r in r.amount.flatMap { a in r.periodInMonths.map { a / $0 } } }
            .reduce(0, +)
    }


    public enum NoteReminder: Equatable, Sendable {

        case write


        case written(ReminderRecord)

        case other(ReminderRecord)
    }


    public func noteReminder(_ reminder: ReminderRecord, wrote: ReminderRecord?) -> NoteReminder {
        guard let there = reminders.first(where: { $0.id == reminder.id }), there.completedDay == nil else { return .write }
        return wrote == reminder || there == reminder ? .written(there) : .other(there)
    }




    public struct NoteTrace: Equatable, Sendable {
        let reminder: ReminderRecord?
        let operations: [UUID]
    }
    public func noteTrace(_ note: UUID) -> NoteTrace {
        .init(reminder: reminders.first { $0.id == note }, operations: appliedOperations)
    }



    public mutating func saveReminder(_ reminder: ReminderRecord, again: Bool = false, operationID: OperationID) throws -> Bool {
        var r = reminder
        r.title = try Self.cleanText(reminder.title, allowEmpty: false)
        if let old = reminders.first(where: { $0.id == r.id }) { r.completedDay = again ? nil : old.completedDay }
        if r.isRepeating { r.completedDay = nil }
        try Self.checkReminder(r)
        return try once(operationID) { s in
            if let i = s.reminders.firstIndex(where: { $0.id == r.id }) { s.reminders[i] = r } else { s.reminders.append(r) }
        }
    }





    public mutating func editReminder(_ reminder: ReminderRecord, from original: ReminderRecord, operationID: OperationID) throws -> Bool {
        if appliedOperations.contains(operationID.rawValue) { return false }
        guard reminder.id == original.id, reminders.first(where: { $0.id == original.id }) == original else {
            throw LifePilotError.invalidInput("reminderChanged")
        }
        return try saveReminder(reminder, operationID: operationID)
    }

    public mutating func removeReminder(_ id: UUID, operationID: OperationID) throws -> Bool {
        guard reminders.contains(where: { $0.id == id }) else {
            if appliedOperations.contains(operationID.rawValue) { return false }
            throw LifePilotError.unknownRecord
        }
        return try once(operationID) { s in s.reminders.removeAll { $0.id == id } }
    }



    public mutating func completeReminder(_ id: UUID, on day: LocalDay, operationID: OperationID) throws -> Bool {
        guard let index = reminders.firstIndex(where: { $0.id == id }) else {
            if appliedOperations.contains(operationID.rawValue) { return false }
            throw LifePilotError.unknownRecord
        }
        var r = reminders[index]
        guard r.completedDay == nil else { return false }
        if r.isRepeating {
            guard let due = r.dueDay else { throw LifePilotError.invalidInput("reminderUndated") }
            let next = try r.nextDue(after: try Self.day(due))
            if let end = r.endDay, next.description > end {

                r.completedDay = day.description
                r.repeatMonths = nil; r.repeatEvery = nil; r.repeatUnit = nil; r.anchorDay = nil; r.endDay = nil
            } else {
                r.dueDay = next.description
            }
        } else {
            r.completedDay = day.description
        }
        return try once(operationID) { $0.reminders[index] = r }
    }






    public static func reminderAnchor(chosen: LocalDay, unit: RepeatUnit?, monthEnd: Bool,
                                      previous: ReminderRecord?) -> Int? {
        guard unit == .month || unit == .year else { return nil }
        if monthEnd { return 31 }
        if let p = previous, let a = p.anchorDay, p.repeatUnit == unit, p.repeatMonths == nil,
           p.dueDay == chosen.description, a > chosen.day, a < 31 {
            return a
        }
        return chosen.day
    }


    static func addingMonths(_ months: Int, to day: LocalDay, anchorDay: Int? = nil) throws -> LocalDay {
        let total = day.year * 12 + (day.month - 1) + months
        let year = total / 12, month = total % 12 + 1
        let target = anchorDay ?? day.day
        for d in stride(from: target, through: 28, by: -1) {
            if let result = try? LocalDay(year: year, month: month, day: d) { return result }
        }
        return try LocalDay(year: year, month: month, day: min(target, 28))
    }
}
