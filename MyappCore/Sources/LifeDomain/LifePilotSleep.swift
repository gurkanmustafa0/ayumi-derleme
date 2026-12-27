import Foundation
import SharedKernel





extension LifePilotState {
    public struct SleepRecord: Codable, Equatable, Sendable {

        public var day: String

        public var bed: Int
        public var wake: Int


        public var minutes: Int { bed < wake ? wake - bed : 1440 - bed + wake }
    }

    public static let sleepMinutesRange = 60...(16 * 60)

    func validateSleep() throws {
        var days = Set<String>()
        for s in sleep {
            _ = try Self.day(s.day)
            guard (0..<1440).contains(s.bed), (0..<1440).contains(s.wake),
                  Self.sleepMinutesRange.contains(s.minutes), days.insert(s.day).inserted else {
                throw LifePilotError.invalidRecord("sleep")
            }
        }
    }

    public func sleep(on day: LocalDay) -> SleepRecord? {
        sleep.first { $0.day == day.description }
    }


    public mutating func setSleep(bed: Int, wake: Int, on day: LocalDay, operationID: OperationID) throws -> Bool {
        let record = SleepRecord(day: day.description, bed: bed, wake: wake)
        guard (0..<1440).contains(bed), (0..<1440).contains(wake),
              Self.sleepMinutesRange.contains(record.minutes) else { throw LifePilotError.invalidInput("sleep") }
        return try once(operationID) { s in
            s.sleep.removeAll { $0.day == day.description }
            s.sleep.append(record)
        }
    }

    public mutating func clearSleep(on day: LocalDay, operationID: OperationID) throws -> Bool {
        guard sleep(on: day) != nil else { return false }
        return try once(operationID) { $0.sleep.removeAll { $0.day == day.description } }
    }


    public func recentSleep(days: Int, endingOn day: LocalDay) -> [SleepRecord] {
        (0..<max(0, days)).compactMap { back in
            (try? day.adding(days: -back)).flatMap { sleep(on: $0) }
        }
    }



    public func sleepNote(endingOn day: LocalDay) -> String? {
        let week = recentSleep(days: 7, endingOn: day)
        let short = week.filter { $0.minutes < 5 * 60 }.count
        if short >= 5 {
            return "Son bir haftada \(short) gece 5 saatten az uyudun. Bu sürerse bir doktorla konuşmak iyi olur."
        }
        let recent = recentSleep(days: 4, endingOn: day)
        if recent.count >= 3 {
            let average = recent.reduce(0) { $0 + $1.minutes } / recent.count
            if average < 6 * 60 {
                return "Son \(recent.count) gecede ortalama \(Self.sleepText(average)) uyudun. Ders süreni kesmeden yatışı biraz öne almayı dene."
            }
        }
        let five = recentSleep(days: 5, endingOn: day)
        if five.count >= 4 {

            let shifted = five.map { ($0.wake - 300 + 1440) % 1440 }
            if let lo = shifted.min(), let hi = shifted.max(), hi - lo >= 180 {
                return "Kalkış saatin son günlerde \(Self.sleepText(hi - lo)) kadar oynuyor. Her gün benzer saatte kalkmak odaklanmayı kolaylaştırır."
            }
        }
        return nil
    }




    public func sleepWarning(endingOn day: LocalDay) -> String? {
        let week = recentSleep(days: 7, endingOn: day)
        let short = week.filter { $0.minutes < 6 * 60 }.count
        if short >= 3 {
            return "Son 7 günde \(short) gece 6 saatten az uyudun. Yatışı biraz öne almak ertesi günün dersini kolaylaştırır."
        }

        func bedKey(_ r: SleepRecord) -> Int { (r.bed - 18 * 60 + 1440) % 1440 }
        let nights = (0..<7).map { back in (try? day.adding(days: -back)).flatMap { sleep(on: $0) } }
        for start in 0...4 {

            guard let a = nights[start], let b = nights[start + 1], let c = nights[start + 2] else { continue }
            if bedKey(a) > bedKey(b), bedKey(b) > bedKey(c), bedKey(a) - bedKey(c) >= 30 {
                return "Son 3 gecede yatış saatin her gece biraz daha geç (\(Self.clockText(c.bed)) → \(Self.clockText(a.bed))). "
                    + "Bu akşam bir önceki saate dönmeyi dene."
            }
        }
        return nil
    }

    static func clockText(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }

    static func sleepText(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) dk" }
        return m == 0 ? "\(h) saat" : "\(h) saat \(m) dk"
    }
}
