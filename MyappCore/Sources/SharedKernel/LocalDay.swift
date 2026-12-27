import Foundation

public enum LocalDayError: Error, Equatable, Sendable {
    case invalidDate
    case invalidTimestamp

    case outOfRange

    case dayNotInTimeZone
}





public struct LocalDay: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public static let supportedYears = 1...9999
    private static let minSerial = serial(year: 1, month: 1, day: 1)
    private static let maxSerial = serial(year: 9999, month: 12, day: 31)

    public init(year: Int, month: Int, day: Int) throws {
        guard Self.supportedYears.contains(year) else { throw LocalDayError.outOfRange }
        guard (1...12).contains(month), (1...Self.daysIn(month: month, year: year)).contains(day) else {
            throw LocalDayError.invalidDate
        }
        self.year = year
        self.month = month
        self.day = day
    }


    public init(containing date: Date, in timeZone: TimeZone) throws {
        guard date.timeIntervalSinceReferenceDate.isFinite else {
            throw LocalDayError.invalidTimestamp
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.era, .year, .month, .day], from: date)
        guard let era = parts.era, let year = parts.year, let month = parts.month, let day = parts.day else {
            throw LocalDayError.invalidTimestamp
        }
        guard era == 1 else { throw LocalDayError.outOfRange }
        try self.init(year: year, month: month, day: day)
    }


    var serial: Int { Self.serial(year: year, month: month, day: day) }

    private init(serial z: Int) {
        let shifted = z + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let doe = shifted - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        self.year = yoe + era * 400 + (m <= 2 ? 1 : 0)
        self.month = m
        self.day = d
    }

    private static func serial(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = month > 2 ? month - 3 : month + 9
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    private static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }




    public static let planningRolloverMinutes = 5 * 60



    public init(planningDayContaining date: Date, in timeZone: TimeZone) throws {
        let calendarDay = try LocalDay(containing: date, in: timeZone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        self = minute < Self.planningRolloverMinutes ? try calendarDay.adding(days: -1) : calendarDay
    }

    public func adding(days: Int) throws -> LocalDay {
        let (target, overflow) = serial.addingReportingOverflow(days)
        guard !overflow, (Self.minSerial...Self.maxSerial).contains(target) else {
            throw LocalDayError.outOfRange
        }
        return LocalDay(serial: target)
    }


    public func days(since other: LocalDay) -> Int { serial - other.serial }


    public var isoWeekday: Int { ((serial % 7) + 7 + 3) % 7 + 1 }



    public var startOfISOWeek: LocalDay { LocalDay(serial: serial - (isoWeekday - 1)) }



    public func start(in timeZone: TimeZone) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(era: 1, year: year, month: month, day: day)
        guard let noonish = calendar.date(from: components) else { throw LocalDayError.dayNotInTimeZone }
        let start = calendar.startOfDay(for: noonish)
        guard (try? LocalDay(containing: start, in: timeZone)) == self else {
            throw LocalDayError.dayNotInTimeZone
        }
        return start
    }

    public static func < (lhs: LocalDay, rhs: LocalDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }
}
