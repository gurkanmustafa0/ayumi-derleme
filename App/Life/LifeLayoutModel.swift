import Foundation







enum LifeCardKind: String, Codable, CaseIterable, Identifiable {
    case calendar, training, drums, nutrition, water, body, reminders

    case protein, weightChart

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calendar: return "Takvim"
        case .training: return "Spor"
        case .drums: return "Bateri"
        case .nutrition: return "Beslenme"
        case .water: return "Su"
        case .body: return "Kilo ve bel"
        case .reminders: return "Hatırlatıcılar"
        case .protein: return "Protein hedefi"
        case .weightChart: return "Kilo grafiği"
        }
    }

    var icon: String {
        switch self {
        case .calendar: return "calendar"
        case .training: return "figure.strengthtraining.traditional"
        case .drums: return "music.quarternote.3"
        case .nutrition: return "fork.knife"
        case .water: return "drop.fill"
        case .body: return "scalemass"
        case .reminders: return "bell"
        case .protein: return "bolt.heart"
        case .weightChart: return "chart.xyaxis.line"
        }
    }




    var showsOnLife: Bool { self != .calendar }


    var hasProgress: Bool {
        switch self {
        case .training, .nutrition, .water, .protein: return true
        case .calendar, .drums, .body, .reminders, .weightChart: return false
        }
    }



    var standard: LifeCardSetting {
        switch self {
        case .protein, .weightChart: return LifeCardSetting(kind: self, visible: false, size: .small, shape: .ring)
        default: return LifeCardSetting(kind: self, visible: true, size: .large)
        }
    }
}

enum LifeCardSize: String, Codable, CaseIterable {
    case small, medium, large
    var title: String {
        switch self {
        case .small: return "Küçük"
        case .medium: return "Orta"
        case .large: return "Büyük"
        }
    }
}


enum LifeCardShape: String, Codable, CaseIterable {
    case number, ring, bar
    var title: String {
        switch self {
        case .number: return "Sayı"
        case .ring: return "Halka"
        case .bar: return "Çubuk"
        }
    }
}

struct LifeCardSetting: Codable, Hashable, Identifiable {
    var kind: LifeCardKind
    var visible: Bool
    var size: LifeCardSize
    var shape: LifeCardShape = .number
    var id: String { kind.rawValue }

    init(kind: LifeCardKind, visible: Bool, size: LifeCardSize, shape: LifeCardShape = .number) {
        self.kind = kind
        self.visible = visible
        self.size = size
        self.shape = shape
    }

    private enum CodingKeys: String, CodingKey { case kind, visible, size, shape }



    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(LifeCardKind.self, forKey: .kind)
        visible = try c.decode(Bool.self, forKey: .visible)
        size = try c.decode(LifeCardSize.self, forKey: .size)
        shape = (try? c.decodeIfPresent(LifeCardShape.self, forKey: .shape)) ?? .number
    }
}

struct LifeLayout: Codable, Equatable {
    var cards: [LifeCardSetting]

    init(cards: [LifeCardSetting]) { self.cards = cards }



    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let entries = try container.decode([LenientCard].self, forKey: .cards)
        cards = entries.compactMap(\.card)
    }

    private struct LenientCard: Decodable {
        let card: LifeCardSetting?
        init(from decoder: Decoder) throws { card = try? LifeCardSetting(from: decoder) }
    }

    static let key = "life.layout"

    static let standard = LifeLayout(cards: LifeCardKind.allCases.map(\.standard))



    func normalized() -> LifeLayout {
        var seen = Set<LifeCardKind>()
        var result = cards.filter { seen.insert($0.kind).inserted }
        for kind in LifeCardKind.allCases where !seen.contains(kind) {
            result.append(kind.standard)
        }
        return LifeLayout(cards: result)
    }





    mutating func show(_ kind: LifeCardKind, at index: Int) {
        guard cards.indices.contains(index) else { return }
        let old = cards[index].kind
        guard old != kind else { return }
        if let other = cards.firstIndex(where: { $0.kind == kind }) {
            cards[other].kind = old
            if cards[index].visible && !cards[other].visible { cards[other].visible = true }
        }
        cards[index].kind = kind
    }

    static func decode(_ data: Data) -> LifeLayout? {
        (try? JSONDecoder().decode(LifeLayout.self, from: data))?.normalized()
    }

    static func load() -> LifeLayout {
        guard let data = UserDefaults.standard.data(forKey: key), let layout = decode(data) else { return standard }
        return layout
    }

    func save() {
        if let data = try? JSONEncoder().encode(normalized()) { UserDefaults.standard.set(data, forKey: Self.key) }
    }


    var segments: [LifeLayoutSegment] {
        var result: [LifeLayoutSegment] = []
        for card in cards where card.visible && card.kind.showsOnLife {
            if let last = result.last, last.size == card.size {
                result[result.count - 1].cards.append(card)
            } else {
                result.append(LifeLayoutSegment(size: card.size, cards: [card]))
            }
        }
        return result
    }
}

struct LifeLayoutSegment: Equatable {
    let size: LifeCardSize
    var cards: [LifeCardSetting]
}
