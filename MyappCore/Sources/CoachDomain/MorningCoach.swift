import Foundation



public enum WrittenPlan {
    public enum Problem: Error, Equatable { case empty, line(Int), overlap(Int), past(Int) }

    public static func parse(_ text: String, nowMinute: Int) throws -> DayIntent {
        var intent = DayIntent()
        var spans: [Range<Int>] = []
        func clock(_ value: Substring) -> String? {
            let parts = value.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, parts[1].count == 2, (try? DayIntent.minute(String(value))) != nil else { return nil }
            return (parts[0].count == 1 ? "0" : "") + String(value)
        }
        for (index, raw) in text.components(separatedBy: "\n").enumerated() {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let n = index + 1
            let clean = line.replacingOccurrences(of: #"^([0-9]{1,2})[.:]([0-9]{2})\h*[-–—]\h*([0-9]{1,2})[.:]([0-9]{2})\h+"#,
                                                   with: "$1:$2 $3:$4 ", options: .regularExpression)
            let parts = clean.split(maxSplits: 2, whereSeparator: \.isWhitespace)
            guard clean != line, parts.count == 3, let start = clock(parts[0]), let end = clock(parts[1]) else {
                throw Problem.line(n)
            }
            let a = try DayIntent.minute(start), b = try DayIntent.minute(end)
            guard a < b else { throw Problem.line(n) }
            guard a >= nowMinute else { throw Problem.past(n) }
            guard !spans.contains(where: { $0.overlaps(a..<b) }) else { throw Problem.overlap(n) }
            spans.append(a..<b)
            let title = String(parts[2]).trimmingCharacters(in: .whitespaces)
            let words = TaskShaping.words(title)
            guard !words.isEmpty, title.count <= DayIntent.titleLimit,
                  !words.contains(where: { ["yarin", "dun", "oburgun"].contains($0) }) else { throw Problem.line(n) }
            if words.first == "tus" && !words.contains(where: { ["sinav", "sinavi", "basvuru", "basvurusu"].contains($0) }) {
                guard (5...150).contains(b - a) else { throw Problem.line(n) }
                intent.tasks.append(.init(title: title, minutes: b - a, area: "tus", must: true, start: start))
            } else {
                intent.fixed.append(.init(title: title, start: start, end: end))
            }
        }
        guard !spans.isEmpty else { throw Problem.empty }
        try intent.validate()
        return intent
    }
}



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

