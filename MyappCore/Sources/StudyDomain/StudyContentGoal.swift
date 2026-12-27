import Foundation
import SharedKernel

public enum StudyContentGoalError: Error, Equatable, Sendable {
    case invalidTarget, invalidCompletedVideos, unknownVideo, invalidSource, invalidTopic
    case invalidDay, duplicateRecord, invalidMinutes
}




public enum StudyContentTarget: Codable, Equatable, Sendable {
    case videos([Int])
    case pages(first: Int, last: Int)
    case questions(Int)

    fileprivate func validate() throws {
        switch self {
        case .videos(let numbers):
            guard (1...500).contains(numbers.count), numbers.allSatisfy({ $0 > 0 }),
                  Set(numbers).count == numbers.count else { throw StudyContentGoalError.invalidTarget }
        case let .pages(first, last):

            guard first > 0, last >= first, last - first < 100_000 else {
                throw StudyContentGoalError.invalidTarget
            }
        case .questions(let count):
            guard (1...100_000).contains(count) else { throw StudyContentGoalError.invalidTarget }
        }
    }

    public var count: Int {
        switch self {
        case .videos(let numbers): return numbers.count
        case let .pages(first, last):

            guard first > 0, last >= first else { return 0 }
            return last - first + 1
        case .questions(let n): return max(0, n)
        }
    }
}

public struct StudyContentPageSpan: Codable, Equatable, Sendable {
    public let first: Int
    public let last: Int
    public init(first: Int, last: Int) throws {
        guard first > 0, last >= first, last - first < 100_000 else {
            throw StudyContentGoalError.invalidTarget
        }
        self.first = first; self.last = last
    }
    private enum CodingKeys: String, CodingKey { case first, last }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(first: c.decode(Int.self, forKey: .first), last: c.decode(Int.self, forKey: .last))
    }
}




public struct StudyContentGoal: Codable, Equatable, Sendable {
    public let id: UUID
    public let sourceID: UUID
    public let topicID: UUID?
    public let start: PilotStudyDay
    public let target: StudyContentTarget
    public let completedVideos: [Int]

    public let confirmedPages: [StudyContentPageSpan]

    public init(id: UUID, sourceID: UUID, topicID: UUID? = nil, start: PilotStudyDay,
                target: StudyContentTarget, completedVideos: [Int] = [], confirmedPages: [StudyContentPageSpan] = []) throws {
        _ = try start.value()
        try target.validate()
        switch target {
        case .videos(let numbers):
            let confirmed = Set(completedVideos)
            guard confirmed.count == completedVideos.count,
                  numbers.filter({ confirmed.contains($0) }) == completedVideos else {
                throw StudyContentGoalError.invalidCompletedVideos
            }
        default:
            guard completedVideos.isEmpty else { throw StudyContentGoalError.invalidCompletedVideos }
        }
        if case let .pages(first, last) = target {
            guard confirmedPages.count <= 1_000 else { throw StudyContentGoalError.invalidTarget }
            var previous: Int? = nil
            for span in confirmedPages {
                guard span.first >= first, span.last <= last,
                      previous.map({ $0 < span.first && span.first - $0 > 1 }) ?? true else {
                    throw StudyContentGoalError.invalidTarget
                }
                previous = span.last
            }
        } else if !confirmedPages.isEmpty {
            throw StudyContentGoalError.invalidTarget
        }
        self.id = id; self.sourceID = sourceID; self.topicID = topicID
        self.start = start; self.target = target; self.completedVideos = completedVideos; self.confirmedPages = confirmedPages
    }

