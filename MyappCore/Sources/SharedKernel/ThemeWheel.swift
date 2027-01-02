import Foundation



public extension ThemeColor {


    init(hue: Double, saturation: Double, brightness: Double) {
        let s = min(max(saturation, 0), 1), v = min(max(brightness, 0), 1)
        let h = (hue - hue.rounded(.down)) * 6
        let sector = Int(h) % 6, f = h - h.rounded(.down)
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        let r, g, b: Double
        switch sector {
        case 0: (r, g, b) = (v, t, p)
        case 1: (r, g, b) = (q, v, p)
        case 2: (r, g, b) = (p, v, t)
        case 3: (r, g, b) = (p, q, v)
        case 4: (r, g, b) = (t, p, v)
        default: (r, g, b) = (v, p, q)
        }
        func part(_ x: Double) -> UInt32 { UInt32((x * 255).rounded()) }
        self.init(rgb: part(r) << 16 | part(g) << 8 | part(b))
    }



    var hsb: (hue: Double, saturation: Double, brightness: Double) {
        let top = max(red, green, blue), spread = top - min(red, green, blue)
        guard spread > 0 else { return (0, 0, top) }
        var h: Double
        if top == red { h = (green - blue) / spread } else if top == green { h = 2 + (blue - red) / spread } else { h = 4 + (red - green) / spread }
        h /= 6
        if h < 0 { h += 1 }
        return (h, spread / top, top)
    }
}




public struct ThemeHexDraft: Equatable, Sendable {
    public var text: String

    public private(set) var shown: String

    public init(_ color: ThemeColor) { text = color.hex; shown = color.hex }



    public mutating func follow(_ color: ThemeColor) { text = color.hex; shown = color.hex }


    public var bad: Bool { text != shown && !text.isEmpty && ThemeColor(hex: text) == nil }



    public mutating func commit() -> ThemeColor? {
        guard text != shown else { return nil }
        guard let good = ThemeColor(hex: text), good.hex != shown else { text = shown; return nil }
        follow(good)
        return good
    }
}




public struct ThemeWheelState: Equatable, Sendable {
    public private(set) var hue = 0.0
    public private(set) var saturation = 0.0
    public private(set) var brightness = 1.0

    public init() {}

    public var color: ThemeColor { ThemeColor(hue: hue, saturation: saturation, brightness: brightness) }




    public var veil: Double { 1 - brightness }


    public var mark: (x: Double, y: Double) {
        let turn = Self.turn(forHue: hue)
        return (cos(turn * 2 * .pi) * saturation, sin(turn * 2 * .pi) * saturation)
    }






    public static func hue(atTurn turn: Double) -> Double {
        let t = (turn - turn.rounded(.down)) * 6
        let sector = min(t.rounded(.down), 5), f = t - sector
        return (sector + f * f * (3 - 2 * f)) / 6
    }


    public static func turn(forHue hue: Double) -> Double {
        let h = (hue - hue.rounded(.down)) * 6
        let sector = min(h.rounded(.down), 5), y = h - sector
        return (sector + 0.5 - sin(asin(1 - 2 * y) / 3)) / 6
    }



    public static func rim(steps: Int = 360) -> [ThemeColor] {
        (0...max(steps, 6)).map { ThemeColor(hue: hue(atTurn: Double($0) / Double(max(steps, 6))), saturation: 1, brightness: 1) }
    }



    public mutating func touch(dx: Double, dy: Double, radius: Double) {
        guard radius > 0 else { return }
        let far = (dx * dx + dy * dy).squareRoot()
        saturation = min(far / radius, 1)
        guard far > 0 else { return }
        let turn = atan2(dy, dx) / (2 * .pi)
        hue = Self.hue(atTurn: turn < 0 ? turn + 1 : turn)
    }


    public mutating func shade(_ share: Double) { brightness = min(max(share, 0), 1) }


    public mutating func adopt(_ new: ThemeColor) {
        guard new != color else { return }
        let v = new.hsb
        brightness = v.brightness
        guard v.brightness > 0 else { return }
        saturation = v.saturation
        if v.saturation > 0 { hue = v.hue }
    }



    public func drawn(dx: Double, dy: Double, radius: Double) -> ThemeColor {
        var at = self
        at.touch(dx: dx, dy: dy, radius: radius)
        return ThemeColor(hue: at.hue, saturation: 1, brightness: 1)
            .mixed(with: .white, 1 - at.saturation)
            .mixed(with: .black, veil)
    }
}






public struct ThemeColorPick: Equatable, Sendable {
    public private(set) var wheel = ThemeWheelState()
    public var draft: ThemeHexDraft

    public init(_ color: ThemeColor) {
        draft = ThemeHexDraft(color)
        wheel.adopt(color)
    }



    public mutating func show(_ color: ThemeColor) {
        wheel.adopt(color)
        if draft.shown != color.hex { draft.follow(color) }
    }


    public mutating func take(_ color: ThemeColor) {
        wheel.adopt(color)
        draft.follow(color)
    }


    public mutating func touch(dx: Double, dy: Double, radius: Double, current: ThemeColor) -> ThemeColor? {
        guard radius > 0 else { return nil }
        wheel.touch(dx: dx, dy: dy, radius: radius)
        return chosen(current)
    }


    public mutating func shade(_ share: Double, current: ThemeColor) -> ThemeColor? {
        wheel.shade(share)
        return chosen(current)
    }

    private mutating func chosen(_ current: ThemeColor) -> ThemeColor? {
        let now = wheel.color
        draft.follow(now)
        return now == current ? nil : now
    }



    public mutating func commit() -> ThemeColor? {
        guard let good = draft.commit() else { return nil }
        wheel.adopt(good)
        return good
    }
}





public struct ThemeStudioLayout: Equatable, Sendable {

    public let sideBySide: Bool

    public let wheel: Double

    public let panelWidth: Double



    public let hexBelow: Bool


    public let scrolls: Bool



    static let stackedRest = 464.0, besideRest = 210.0, narrowPanelExtra = 54.0, smallestWheel = 176.0

    public init(width: Double, height: Double, open: Bool) {
        if width >= 500 {
            sideBySide = true
            wheel = width >= 700 ? 252 : 200
            panelWidth = wheel + 24
            hexBelow = wheel < 252
            scrolls = open && height < wheel + Self.besideRest + (hexBelow ? Self.narrowPanelExtra : 0)
        } else {
            sideBySide = false
            let room = height - Self.stackedRest
            wheel = min(252, max(Self.smallestWheel, room))
            panelWidth = 0
            hexBelow = false
            scrolls = open && room < Self.smallestWheel
        }
    }
}
