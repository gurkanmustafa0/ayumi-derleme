import Foundation
import SharedKernel





public struct CoachActionCard: Codable, Equatable, Sendable, Identifiable {
    public enum State: String, Codable, Sendable {
        case pending, ran, dismissed

        var rank: Int { switch self { case .pending: 0; case .dismissed: 1; case .ran: 2 } }
    }

    public struct Item: Codable, Equatable, Sendable {
        public var command: CoachCommand

        public var tier: CoachCommand.Tier
        public var selected: Bool

        public var done: Bool?

        public var reversedOnPeer: Bool?
        public var reason: String?






        public var uncertain: Bool?
        public var isUncertain: Bool { done != true && (uncertain == true || CoachActionCard.isUncertainReason(reason)) }




        public var expected: String?



        public var doubt: String?

        public init(command: CoachCommand, tier: CoachCommand.Tier, selected: Bool, done: Bool? = nil, reason: String? = nil,
                    expected: String? = nil, doubt: String? = nil) {
            self.command = command
            self.tier = tier
            self.selected = selected
            self.done = done
            self.reason = reason
            self.expected = expected
            self.doubt = doubt
        }
    }

    public var id: UUID
    public var items: [Item]

    public var day: String

    public var dropped: [String]
    public var state: State

    public var autoRan: Bool

    public var journalID: UUID?
    public var undone: Bool

    public var undoNote: String?

    public init(id: UUID = UUID(), items: [Item], day: String, dropped: [String] = [], state: State = .pending,
                autoRan: Bool = false, journalID: UUID? = nil, undone: Bool = false, undoNote: String? = nil) {
        self.id = id
        self.items = items
        self.day = day
        self.dropped = dropped
        self.state = state
        self.autoRan = autoRan
        self.journalID = journalID
        self.undone = undone
        self.undoNote = undoNote
    }

    public static let notSelectedReason = "Seçmedin; yapılmadı."
    public static let dayChangedReason = "Gün değişti; yapılmadı. İstersen yeniden söyle."

    public static let interruptedReason = "Uygulama bu kart yapılırken kapandı; yapılmış olabilir. Kontrol et, gerekirse elle düzelt."

    public static func isUncertainReason(_ reason: String?) -> Bool {
        guard let reason else { return false }
        return reason == interruptedReason || WriteTally.uncertainTexts.contains(reason)
    }
    private var hasUncertainResult: Bool { items.contains { $0.isUncertain } }
    public var needsUndoReview: Bool { state == .ran && !undone && undoNote != nil }

    public func resultLabel(for item: Item) -> String? {
        guard state == .ran, item.done == true else { return nil }
        if undone || item.reversedOnPeer == true { return "Geri alındı" }
        return needsUndoReview ? "Geri alma sonucunu kontrol et" : "Tamamlandı"
    }

    public var displayedUndoNote: String? {
        if hasPendingResult { return nil }
        if undone && hasUncertainResult {
            return "Geri alma tamamlandı. Kesintiye uğrayan satırları ayrıca kontrol et."
        }
        return undoNote
    }

    public static let textLimit = 300





    public static func cards(for kept: [CoachCommand], dropped: [String], doubts: [Int: String] = [:], day: LocalDay) -> [CoachActionCard] {
        let d = day.description
        let normal = kept.enumerated().filter { $0.element.tier == .a || $0.element.tier == .b }
        let strong = kept.enumerated().filter { $0.element.tier == .bPlus }
        var out: [CoachActionCard] = []
        if !normal.isEmpty {
            out.append(CoachActionCard(items: normal.map { i, c in
                Item(command: c, tier: c.tier, selected: startsTicked(c) && doubts[i] == nil, doubt: doubts[i])
            }, day: d))
        }
        for (i, c) in strong {
            out.append(CoachActionCard(items: [Item(command: c, tier: .bPlus, selected: false, doubt: doubts[i])], day: d))
        }
        if !dropped.isEmpty {
            if out.isEmpty { out.append(CoachActionCard(items: [], day: d, dropped: dropped, state: .ran)) }
            else { out[0].dropped = dropped }
        }
        return out
    }