    private enum CodingKeys: String, CodingKey {
        case id, sourceID, topicID, start, target, completedVideos, confirmedPages
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: c.decode(UUID.self, forKey: .id),
                      sourceID: c.decode(UUID.self, forKey: .sourceID),
                      topicID: c.decodeIfPresent(UUID.self, forKey: .topicID),
                      start: c.decode(PilotStudyDay.self, forKey: .start),
                      target: c.decode(StudyContentTarget.self, forKey: .target),
                      completedVideos: c.decode([Int].self, forKey: .completedVideos),
                      confirmedPages: c.decodeIfPresent([StudyContentPageSpan].self, forKey: .confirmedPages) ?? [])
    }

    public func validate(against catalog: StudyCatalog) throws {
        guard let source = catalog.sources.first(where: { $0.id == sourceID }) else {
            throw StudyContentGoalError.invalidSource
        }
        if let topicID, !catalog.topics.contains(where: { $0.id == topicID && $0.sourceID == sourceID }) {
            throw StudyContentGoalError.invalidTopic
        }
        if case let .pages(_, last) = target, let limit = source.pageCount, last > limit {
            throw StudyContentGoalError.invalidTarget
        }
    }



    public func confirmingVideo(_ number: Int) throws -> StudyContentGoal {
        guard case .videos(let numbers) = target, numbers.contains(number) else {
            throw StudyContentGoalError.unknownVideo
        }
        let confirmed = Set(completedVideos + [number])
        return try StudyContentGoal(id: id, sourceID: sourceID, topicID: topicID, start: start,
                                    target: target, completedVideos: numbers.filter(confirmed.contains))
    }



    public func confirmingPages(first: Int, last: Int) throws -> StudyContentGoal {
        guard case let .pages(lo, hi) = target, first >= lo, last <= hi else {
            throw StudyContentGoalError.invalidTarget
        }
        let new = try StudyContentPageSpan(first: first, last: last)
        var merged: [StudyContentPageSpan] = []
        for span in (confirmedPages + [new]).sorted(by: { ($0.first, $0.last) < ($1.first, $1.last) }) {
            if let tail = merged.last, tail.last == Int.max || span.first <= tail.last + 1 {
                merged.removeLast()
                merged.append(try StudyContentPageSpan(first: tail.first, last: max(tail.last, span.last)))
            } else { merged.append(span) }
        }
        return try StudyContentGoal(id: id, sourceID: sourceID, topicID: topicID, start: start,
                                    target: target, confirmedPages: merged)
    }


    public func removingConfirmedPages(_ span: StudyContentPageSpan) throws -> StudyContentGoal {
        guard confirmedPages.contains(span) else { throw StudyContentGoalError.invalidTarget }
        return try StudyContentGoal(id: id, sourceID: sourceID, topicID: topicID, start: start,
                                    target: target, confirmedPages: confirmedPages.filter { $0 != span })
    }


    public func unconfirmingVideo(_ number: Int) throws -> StudyContentGoal {
        guard case .videos(let numbers) = target, numbers.contains(number) else {
            throw StudyContentGoalError.unknownVideo
        }
        return try StudyContentGoal(id: id, sourceID: sourceID, topicID: topicID, start: start,
                                    target: target, completedVideos: completedVideos.filter { $0 != number })
    }
}

public struct StudyContentProgress: Equatable, Sendable {
    public enum Next: Equatable, Sendable {
        case video(Int), page(Int), questions(Int)
    }
    public let completed: Int
    public let targetCount: Int
    public let next: Next?
    public let remainingMinutes: Int?
    public var isComplete: Bool { completed == targetCount }


    public var mayOfferOptionalWork: Bool { isComplete && (remainingMinutes ?? 0) > 0 }

    public static func make(goal: StudyContentGoal, records: [StudyWorkRecord], on day: LocalDay,
                            dailyGoalMinutes: Int?, measuredTodayMinutes: Int?) throws -> StudyContentProgress {
        let start = try goal.start.value()
        guard start <= day else { throw StudyContentGoalError.invalidDay }
        if let minutes = dailyGoalMinutes, minutes < 0 { throw StudyContentGoalError.invalidMinutes }
        if let minutes = measuredTodayMinutes, minutes < 0 { throw StudyContentGoalError.invalidMinutes }
        guard Set(records.map(\.id)).count == records.count else { throw StudyContentGoalError.duplicateRecord }
        let eligible = records.filter {
            $0.day >= start && $0.day <= day && $0.sourceID.rawValue == goal.sourceID &&
            (goal.topicID == nil || $0.topicID?.rawValue == goal.topicID)
        }
        let completed: Int
        let next: Next?
        switch goal.target {
        case .videos(let numbers):
            let seen = Set(goal.completedVideos)
            completed = seen.count; next = numbers.first(where: { !seen.contains($0) }).map(Next.video)
        case let .pages(first, last):



            let learning: Set<StudyPhase> = [.bookFilling, .firstLearning]
            let recordedSpans = eligible.filter { !$0.secondsByPhase.isEmpty && $0.secondsByPhase.keys.allSatisfy(learning.contains) }.compactMap { record -> (Int, Int)? in
                guard let p = record.pages, p.last >= first, p.first <= last else { return nil }
                return (max(first, p.first), min(last, p.last))
            }
            let spans = (recordedSpans + goal.confirmedPages.map { ($0.first, $0.last) })
                .sorted { ($0.0, $0.1) < ($1.0, $1.1) }
            var count = 0, end: Int? = nil, firstGap: Int? = nil
            for (lo, hi) in spans {
                if let e = end {
                    if e == Int.max || hi <= e { continue }
                    let from = max(lo, e + 1)
                    if lo > e + 1 && firstGap == nil { firstGap = e + 1 }
                    count += hi - from + 1
                } else {
                    if lo > first { firstGap = first }
                    count += hi - lo + 1
                }
                end = hi
            }
            completed = count
            if let gap = firstGap { next = .page(gap) }
            else if let e = end { next = e < last ? .page(e + 1) : nil }
            else { next = .page(first) }
        case .questions(let count):

            completed = eligible.reduce(0) { total, record in
                guard let q = record.questions else { return total }
                return total + min(count - total, q.correct + q.incorrect)
            }
            next = completed < count ? .questions(count - completed) : nil
        }
        let remaining: Int?
        if let daily = dailyGoalMinutes, daily > 0, let actual = measuredTodayMinutes {
            remaining = max(0, daily - min(daily, actual))
        } else { remaining = nil }
        return StudyContentProgress(completed: completed, targetCount: goal.target.count,
                                    next: next, remainingMinutes: remaining)
    }
}
