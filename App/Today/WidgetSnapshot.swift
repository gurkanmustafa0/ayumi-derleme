import Foundation




struct WidgetSnapshot: Codable, Equatable {
    struct Item: Codable, Equatable {
        enum Kind: String, Codable { case study, other }
        var kind: Kind
        var start: Int
        var end: Int
        var title: String { kind == .study ? "TUS çalışması" : "Planlı iş" }
    }

    var day: String

    var tusMinutes: Int?
    var tusGoal: Int?

    var upcoming: [Item]?
    var tasksDone: Int?
    var tasksTotal: Int?

    static let fileName = "widget-snapshot.json"
    static let groupKey = "MyappAppGroup"
    static let route = URL(string: "myapp-widget://today")!



    struct Stored: Codable {
        static let lifetime: TimeInterval = 15 * 60
        let version: Int
        let capturedAt: Date
        let timeZoneID: String
        let snapshot: WidgetSnapshot
        init(_ snapshot: WidgetSnapshot, at date: Date = .now, timeZoneID: String = TimeZone.current.identifier) {
            version = 3; capturedAt = date; self.timeZoneID = timeZoneID; self.snapshot = snapshot
        }
        var expiresAt: Date { capturedAt.addingTimeInterval(Self.lifetime) }
        func validSnapshot(at date: Date, timeZoneID: String) -> WidgetSnapshot? {
            guard timeZoneID == self.timeZoneID, capturedAt <= date, date < expiresAt else { return nil }
            return snapshot
        }
    }

    static func decodeStored(_ data: Data) -> Stored? {
        guard let stored = try? JSONDecoder().decode(Stored.self, from: data), stored.version == 3,
              stored.capturedAt.timeIntervalSinceReferenceDate.isFinite,
              TimeZone(identifier: stored.timeZoneID) != nil else { return nil }
        let s = stored.snapshot
        guard s.day.count == 10,
              s.tusMinutes.map({ (0...1440).contains($0) }) ?? true,
              s.tusGoal.map({ $0 > 0 && $0 <= 1440 }) ?? true,
              (s.tasksDone == nil) == (s.tasksTotal == nil),
              s.tasksDone.map({ $0 >= 0 }) ?? true,
              s.tasksTotal.map({ $0 >= (s.tasksDone ?? 0) }) ?? true,
              (s.upcoming?.count ?? 0) <= 6,
              s.upcoming?.allSatisfy({ $0.start >= 0 && $0.end <= 1740 && $0.start < $0.end }) ?? true
        else { return nil }
        return stored
    }

    static func decode(_ data: Data) -> WidgetSnapshot? { decodeStored(data)?.snapshot }

    static var fileURL: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: groupKey) as? String, !group.isEmpty,
              let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return folder.appendingPathComponent(fileName)
    }
    static func read() -> Stored? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return decodeStored(data)
    }


    static func counts<ID: Hashable>(placed: [ID], done: [ID], overflow: [ID]) -> (done: Int, total: Int) {
        let completed = Set(done)
        return (completed.count, Set(placed).union(completed).union(overflow).count)
    }

    func nextItem(atMinute minute: Int) -> Item? {
        upcoming?.first { $0.end > minute }
    }
    static func planningDay(of date: Date, calendar: Calendar = .current) -> (day: String, minute: Int) {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        var minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        var dayDate = date
        if minute < 5 * 60, let previous = calendar.date(byAdding: .day, value: -1, to: date) {
            dayDate = previous
            minute += 24 * 60
        }
        let d = calendar.dateComponents([.year, .month, .day], from: dayDate)
        return (String(format: "%04d-%02d-%02d", d.year ?? 0, d.month ?? 0, d.day ?? 0), minute)
    }
    static func clock(_ minute: Int) -> String {
        let m = ((minute % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) dk" }
        return m == 0 ? "\(h) sa" : "\(h) sa \(m) dk"
    }
}
