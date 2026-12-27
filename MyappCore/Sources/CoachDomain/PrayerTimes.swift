import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif






public enum PrayerTimes {
    static let istanbulLongitude = 28.9784

    static let istanbulUTCOffsetMinutes = 180.0
    static let dhuhrTemkinMinutes = 5.0


    public static func istanbulDhuhr(on day: LocalDay) -> Int {

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let noon = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12))!
        let n = noon.timeIntervalSince1970 / 86_400 - 10_957.5
        let rad = Double.pi / 180
        let g = (357.529 + 0.98560028 * n) * rad
        let q = 280.459 + 0.98564736 * n
        let l = (q + 1.915 * sin(g) + 0.020 * sin(2 * g)) * rad
        let e = (23.439 - 0.00000036 * n) * rad
        let ra = atan2(cos(e) * sin(l), cos(l)) / rad / 15
        var eqt = q / 15 - ra
        eqt -= 24 * (eqt / 24).rounded()
        let transitUTC = 12 - istanbulLongitude / 15 - eqt
        let local = transitUTC * 60 + istanbulUTCOffsetMinutes + dhuhrTemkinMinutes
        return Int(local.rounded())
    }
}
