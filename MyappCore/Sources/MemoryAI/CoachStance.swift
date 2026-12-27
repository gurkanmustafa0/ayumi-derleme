import Foundation




public enum CoachStance: Equatable, Sendable {

    case crisis

    case unwell

    case firmNo

    case overplanned

    case stalled
    case ordinary

    static let crisisWords = ["intihar", "kendime zarar", "kendimi oldur", "olmek istiyorum", "yasamak istemiyorum",
                              "canima kiy", "kendimi kes", "hayatima son", "olsem de kurtul", "yok olmak istiyorum"]
    static let unwellWords = ["hastayim", "hasta oldum", "atesim var", "kusuyorum", "kustum", "migren", "nefes alamiyorum", "gogsum agriyor",
                              "bayildim", "tukendim", "panik atak", "cok kotuyum", "dayanamiyorum", "agliyorum", "depres"]
    static let noWords = ["kesinlikle gitmeyecegim", "kesin gitmiyorum", "kararim kesin", "gitmiyorum nokta", "istemiyorum israr etme",
                          "israr etme", "kesinlikle yapmayacagim", "ustume gelme"]
    static let robotWords = ["robot gibi", "saat saat bun", "dakika dakika", "plan bunalt", "saatler bunalt", "bunaltiyor"]
    static let stalledWords = ["hicbir sey yapmadim", "hic calismadim", "telefona daldim", "telefondayim", "yapasim yok", "yatiyorum",
                               "uc gundur", "3 gundur", "tv izl", "televizyon izl", "canim istemiyor", "erteliyorum", "motivasyon"]

    public static func read(_ text: String) -> CoachStance {
        let t = " " + folded(text) + " "
        func has(_ words: [String]) -> Bool { words.contains { t.contains($0) } }
        if has(crisisWords) { return .crisis }
        if has(unwellWords) { return .unwell }
        if has(noWords) { return .firmNo }
        if has(robotWords) { return .overplanned }
        if has(stalledWords) { return .stalled }
        return .ordinary
    }

    static func folded(_ text: String) -> String {
        let lower = text.lowercased(with: Locale(identifier: "tr_TR"))
        let plain = lower.decomposedStringWithCanonicalMapping.unicodeScalars
            .filter { $0.properties.generalCategory != .nonspacingMark }.map { $0 == "ı" ? "i" : Character($0) }
        return String(plain).split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }


    public var instruction: String? {
        switch self {
        case .crisis:
            return "Yaklaşım: planı, hedefi ve motivasyonu bırak. Sakin ve sıcak ol. Şu an güvende olup olmadığını ve kendine zarar vermeyi düşünüp düşünmediğini doğrudan sor; yanında güvendiği birinin olmasını ve acil yardım (112) ya da en yakın acil servise ulaşmasını öner. day, commands ve suggestions boş kalsın."
        case .unwell:
            return "Yaklaşım: sertlik ve sitem yok. Bunu tembellik sayma. Yükü azalt, dinlenmeyi ve gerekirse sağlık kuruluşunu öner; tanı koyma. Plan isterse energy \"hasta\"."
        case .firmNo:
            return "Yaklaşım: kararına saygı duy, bir daha ikna etmeye çalışma. İlgili alanı \"hayir\" yaz, kalan günü ona göre kur."
        case .overplanned:
            return "Yaklaşım: saatli plan dayatma. form \"esnek\" (yalnız sıra) ya da \"hedef\" (yalnız günün hedefi) kullan; reply'da saat yazma. Hedefi hemen bırakma, tek somut ilk adım ver."
        case .stalled:
            return "Yaklaşım: sert, samimi ve kısa konuş; yerinde hafif argo olabilir. Davranışa karşı çık, kişiliğini aşağılama. Nedeni telefon/TV ya da yatmaksa ortamı değiştir (site çalışma odası, telefon odak modunda) ve transfer'e geçiş dakikasını yaz. 15 dakika içinde başlayacak tek somut adımla bitir. Bunu her mesajda yapma."
        case .ordinary: return nil
        }
    }


    public var allowsPlan: Bool { self != .crisis }
}



public struct CoachOutbox: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable { case waiting, sending, failed }
    public struct Item: Codable, Equatable, Sendable, Identifiable {
        public let id: UUID
        public let text: String

        public let chat: UUID?
        public var phase: Phase
        public var reason: String?


        public var mayHaveArrived: Bool?
    }

    public private(set) var items: [Item] = []

    public private(set) var handled: [UUID] = []
    public static let limit = 20

    public init() {}


    @discardableResult
    public mutating func add(_ text: String, id: UUID, chat: UUID?) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, items.count < Self.limit, !handled.contains(id), !items.contains(where: { $0.id == id }) else { return false }
        items.append(Item(id: id, text: clean, chat: chat, phase: .waiting))
        return true
    }



    public mutating func takeNext(chat: UUID?) -> Item? {
        guard !items.contains(where: { $0.phase == .sending }),
              let i = items.firstIndex(where: { $0.chat == chat }), items[i].phase == .waiting else { return nil }
        items[i].phase = .sending
        return items[i]
    }


    @discardableResult
    public mutating func cancel(_ id: UUID) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].phase != .sending else { return false }
        remember(id); items.remove(at: i)
        return true
    }

    public mutating func finish(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        remember(id); items.remove(at: i)
    }



    public mutating func fail(_ id: UUID, reason: String, mayHaveArrived: Bool) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].phase = .failed; items[i].reason = reason
        items[i].mayHaveArrived = mayHaveArrived ? true : nil
    }



    @discardableResult
    public mutating func retry(_ id: UUID, knowing: Bool = false) -> Bool {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].phase == .failed,
              knowing || items[i].mayHaveArrived != true else { return false }
        items[i].phase = .waiting; items[i].reason = nil; items[i].mayHaveArrived = nil
        return true
    }



    public mutating func restored() {
        for i in items.indices where items[i].phase == .sending {
            items[i].phase = .failed
            items[i].reason = "Gönderilirken uygulama kapandı; gitmiş olabilir."
            items[i].mayHaveArrived = true
        }
    }

    private mutating func remember(_ id: UUID) { handled = Array((handled + [id]).suffix(200)) }
}
