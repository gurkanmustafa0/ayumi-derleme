import Foundation
import SharedKernel






public struct PilotBookPlan: Codable, Equatable, Sendable {
    public struct Finished: Codable, Equatable, Sendable {
        public let source: UUID
        public let day: PilotStudyDay
        public init(source: UUID, day: PilotStudyDay) { self.source = source; self.day = day }
    }

    public let order: [UUID]


    public let finished: [Finished]

    public init(order: [UUID], finished: [Finished] = []) {
        self.order = order
        self.finished = finished
    }

    public enum Problem: Error, Equatable, Sendable {
        case unknownBook(UUID), repeatedBook(UUID), invalidDay

        case questionBook
    }

    public func validate(against catalog: StudyCatalog) throws {
        let known = Set(catalog.sources.map(\.id))
        var seen = Set<UUID>()
        for id in order {
            guard known.contains(id) else { throw Problem.unknownBook(id) }
            guard seen.insert(id).inserted else { throw Problem.repeatedBook(id) }
        }
        var marked = Set<UUID>()
        for f in finished {
            guard known.contains(f.source) else { throw Problem.unknownBook(f.source) }
            guard marked.insert(f.source).inserted else { throw Problem.repeatedBook(f.source) }
            guard (try? f.day.value()) != nil else { throw Problem.invalidDay }
        }
    }

    public func finishedDay(_ source: UUID) -> PilotStudyDay? { finished.first { $0.source == source }?.day }





    public func makingMain(_ source: UUID, done: Set<UUID>) -> PilotBookPlan {
        var rest = order.filter { $0 != source }
        let at = rest.firstIndex { !done.contains($0) } ?? rest.count
        rest.insert(source, at: at)
        return PilotBookPlan(order: rest, finished: finished)
    }

    public func marking(_ source: UUID, finishedOn day: LocalDay) -> PilotBookPlan {
        PilotBookPlan(order: order, finished: finished.filter { $0.source != source } + [Finished(source: source, day: PilotStudyDay(day))])
    }

    public func unmarking(_ source: UUID) -> PilotBookPlan {
        PilotBookPlan(order: order, finished: finished.filter { $0.source != source })
    }

    public func replacingOrder(_ order: [UUID]) -> PilotBookPlan {
        PilotBookPlan(order: order, finished: finished)
    }
}
