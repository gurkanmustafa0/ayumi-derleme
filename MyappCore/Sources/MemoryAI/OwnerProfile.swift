import Foundation
import SharedKernel






public enum ProfileSection: String, CaseIterable, Codable, Sendable {
    case rhythm, tus, body, habits, coach

    public var title: String {
        switch self {
        case .rhythm: return "Günlük düzen"
        case .tus: return "TUS"
        case .body: return "Spor ve beslenme"
        case .habits: return "Alışkanlıklar"
        case .coach: return "Koçla çalışma"
        }
    }
}

public struct ProfileQuestion: Identifiable, Equatable, Sendable {
    public let id: String
    public let section: ProfileSection
    public let text: String
    public let options: [String]

    public let multi: Bool

    public let allowsNote: Bool

    public init(_ id: String, _ section: ProfileSection, _ text: String, _ options: [String] = [],
                multi: Bool = false, note: Bool = true) {
        self.id = id
        self.section = section
        self.text = text
        self.options = options
        self.multi = multi
        self.allowsNote = note || options.isEmpty
    }
}

public enum ProfileError: Error, Equatable, Sendable {
    case unknownQuestion
    case unknownOption
    case tooManyChoices
    case noteTooLong
    case empty
    case unknownNote
    case duplicateNote
    case noteText
    case unreadable

    case pasteHasProblems
    case pasteEmpty

    case changedSincePreview
}


public enum CoachNoteOutcome: Equatable, Sendable {
    case saved(UUID)


    case known(UUID, fromThisMessage: Bool)

    case notKept

    case failed
}

public struct MemoryPilotState: Codable, Equatable, Sendable {


    public static let schemaVersion = 2
    public static let noteLimit = 300
    public static let factLimit = 200

    public struct Answer: Codable, Equatable, Sendable {
        public var choices: [String]
        public var note: String
        public var answeredAt: Date
    }


    public enum Source: String, Codable, Sendable {

        case claude

        case owner


        case coach
    }

    public struct Fact: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public var text: String


        public var source: Source

        public var confirmed: Bool

        public var addedAt: Date?



        public var evidence: String?



        public var inferred: Bool?