    private static func needsLocalTick(_ c: CoachCommand) -> Bool {
        c.kind == .setDefaultModel || c.kind == .rememberNote || c.kind == .attributePastReview || CoachCommand.schoolStudyKinds.contains(c.kind)
    }

    static func startsTicked(_ c: CoachCommand) -> Bool {
        c.tier == .a && !needsLocalTick(c)
    }



    public static func legacy(commands: [CoachCommand], results: [String?]?, dismissed: Bool, day: String?) -> CoachActionCard? {
        guard !commands.isEmpty, let day else { return nil }
        let items = commands.enumerated().map { i, c -> Item in
            let r: String?? = results.map { $0.indices.contains(i) ? $0[i] : "Sonuç bilinmiyor." }
            switch r {
            case .none: return Item(command: c, tier: c.tier, selected: dismissed || !needsLocalTick(c))
            case .some(.none): return Item(command: c, tier: c.tier, selected: true, done: true)
            case .some(.some(let why)): return Item(command: c, tier: c.tier, selected: true, done: false, reason: why)
            }
        }

        let id = UUID(uuidString: Self.stableID(day + commands.map { $0.line() }.joined(separator: "|"))) ?? UUID()
        return CoachActionCard(id: id, items: items, day: day, state: results != nil ? .ran : (dismissed ? .dismissed : .pending))
    }



    public static func suggestionID(answer: UUID, index: Int, value: CoachSuggestion) -> UUID {
        let title = value.title.precomposedStringWithCanonicalMapping
        let seed = "suggestion|\(answer.uuidString)|\(index)|\(value.kind.rawValue)|\(value.minutes)|\(title)"
        return UUID(uuidString: stableID(seed)) ?? answer
    }

    static func stableID(_ text: String) -> String {
        var a: UInt64 = 0xcbf29ce484222325, b: UInt64 = 0x84222325cbf29ce4
        for byte in text.utf8 { a ^= UInt64(byte); a = a &* 0x100000001b3; b ^= UInt64(byte); b = b &* 0x100000001b3 &+ 7 }
        let hex = String(format: "%016llx%016llx", a, b)
        let s = Array(hex)
        return String(s[0..<8]) + "-" + String(s[8..<12]) + "-" + String(s[12..<16]) + "-" + String(s[16..<20]) + "-" + String(s[20..<32])
    }

    public var isPending: Bool { state == .pending && !items.isEmpty && !hasPendingResult }


    private var hasPendingResult: Bool {
        state == .pending && (autoRan || journalID != nil || undone || undoNote != nil ||
            items.contains { $0.done != nil || $0.reason != nil || $0.reversedOnPeer == true })
    }
    public var selectedCount: Int { items.filter(\.selected).count }



    public var isStrong: Bool { items.contains { $0.tier == .bPlus || $0.command.tier == .bPlus } }





    public var runsWithoutTap: Bool {
        isPending && !isStrong && items.allSatisfy { item in
            let spec = item.command.spec
            return item.doubt == nil && !Self.needsLocalTick(item.command)
                && item.command.tier != .c && item.command.manualOnlyReason == nil
                && (!spec.modules.isEmpty || !spec.defaults.isEmpty)
        }
    }



    public var title: String {
        switch state {
        case .pending:
            if hasPendingResult { return "İşlem sonucu belirsiz" }
            return isStrong ? "Ayrıca onay gerekiyor" : "Yapacaklarım"
        case .dismissed: return "Vazgeçildi"
        case .ran:
            if hasUncertainResult { return "İşlem sonucu belirsiz" }
            if undone { return "Geri alındı" }
            if needsUndoReview { return "Geri alma kontrolü gerekiyor" }
            let done = items.filter { $0.done == true && $0.reversedOnPeer != true }.count
            if done == 0 {
                let expired = !items.isEmpty && items.allSatisfy { $0.reason == Self.dayChangedReason }
                return expired ? "Süresi doldu" : "Hiçbir işlem yapılmadı"
            }


            let ran = items.filter { $0.done == true && $0.reversedOnPeer != true }
            let removals = ran.filter { $0.command.kind.rawValue.hasPrefix("remove") }.count
            let own = removals == 0 ? "Kendi sözünle kaydettim" : removals == ran.count ? "Kendi sözünle sildim" : "Kendi sözünle yaptım"
            let head = autoRan ? own : "Yaptıklarım"
            return done == items.count ? head : head + " (\(done)/\(items.count))"
        }
    }


