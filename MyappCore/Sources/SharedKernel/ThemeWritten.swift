import Foundation

public extension ThemeBook {




    func written(mode: String?, light: String?, dark: String?, at now: Double) -> ThemeBook? {
        let tr = Locale(identifier: "tr_TR")
        func palette(_ name: String) -> ThemePalette? {
            let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: tr)
            if let own = shownSaved.first(where: { $0.name.lowercased(with: tr) == key }) { return own.palette }
            return ThemePalette.presets.first { $0.name.lowercased(with: tr) == key || $0.name.lowercased() == name.lowercased() }?.palette
        }
        var book = self
        if let mode {
            guard let m = ["sistem": Mode.system, "acik": .light, "koyu": .dark][mode] else { return nil }
            book.mode = m
        }
        if let light { guard let p = palette(light) else { return nil }; book.light = p }
        if let dark { guard let p = palette(dark) else { return nil }; book.dark = p }
        if book != self { book.changedAt = now }
        return book
    }

    var themeNames: [String] { ThemePalette.presets.map(\.name) + shownSaved.map(\.name) }
}