        public init(id: UUID, text: String, source: Source, confirmed: Bool, addedAt: Date? = nil,
                    evidence: String? = nil, inferred: Bool? = nil) {
            self.id = id
            self.text = text
            self.source = source
            self.confirmed = confirmed
            self.addedAt = addedAt
            self.evidence = evidence
            self.inferred = inferred
        }
    }

    public private(set) var answers: [String: Answer]
    public private(set) var facts: [Fact]


    public private(set) var removedNotes: [String]



    private var chatLearningPaused: Bool?
    public var learnsFromChat: Bool { chatLearningPaused != true }
    public mutating func setChatLearning(_ enabled: Bool) {
        chatLearningPaused = enabled ? nil : true
    }

    enum CodingKeys: String, CodingKey { case answers, facts, removedNotes, chatLearningPaused }



    public init(answers: [String: Answer] = [:], facts: [Fact] = [], removedNotes: [String] = []) {
        self.answers = answers
        self.facts = facts
        self.removedNotes = removedNotes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        answers = try c.decode([String: Answer].self, forKey: .answers)
        facts = try c.decode([Fact].self, forKey: .facts)
        removedNotes = try c.decodeIfPresent([String].self, forKey: .removedNotes) ?? []
        chatLearningPaused = try c.decodeIfPresent(Bool.self, forKey: .chatLearningPaused)
    }



    public static let questions: [ProfileQuestion] = [
        .init("days", .rhythm, "Şu an günlerin nelerle geçiyor?", ["Okul / ders", "Staj", "Nöbet", "İş"], multi: true),
        .init("shifts", .rhythm, "Nöbetlerin ne zaman oluyor?", ["Değişiyor, belli değil", "Hafta içi", "Hafta sonu", "Ayda birkaç kez", "Nöbetim yok"]),
        .init("chronotype", .rhythm, "Sabahçı mısın, akşamcı mı?", ["Sabahçı", "Akşamcı", "Fark etmez"]),
        .init("wake", .rhythm, "Genelde kaçta uyanıyorsun?", ["06:00'dan önce", "06–07", "07–08", "08–09", "09:00'dan sonra"]),
        .init("sleep", .rhythm, "Genelde kaçta yatıyorsun?", ["22:00'den önce", "22–23", "23–00", "00–01", "01:00'den sonra"]),
        .init("sleepNeed", .rhythm, "Kendini iyi hissetmek için kaç saat uyku lazım?", ["6 saat", "7 saat", "8 saat", "9 saat"]),
        .init("tusHard", .tus, "TUS çalışırken en çok neyi zor buluyorsun?",
              ["Başlamak", "Uzun süre odaklanmak", "Tekrar yapmak", "Soru çözmek", "Plan yapmak"], multi: true),
        .init("focus", .tus, "Tek oturumda ne kadar verimli çalışabiliyorsun?", ["25 dakika", "45 dakika", "1 saat", "1,5 saat ve üstü"]),
        .init("tusTopics", .tus, "Seni en çok zorlayan dersler ya da konular hangileri?"),
        .init("sport", .body, "Hangi sporları yapıyorsun ya da yapmak istiyorsun?",
              ["Ağırlık / fitness", "Koşu", "Yüzme", "Yürüyüş", "Evde egzersiz"], multi: true),
        .init("food", .body, "Beslenmede hedefin ne?", ["Kilo vermek", "Kilo almak", "Kas yapmak", "Kilomu korumak", "Düzenli yemek"]),
        .init("cooking", .body, "Yemeklerin nasıl?", ["Çoğunlukla kendim yapıyorum", "Ara sıra yapıyorum", "Çoğunlukla dışarıda / yemekhanede"]),
        .init("neglect", .habits, "En çok neyi ihmal ediyorsun?", ["TUS", "Spor", "Su", "Bateri", "İngilizce", "Uyku"], multi: true),
        .init("delay", .habits, "Seni en çok ne erteletiyor?",
              ["Yorgunluk", "Telefon / sosyal medya", "Canım istemiyor", "Zaman yok", "Nereden başlayacağımı bilmiyorum"], multi: true),
        .init("tone", .coach, "Koç seninle nasıl konuşsun?", ["Kısa ve net", "Sıcak ve destekleyici", "Sert ve zorlayıcı"]),
        .init("missed", .coach, "Bir hedefi kaçırınca koç ne yapsın?",
              ["Hatırlatsın", "Planı hafifletsin", "Nedenini sorsun", "Bir şey demesin"], multi: true),
        .init("other", .coach, "Koçun bilmesini istediğin başka bir şey var mı?"),
    ]

    public static func question(_ id: String) -> ProfileQuestion? { questions.first { $0.id == id } }

    public var answeredCount: Int { Self.questions.filter { answers[$0.id] != nil }.count }


    public mutating func answer(_ id: String, choices: [String], note: String, at date: Date) throws {
        guard let q = Self.question(id) else { throw ProfileError.unknownQuestion }
        guard choices.allSatisfy(q.options.contains), Set(choices).count == choices.count else { throw ProfileError.unknownOption }
        guard q.multi || choices.count <= 1 else { throw ProfileError.tooManyChoices }
        let note = q.allowsNote ? note.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        guard note.count <= Self.noteLimit else { throw ProfileError.noteTooLong }
        if choices.isEmpty && note.isEmpty { answers[id] = nil; return }

        answers[id] = Answer(choices: q.options.filter(choices.contains), note: note, answeredAt: date)
    }

    public mutating func clearAnswer(_ id: String) { answers[id] = nil }



    public mutating func confirm(_ id: UUID) throws {
        guard let i = facts.firstIndex(where: { $0.id == id }) else { throw ProfileError.unknownNote }
        facts[i].confirmed = true
    }


    public mutating func edit(_ id: UUID, text: String) throws {
        guard let i = facts.firstIndex(where: { $0.id == id }) else { throw ProfileError.unknownNote }
        let clean = try Self.cleanFact(text)
        let old = Self.normalized(facts[i].text)
        let key = Self.looseKey(clean)
        guard !facts.contains(where: { $0.id != id && Self.looseKey($0.text) == key })
        else { throw ProfileError.duplicateNote }
        if Self.looseKey(old) != key && !wasRemoved(old) { removedNotes.append(old) }
        removedNotes.removeAll { Self.looseKey($0) == key }
        facts[i].text = clean
        facts[i].source = .owner
        facts[i].inferred = nil
        clearSharedEvidence(at: i)
        facts[i].confirmed = true
    }



    public mutating func addFact(_ text: String, at date: Date = Date()) throws {
        let clean = try Self.cleanFact(text)
        guard !hasNote(clean) else { throw ProfileError.duplicateNote }
        let key = Self.looseKey(clean)
        removedNotes.removeAll { Self.looseKey($0) == key }
        facts.append(Fact(id: UUID(), text: clean, source: .owner, confirmed: true, addedAt: date))
    }



    public mutating func suggest(_ text: String, at date: Date = Date()) throws {
        facts.append(Fact(id: UUID(), text: try Self.cleanFact(text), source: .claude, confirmed: false, addedAt: date))
    }


    public static let coachNoteLimit = 300

    public static let missedReasonPrefix = "Kaçırma nedeni ("

    public static let missedReasonLimit = 10














    public mutating func learn(_ text: String, from ownerText: String? = nil, at date: Date = Date(), id: UUID = UUID()) throws -> UUID? {
        guard allowsLearning(from: ownerText) else { return nil }
        return try learnAllowed(text, from: ownerText, at: date, id: id)
    }

    private func allowsLearning(from message: String?) -> Bool {
        guard learnsFromChat else { return false }
        guard let message else { return true }
        let privacy = CoachReadOnlySession.assessment(current: false, ownerText: message)
        return !privacy.next && !privacy.forbidsKeeping
    }

    private mutating func learnAllowed(_ text: String, from ownerText: String?, at date: Date, id: UUID) throws -> UUID? {
        let clean = try Self.cleanFact(text)
        guard !facts.contains(where: { $0.id == id }) else { return nil }
        guard !hasNote(clean), !wasRemoved(clean) else { return nil }
        var dropped = Set<UUID>()
        if clean.hasPrefix(Self.missedReasonPrefix) {

            let older = facts.enumerated().filter {
                $0.element.source == .coach && $0.element.text.hasPrefix(Self.missedReasonPrefix)
            }.sorted { a, b in
                let da = a.element.addedAt ?? .distantPast, db = b.element.addedAt ?? .distantPast
                return da != db ? da < db : a.offset < b.offset
            }.map(\.element)
            let excess = older.count - Self.missedReasonLimit + 1
            if excess > 0 {


                guard date >= (older[excess - 1].addedAt ?? .distantPast) else { return nil }
                dropped = Set(older.prefix(excess).map(\.id))
            }
        }
        guard facts.filter({ $0.source == .coach && !dropped.contains($0.id) }).count < Self.coachNoteLimit else { return nil }
        facts.removeAll { dropped.contains($0.id) }
        let evidence = ownerText.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)) }.flatMap { $0.isEmpty ? nil : $0 }
        let inferred = ownerText.map { !Self.isSaid(clean, in: $0) }
        facts.append(Fact(id: id, text: clean, source: .coach, confirmed: true, addedAt: date, evidence: evidence, inferred: inferred))
        return id
    }






    public mutating func keep(_ text: String, from ownerText: String? = nil, id: UUID, at date: Date = Date()) -> CoachNoteOutcome {

        guard allowsLearning(from: ownerText) else { return .notKept }
        do {
            if let saved = try learnAllowed(text, from: ownerText, at: date, id: id) { return .saved(saved) }
            let key = Self.looseKey(try Self.cleanFact(text))
            guard let fact = facts.first(where: { Self.looseKey($0.text) == key }) else { return .notKept }
            return .known(fact.id, fromThisMessage: fact.source == .coach && fact.id == id)
        } catch { return .notKept }
    }


    static func isSaid(_ note: String, in message: String) -> Bool {
        let key = normalized(note)
        return !key.isEmpty && key == normalized(message) && !message.contains("?")
    }



    private mutating func clearSharedEvidence(at index: Int) {
        guard let quote = facts[index].evidence else { return }
        for i in facts.indices where facts[i].evidence == quote {
            facts[i].evidence = nil
        }
    }

    public mutating func remove(_ id: UUID) throws {
        guard let i = facts.firstIndex(where: { $0.id == id }) else { throw ProfileError.unknownNote }
        let mark = Self.normalized(facts[i].text)
        clearSharedEvidence(at: i)
        facts.remove(at: i)
        if !removedNotes.contains(mark) { removedNotes.append(mark) }
    }


    static func normalized(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }



    static func looseKey(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr"))
            .replacingOccurrences(of: "ı", with: "i")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    func wasRemoved(_ text: String) -> Bool {
        let key = Self.looseKey(text)
        return removedNotes.contains { Self.looseKey($0) == key }
    }

    func hasNote(_ text: String) -> Bool {
        let key = Self.looseKey(text)
        return facts.contains { Self.looseKey($0.text) == key }
    }

    static func cleanFact(_ text: String) throws -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= factLimit, !t.contains("\n") else { throw ProfileError.noteText }
        return t
    }




    public var coachLines: [String] {
        var lines: [String] = []
        for q in Self.questions {
            guard let a = answers[q.id] else { continue }
            let parts = a.choices + (a.note.isEmpty ? [] : [a.note])
            lines.append("\(q.text) → \(parts.joined(separator: "; "))")
        }
        for f in facts where f.confirmed {
            let label: String
            switch f.source {
            case .owner: label = "Kendisi söyledi: "
            case .claude: label = "Kendisi onayladı: "
            case .coach:
                switch f.inferred {
                case .some(false): label = "Sohbet notu (kaynağı doğrula): "
                case .some(true): label = "Sohbetten çıkarım (kendisi söylemedi, kesin değil): "
                case .none: label = "Sohbetten alındı (kaynağı kayıtlı değil): "
                }
            }
            lines.append(label + f.text)
        }
        return lines
    }



    public static func decode(_ data: Data) throws -> MemoryPilotState {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        guard let raw = try? decoder.decode(MemoryPilotState.self, from: data) else { throw ProfileError.unreadable }

        var checked = MemoryPilotState(answers: [:], facts: [])
        checked.setChatLearning(raw.learnsFromChat)
        for (id, a) in raw.answers { try checked.answer(id, choices: a.choices, note: a.note, at: a.answeredAt) }
        var seenIDs = Set<UUID>()
        for f in raw.facts {
            guard seenIDs.insert(f.id).inserted else { throw ProfileError.unreadable }
            checked.facts.append(Fact(id: f.id, text: try cleanFact(f.text), source: f.source,
                                      confirmed: f.confirmed, addedAt: f.addedAt, evidence: f.evidence, inferred: f.inferred))
        }
        var seenMarks = Set<String>()
        for mark in raw.removedNotes {
            let clean = normalized(mark)
            guard !clean.isEmpty, clean.count <= factLimit, seenMarks.insert(clean).inserted else {
                throw ProfileError.unreadable
            }
            checked.removedNotes.append(clean)
        }
        return checked
    }
}