    public mutating func toggle(_ index: Int) {
        guard isPending, items.indices.contains(index) else { return }
        items[index].selected.toggle()
    }


    public var toRun: [(index: Int, command: CoachCommand)] {
        guard isPending else { return [] }
        return items.enumerated().filter { $0.element.selected }.map { ($0.offset, $0.element.command) }
    }



    public mutating func finish(_ results: [Int: String?], journalID: UUID?, autoRan: Bool = false) {
        guard state == .pending else { return }
        for i in items.indices {
            if let r = results[i] {

                items[i].done = CoachLineResult.isDone(r)
                items[i].reason = r
                if items[i].done != true, Self.isUncertainReason(r) { items[i].uncertain = true }
            } else {
                items[i].done = false
                items[i].reason = items[i].selected ? "Yapılmadı." : Self.notSelectedReason
            }
        }
        state = .ran
        self.journalID = journalID
        self.autoRan = autoRan
    }




    public mutating func interrupt(journalID: UUID?) {
        guard state == .pending else { return }
        for i in items.indices {
            items[i].done = false
            items[i].reason = items[i].selected ? Self.interruptedReason : Self.notSelectedReason
            if items[i].selected { items[i].uncertain = true }
        }
        state = .ran
        self.journalID = journalID
    }


    public mutating func expire() {
        guard state == .pending, !hasPendingResult else { return }
        for i in items.indices { items[i].done = false; items[i].reason = Self.dayChangedReason }
        state = .ran
    }

    public mutating func dismiss() {
        guard state == .pending, !hasPendingResult else { return }
        state = .dismissed
    }


    public var appNote: String? {
        if hasPendingResult { return "[Uygulama: Kartın işlem sonucu belirsiz. Kontrol etmeden tekrarlama.]" }


        if needsUndoReview {
            if items.contains(where: { $0.reversedOnPeer == true }) {
                return "[Uygulama: Bazı işlemler geri alındı. Kalan kayıtları kontrol etmeden işlemleri tekrarlama.]"
            }
            return "[Uygulama: Geri alma tam doğrulanamadı. Kayıtları kontrol etmeden işlemleri tekrarlama.]"
        }
        let commands = items.map(\.command)
        let results: [String?]? = state == .ran ? items.map { $0.reversedOnPeer == true ? "Geri alındı." : ($0.done == true ? nil : ($0.reason ?? "Yapılmadı.")) } : nil
        var note = CoachCommand.appNote(commands: commands, results: results, dismissed: state == .dismissed, dropped: dropped)
        if undone, let n = note {
            let result = hasUncertainResult ? "Geri alma sonrasında kesintiye uğrayan satırları kontrol et." : "Sonra Geri al ile geri alındı."
            note = String(n.dropLast(2)) + ". " + result + "]"
        }
        return note
    }


    public static func appNote(_ cards: [CoachActionCard]) -> String? {
        let notes = cards.compactMap(\.appNote)
        guard !notes.isEmpty else { return nil }
        return notes.joined(separator: " ")
    }



    func hasSameOperations(as other: CoachActionCard) -> Bool {
        id == other.id && day == other.day &&
            items.elementsEqual(other.items, by: { $0.command == $1.command })
    }




