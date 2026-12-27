import Foundation
import SharedKernel

public enum StudyDailyActivityError: Error, Equatable, Sendable {
    case invalidTotal
}




public struct StudyDailyActivity: Equatable, Sendable {
    public let day: LocalDay
    public let savedRecordCount: Int
    public let timedRecordCount: Int
    public let savedSeconds: TimeInterval?
    public let openTimerCount: Int
    public let unsavedFinishedCount: Int
    public let confirmationNeededCount: Int

    public let reviewsDueToday: Int
    public let overdueReviews: Int


    public var heldReviews: Int = 0
    public let reviewsNeedingAttention: Int

    public static func read(from workspace: PilotStudyWorkspace, on day: LocalDay) throws -> Self {
        let projection = try workspace.journal.projection()
        let records = projection.records.filter { $0.day == day }
        let durations = records.compactMap(\.totalSeconds)
        let total = durations.reduce(0.0, +)
        guard total.isFinite, total >= 0 else { throw StudyDailyActivityError.invalidTotal }



        let savedIDs = Set(projection.records.map(\.id))
        let pending = projection.coordinator.sessions.values.filter { !savedIDs.contains($0.sessionID) }
        let reviews = try workspace.notebook().queue(on: day)
        let due = try StudyDueReviews.read(workspace, on: day, queue: reviews)
        var activity = Self(day: day, savedRecordCount: records.count, timedRecordCount: durations.count,
                    savedSeconds: durations.isEmpty ? nil : total,
                    openTimerCount: pending.filter { $0.status != .finished }.count,
                    unsavedFinishedCount: pending.filter { $0.status == .finished }.count,
                    confirmationNeededCount: pending.filter { $0.pendingSegment != nil }.count,
                    reviewsDueToday: due.today.count, overdueReviews: due.overdue.count,
                    reviewsNeedingAttention: reviews.conflicts.count + reviews.futureEvidence.count)
        activity.heldReviews = due.held.count
        return activity
    }
}





public enum StudyTimeReading: Equatable, Sendable {
    case noRecords, noTime, measured(seconds: Double), unavailable

    public static let maximumSecondsPerDay: Double = 24 * 60 * 60

    public static func read(from workspace: PilotStudyWorkspace?, on day: LocalDay) -> Self {
        guard let workspace, let activity = try? StudyDailyActivity.read(from: workspace, on: day) else {
            return .unavailable
        }
        guard let seconds = activity.savedSeconds else {
            return activity.savedRecordCount == 0 ? .noRecords : .noTime
        }
        guard seconds.isFinite, seconds >= 0, seconds <= maximumSecondsPerDay else { return .unavailable }
        return .measured(seconds: seconds)
    }

    public var seconds: Double? {
        guard case .measured(let value) = self, value.isFinite, value >= 0 else { return nil }
        return value
    }

    public var minutes: Int? {
        guard let seconds else { return nil }
        return Int(exactly: (seconds / 60).rounded(.down))
    }



    public static func total(_ readings: [Self]) -> Self {
        var seconds = 0.0
        var measured = false
        var untimed = false
        for reading in readings {
            switch reading {
            case .unavailable: return .unavailable
            case .noRecords: continue
            case .noTime: untimed = true
            case .measured(let value):
                guard reading.minutes != nil else { return .unavailable }
                seconds += value
                guard seconds.isFinite, Int(exactly: (seconds / 60).rounded(.down)) != nil else {
                    return .unavailable
                }
                measured = true
            }
        }
        return measured ? .measured(seconds: seconds) : (untimed ? .noTime : .noRecords)
    }
}






public enum StudyTimeToday: Equatable, Sendable {

    case exact(minutes: Int)

    case atLeast(minutes: Int)

    case unknown



    public init(reading: StudyTimeReading, activity: StudyDailyActivity?) {
        switch reading {
        case .noRecords:
            self = .exact(minutes: 0)
        case .noTime, .unavailable:
            self = .unknown
        case .measured:
            guard let minutes = reading.minutes else { self = .unknown; return }
            if let activity, activity.savedRecordCount == activity.timedRecordCount {
                self = .exact(minutes: minutes)
            } else {
                self = .atLeast(minutes: minutes)
            }
        }
    }

    public static func read(from workspace: PilotStudyWorkspace?, on day: LocalDay) -> Self {
        guard let workspace else { return .unknown }
        let activity = try? StudyDailyActivity.read(from: workspace, on: day)
        return Self(reading: StudyTimeReading.read(from: workspace, on: day), activity: activity)
    }



    public var exactMinutes: Int? {
        if case .exact(let minutes) = self { return minutes }
        return nil
    }


    public var leastMinutes: Int? {
        switch self {
        case .exact(let minutes), .atLeast(let minutes): return minutes
        case .unknown: return nil
        }
    }

    public var isLowerBound: Bool {
        if case .atLeast = self { return true }
        return false
    }



    public func minutesLeft(goal: Int) -> Int? {
        guard goal > 0, let minutes = exactMinutes else { return nil }
        return max(0, goal - minutes)
    }


    public func goalShare(goal: Int) -> Double? {
        guard goal > 0, let minutes = exactMinutes else { return nil }
        return min(1, Double(minutes) / Double(goal))
    }


    public func text(_ duration: (Int) -> String) -> String? {
        switch self {
        case .exact(let minutes): return duration(minutes)
        case .atLeast(let minutes): return "en az " + duration(minutes)
        case .unknown: return nil
        }
    }
}