public struct ProfileImport: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public let id: String
        public let choices: [String]
        public let note: String
    }
    public static let header = "#myapp-tanisma 1"



    public static let chatLineLimit = 60




    public static let chatGPTPrompt = """
    Uygulamamdaki kişisel koçun beni senin kadar iyi tanıması için, benim hakkımda bildiğin ve \
    hatırladığın her şeyi aşağıdaki düzende yaz.

    Kurallar:
    - İlk satır tam olarak şu olsun: \(header)
    - Her bilgi ayrı bir satırda. Benim kendim söylediklerim "not: " ile, senin benim hakkımda \
    çıkardığın tahminler "öneri: " ile başlasın.
    - Her satır tek satır ve en fazla 200 karakter. En fazla \(chatLineLimit) satır.
    - Konular: TUS hazırlığım (hedef, aşama, kaynaklar, güçlü ve zayıf derslerim, çalışma \
    saatlerim ve süreler), günlük düzenim (kalkış, uyku, gün sonu), spor, beslenme, bateri, \
    İngilizce, istemediğim ve sevmediğim şeyler, beni motive eden şeyler, benimle nasıl \
    konuşulmasını istediğim.
    - Sağlık teşhisi, ilaç, şifre, adres, telefon ve para bilgisi yazma.
    - Başka hiçbir şey yazma: başlık, açıklama ya da kod bloğu olmasın.
    """

    public private(set) var answers: [Item] = []

    public private(set) var notes: [String] = []

    public private(set) var suggestions: [String] = []
    public private(set) var problems: [String] = []

    public var isEmpty: Bool { answers.isEmpty && notes.isEmpty && suggestions.isEmpty }

    public static func parse(_ text: String) -> ProfileImport {
        var result = ProfileImport()


        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("```") }
        guard lines.first == header else {
            result.problems = ["Bu metin tanışma notu değil (ilk satır \(header) olmalı)."]
            return result
        }
        var seen = Set<String>()
        for line in lines.dropFirst() {
            if line.hasPrefix("öneri:") {
                let note = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                if (try? MemoryPilotState.cleanFact(note)) != nil { result.suggestions.append(note) }
                else { result.problems.append("Öneri uygun değil: \(line.prefix(40))") }
            } else if line.hasPrefix("not:") {
                let note = String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                if (try? MemoryPilotState.cleanFact(note)) != nil { result.notes.append(note) }
                else { result.problems.append("Not uygun değil: \(line.prefix(40))") }
            } else if line.hasPrefix("soru "), let colon = line.firstIndex(of: ":") {
                let id = line[line.index(line.startIndex, offsetBy: 5)..<colon].trimmingCharacters(in: .whitespaces)
                let body = line[line.index(after: colon)...]
                let halves = body.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
                let choices = (halves.first ?? "").split(separator: ";")
                    .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                let note = halves.count > 1 ? halves[1].trimmingCharacters(in: .whitespaces) : ""
                var probe = MemoryPilotState(answers: [:], facts: [])
                if choices.isEmpty && note.isEmpty {

                    result.problems.append("Boş cevap (silmek için uygulamada sil): \(id)")
                } else if seen.contains(id) {
                    result.problems.append("Aynı soru iki kez: \(id)")
                } else if (try? probe.answer(id, choices: choices, note: note, at: Date(timeIntervalSince1970: 0))) != nil {
                    seen.insert(id)
                    result.answers.append(Item(id: id, choices: choices, note: note))
                } else {
                    result.problems.append("Cevap uygun değil: \(line.prefix(40))")
                }
            } else {
                result.problems.append("Anlaşılmayan satır: \(line.prefix(40))")
            }
        }
        return result
    }
}



