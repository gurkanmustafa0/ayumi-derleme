import Foundation
import SharedKernel




public struct StudyMeasuredPace: Equatable, Sendable {
    public enum Unit: Equatable, Sendable { case pages, answeredQuestions }
    public let unit: Unit
    public let samples: Int
    public let units: Int
    public let seconds: Double

    public var minutesPerTen: Double { seconds / Double(units) / 6 }




    public static func make(records: [StudyWorkRecord], source: RecordID, on day: LocalDay,
                            unit: Unit) -> StudyMeasuredPace? {
        guard Set(records.map(\.id)).count == records.count else { return nil }
        var units = 0, seconds = 0.0, samples = 0
        for r in records where r.sourceID == source && r.day <= day && day.days(since: r.day) < 14 {
            let number: Int
            let duration: Double
            switch unit {
            case .pages:


                let allowed: Set<StudyPhase> = [.bookFilling, .firstLearning]
                guard let pages = r.pages, r.questions == nil,
                      r.secondsByPhase.keys.allSatisfy(allowed.contains) else { continue }
                number = pages.count
                duration = (r.secondsByPhase[.bookFilling] ?? 0) + (r.secondsByPhase[.firstLearning] ?? 0)
            case .answeredQuestions:
                guard let q = r.questions,
                      r.secondsByPhase.keys.allSatisfy({ $0 == .questions }) else { continue }
                number = q.correct + q.incorrect
                duration = r.secondsByPhase[.questions] ?? 0
            }
            guard number > 0, duration.isFinite, duration > 0 else { continue }
            let (newUnits, overflow) = units.addingReportingOverflow(number)
            let newSeconds = seconds + duration
            guard !overflow, newSeconds.isFinite else { return nil }
            units = newUnits; seconds = newSeconds; samples += 1
        }
        guard samples >= 2, units > 0 else { return nil }
        return StudyMeasuredPace(unit: unit, samples: samples, units: units, seconds: seconds)
    }
}
