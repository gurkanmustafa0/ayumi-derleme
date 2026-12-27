import Foundation



public struct MorningCoachAnswers: Equatable, Sendable {
    public var startMinute: Int
    public var preparationMinutes: Int
    public var studyMinutes: Int
    public var tired: Bool
    public var additionalFixed: [DayIntent.Fixed]
    public var additionalTasks: [DayIntent.Task]

    public init(startMinute: Int, preparationMinutes: Int, studyMinutes: Int,
                tired: Bool, additionalFixed: [DayIntent.Fixed] = [], additionalTasks: [DayIntent.Task] = []) {
        self.startMinute = startMinute
        self.preparationMinutes = preparationMinutes
        self.studyMinutes = studyMinutes
        self.tired = tired
        self.additionalFixed = additionalFixed
        self.additionalTasks = additionalTasks
    }




    public func intent() throws -> (day: DayIntent, ownerText: String) {
        guard (MinuteRange.rolloverMinute..<MinuteRange.maxEnd).contains(startMinute),
              (0...180).contains(preparationMinutes),
              (0...900).contains(studyMinutes),
              preparationMinutes < MinuteRange.maxEnd - startMinute else {
            throw DayIntent.Problem.minutes
        }
        let start = startMinute + preparationMinutes
        let clock = String(format: "%02d:%02d", (start / 60) % 24, start % 60)
        let quote = "\(studyMinutes) dk"
        let value = DayIntent(start: clock, studyMinutes: studyMinutes, studyQuote: quote,
                              energy: tired ? "yorgun" : "normal", fixed: additionalFixed, tasks: additionalTasks)
        try value.validate()
        return (value, "\(quote) TUS")
    }
}




public enum WeeklyCoachEvidence {
    public struct Sample: Equatable, Sendable {
        public var planned: Int
        public var actual: Int?
        public var savedRecordCount: Int?
        public var timedRecordCount: Int?
        public init(planned: Int, actual: Int?, savedRecordCount: Int?, timedRecordCount: Int?) {
            self.planned = planned; self.actual = actual
            self.savedRecordCount = savedRecordCount; self.timedRecordCount = timedRecordCount
        }
    }
    public struct Summary: Equatable, Sendable {
        public let covered: Int
        public let possible: Int
        public let planned: Int
        public let actual: Int
        public var difference: Int { actual - planned }
    }
    public static func summarize(_ samples: [Sample]) -> Summary? {
        guard samples.count <= 7 else { return nil }
        let valid = samples.compactMap { s -> (Int, Int)? in
            guard let actual = s.actual, let records = s.savedRecordCount, records > 0,
                  s.timedRecordCount == records, (0...1440).contains(actual), (1...1440).contains(s.planned)
            else { return nil }
            return (s.planned, actual)
        }
        guard valid.count >= 2 else { return nil }
        return Summary(covered: valid.count, possible: samples.count,
                       planned: valid.reduce(0) { $0 + $1.0 },
                       actual: valid.reduce(0) { $0 + $1.1 })
    }
}





public enum FreeStudyWindow {
    public static func minutes(requested: Int, now: Int, window: MinuteRange?,
                               protected: [MinuteRange], partialMinuteElapsed: Bool = false) -> Int? {
        guard (1...30).contains(requested), let window,
              window.start <= now, now < window.end else { return nil }
        let future = protected.filter { $0.end > now }
        if future.contains(where: { $0.start <= now }) { return 0 }
        let end = min(window.end, future.map(\.start).min() ?? window.end)


        let capacityStart = now + (partialMinuteElapsed ? 1 : 0)
        return max(0, min(requested, end - capacityStart))
    }
}