public struct ProfilePastePlan: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case newAnswer, changedAnswer, sameAnswer, newNote, existingNote
        case newSuggestion

        case removedNote
    }

    public struct Change: Equatable, Sendable {
        public let kind: Kind
        public let title: String
        public let before: String?
        public let after: String
    }

    public let base: MemoryPilotState
    public let paste: ProfileImport
    public let changes: [Change]

    public var canApply: Bool { paste.problems.isEmpty && !paste.isEmpty }
    public var problems: [String] { paste.problems }
}

extension MemoryPilotState {
    public func plan(_ paste: ProfileImport) -> ProfilePastePlan {
        func shown(_ choices: [String], _ note: String) -> String {
            (choices + (note.isEmpty ? [] : [note])).joined(separator: "; ")
        }
        var changes: [ProfilePastePlan.Change] = []
        for item in paste.answers {
            let title = Self.question(item.id)?.text ?? item.id
            let order = Self.question(item.id)?.options ?? []
            let choices = order.filter(item.choices.contains)
            let after = shown(choices, item.note)
            if let old = answers[item.id] {
                let before = shown(old.choices, old.note)
                let unchanged = old.choices == choices && old.note == item.note
                changes.append(.init(kind: unchanged ? .sameAnswer : .changedAnswer,
                                     title: title, before: before, after: after))
            } else {
                changes.append(.init(kind: .newAnswer, title: title, before: nil, after: after))
            }
        }

        var seen = Set(facts.map { Self.looseKey($0.text) })
        for (note, isSuggestion) in paste.notes.map({ ($0, false) }) + paste.suggestions.map({ ($0, true) }) {
            let kind: ProfilePastePlan.Kind = wasRemoved(note) ? .removedNote
                : !seen.insert(Self.looseKey(note)).inserted ? .existingNote : isSuggestion ? .newSuggestion : .newNote
            changes.append(.init(kind: kind, title: isSuggestion ? "Öneri" : "Not", before: nil, after: note))
        }
        return ProfilePastePlan(base: self, paste: paste, changes: changes)
    }




    public mutating func apply(_ plan: ProfilePastePlan, at date: Date) throws {
        guard plan.paste.problems.isEmpty else { throw ProfileError.pasteHasProblems }
        guard !plan.paste.isEmpty else { throw ProfileError.pasteEmpty }
        guard self == plan.base else { throw ProfileError.changedSincePreview }
        var copy = self
        for (item, change) in zip(plan.paste.answers, plan.changes) where change.kind != .sameAnswer {
            try copy.answer(item.id, choices: item.choices, note: item.note, at: date)
        }
        for note in plan.paste.notes where !copy.hasNote(note) && !copy.wasRemoved(note) {
            try copy.addFact(note, at: date)
        }
        for note in plan.paste.suggestions where !copy.hasNote(note) && !copy.wasRemoved(note) {
            try copy.suggest(note, at: date)
        }
        self = copy
    }

    public mutating func apply(_ paste: ProfileImport, at date: Date) throws {
        try apply(plan(paste), at: date)
    }
}
