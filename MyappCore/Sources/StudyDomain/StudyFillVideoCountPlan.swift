import Foundation
import SharedKernel



public enum StudyFillForecast {
    public enum Unit: String, CaseIterable, Hashable, Sendable {
        case minutes, videos
        public var maximumRate: Int { self == .minutes ? 1_440 : PilotFillStage.videoCountLimit }
    }

    public enum Outcome: Equatable, Sendable {
        case invalidRate
        case unknownRemaining
        case noRemaining
        case finish(LocalDay, days: Int)
        case outOfRange
    }




    public static func estimate(remaining: Int?, rate: Int, unit: Unit, today: LocalDay) -> Outcome {
        guard (1...unit.maximumRate).contains(rate) else { return .invalidRate }
        guard let remaining, remaining >= 0 else { return .unknownRemaining }
        guard remaining > 0 else { return .noRemaining }
        let days = remaining / rate + (remaining % rate == 0 ? 0 : 1)
        guard days < 36_500, let finish = try? today.adding(days: days - 1) else { return .outOfRange }
        return .finish(finish, days: days)
    }
}



public struct StudyFillVideoCountPlan: Equatable, Sendable {
    public struct Assignment: Equatable, Sendable {
        public let book: RecordID
        public let count: Int
    }
    public let goal: Int
    public let recordedToday: Int
    public let remainingGoal: Int
    public let assignments: [Assignment]

    public let needsCountsFor: RecordID?
}

extension StudyFillProgress {


    public var totalVideoCountRemaining: Int? {
        guard !order.isEmpty else { return nil }
        var n = 0
        for id in order {
            guard let b = book(id) else { return nil }
            if b.isDone { continue }
            guard let left = b.videoCountRemaining else { return nil }
            let (sum, overflow) = n.addingReportingOverflow(left)
            guard !overflow else { return nil }
            n = sum
        }
        return n
    }



    public var recordedVideoCountToday: Int {
        order.reduce(0) { sum, id in



            guard let b = book(id), !b.isDone || b.completedOn == today else { return sum }
            return StudyFillProgress.adding(sum, b.watchedVideoToday ?? 0)
        }
    }

    public var perDayVideoCountForTarget: Int? {
        guard targetUsesVideoCount, let target, target >= today,
              let left = totalVideoCountRemaining else { return nil }
        if left == 0 { return 0 }
        let days = max(1, target.days(since: today) + 1)
        let startOfDay = StudyFillProgress.adding(left, recordedVideoCountToday)
        return startOfDay / days + (startOfDay % days == 0 ? 0 : 1)
    }



    public func forecastRemaining(unit: StudyFillForecast.Unit, book id: RecordID? = nil) -> Int? {
        if let id {
            guard let b = book(id), b.kind == .subject else { return nil }
            if b.isDone { return 0 }
            return unit == .minutes ? b.left : b.videoCountRemaining
        }
        guard !order.isEmpty else { return nil }
        return unit == .minutes ? totalLeft : totalVideoCountRemaining
    }



    public var videoCountPlan: StudyFillVideoCountPlan? {
        guard fillingActive, let goal = dailyVideoCountGoal ?? perDayVideoCountForTarget, goal > 0 else { return nil }
        let recorded = recordedVideoCountToday
        let remaining = max(0, goal - recorded)
        var unassigned = remaining
        var assignments: [StudyFillVideoCountPlan.Assignment] = []
        var missing: RecordID?
        for id in order where unassigned > 0 {
            guard let b = book(id) else { missing = id; break }
            guard !b.isDone else { continue }
            guard let left = b.videoCountRemaining else { missing = id; break }
            let count = min(left, unassigned)
            if count > 0 {
                assignments.append(.init(book: id, count: count))
                unassigned -= count
            }
        }
        return .init(goal: goal, recordedToday: recorded, remainingGoal: remaining,
                     assignments: assignments, needsCountsFor: missing)
    }
}