    public static func merged(_ a: CoachActionCard, _ b: CoachActionCard) -> CoachActionCard? {
        guard a.hasSameOperations(as: b) else { return nil }
        guard a != b else { return a }


        let left = (a.state.rank, a.items.lazy.filter { $0.done == true }.count, a.hasPendingResult ? 1 : 0)
        let right = (b.state.rank, b.items.lazy.filter { $0.done == true }.count, b.hasPendingResult ? 1 : 0)
        let aFirst = left == right ? Self.sortKey(a) >= Self.sortKey(b) : left > right
        var m = aFirst ? a : b
        let other = aFirst ? b : a
        if m.state == .ran, other.state == .ran {
            for i in m.items.indices where m.items[i].done != true {
                let alternate = other.items[i]
                if alternate.done == true || (alternate.isUncertain && !m.items[i].isUncertain) {
                    m.items[i] = alternate
                }
            }
        }
        let drops = [a.dropped, b.dropped].max {
            $0.count == $1.count ? $0.lexicographicallyPrecedes($1) : $0.count < $1.count
        } ?? m.dropped
        m.dropped = drops


        if other.hasPendingResult {
            let rejected = m.state == .ran && m.journalID == nil && !m.undone && !m.items.isEmpty
                && !m.hasUncertainResult && m.items.allSatisfy { $0.done == false }
            if m.state == .dismissed || rejected {
                var held = other
                held.dropped = drops
                return held
            }


            if m.state == .ran {
                for i in m.items.indices where m.items[i].done != true {
                    m.items[i].done = false
                    if !m.items[i].isUncertain { m.items[i].reason = interruptedReason }
                    m.items[i].uncertain = true
                }
            }
        }

        guard m.state == other.state else { return m }
        m.autoRan = a.autoRan || b.autoRan
        m.journalID = [a.journalID, b.journalID].compactMap { $0 }.max { $0.uuidString < $1.uuidString }
        m.undone = a.undone || b.undone
        m.undoNote = [a.undoNote, b.undoNote].compactMap { $0 }.max()
        if a.state == .ran && b.state == .ran {
            let done = m.items.indices.filter { m.items[$0].done == true }
            let reversed = done.filter { i in
                (a.items[i].done == true && (a.undone || a.items[i].reversedOnPeer == true)) ||
                (b.items[i].done == true && (b.undone || b.items[i].reversedOnPeer == true))
            }
            if !done.isEmpty {


                let complete = [a, b].filter { card in done.allSatisfy { card.items[$0].done == true } }
                m.journalID = complete.compactMap(\.journalID).max { $0.uuidString < $1.uuidString }
                m.undone = reversed.count == done.count
                m.undoNote = complete.compactMap(\.undoNote).max()


                if m.undoNote == nil, [a, b].contains(where: { card in
                    !card.undone && card.undoNote != nil && card.items.contains { $0.done == true }
                }) {
                    m.undoNote = "Geri alma tam doğrulanamadı. Kayıtları kontrol et."
                }
            }
            if !reversed.isEmpty {
                for i in done { m.items[i].reversedOnPeer = !m.undone && reversed.contains(i) ? true : nil }
                m.undoNote = m.undone && !m.hasUncertainResult ? "Geri alındı." : "Bazı işlemler geri alındı. Kalan kayıtları ilgili ekrandan kontrol et."
            }
        }
        return m
    }

    private static func sortKey(_ c: CoachActionCard) -> String {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return (try? e.encode(c)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }




    public func operationID(item: Int, write: Int = 0) -> UUID {
        UUID(uuidString: Self.stableID("op|\(id.uuidString)|\(item)|\(write)")) ?? id
    }



    public mutating func untickBigSteps() {
        guard state == .pending else { return }
        for i in items.indices where !Self.startsTicked(items[i].command) || items[i].doubt != nil { items[i].selected = false }
    }









    public func runnable() -> Result<[(index: Int, command: CoachCommand)], Quarantine> {
        guard !hasPendingResult else { return .failure(Quarantine("bekleyen kartta önceki işlem veya geri alma bilgisi var", uncertain: true)) }
        guard isValid, let today = CoachChatLog.day(day) else { return .failure(Quarantine("kartın günü okunamadı")) }
        let strong = items.contains { $0.tier == .bPlus || $0.command.tier == .bPlus }
        if strong, items.count != 1 { return .failure(Quarantine("önemli adım tek başına olmalı")) }
        var out: [(index: Int, command: CoachCommand)] = []
        for (i, item) in items.enumerated() {
            let c = item.command
            let reasonLength = item.reason?.count ?? 0
            let expectedLength = item.expected?.count ?? 0
            guard reasonLength <= Self.textLimit, expectedLength <= Self.textLimit else {
                return .failure(Quarantine("kartta çok uzun yazı var"))
            }
            guard item.tier == c.tier, c.tier != .c else { return .failure(Quarantine("\(c.spec.summary): onay düzeyi uymuyor")) }
            guard c.manualOnlyReason == nil else { return .failure(Quarantine("\(c.spec.summary): yalnız elle yapılır")) }
            guard let ok = c.checked(today: today), ok.line() == c.line(), ok.consentText == c.consentText else {
                return .failure(Quarantine("\(c.spec.summary): eksik ya da sınır dışı bilgi"))
            }
            if state == .pending, item.selected { out.append((i, ok)) }
        }
        return .success(out)
    }


    public var quarantine: Quarantine? {
        guard state == .pending else { return nil }
        if case .failure(let q) = runnable() { return q }
        return nil
    }



    public static func fingerprint(_ text: String) -> String { stableID(text) }


    public struct Quarantine: Error, Equatable, Sendable {
        public let why: String
        private let uncertain: Bool
        public init(_ why: String, uncertain: Bool = false) {
            self.why = why
            self.uncertain = uncertain
        }
        public var text: String {
            if uncertain { return "Kart daha önce işlenmiş olabilir. Tekrar denemeden önce kayıtlarını kontrol et." }
            return "Bu kart doğrulanamadı (\(why)); yapılmadı. İstersen koça yeniden söyle."
        }
    }


    public var isValid: Bool {
        items.count <= CoachCommand.limit && dropped.count <= CoachCommand.limit * 2
            && CoachChatLog.day(day)?.description == day
            && dropped.allSatisfy { $0.count <= 300 }
            && (state == .ran || items.allSatisfy { $0.done == nil })
    }
}







public struct CoachUndoJournal: Codable, Equatable, Sendable {
    public struct Document: Codable, Equatable, Sendable {
        public let name: String
        public let schemaVersion: Int

