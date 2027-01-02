import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif







enum CoachOperation {
    private static var card: CoachActionCard?
    private static var item = 0
    private static var writes = 0

    @MainActor
    static func with<T>(_ card: CoachActionCard, item: Int, _ body: () -> T) -> T {
        let saved = (self.card, self.item, writes)
        self.card = card
        self.item = item
        writes = 0
        defer { (self.card, self.item, writes) = saved }
        return body()
    }




    static func outside<T>(_ body: () -> T) -> T {
        let saved = (card, item, writes)
        card = nil
        defer { (card, item, writes) = saved }
        return body()
    }


    static func next() -> OperationID? {
        guard let card else { return nil }
        defer { writes += 1 }
        return OperationID(card.operationID(item: item, write: writes))
    }


    static func nextID() -> UUID? { next()?.rawValue }
}
