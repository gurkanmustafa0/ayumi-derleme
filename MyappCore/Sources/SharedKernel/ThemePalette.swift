import Foundation



public struct ThemeColor: Hashable, Sendable, Codable {
    public let rgb: UInt32
    public init(rgb: UInt32) { self.rgb = rgb & 0xFFFFFF }


    public init?(hex text: String) {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, t.allSatisfy({ $0.isASCII && $0.isHexDigit }), let value = UInt32(t, radix: 16) else { return nil }
        rgb = value
    }

    public var hex: String { String(format: "#%06X", rgb) }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        guard let color = ThemeColor(hex: try c.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "colour")
        }
        self = color
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(hex)
    }

    public var red: Double { Double((rgb >> 16) & 0xFF) / 255 }
    public var green: Double { Double((rgb >> 8) & 0xFF) / 255 }
    public var blue: Double { Double(rgb & 0xFF) / 255 }


    public var luminance: Double {
        func part(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * part(red) + 0.7152 * part(green) + 0.0722 * part(blue)
    }

    public func contrast(with other: ThemeColor) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }


    public func mixed(with other: ThemeColor, _ share: Double) -> ThemeColor {
        func part(_ a: Double, _ b: Double) -> UInt32 { UInt32(((a + (b - a) * min(max(share, 0), 1)) * 255).rounded()) }
        return ThemeColor(rgb: part(red, other.red) << 16 | part(green, other.green) << 8 | part(blue, other.blue))
    }

    static let white = ThemeColor(rgb: 0xFFFFFF)
    static let ink = ThemeColor(rgb: 0x1B1B2C)
    static let black = ThemeColor(rgb: 0x000000)



    public var text: ThemeColor {
        let dark = contrast(with: .ink) >= 4.5 ? ThemeColor.ink : .black
        return contrast(with: .white) >= contrast(with: dark) ? .white : dark
    }



    public func readable(on ground: ThemeColor, ratio: Double = 4.5) -> ThemeColor {
        guard contrast(with: ground) < ratio else { return self }
        let target: ThemeColor = ground.contrast(with: .white) >= ground.contrast(with: .black) ? .white : .black
        for step in 1...20 {
            let c = mixed(with: target, Double(step) / 20)
            if c.contrast(with: ground) >= ratio { return c }
        }
        return target
    }
}


public struct ThemePalette: Codable, Hashable, Sendable {
    public enum Slot: String, CaseIterable, Sendable {
        case background, card, active, accent, tus, drums, sport, food, sleep
        public var title: String {
            switch self {
            case .background: return "Arka plan"
            case .card: return "Kartlar"
            case .active: return "Aktif kart"
            case .accent: return "Vurgu"
            case .tus: return "TUS"
            case .drums: return "Bateri"
            case .sport: return "Spor"
            case .food: return "Beslenme"
            case .sleep: return "Uyku"
            }
        }
    }

    public var background, card, active, accent, tus, drums, sport, food, sleep: ThemeColor

    public init(_ c: [UInt32], accent: UInt32? = nil) {
        precondition(c.count == 8)
        background = .init(rgb: c[0]); card = .init(rgb: c[1]); active = .init(rgb: c[2]); tus = .init(rgb: c[3])
        drums = .init(rgb: c[4]); sport = .init(rgb: c[5]); food = .init(rgb: c[6]); sleep = .init(rgb: c[7])
        self.accent = .init(rgb: accent ?? c[3])
    }

    public subscript(slot: Slot) -> ThemeColor {
        get {
            switch slot {
            case .background: return background
            case .card: return card
            case .active: return active
            case .accent: return accent
            case .tus: return tus
            case .drums: return drums
            case .sport: return sport
            case .food: return food
            case .sleep: return sleep
            }
        }
        set {
            switch slot {
            case .background: background = newValue
            case .card: card = newValue
            case .active: active = newValue
            case .accent: accent = newValue
            case .tus: tus = newValue
            case .drums: drums = newValue
            case .sport: sport = newValue
            case .food: food = newValue
            case .sleep: sleep = newValue
            }
        }
    }

    public var isDark: Bool { background.text == .white }