        public let before: Data?
        public var afterFingerprint: String?

        public init(name: String, schemaVersion: Int, before: Data?, afterFingerprint: String? = nil) {
            self.name = name
            self.schemaVersion = schemaVersion
            self.before = before
            self.afterFingerprint = afterFingerprint
        }
    }

    public struct Setting: Codable, Equatable, Sendable {
        public let key: String




        public let before: JSONValue?
        public var after: JSONValue?

        public init(key: String, before: JSONValue?, after: JSONValue? = nil) {
            self.key = key
            self.before = before
            self.after = after
        }
    }

    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        public let id: UUID
        public let createdAt: Date
        public var documents: [Document]
        public var settings: [Setting]



        public var inFlight: UUID?

        fileprivate var completedRun: String?


        public fileprivate(set) var skippedParts: Bool?


        public fileprivate(set) var restoring: Bool?


        fileprivate var supportsSettingRetries: Bool?

        public init(id: UUID = UUID(), createdAt: Date, documents: [Document], settings: [Setting], inFlight: UUID? = nil) {
            self.id = id
            self.createdAt = createdAt
            self.documents = documents
            self.settings = settings
            self.inFlight = inFlight
            self.supportsSettingRetries = true
        }


        public var isEmpty: Bool { documents.isEmpty && settings.isEmpty }
    }

    public static let keep = 10
    public private(set) var entries: [Entry] = []

    public init() {}



    public static func fingerprint(_ data: Data?) -> String {
        guard let data else { return "none" }
        var h: UInt64 = 0xcbf29ce484222325
        for b in data { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return String(h, radix: 16) + "-" + String(data.count)
    }

    public mutating func add(_ entry: Entry) {
        entries.removeAll { $0.id == entry.id }
        entries.append(entry)

        while entries.count > Self.keep, let i = entries.firstIndex(where: { $0.inFlight == nil }) { entries.remove(at: i) }
    }

    public mutating func remove(_ id: UUID) { entries.removeAll { $0.id == id } }

    public mutating func startRestore(_ id: UUID) -> Bool {
        guard let i = entries.firstIndex(where: { $0.id == id }),
              entries[i].inFlight == nil, entries[i].restoring != true else { return false }
        entries[i].restoring = true
        return true
    }






    @discardableResult
    public mutating func keepOnly(_ id: UUID, documents: Set<String>, settings: Set<String>, skippedParts: Bool = false) -> Bool {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return false }
        var entry = entries[i]
        entry.restoring = nil
        if skippedParts { entry.skippedParts = true }
        entry.documents.removeAll { !documents.contains($0.name) }
        entry.settings.removeAll { !settings.contains($0.key) }
        if entry.isEmpty {
            entries.remove(at: i)
            return false
        }
        entries[i] = entry
        return true
    }


