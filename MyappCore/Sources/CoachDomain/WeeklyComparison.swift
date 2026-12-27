




public struct WeeklyComparison: Equatable, Sendable {
    public enum Kind: Sendable {

        case total

        case count

        case average



        case events
    }


    public let value: Int?

    public let previous: Int?
    public let recordedDays: Int
    public let previousRecordedDays: Int
    public let days: Int



    public let better: Bool?

    public static func make(this: [Int?], last: [Int?], kind: Kind, higherIsBetter: Bool = true) -> WeeklyComparison {
        func summary(_ days: [Int?]) -> (value: Int?, recorded: Int) {
            let known = days.compactMap { $0 }
            guard !known.isEmpty else { return (nil, 0) }
            switch kind {
            case .total: return (known.reduce(0, +), known.count)
            case .count: return (known.filter { $0 > 0 }.count, known.count)
            case .events: return (known.filter { $0 > 0 }.count, known.count)
            case .average:
                let sum = known.reduce(0, +)
                return ((sum + known.count / 2) / known.count, known.count)
            }
        }
        var a = summary(this), b = summary(last)
        if kind == .events {

            a.value = a.value ?? 0
            b.value = b.value ?? 0
        }
        var better: Bool?
        let sameDays = this.count == last.count && zip(this, last).allSatisfy { ($0 == nil) == ($1 == nil) }
        if kind != .events, let v = a.value, let p = b.value, v != p, sameDays {
            better = higherIsBetter ? v > p : v < p
        }
        return WeeklyComparison(value: a.value, previous: b.value, recordedDays: a.recorded,
                                previousRecordedDays: b.recorded, days: this.count, better: better)
    }
}



public enum WeeklyNotes {

    public static let questionSharePercent = 20

    public static let minimumStudyMinutes = 120



    public static func studyBalance(totalMinutes: Int, questionMinutes: Int) -> String? {
        guard totalMinutes >= minimumStudyMinutes, questionMinutes >= 0, questionMinutes <= totalMinutes else { return nil }
        let percent = questionMinutes * 100 / totalMinutes
        guard percent < questionSharePercent else { return nil }
        return "Bu hafta TUS süresinde soru çözmenin payı: %\(percent). Okuduğunu soruyla sınamak kalıcılığı artırır; "
            + "soru payını biraz artırmayı dene."
    }
}
