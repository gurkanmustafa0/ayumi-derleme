import Foundation
import SharedKernel











public struct NextActionCandidate: Hashable, Sendable {
    public let taskID: RecordID
    public let state: TodayItemState

    public let minutes: Int



    public let freeMinutes: Int?

    public let isLocked: Bool


    public init?(taskID: RecordID, state: TodayItemState, minutes: Int,
                 freeMinutes: Int? = nil, isLocked: Bool = false) {
        guard minutes > 0, (freeMinutes ?? 0) >= 0 else { return nil }
        self.taskID = taskID
        self.state = state
        self.minutes = minutes
        self.freeMinutes = freeMinutes
        self.isLocked = isLocked
    }

    public init?(_ item: TodayItem, freeMinutes: Int? = nil) {
        self.init(taskID: item.taskID, state: item.state, minutes: item.range.end - item.range.start,
                  freeMinutes: freeMinutes, isLocked: item.isLocked)
    }
}

public enum NextAction: Equatable, Sendable {

    case resume(RecordID)

    case start(RecordID, minutes: Int)

    case nothingFits(shortestMinutes: Int)
    case nothingOpen








    public static func pick(active: RecordID?, candidates: [NextActionCandidate], limit: Int? = nil) -> NextAction {
        if let active { return .resume(active) }
        var open = candidates.filter { $0.state != .done && $0.state != .inProgress }

        open.removeAll { $0.isLocked && $0.state != .now }
        guard !open.isEmpty else { return .nothingOpen }
        let rank: (NextActionCandidate) -> Int = { c in
            switch c.state {
            case .now: return 0
            case .timePassed: return 1
            default: return 2
            }
        }

        let ordered = open.enumerated().sorted { a, b in
            let ra = rank(a.element), rb = rank(b.element)
            return ra == rb ? a.offset < b.offset : ra < rb
        }.map(\.element)


        if let limit, limit < 1 { return .nothingFits(shortestMinutes: open.map(\.minutes).min() ?? 0) }
        let fits: (NextActionCandidate) -> Bool = { c in
            guard let free = c.freeMinutes, free >= c.minutes else { return false }
            return limit.map { c.minutes <= $0 } ?? true
        }
        if let fit = ordered.first(where: fits) {
            return .start(fit.taskID, minutes: fit.minutes)
        }
        return .nothingFits(shortestMinutes: open.map(\.minutes).min() ?? 0)
    }
}
