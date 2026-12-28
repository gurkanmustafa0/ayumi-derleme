import SwiftUI
import UIKit
import Observation
#if canImport(SharedKernel)
import SharedKernel
#endif





@Observable
final class ThemeStore: @unchecked Sendable {
    static let shared = ThemeStore()
    static let cacheKey = "ayumi.theme.book"

    private static let oldModeKey = "myapp.appearance.mode"

    private(set) var book: ThemeBook

    private init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.cacheKey), let saved = try? JSONDecoder().decode(ThemeBook.self, from: data), saved.validate() {
            book = saved
        } else {
            var fresh = ThemeBook()
            switch defaults.string(forKey: Self.oldModeKey) {
            case "light": fresh.mode = .light
            case "dark": fresh.mode = .dark
            default: break
            }
            book = fresh
        }
    }


    func show(_ next: ThemeBook) {
        guard next != book, next.validate() else { return }
        book = next
        if let data = try? JSONEncoder().encode(next) { UserDefaults.standard.set(data, forKey: Self.cacheKey) }
    }
}



enum Theme {

    struct Shades {
        let palette: ThemePalette
        let text, muted, accent, onAccent, separator, current, currentAccent, onActive: ThemeColor
        let completed, completedSurface, warning, rail: ThemeColor

        init(_ p: ThemePalette) {
            palette = p
            let ink: ThemeColor = p.isDark ? ThemeColor(rgb: 0xF4F4FA) : ThemeColor(rgb: 0x24243B)
            text = ink.readable(on: p.card, ratio: 7).readable(on: p.background, ratio: 7)
            muted = text.mixed(with: p.background, 0.34).readable(on: p.background).readable(on: p.card)
            accent = p.accent.readable(on: p.card).readable(on: p.background)
            onAccent = accent.text
            separator = text.mixed(with: p.card, 0.86)
            current = p.active.mixed(with: p.card, 0.86)
            currentAccent = p.active.readable(on: current)
            onActive = p.active.text
            completed = p.food.readable(on: p.card).readable(on: p.background)
            completedSurface = p.food.mixed(with: p.card, 0.88)
            warning = ThemeColor(rgb: p.isDark ? 0xF0B46A : 0xA04B10).readable(on: p.card).readable(on: p.background)
            rail = p.tus.mixed(with: p.card, 0.45)
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [ThemePalette: Shades] = [:]

    static func shades(_ palette: ThemePalette) -> Shades {
        lock.lock()
        defer { lock.unlock() }
        if let have = cache[palette] { return have }
        if cache.count > 64 { cache.removeAll() }
        let made = Shades(palette)
        cache[palette] = made
        return made
    }

    private static func color(_ pick: (Shades) -> ThemeColor) -> Color {
        let book = ThemeStore.shared.book
        let light = pick(shades(book.light)).rgb, dark = pick(shades(book.dark)).rgb
        return Color(UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) })
    }

    static var scheme: ColorScheme? {
        switch ThemeStore.shared.book.mode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    static var background: Color { color(\.palette.background) }
    static var text: Color { color(\.text) }
    static var accent: Color { color(\.accent) }
    static var muted: Color { color(\.muted) }
    static var card: Color { color(\.palette.card) }
    static var surface: Color { card }
    static var separator: Color { color(\.separator) }
    static var current: Color { color(\.current) }
    static var currentAccent: Color { color(\.currentAccent) }
    static var completed: Color { color(\.completed) }
    static var completedSurface: Color { color(\.completedSurface) }
    static var warning: Color { color(\.warning) }

    static var middling: Color { color { ThemeColor(rgb: $0.palette.isDark ? 0xE8C35A : 0xE2B030) } }
    static var bad: Color { color { ThemeColor(rgb: $0.palette.isDark ? 0xE07A7A : 0xCF5B5B) } }

    static var onCompleted: Color { color { $0.completed.text } }
    static var onMiddling: Color { color { ThemeColor(rgb: $0.palette.isDark ? 0xE8C35A : 0xE2B030).text } }
    static var onBad: Color { color { ThemeColor(rgb: $0.palette.isDark ? 0xE07A7A : 0xCF5B5B).text } }
    static var onAccent: Color { color(\.onAccent) }
    static var rail: Color { color(\.rail) }
    static var sun: Color { accent }

    static var active: Color { color(\.palette.active) }
    static var onActive: Color { color(\.onActive) }


    static func area(_ slot: ThemePalette.Slot) -> Color { color { $0.palette[slot] } }

    static func areaText(_ slot: ThemePalette.Slot) -> Color { color { $0.palette[slot].readable(on: $0.palette.card) } }

    static let cardRadius: CGFloat = 20
    static let tileRadius: CGFloat = 16

    static let spring = Animation.spring(response: 0.32, dampingFraction: 0.86)
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255,
                  green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255,
                  alpha: 1)
    }
}

extension View {
    func themeCard(padding: CGFloat = 14) -> some View {
        self.padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(Theme.separator, lineWidth: 0.5))
    }


    func themedList() -> some View {
        scrollContentBackground(.hidden).background(Theme.background).foregroundStyle(Theme.text)
    }
}


struct ThemePrimaryButtonStyle: ButtonStyle {

    var fill: Color? = nil
    var ink: Color? = nil
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(enabled ? ink ?? Theme.onAccent : Theme.muted)
            .padding(.horizontal, 18)
            .frame(minHeight: 50)
            .background(enabled ? fill ?? Theme.accent : Theme.separator,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .scaleEffect(configuration.isPressed && enabled && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed && enabled ? 0.9 : 1)
            .animation(Theme.spring, value: configuration.isPressed)
    }
}


struct MenuRow: View {
    let title: String
    var subtitle: String? = nil
    let symbol: String
    var slot: ThemePalette.Slot = .accent

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.body.weight(.semibold))
                .foregroundStyle(Theme.areaText(slot))
                .frame(width: 38, height: 38)
                .background(Theme.area(slot).opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(Theme.text)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline).foregroundStyle(Theme.muted)
                }
            }
            Spacer(minLength: 4)
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
