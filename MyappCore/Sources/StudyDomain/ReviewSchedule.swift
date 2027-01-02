import SharedKernel













public struct ReviewSchedule: Equatable, Sendable {
    public var intervals: [Int]
    public var finalStretch: Int
    public var finalGap: Int

    public static let standard = ReviewSchedule(intervals: [1, 3, 7, 14, 30, 60], finalStretch: 60, finalGap: 14)

    public static let wrongQuestions = ReviewSchedule(intervals: [3, 10, 30, 60], finalStretch: 60, finalGap: 14)

    public init(intervals: [Int], finalStretch: Int, finalGap: Int) {
        precondition(!intervals.isEmpty && intervals.allSatisfy { $0 > 0 } && finalGap > 0)
        self.intervals = intervals
        self.finalStretch = finalStretch
        self.finalGap = finalGap
    }



    public func gap(completed: Int, from day: LocalDay, exam: LocalDay?) -> Int? {
        var gap = intervals[min(max(completed, 0), intervals.count - 1)]
        guard let exam else { return gap }
        let left = exam.days(since: day)
        guard left > 1 else { return nil }
        if left <= finalStretch {
            gap = min(gap, finalGap)
        } else if left - gap < finalStretch {


            gap = max(left - finalStretch, min(gap, finalGap))
        }
        return min(gap, left - 1)
    }



    public enum ExamDate: Equatable, Sendable {
        case exact(LocalDay)
        case estimatedMonth(first: LocalDay)
    }






    public func gap(completed: Int, from day: LocalDay, examDate: ExamDate?) -> Int? {
        switch examDate {
        case nil: return gap(completed: completed, from: day, exam: nil)
        case .exact(let exam)?: return gap(completed: completed, from: day, exam: exam)
        case .estimatedMonth(let first)?:
            if first.days(since: day) > 1 { return gap(completed: completed, from: day, exam: first) }
            guard day.days(since: first) < 31 else { return nil }
            return min(finalGap, intervals[min(max(completed, 0), intervals.count - 1)])
        }
    }


    public func plan(from day: LocalDay, completed: Int = 0, exam: LocalDay) -> [LocalDay] {
        var days: [LocalDay] = []
        var current = day
        var step = completed
        while let gap = gap(completed: step, from: current, exam: exam), let next = try? current.adding(days: gap) {
            days.append(next)
            current = next
            step += 1
        }
        return days
    }
}







public struct ReviewProgress: Equatable, Sendable {

    public var weakAtOrBelow: Int

    public var holdAtOrBelow: Int

    public static let standard = ReviewProgress(weakAtOrBelow: 2, holdAtOrBelow: 3)

    public init(weakAtOrBelow: Int, holdAtOrBelow: Int) {
        self.weakAtOrBelow = weakAtOrBelow
        self.holdAtOrBelow = max(weakAtOrBelow, holdAtOrBelow)
    }


    public func step(after recalls: [Int?]) -> Int {
        var step = 0
        for recall in recalls {
            guard let recall else { continue }
            if recall <= weakAtOrBelow { step = 0 }
            else if recall > holdAtOrBelow { step += 1 }
        }
        return step
    }




    public func step(after history: [(day: LocalDay, recall: Int?)], onOrBefore day: LocalDay) -> Int {
        let ordered = history.enumerated()
            .filter { $0.element.day <= day }
            .sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }
        return step(after: ordered.map(\.element.recall))
    }

    public enum DecisionReason: String, Sendable {

        case first

        case weak

        case partial

        case good


        case tooEarly


        case capEased

        case unrated
    }

    public struct Decision: Equatable, Sendable {
        public let step: Int

        public let maxGap: Int?
        public let reason: DecisionReason
    }














    public func decision(after history: [(day: LocalDay, recall: Int?)], onOrBefore day: LocalDay,
                         intervals: [Int], plannedLimit: Int? = nil, weakGap: Int = 1) -> Decision {
        let ordered = history.enumerated()
            .filter { $0.element.day <= day }
            .sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }
            .map(\.element)
        var step = 0
        var maxGap: Int?
        var reason = DecisionReason.first
        var previous: LocalDay?
        var sawUnrated = false
        for item in ordered {
            guard let recall = item.recall else { sawUnrated = true; continue }
            sawUnrated = false
            if recall <= weakAtOrBelow {
                step = 0; maxGap = max(1, weakGap); reason = .weak
            } else if recall <= holdAtOrBelow {
                maxGap = 3; reason = .partial
            } else {
                let nominal = intervals.isEmpty ? 1 : intervals[min(max(step, 0), intervals.count - 1)]
                let planned = max(1, min(nominal, plannedLimit ?? nominal))
                let effective = max(1, min(planned, maxGap ?? planned))
                let elapsed = previous.map { item.day.days(since: $0) }
                if let elapsed, elapsed < max(1, (effective + 1) / 2) {
                    reason = .tooEarly
                } else if let cap = maxGap, cap < planned, let elapsed, elapsed < planned {

                    if let rung = intervals.sorted().first(where: { $0 > cap }), rung < planned {
                        maxGap = rung
                    } else {
                        maxGap = nil
                    }
                    reason = .capEased
                } else {
                    maxGap = nil; step += 1; reason = .good
                }
            }
            previous = item.day
        }
        if sawUnrated && reason == .first { reason = .unrated }
        return Decision(step: step, maxGap: maxGap, reason: reason)
    }


    public static let presets: [ReviewPreset] = [
        ReviewPreset(name: "Standart", intervals: [1, 3, 7, 14, 30, 60]),
        ReviewPreset(name: "Sık", intervals: [1, 2, 4, 7, 14, 30]),
        ReviewPreset(name: "Seyrek", intervals: [2, 7, 14, 30, 60, 90])
    ]
}

public struct ReviewPreset: Equatable, Hashable, Sendable, Identifiable {
    public let name: String
    public let intervals: [Int]
    public var id: String { name }
    public init(name: String, intervals: [Int]) { self.name = name; self.intervals = intervals }
}
