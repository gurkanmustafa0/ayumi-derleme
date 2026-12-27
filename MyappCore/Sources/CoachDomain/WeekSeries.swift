import Foundation
import SharedKernel



public enum WeekSeries {
    public enum Kind: String, CaseIterable, Sendable {
        case study, drums, workouts
        public var title: String {
            switch self {
            case .study: return "TUS"
            case .drums: return "Bateri"
            case .workouts: return "Antrenman"
            }
        }

        public var isCount: Bool { self == .workouts }
    }

    public struct Point: Equatable, Sendable {
        public let day: LocalDay

        public let value: Int?
        public init(day: LocalDay, value: Int?) { self.day = day; self.value = value }
    }


    public static func week(containing today: LocalDay, weeksBack: Int, value: (LocalDay) -> Int?) -> [Point] {
        guard let start = try? today.startOfISOWeek.adding(days: -7 * weeksBack) else { return [] }
        return (0..<7).compactMap { i in
            guard let d = try? start.adding(days: i) else { return nil }
            return Point(day: d, value: d > today ? nil : value(d))
        }
    }

    public static func total(_ points: [Point]) -> Int? {
        let known = points.compactMap(\.value)
        return known.isEmpty ? nil : known.reduce(0, +)
    }


    public static func sleepAverage(_ points: [Point]) -> (minutes: Int, nights: Int)? {
        let known = points.compactMap(\.value)
        guard !known.isEmpty else { return nil }
        return (Int((Double(known.reduce(0, +)) / Double(known.count)).rounded()), known.count)
    }
}
