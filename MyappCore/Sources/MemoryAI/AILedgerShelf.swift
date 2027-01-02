import Foundation







public struct AILedgerShelf {
    public enum Read: Equatable { case missing, failed, found(Data) }
    public enum Load: Equatable { case fresh, loaded(AIBudgetLedger), unavailable }

    public let main: String
    public var side: String { main + "-2" }
    let read: (String) -> Read
    let write: (Data, String) -> Bool
    let remove: (String) -> Void

    public init(main: String, read: @escaping (String) -> Read, write: @escaping (Data, String) -> Bool, remove: @escaping (String) -> Void) {
        self.main = main; self.read = read; self.write = write; self.remove = remove
    }

    private func load(_ place: String) -> Load {
        switch read(place) {
        case .missing: return .fresh
        case .failed: return .unavailable
        case .found(let data): return (try? JSONDecoder().decode(AIBudgetLedger.self, from: data)).map { .loaded($0) } ?? .unavailable
        }
    }


    public var isPartial: Bool { load(main) == .unavailable || load(side) == .unavailable }

    public func load() -> Load {
        let first = load(main), second = load(side)
        switch (first, second) {
        case (.unavailable, _): return second == .fresh ? .unavailable : second
        case (_, .loaded(let later)):
            guard case .loaded(let earlier) = first else { return second }
            return .loaded(earlier.joined(with: later))
        default: return first
        }
    }





    public func save(_ ledger: AIBudgetLedger) -> Bool {
        let first = load(main), second = load(side)
        var whole = ledger
        for case .loaded(let kept) in [second, first] { whole = kept.joined(with: whole) }
        let place = first == .unavailable ? side : main
        guard !(first == .unavailable && second == .unavailable),
              let data = try? JSONEncoder().encode(whole), write(data, place) else { return false }
        if place == main, case .loaded = second { remove(side) }
        return true
    }
}

extension AIBudgetLedger {

    public func holds(_ other: AIBudgetLedger) -> Bool { other.joined(with: self).entries == entries }



    public func joined(with later: AIBudgetLedger) -> AIBudgetLedger {
        var whole = later
        whole.take(entries, latest: latestMonth, trusted: trustedMonth)
        return whole
    }
}