    public static let ayumi = ThemePalette([0xF4F3FA, 0xFFFFFF, 0x7954CE, 0x9670E7, 0x438EE9, 0xEF914E, 0x36A58C, 0x7584C7])
    public static let ocean = ThemePalette([0xEDF3F8, 0xFFFFFF, 0x245A91, 0x547ECB, 0x159C9C, 0xE5A04B, 0x36A58C, 0x7584C7])
    public static let forest = ThemePalette([0xE9F0EB, 0xFFFFFF, 0x346A55, 0x548C72, 0x5596B5, 0xC98D53, 0x7A9E43, 0x8094B8])
    public static let sand = ThemePalette([0xF2EDE5, 0xFFFFFF, 0xA37B58, 0xAA8265, 0x638D9D, 0xCF8757, 0x7C9A70, 0x8D86A8])
    public static let midnight = ThemePalette([0x151B2D, 0x232C40, 0x454D91, 0xA69BF4, 0x62B8E9, 0xEFAA69, 0x58C5A5, 0x9CA9ED])
    public static let presets: [(name: String, palette: ThemePalette)] = [
        ("Ayumi", ayumi), ("Ocean", ocean), ("Forest", forest), ("Sand", sand), ("Midnight", midnight)
    ]
}



public struct ThemeBook: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable { case system, light, dark }

    public struct Saved: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var name: String
        public var palette: ThemePalette

        public var changedAt: Double

        public var removed: Bool?
        public init(id: UUID, name: String, palette: ThemePalette, changedAt: Double, removed: Bool? = nil) {
            self.id = id; self.name = name; self.palette = palette; self.changedAt = changedAt; self.removed = removed
        }
    }

    public var mode: Mode = .system
    public var light: ThemePalette = .ayumi
    public var dark: ThemePalette = .midnight

    public var changedAt: Double = 0
    public private(set) var saved: [Saved] = []

    public static let nameLimit = 40
    public static let savedLimit = 40

    public init() {}

    public enum Problem: Error, Equatable, Sendable { case name, tooMany }

    public var shownSaved: [Saved] { saved.filter { $0.removed != true } }



    public mutating func save(_ palette: ThemePalette, as name: String, id: UUID, at now: Double) throws {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= Self.nameLimit,
              !clean.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { throw Problem.name }
        let tr = Locale(identifier: "tr_TR")
        if let i = saved.firstIndex(where: { $0.removed != true && $0.name.lowercased(with: tr) == clean.lowercased(with: tr) }) {
            saved[i].palette = palette; saved[i].name = clean; saved[i].changedAt = now
            return
        }
        guard shownSaved.count < Self.savedLimit else { throw Problem.tooMany }
        saved.append(Saved(id: id, name: clean, palette: palette, changedAt: now))
    }

    public mutating func remove(_ id: UUID, at now: Double) {
        guard let i = saved.firstIndex(where: { $0.id == id }) else { return }
        saved[i].removed = true; saved[i].changedAt = now
    }



    public static func merged(base: ThemeBook?, _ a: ThemeBook?, _ b: ThemeBook?) -> ThemeBook? {
        guard let a else { return b }
        guard let b else { return a }
        if a == b { return a }

        let first: ThemeBook
        if (a.changedAt, a.sortKey) >= (b.changedAt, b.sortKey) { first = a } else { first = b }
        var out = first
        var byID: [UUID: Saved] = [:]
        for s in a.saved + b.saved {
            if let have = byID[s.id], (have.changedAt, have.removed == true ? 1 : 0, have.name) >= (s.changedAt, s.removed == true ? 1 : 0, s.name) { continue }
            byID[s.id] = s
        }
        out.saved = byID.values.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
        return out
    }

    private var sortKey: String {
        mode.rawValue + ThemePalette.Slot.allCases.map { light[$0].hex + dark[$0].hex }.joined()
    }

    public func validate() -> Bool {
        saved.count <= Self.savedLimit * 5 && saved.allSatisfy { !$0.name.isEmpty && $0.name.count <= Self.nameLimit && $0.changedAt.isFinite }
            && changedAt.isFinite && Set(saved.map(\.id)).count == saved.count
    }
}
