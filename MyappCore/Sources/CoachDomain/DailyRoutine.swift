import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif








public struct DailyRoutine: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Identifiable, Sendable {

        public var task: CoachPilotState.TaskRecord

        public var weekdays: [Int]



        public var monthDay: Int?


        public var habit: Habit?





        public var weekly: Int?

        public var id: UUID { task.id }

        public init(task: CoachPilotState.TaskRecord, weekdays: [Int], habit: Habit? = nil, monthDay: Int? = nil,
                    weekly: Int? = nil) {
            self.task = task
            let times = weekly.flatMap { (1...7).contains($0) ? $0 : nil }
            let monthly = times == nil ? monthDay.flatMap { (1...31).contains($0) ? $0 : nil } : nil
            self.weekly = times
            self.monthDay = monthly
            self.weekdays = monthly == nil && times == nil ? Self.clean(weekdays) : []
            self.habit = habit
        }


        public func isDue(on day: LocalDay) -> Bool {
            if weekly != nil { return false }
            if let monthDay { return day.day == min(monthDay, DailyRoutine.daysInMonth(of: day)) }
            return weekdays.contains(day.isoWeekday)
        }




        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let task = try c.decode(CoachPilotState.TaskRecord.self, forKey: .task)
            try task.validate()
            let monthDay = try c.decodeIfPresent(Int.self, forKey: .monthDay)
            if let monthDay, !(1...31).contains(monthDay) { throw CoachPilotError.invalidTask("monthDay") }
            let weekly = try c.decodeIfPresent(Int.self, forKey: .weekly)
            if let weekly, !(1...7).contains(weekly) || monthDay != nil { throw CoachPilotError.invalidTask("weekly") }
            let days = monthDay == nil && weekly == nil ? Self.clean(try c.decode([Int].self, forKey: .weekdays)) : []
            guard !days.isEmpty || monthDay != nil || weekly != nil else { throw CoachPilotError.invalidTask("weekdays") }


            let habit = try c.decodeIfPresent(Habit.self, forKey: .habit)
            try habit?.validate()
            self.task = task
            self.weekdays = days
            self.monthDay = monthDay
            self.habit = habit
            self.weekly = weekly
        }

        static func clean(_ days: [Int]) -> [Int] {
            days.filter { (1...7).contains($0) }.reduce(into: [Int]()) { r, d in
                if !r.contains(d) { r.append(d) }
            }.sorted()
        }
    }


    private struct LossyItem: Decodable {
        let item: Item?
        init(from decoder: Decoder) throws { item = try? Item(from: decoder) }
    }

    public static let everyDay: [Int] = [1, 2, 3, 4, 5, 6, 7]
    public static let weekdaysOnly: [Int] = [1, 2, 3, 4, 5]
    public static let weekendOnly: [Int] = [6, 7]


    public static func daysInMonth(of day: LocalDay) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: DateComponents(year: day.year, month: day.month, day: 1))!
        return calendar.range(of: .day, in: .month, for: date)?.count ?? 28
    }



    public static func repeatText(weekdays: [Int], monthDay: Int? = nil) -> String {
        if let monthDay, (1...31).contains(monthDay) { return "Her ayın \(monthDay)\(dayOrdinalSuffix(monthDay))" }
        if weekdays == everyDay { return "Her gün" }
        if weekdays == weekdaysOnly { return "Hafta içi" }
        if weekdays == weekendOnly { return "Hafta sonu" }

        let valid = weekdays.filter { (1...7).contains($0) }
        if valid.count == 1 { return "Her " + dayNames[valid[0] - 1] }
        return valid.isEmpty ? "Gün yok" : valid.map { shortDayNames[$0 - 1] }.joined(separator: ", ")
    }

    public static func repeatText(_ item: Item) -> String {
        if let times = item.weekly { return "Haftada \(times) kez" }
        return repeatText(weekdays: item.weekdays, monthDay: item.monthDay)
    }

    public static let dayNames = ["pazartesi", "salı", "çarşamba", "perşembe", "cuma", "cumartesi", "pazar"]
    public static let shortDayNames = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]


    public static func dayOrdinalSuffix(_ n: Int) -> String {
        switch n % 10 {
        case 0: return n % 100 == 20 ? "'si" : "'u"
        case 1, 5, 8: return "'i"
        case 2, 7: return "'si"
        case 3, 4: return "'ü"
        case 6: return "'sı"
        default: return "'u"
        }
    }

    public var items: [Item]

    public init(items: [Item] = []) { self.items = items }

    private enum CodingKeys: String, CodingKey { case items }



    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try c.decode([LossyItem].self, forKey: .items)
        var seen = Set<UUID>()
        var kept: [Item] = []
        for entry in raw {
            guard let item = entry.item, seen.insert(item.id).inserted else { continue }
            kept.append(item)
        }
        items = kept
        droppedOnLoad = raw.count - kept.count
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(items, forKey: .items)
    }


    public private(set) var droppedOnLoad = 0

    public static func == (a: DailyRoutine, b: DailyRoutine) -> Bool { a.items == b.items }


    public static func taskID(item: UUID, day: LocalDay) -> UUID {
        var bytes = item.uuid
        let stamp = UInt64(day.year) * 10_000 + UInt64(day.month) * 100 + UInt64(day.day)
        withUnsafeMutableBytes(of: &bytes) { raw in
            for i in 0..<8 {
                raw[8 + i] ^= UInt8(truncatingIfNeeded: stamp >> (8 * UInt64(7 - i)))
            }
        }
        return UUID(uuid: bytes)
    }




    static func partIDs(item: Item, day: LocalDay) -> [UUID] {
        let first = taskID(item: item.id, day: day)
        return parts(item).indices.map { k in
            guard k > 0 else { return first }
            var bytes = first.uuid
            withUnsafeMutableBytes(of: &bytes) { raw in raw[0] ^= UInt8(truncatingIfNeeded: k) }
            return UUID(uuid: bytes)
        }
    }



    static func partID(of taskID: UUID, item: Item, from: LocalDay, to: LocalDay) -> UUID? {
        guard let k = partIDs(item: item, day: from).firstIndex(of: taskID) else { return nil }
        let there = partIDs(item: item, day: to)
        return k < there.count ? there[k] : nil
    }

    static func parts(_ item: Item) -> [Int] {
        item.task.module == Codes.module(.study) ? TaskShaping.blocks(for: item.task.minutes) : [item.task.minutes]
    }


    public func isRoutineTask(_ taskID: UUID, on day: LocalDay) -> Bool {
        item(forCopy: taskID, on: day) != nil
    }



    public func item(forCopy taskID: UUID, on day: LocalDay) -> Item? {
        items.first { Self.partIDs(item: $0, day: day).contains(taskID) }
    }






    public func due(on day: LocalDay, skip: Set<UUID>) -> [CoachPilotState.TaskRecord] {
        items.flatMap { item -> [CoachPilotState.TaskRecord] in
            guard item.isDue(on: day) else { return [] }
            let ids = Self.partIDs(item: item, day: day)
            guard !skip.contains(ids[0]) || ids.count == 1 else { return [] }
            return zip(ids, Self.parts(item)).compactMap { id, minutes in
                guard !skip.contains(id) else { return nil }
                var copy = item.task
                copy.id = id
                copy.minutes = minutes


                copy.routine = true
                return copy
            }
        }
    }
}