    public var interrupted: [Entry] { entries.filter { $0.inFlight != nil } }




    public mutating func close(_ id: UUID, card: CoachActionCard? = nil, current: (String) -> Data?, setting: (String) -> JSONValue?) -> UUID? {
        guard var entry = entry(id) else { return nil }
        if let card, entry.inFlight == card.id, card.journalID == id {
            entry.completedRun = Self.runKey(card)
        }
        let closed = Self.closing(entry, current: current, setting: setting)
        entries.removeAll { $0.id == id }
        guard let closed else { return nil }
        entries.append(closed)
        return closed.id
    }


    public static func closing(_ entry: Entry, current: (String) -> Data?, setting: (String) -> JSONValue?) -> Entry? {
        var entry = entry
        for i in entry.documents.indices {
            entry.documents[i].afterFingerprint = fingerprint(current(entry.documents[i].name))
        }
        entry.documents.removeAll { $0.afterFingerprint == fingerprint($0.before) }
        for i in entry.settings.indices { entry.settings[i].after = setting(entry.settings[i].key) }
        entry.settings.removeAll { $0.before == $0.after }
        entry.inFlight = nil
        return entry.isEmpty ? nil : entry
    }

    public func entry(_ id: UUID) -> Entry? { entries.first { $0.id == id } }

    private static func runKey(_ card: CoachActionCard) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(card.items.map(\.command)) else { return nil }
        let done = card.items.map { $0.done == true ? "1" : "0" }.joined()
        return CoachActionCard.fingerprint(card.id.uuidString + "|" + card.day + "|" + done + "|" + data.base64EncodedString())
    }



    public func localEntryID(for card: CoachActionCard) -> UUID? {
        guard card.state == .ran, !card.undone, let id = card.journalID else { return nil }
        guard !card.items.contains(where: { $0.reversedOnPeer == true }), let key = Self.runKey(card) else { return nil }
        if let direct = entry(id) {
            guard direct.inFlight == nil, direct.restoring != true, direct.completedRun == nil || direct.completedRun == key else { return nil }
            return id
        }


        if CoachActionCard.legacy(commands: card.items.map(\.command), results: nil,
                                  dismissed: false, day: card.day)?.id == card.id { return nil }
        let candidates = entries.filter { $0.inFlight == nil && $0.completedRun == key }
        return candidates.count == 1 && candidates.first?.restoring != true ? candidates.first?.id : nil
    }

    public enum DocumentState: Equatable, Sendable {

        case restorable(Data)

        case changedSince

        case unchanged

        case noEarlierCopy
    }


    public static func plan(_ entry: Entry, current: (String) -> Data?) -> [String: DocumentState] {
        var out: [String: DocumentState] = [:]
        for d in entry.documents {
            let now = current(d.name)
            let nowPrint = fingerprint(now)
            if nowPrint == fingerprint(d.before) { out[d.name] = .unchanged; continue }
            guard nowPrint == d.afterFingerprint else { out[d.name] = .changedSince; continue }
            guard let before = d.before else { out[d.name] = .noEarlierCopy; continue }
            out[d.name] = .restorable(before)
        }
        return out
    }










    public static func restoreSchema(payload: Data, savedAt schemaVersion: Int, supported: Int,
                                     validate: ((_ schemaVersion: Int, _ payload: Data) throws -> Void)?) -> Int? {
        guard schemaVersion >= 1, schemaVersion <= supported, let validate else { return nil }
        guard (try? validate(supported, payload)) != nil else { return nil }
        return supported
    }


    public static func restorableSettings(_ entry: Entry, current: (String) -> JSONValue?) -> [Setting] {
        entry.settings.filter { $0.before != $0.after && current($0.key) == $0.after }
    }


    public static func changedSettings(_ entry: Entry, current: (String) -> JSONValue?) -> [Setting] {
        entry.settings.filter { setting in
            guard setting.before != setting.after else { return false }
            let now = current(setting.key)
            return now != setting.after && (entry.supportsSettingRetries != true || now != setting.before)
        }
    }
}
