import Foundation



public struct HomeLayout: Codable, Equatable, Sendable {
    public enum Part: String, Codable, CaseIterable, Sendable {
        case timer, rings, plan, habits, notes

        public var title: String {
            switch self {
            case .timer: return "Kronometre"
            case .rings: return "Günlük ilerleme"
            case .plan: return "Bugünün planı"
            case .habits: return "Alışkanlıklar"
            case .notes: return "Günün notları"
            }
        }
    }


    public private(set) var order: [Part]
    public private(set) var hidden: Set<Part>


    public var smart: Bool

    public init() {
        order = Part.allCases


        hidden = [.habits, .notes]
        smart = false
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        let names = (try? c.decode([String].self, forKey: .order)) ?? []
        var seen: [Part] = []
        for part in names.compactMap(Part.init(rawValue:)) where !seen.contains(part) { seen.append(part) }
        order = seen + Part.allCases.filter { !seen.contains($0) }
        hidden = Set(((try? c.decode([String].self, forKey: .hidden)) ?? []).compactMap(Part.init(rawValue:)))
        smart = (try? c.decode(Bool.self, forKey: .smart)) ?? false
    }

    private enum CodingKeys: String, CodingKey { case order, hidden, smart }

    public mutating func move(from: IndexSet, to: Int) {
        let moving = from.filter { order.indices.contains($0) }.map { order[$0] }
        guard !moving.isEmpty, (0...order.count).contains(to) else { return }
        let before = order[..<to].filter { !moving.contains($0) }.count
        order.removeAll { moving.contains($0) }
        order.insert(contentsOf: moving, at: before)
    }

    public mutating func setHidden(_ part: Part, _ hide: Bool) {
        if hide { hidden.insert(part) } else { hidden.remove(part) }
    }



    public func shown(sessionOpen: Bool, planOpen: Bool) -> [Part] {
        let mine = order.filter { !hidden.contains($0) }
        guard smart else { return mine }
        let first: [Part] = sessionOpen ? [.timer, .plan] : planOpen ? [.plan] : []
        return first.filter { mine.contains($0) } + mine.filter { !first.contains($0) }
    }

    public static func read(_ text: String) -> HomeLayout {
        text.data(using: .utf8).flatMap { try? JSONDecoder().decode(HomeLayout.self, from: $0) } ?? HomeLayout()
    }

    public var text: String {
        (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
