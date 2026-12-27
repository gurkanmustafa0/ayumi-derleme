import Foundation
import SharedKernel








public struct AllTimeTotals: Equatable, Sendable {
    public enum Area: String, CaseIterable, Sendable {
        case tus, drums, english, sport, water
    }


    public static let maximumSecondsPerDay = 24 * 60 * 60

    public static let maximumAmountPerDay = 100_000




    public struct Entry: Equatable, Sendable {
        public let area: Area
        public let day: LocalDay
        public let seconds: Int
        public let amount: Int

        public init(area: Area, day: LocalDay, seconds: Int = 0, amount: Int = 0) {
            self.area = area
            self.day = day
            self.seconds = seconds
            self.amount = amount
        }


        public init(area: Area, day: LocalDay, minutes: Int, amount: Int = 0) {
            let (s, overflow) = minutes.multipliedReportingOverflow(by: 60)
            self.init(area: area, day: day, seconds: overflow ? Int.max : s, amount: amount)
        }

        var isPlausible: Bool {
            (0...AllTimeTotals.maximumSecondsPerDay).contains(seconds)
                && (0...AllTimeTotals.maximumAmountPerDay).contains(amount)
        }
        var isEmpty: Bool { seconds == 0 && amount == 0 }
    }

    public struct Line: Equatable, Sendable {
        public let area: Area

        public let minutes: Int
        public let amount: Int

        public let activeDays: Int

        public let since: LocalDay

        public let spanDays: Int
    }


    public let since: LocalDay?

    public let days: Int

    public let lines: [Line]

    public let rejected: Int


    public let unreadable: [Area]

    public var isEmpty: Bool { lines.isEmpty && rejected == 0 && unreadable.isEmpty }

    public static func make(_ entries: [Entry], today: LocalDay, unreadable: [Area] = []) -> AllTimeTotals {
        let current: [Entry] = entries.filter { $0.day <= today && !$0.isEmpty }
        let kept: [Entry] = current.filter(\.isPlausible)
        var rejected: Int = current.count - kept.count
        var lines: [Line] = []
        for area in Area.allCases {
            let mine: [Entry] = kept.filter { $0.area == area }
            guard let first = mine.map(\.day).min() else { continue }
            var seconds = 0
            var amount = 0
            var overflow = false
            for e in mine {
                let s = seconds.addingReportingOverflow(e.seconds)
                let a = amount.addingReportingOverflow(e.amount)
                if s.overflow || a.overflow { overflow = true; break }
                seconds = s.partialValue
                amount = a.partialValue
            }

            if overflow { rejected += mine.count; continue }
            lines.append(Line(area: area, minutes: seconds / 60, amount: amount,
                              activeDays: Set(mine.map(\.day)).count,
                              since: first, spanDays: today.days(since: first) + 1))
        }
        let first = lines.map(\.since).min()
        return AllTimeTotals(since: first, days: first.map { today.days(since: $0) + 1 } ?? 0,
                             lines: lines, rejected: rejected,
                             unreadable: Area.allCases.filter { unreadable.contains($0) })
    }

    public func line(_ area: Area) -> Line? { lines.first { $0.area == area } }



    public static func title(_ area: Area) -> String {
        switch area {
        case .tus: return "TUS"
        case .drums: return "Bateri"
        case .english: return "İngilizce"
        case .sport: return "Spor"
        case .water: return "Su"
        }
    }



    public static func value(_ line: Line) -> String {
        switch line.area {
        case .tus, .drums, .english:
            return line.minutes > 0 ? TodayText.duration(line.minutes) : "\(line.activeDays) gün"
        case .sport:
            return "\(line.amount) antrenman"
        case .water:
            return litres(line.amount)
        }
    }




    public static func detail(_ line: Line) -> String {
        var parts: [String] = []
        switch line.area {
        case .tus, .drums, .english:
            if line.minutes > 0 {
                parts.append("\(line.activeDays) gün")
                let average = line.minutes / max(1, line.spanDays)
                if average > 0 { parts.append("günde ort. " + TodayText.duration(average)) }
            }
        case .sport:
            if line.spanDays >= 7 {
                let perWeek = Double(line.amount) * 7 / Double(line.spanDays)
                parts.append("haftada ort. " + oneDecimal(perWeek))
            }
        case .water:
            parts.append("\(line.activeDays) gün kayıtlı")
        }
        return parts.joined(separator: " · ")
    }


    public var warning: String? {
        var parts: [String] = []
        if !unreadable.isEmpty {
            parts.append("Okunamadı: " + unreadable.map(Self.title).joined(separator: ", "))
        }
        if rejected > 0 { parts.append("\(rejected) olağan dışı kayıt sayılmadı") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func litres(_ ml: Int) -> String {
        oneDecimal(Double(ml) / 1000) + " L"
    }



    static func oneDecimal(_ value: Double) -> String {
        let scaled = (value * 10).rounded()
        guard scaled.isFinite, abs(scaled) < 1e15 else { return "?" }
        let tenths = Int(scaled)
        return tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10),\(abs(tenths % 10))"
    }
}
