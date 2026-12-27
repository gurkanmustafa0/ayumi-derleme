import Foundation





public struct ScreenKeyboard: Equatable, Sendable {
    public enum Layer: Equatable, Sendable { case letters, symbols }

    public static let letterRows: [[String]] = [
        ["q", "w", "e", "r", "t", "y", "u", "ı", "o", "p", "ğ", "ü"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l", "ş", "i"],
        ["z", "x", "c", "v", "b", "n", "m", "ö", "ç"],
    ]
    public static let symbolRows: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["-", "/", ":", ";", "(", ")", "₺", "&", "@", "\""],
        [".", ",", "?", "!", "'", "%", "+", "=", "*", "#"],
    ]
    public static let defaultLimit = 8000

    public private(set) var text: String
    public private(set) var layer: Layer = .letters
    public private(set) var shifted: Bool
    public let limit: Int
    public let allowsNewline: Bool

    public init(text: String = "", limit: Int = ScreenKeyboard.defaultLimit, allowsNewline: Bool = true) {
        self.text = String(text.prefix(limit))
        self.limit = limit
        self.allowsNewline = allowsNewline
        self.shifted = Self.startsSentence(self.text)
    }


    static func startsSentence(_ text: String) -> Bool {
        guard let last = text.last else { return true }
        if last == "\n" { return true }
        guard last == " " else { return false }
        let before = text.dropLast().last
        return before == "." || before == "?" || before == "!"
    }


    public func shown(_ key: String) -> String {
        layer == .letters && shifted ? key.uppercased(with: Locale(identifier: "tr")) : key
    }

    public mutating func type(_ key: String) {
        append(shown(key))
    }

    public mutating func space() {

        append(" ")
    }

    public mutating func newline() {
        guard allowsNewline else { return }
        append("\n")
    }

    public mutating func backspace() {
        guard !text.isEmpty else { return }
        text.removeLast()
        shifted = Self.startsSentence(text)
    }

    public mutating func clear() {
        text = ""
        shifted = true
    }

    public mutating func toggleShift() { shifted.toggle() }

    public mutating func toggleLayer() { layer = layer == .letters ? .symbols : .letters }

    private mutating func append(_ s: String) {
        guard text.count + s.count <= limit else { return }
        text += s
        shifted = Self.startsSentence(text)

    }
}
