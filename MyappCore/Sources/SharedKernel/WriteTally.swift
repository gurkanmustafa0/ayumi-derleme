





public struct WriteTally: Equatable, Sendable {
    public var changed = 0
    public var unchanged = 0
    public var unavailable = 0


    public var uncertain = 0
    public init() {}


    public func since(_ earlier: WriteTally) -> WriteTally {
        var t = WriteTally()
        t.changed = changed - earlier.changed
        t.unchanged = unchanged - earlier.unchanged
        t.unavailable = unavailable - earlier.unavailable
        t.uncertain = uncertain - earlier.uncertain
        return t
    }

    public static let unchangedText = "Kayıt değişmedi: ya zaten bu durumdaydı ya da işlem bu kayda uygulanamadı. İlgili ekrandan kontrol et."
    public static let unavailableText = "Kayıt şu an açık değil; işlem yapılmadı."

    public static let notWrittenText = "Kaydedilemedi; kayıt yeniden okundu, değişiklik yazılmamış. Tekrar dene."


    public static let changedText = "Kaydederken hata oldu; kayıt yeniden okundu ve değişmiş. Değişiklik yazılmış olabilir: ilgili ekrandan kontrol et, yeniden denemeden önce bak."


    public static let blockedText = "Kaydın sonucu doğrulanamadı ve kayıt şu an okunamıyor. Okunana kadar bu kayda yeni yazım yapılmaz."

    public static let studyUncertainText = "TUS kaydının sonucu doğrulanamadı; yazılmış olabilir. TUS › Kayıtlar'dan kontrol et, yeniden denemeden önce bak."




    public static let unknownEndText = "Kaydın sonucu doğrulanamadı; yazılmış olabilir. İlgili ekrandan kontrol et, yeniden denemeden önce bak."
    public static let uncertainTexts: Set<String> = [changedText, blockedText, studyUncertainText, unknownEndText]
    public static let dayTurnedText = "Gün değişti; işlem yapılmadı."


    public enum FailedSave: Equatable, Sendable {
        case notWritten, changed, unreadable
        public init(readable: Bool, sameAsBefore: Bool) {
            self = !readable ? .unreadable : sameAsBefore ? .notWritten : .changed
        }
        public var text: String {
            switch self {
            case .notWritten: WriteTally.notWrittenText
            case .changed: WriteTally.changedText
            case .unreadable: WriteTally.blockedText
            }
        }

        public var isUncertain: Bool { self != .notWritten }
    }

    public static let unverifiedText = "İşlemin yazıldığı doğrulanamadı. İlgili ekrandan kontrol et; yeniden denemeden önce bak."




    public func lineResult(message: String?) -> String? {

        if uncertain > 0 { return message.flatMap { Self.uncertainTexts.contains($0) ? $0 : nil } ?? Self.unknownEndText }
        if let message { return message }
        if changed > 0 { return nil }
        if unavailable > 0 { return Self.unavailableText }
        return unchanged > 0 ? Self.unchangedText : Self.unverifiedText
    }
}
