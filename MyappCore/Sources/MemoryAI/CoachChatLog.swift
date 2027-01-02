import Foundation
import SharedKernel













public struct CoachChatLog: Codable, Equatable, Sendable {
    public static let schemaVersion = 1
    public static let maxConversations = 30


    public static let maxMergedConversations = 60


    public static let maxTombstones = 20_000
    public static let maxMessages = 300


    public static let maxTextLength = 60_000
    public static let maxEncodedBytes = 4 * 1024 * 1024
    public static let titleLength = 40


    public static let maxCards = 10

    public struct Learned: Codable, Equatable, Sendable {
        public var noteID: UUID
        public var text: String
        public var undone: Bool
        public init(noteID: UUID, text: String, undone: Bool) {
            self.noteID = noteID; self.text = text; self.undone = undone
        }
    }

    public struct ActivityExclusion: Codable, Equatable, Sendable {
        public let date: String
        public let workout: Bool
        public let drums: Bool

        public init(date: String, workout: Bool, drums: Bool) {
            self.date = date
            self.workout = workout
            self.drums = drums
        }
    }


    public struct Message: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var createdAt: Date
        public var fromCoach: Bool
        public var text: String

        public var isNote: Bool
        public var ownerText: String
        public var suggestions: [CoachSuggestion]
        public var accepted: [Int]
        public var meals: [CoachMeal]
        public var mealIDs: [UUID]
        public var mealsAdded: [Int]

        public var day: JSONValue?
        public var dayApplied: Bool
        public var learned: [Learned]
        public var commands: [CoachCommand]
        public var commandsDay: String?
        public var commandResults: [String?]?
        public var commandsDismissed: Bool






        public var actions: [CoachActionCard]?


        public var answers: UUID?




        public var charts: [String: [String]]?



        public var chartConflicts: [String]?



        public var selfStart: Bool?


        public var excludedStudyDate: String?
        public var excludedActivities: ActivityExclusion?

        public var exclusionOrigin: Date?

        public init(id: UUID = UUID(), createdAt: Date, fromCoach: Bool, text: String, isNote: Bool = false,
                    ownerText: String = "", suggestions: [CoachSuggestion] = [], accepted: [Int] = [],
                    meals: [CoachMeal] = [], mealIDs: [UUID] = [], mealsAdded: [Int] = [],
                    day: JSONValue? = nil, dayApplied: Bool = false, learned: [Learned] = [],
                    commands: [CoachCommand] = [], commandsDay: String? = nil,
                    commandResults: [String?]? = nil, commandsDismissed: Bool = false,
                    actions: [CoachActionCard]? = nil) {
            self.id = id; self.createdAt = createdAt; self.fromCoach = fromCoach; self.text = text
            self.isNote = isNote; self.ownerText = ownerText; self.suggestions = suggestions
            self.accepted = accepted; self.meals = meals; self.mealIDs = mealIDs; self.mealsAdded = mealsAdded
            self.day = day; self.dayApplied = dayApplied; self.learned = learned; self.commands = commands
            self.commandsDay = commandsDay; self.commandResults = commandResults
            self.commandsDismissed = commandsDismissed
            self.actions = actions
        }



        public var cards: [CoachActionCard] {
            if let actions { return actions }
            return CoachActionCard.legacy(commands: commands, results: commandResults, dismissed: commandsDismissed,
                                          day: commandsDay).map { [$0] } ?? []
        }


        public var hasLegacyCommands: Bool { !commands.isEmpty }


        fileprivate mutating func mirrorUncertainResult() {
            guard hasLegacyCommands, let cards = actions, cards.count == 1,
                  let card = cards.first, !card.isPending,
                  !commandsDismissed || card.state != .dismissed else { return }
            if commandResults == nil, card.state == .pending, !commandsDismissed {
                setCards(cards)
                return
            }
            guard let legacy = CoachActionCard.legacy(commands: commands, results: commandResults, dismissed: false, day: commandsDay),
                  card.hasSameOperations(as: legacy) else { return }
            if commandResults == nil {

                if card.state == .pending { commandsDismissed = false }
                setCards(cards)
            } else if card.state != .dismissed, var results = commandResults, results.count == card.items.count {


                for i in results.indices where results[i] != nil {
                    if card.items[i].done == true {
                        results[i] = nil
                    } else if card.items[i].isUncertain {
                        results[i] = card.items[i].reason ?? CoachActionCard.interruptedReason
                    } else if card.state == .pending {
                        results[i] = CoachActionCard.interruptedReason
                    }
                }
                commandResults = results
            }
        }



        public mutating func setCards(_ cards: [CoachActionCard]) {
            actions = cards.isEmpty && !hasLegacyCommands ? nil : cards
            guard hasLegacyCommands, cards.count == 1, let card = cards.first,
                  card.items.map(\.command) == commands else { return }
            switch card.state {
            case .ran:
                commandResults = card.items.map { $0.done == true ? nil : ($0.reason ?? "Yapılmadı.") }
                commandsDismissed = false
            case .dismissed:
                if commandResults == nil { commandsDismissed = true }
            case .pending:


                if !card.isPending, commandsDay == card.day, commandResults == nil, !commandsDismissed {
                    commandResults = card.items.map { _ in CoachActionCard.interruptedReason }
                }
            }
        }
    }

    public struct Conversation: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var createdAt: Date

        public var title: String
        public var messages: [Message]


        public var historyStart: Int



        public var notesDigest: String?


        public var droppedMessages: [UUID] = []

        public var hasSyncContent: Bool { !messages.isEmpty || !droppedMessages.isEmpty }



        public var modelOverride: CoachModel? = nil

        public var updatedAt: Date { messages.last?.createdAt ?? createdAt }


        public func model(default fallback: CoachModel) -> CoachModel { modelOverride ?? fallback }
    }

    public private(set) var conversations: [Conversation] = []
    public private(set) var currentID: UUID?

    public private(set) var deletedConversations: [UUID] = []

    public init() {}



    public func gymAccess(in week: LocalDay, now: Date, zone: TimeZone) -> Int? {
        let monday = week.startOfISOWeek
        guard let start = try? monday.start(in: zone), let end = try? monday.adding(days: 7).start(in: zone),
              start <= now else { return nil }
        var latest: Date?
        var limit: Int?
        let values = ["bir": 1, "iki": 2, "uc": 3, "dort": 4, "bes": 5, "alti": 6, "yedi": 7]
        for chat in conversations {
            for row in chat.messages.dropFirst(max(0, chat.historyStart)).reversed() {
                guard !row.fromCoach, !row.isNote, row.createdAt <= now,
                      row.createdAt >= start, row.createdAt < end.addingTimeInterval(6 * 3600),
                      latest.map({ row.createdAt > $0 }) ?? true,
                      row.text.utf8.count < 220, !row.text.contains(where: { "?“”\"".contains($0) }),
                      (try? LocalDay(planningDayContaining: row.createdAt, in: zone).startOfISOWeek) == monday else { continue }
                let text = CoachStance.folded(row.text)
                if ["bu hafta salon kisiti yok", "bu hafta her gun salona gidebilirim"].contains(text) {
                    latest = row.createdAt
                    limit = nil
                    continue
                }
                let words = text.split(separator: " ").map(String.init)
                guard words.starts(with: ["bu", "hafta"]) else { continue }
                let tail = words.dropFirst(2).drop(while: { ["sadece", "yalniz", "en", "fazla"].contains($0) })
                guard let first = tail.first, let count = values[first] ?? Int(first), (1...7).contains(count),
                      ["gun salona erisimim var", "gun salona gidebilirim", "gun spor salonuna gidebilirim"]
                        .contains(tail.dropFirst().joined(separator: " ")) else { continue }
                latest = row.createdAt
                limit = count
            }
        }
        return limit
    }



    public func pauseStudyReminders(on day: LocalDay, now: Date, zone: TimeZone) -> Bool {
        guard let first = try? day.start(in: zone) else { return false }
        return conversations.contains { chat in
            chat.messages.reversed().contains { row in
                !row.fromCoach && !row.isNote && row.createdAt >= first && row.createdAt <= now
                    && (try? LocalDay(planningDayContaining: row.createdAt, in: zone)) == day
                    && OwnerCondition.reportsIllness(row.text)
            }
        }
    }


    public func hasMessage(_ id: UUID) -> Bool { conversations.contains { $0.messages.contains { $0.id == id } } }

    public func hasAnswer(to id: UUID) -> Bool {
        conversations.contains { $0.messages.contains { $0.fromCoach && !$0.isNote && $0.answers == id } }
    }

    public var current: Conversation? { conversations.first { $0.id == currentID } }


    public func canStartNewChat(outbox: CoachOutbox, spaceLow: Bool, cardRunning: Bool) -> Bool {
        guard !spaceLow, !cardRunning, !isFull, let current else { return false }
        return current.hasSyncContent || outbox.items.contains { $0.chat == current.id }
    }


    public var byRecent: [Conversation] {
        conversations.sorted { ($0.updatedAt, $0.id.uuidString) > ($1.updatedAt, $1.id.uuidString) }
    }






    @discardableResult
    public mutating func newConversation(now: Date, notes: [String]? = nil, reuseEmpty: Bool = true) -> Bool {
        if reuseEmpty, let c = current, !c.hasSyncContent { return true }
        guard !isFull else { return false }
        let c = Conversation(id: UUID(), createdAt: now, title: Self.untitled, messages: [], historyStart: 0,
                             notesDigest: notes.map(Self.digest), droppedMessages: [])
        conversations.append(c)
        currentID = c.id
        return true
    }

    public var isFull: Bool { conversations.count >= Self.maxConversations }




    @discardableResult
    public mutating func interruptCard(_ cardID: UUID, journalID: UUID?) -> Bool {



        var matches = 0
        var pending: [(Int, Int, Int)] = []
        for c in conversations.indices {
            for m in conversations[c].messages.indices {
                let cards = conversations[c].messages[m].cards
                for k in cards.indices where cards[k].id == cardID {
                    matches += 1
                    if cards[k].isPending { pending.append((c, m, k)) }
                }
            }
        }
        for (c, m, k) in pending {
            var cards = conversations[c].messages[m].cards
            cards[k].interrupt(journalID: matches == 1 ? journalID : nil)
            conversations[c].messages[m].setCards(cards)
        }
        return !pending.isEmpty
    }


    public func holdsPendingCard(_ cardID: UUID) -> Bool {
        conversations.contains { c in c.messages.contains { m in m.cards.contains { $0.id == cardID && $0.isPending } } }
    }

    public static let untitled = "Yeni sohbet"

    public mutating func open(_ id: UUID) -> Bool {
        guard conversations.contains(where: { $0.id == id }) else { return false }
        currentID = id
        return true
    }




    public mutating func setCurrentMessages(_ messages: [Message], historyStart: Int, now: Date) {
        if current == nil { newConversation(now: now) }
        guard let i = conversations.firstIndex(where: { $0.id == currentID }) else { return }
        var kept = messages.map(Self.clipped)
        var start = max(0, min(historyStart, kept.count))
        if kept.count > Self.maxMessages {
            let cut = kept.count - Self.maxMessages
            conversations[i].droppedMessages = Self.cappedTombstones(conversations[i].droppedMessages + kept.prefix(cut).map(\.id))
            kept.removeFirst(cut)
            start = max(0, start - cut)
        }
        conversations[i].messages = kept
        conversations[i].historyStart = start
        if conversations[i].title == Self.untitled,
           let first = kept.first(where: { !$0.fromCoach && !$0.isNote && !$0.text.isEmpty }) {
            conversations[i].title = first.selfStart == true ? "Koç yazdı" : Self.title(from: first.text)
        }
    }



    public mutating func cutAllHistory() {
        for i in conversations.indices { conversations[i].historyStart = conversations[i].messages.count }
    }







    @discardableResult
    public mutating func notesChanged(from old: [String], to new: [String]) -> Bool {
        let removed = !Set(old).subtracting(new).isEmpty
        let was = Self.digest(old), now = Self.digest(new)
        var openCut = false
        for i in conversations.indices {
            if removed || conversations[i].notesDigest != was {
                if conversations[i].historyStart < conversations[i].messages.count,
                   conversations[i].id == currentID { openCut = true }
                conversations[i].historyStart = conversations[i].messages.count
            }
            conversations[i].notesDigest = now
        }
        return openCut
    }





    @discardableResult
    public mutating func checkNotes(_ notes: [String]) -> Bool {
        guard let i = conversations.firstIndex(where: { $0.id == currentID }) else { return false }
        let d = Self.digest(notes)
        guard conversations[i].notesDigest != d else { return false }
        let hadHistory = conversations[i].historyStart < conversations[i].messages.count
        conversations[i].historyStart = conversations[i].messages.count
        conversations[i].notesDigest = d
        return hadHistory
    }


    static func digest(_ notes: [String]) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for line in notes {
            for b in line.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
            h ^= 0x0a; h = h &* 0x100000001b3
        }
        return String(h, radix: 16)
    }


    public mutating func delete(_ id: UUID) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        conversations.removeAll { $0.id == id }
        deletedConversations = Self.sortedIDs(deletedConversations + [id])
        if currentID == id { currentID = byRecent.first?.id }
    }



    @discardableResult
    public mutating func setModelOverride(_ model: CoachModel?, now: Date) -> Bool {
        if current == nil { newConversation(now: now) }
        guard let i = conversations.firstIndex(where: { $0.id == currentID }) else { return false }
        conversations[i].modelOverride = model
        return true
    }

    public mutating func rename(_ id: UUID, to title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[i].title = String(clean.prefix(Self.titleLength))
    }

    static func title(from text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        let clean = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return untitled }
        return clean.count > titleLength ? String(clean.prefix(titleLength - 1)) + "…" : clean
    }

    private static func clipped(_ m: Message) -> Message {
        var m = m
        if m.text.count > maxTextLength { m.text = String(m.text.prefix(maxTextLength)) }
        if m.ownerText.count > maxTextLength { m.ownerText = String(m.ownerText.prefix(maxTextLength)) }
        return m
    }



    static func sortedIDs<S: Sequence>(_ ids: S) -> [UUID] where S.Element == UUID {
        Array(Set(ids)).sorted { $0.uuidString < $1.uuidString }
    }





    static func cappedTombstones<S: Sequence>(_ ids: S) -> [UUID] where S.Element == UUID {
        let sorted = sortedIDs(ids)
        return sorted.count > maxTombstones ? Array(sorted.suffix(maxTombstones)) : sorted
    }








    public func merged(with other: CoachChatLog) throws -> CoachChatLog {
        try merged(with: other, preferringOther: false)
    }




    public func merged(with other: CoachChatLog, preferringOther: Bool) throws -> CoachChatLog {
        var out = CoachChatLog()
        out.deletedConversations = Self.sortedIDs(deletedConversations + other.deletedConversations)
        guard out.deletedConversations.count <= Self.maxTombstones else { throw Problem.tooLarge }
        let gone = Set(out.deletedConversations)
        var byID: [UUID: Conversation] = [:]
        for c in conversations + other.conversations where !gone.contains(c.id) {
            byID[c.id] = try byID[c.id].map { try Self.merge($0, c, preferringSecond: preferringOther) } ?? c
        }
        guard byID.count <= Self.maxMergedConversations else { throw Problem.conflict("conversations") }
        out.conversations = byID.values.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
        if let currentID, byID[currentID] != nil { out.currentID = currentID } else { out.currentID = out.byRecent.first?.id }
        try out.validate()
        return out
    }

    private static func merge(_ a: Conversation, _ b: Conversation, preferringSecond: Bool) throws -> Conversation {
        guard a != b else { return a }
        var c = a
        c.createdAt = min(a.createdAt, b.createdAt)
        c.title = a.title == b.title ? a.title
            : a.title == untitled ? b.title : b.title == untitled ? a.title : max(a.title, b.title)
        c.notesDigest = a.notesDigest == b.notesDigest ? a.notesDigest : nil


        switch (a.modelOverride, b.modelOverride) {
        case let (x?, y?): c.modelOverride = x.rawValue >= y.rawValue ? x : y
        case let (x, y): c.modelOverride = x ?? y
        }
        var dropped = Set(a.droppedMessages).union(b.droppedMessages)
        var byID: [UUID: Message] = [:]
        for m in a.messages + b.messages where !dropped.contains(m.id) {
            byID[m.id] = try byID[m.id].map { try merge($0, m, preferringSecond: preferringSecond) } ?? m
        }
        var messages = byID.values.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }

        let cut = Set(a.messages.prefix(a.historyStart).map(\.id)).union(b.messages.prefix(b.historyStart).map(\.id))
        var start = (messages.lastIndex { cut.contains($0.id) } ?? -1) + 1
        if messages.count > maxMessages {
            let extra = messages.count - maxMessages
            dropped.formUnion(messages.prefix(extra).map(\.id))
            messages.removeFirst(extra)
            start = max(0, start - extra)
        }
        c.messages = messages
        c.historyStart = start
        c.droppedMessages = cappedTombstones(dropped)
        return c
    }

    private static func merge(_ a: Message, _ b: Message, preferringSecond: Bool) throws -> Message {
        guard a != b else { return a }



        let compatibleText = a.text == b.text || (preferringSecond && sameCards(a.cards, b.cards))
        let leftDay = a.excludedStudyDate ?? a.excludedActivities?.date
        let rightDay = b.excludedStudyDate ?? b.excludedActivities?.date
        let compatible = a.createdAt == b.createdAt && a.fromCoach == b.fromCoach && compatibleText
            && a.isNote == b.isNote && a.ownerText == b.ownerText && a.suggestions == b.suggestions
            && a.meals == b.meals && a.mealIDs == b.mealIDs && a.day == b.day && a.commands == b.commands
            && a.commandsDay == b.commandsDay && sameCards(a.actions, b.actions)
            && a.learned.map(\.noteID) == b.learned.map(\.noteID) && a.learned.map(\.text) == b.learned.map(\.text)


            && (a.answers == nil || b.answers == nil || a.answers == b.answers)
            && (leftDay == nil || rightDay == nil || leftDay == rightDay)
            && (a.excludedActivities == nil || b.excludedActivities == nil || a.excludedActivities == b.excludedActivities)
        guard compatible else {
            if preferringSecond {
                var chosen = b


                if a.fromCoach && b.fromCoach && !a.isNote && !b.isNote,
                   a.createdAt == b.createdAt, a.ownerText == b.ownerText,
                   a.answers == nil || b.answers == nil || a.answers == b.answers {


                    chosen.answers = b.answers ?? a.answers
                    preserveDecisions(from: a, in: &chosen)




                    let kept = CoachVisual.joined(.init(charts: a.charts ?? [:], conflicts: a.chartConflicts ?? []), text: a.text,
                                                  .init(charts: b.charts ?? [:], conflicts: b.chartConflicts ?? []), text: b.text, chosen: b.text,
                                                  ofCoachAnswer: a.selfStart != true && b.selfStart != true)
                    chosen.charts = kept.charts.isEmpty ? nil : kept.charts
                    chosen.chartConflicts = kept.conflicts.isEmpty ? nil : kept.conflicts
                    chosen.selfStart = a.selfStart == true || b.selfStart == true ? true : nil
                }
                return chosen
            }
            throw Problem.conflict("message")
        }
        var m = a
        if preferringSecond { m.text = b.text }
        m.answers = a.answers ?? b.answers



        let kept = CoachVisual.joined(.init(charts: a.charts ?? [:], conflicts: a.chartConflicts ?? []), text: a.text,
                                      .init(charts: b.charts ?? [:], conflicts: b.chartConflicts ?? []), text: b.text, chosen: m.text,
                                      ofCoachAnswer: m.fromCoach && !m.isNote && a.selfStart != true && b.selfStart != true)
        m.charts = kept.charts.isEmpty ? nil : kept.charts
        m.chartConflicts = kept.conflicts.isEmpty ? nil : kept.conflicts

        m.selfStart = a.selfStart == true || b.selfStart == true ? true : nil
        m.excludedStudyDate = a.excludedStudyDate ?? b.excludedStudyDate
        m.excludedActivities = a.excludedActivities ?? b.excludedActivities
        m.exclusionOrigin = [a.exclusionOrigin, b.exclusionOrigin].compactMap { $0 }.min()
        m.accepted = Array(Set(a.accepted).union(b.accepted)).sorted()
        m.mealsAdded = Array(Set(a.mealsAdded).union(b.mealsAdded)).sorted()
        m.dayApplied = a.dayApplied || b.dayApplied
        m.learned = zip(a.learned, b.learned).map { x, y in
            Learned(noteID: x.noteID, text: x.text, undone: x.undone || y.undone)
        }
        mergeLegacyDecisions(a, b, into: &m)
        switch (a.actions, b.actions) {
        case let (x?, y?): m.actions = zip(x, y).map { p, q in CoachActionCard.merged(p, q) ?? p }
        case let (x, y): m.actions = x ?? y
        }

        if let legacy = CoachActionCard.legacy(commands: m.commands, results: m.commandResults,
                                               dismissed: m.commandsDismissed, day: m.commandsDay),
           let cards = m.actions, cards.count == 1, let card = cards.first, card.id == legacy.id {
            m.actions = [CoachActionCard.merged(card, legacy) ?? card]
            m.mirrorUncertainResult()
        }
        return m
    }

    private static func preserveDecisions(from local: Message, in peer: inout Message) {
        let accepted = local.accepted.filter { i in
            local.suggestions.indices.contains(i) && peer.suggestions.indices.contains(i)
                && local.suggestions[i] == peer.suggestions[i]
        }
        peer.accepted = Set(peer.accepted + accepted).sorted()
        let added = local.mealsAdded.compactMap { i -> Int? in
            guard local.mealIDs.indices.contains(i), local.meals.indices.contains(i) else { return nil }
            let matches = peer.meals.indices.filter { j in
                peer.mealIDs.indices.contains(j) && peer.mealIDs[j] == local.mealIDs[i] && peer.meals[j] == local.meals[i]
            }
            if matches.contains(i) { return i }
            return matches.count == 1 ? matches.first : nil
        }
        peer.mealsAdded = Set(peer.mealsAdded + added).sorted()
        if local.day != nil && local.day == peer.day { peer.dayApplied = peer.dayApplied || local.dayApplied }
        for i in peer.learned.indices {
            let fact = peer.learned[i]
            if local.learned.contains(where: { $0.undone && $0.noteID == fact.noteID && $0.text == fact.text }) {
                peer.learned[i].undone = true
            }
        }
        if local.commands == peer.commands, local.commandsDay == peer.commandsDay {
            let original = peer
            mergeLegacyDecisions(local, original, into: &peer)
        }

        let decided = local.cards.filter { !$0.isPending }
        var cards = peer.cards
        var changed = false
        for i in cards.indices {
            guard let match = decided.first(where: { $0.hasSameOperations(as: cards[i]) }),
                  let joined = CoachActionCard.merged(match, cards[i]) else { continue }
            cards[i] = joined
            changed = true
        }
        if changed { peer.setCards(cards) }
        peer.mirrorUncertainResult()
    }

    private static func mergeLegacyDecisions(_ a: Message, _ b: Message, into m: inout Message) {




        switch (a.commandResults, b.commandResults) {
        case let (x?, y?):
            m.commandResults = zip(x, y).map { p, q in
                guard let p, let q else { return nil }
                if CoachActionCard.isUncertainReason(p) { return p }
                if CoachActionCard.isUncertainReason(q) { return q }
                return min(p, q)
            }
        case let (x?, nil): m.commandResults = x
        case let (nil, y?): m.commandResults = y
        case (nil, nil): m.commandResults = nil
        }
        m.commandsDismissed = m.commandResults == nil && (a.commandsDismissed || b.commandsDismissed)
    }



    private static func sameCards(_ a: [CoachActionCard]?, _ b: [CoachActionCard]?) -> Bool {
        guard let a, let b else { return true }
        return a.elementsEqual(b, by: { $0.hasSameOperations(as: $1) })
    }










    public func syncCopy(maxBytes: Int) throws -> Data? {
        var copy = self
        copy.currentID = nil


        func syncRow(_ row: Conversation) -> Conversation? {
            guard row.hasSyncContent else { return nil }
            guard row.messages.isEmpty else { return row }
            var copy = row
            copy.title = Self.untitled
            return copy
        }
        copy.conversations = conversations.compactMap { syncRow($0) }

        for c in copy.conversations.indices {
            for i in copy.conversations[c].messages.indices where copy.conversations[c].messages[i].hasLegacyCommands {
                copy.conversations[c].messages[i].mirrorUncertainResult()
            }
        }
        guard !copy.conversations.isEmpty || !copy.deletedConversations.isEmpty else { return nil }
        let data = try copy.encoded()
        guard data.count > maxBytes else { return data }





        let order = copy.conversations.flatMap(\.messages)
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
        func cut(_ k: Int) throws -> Data {
            let gone = Set(order.prefix(k).map(\.id))
            var trimmed = copy
            trimmed.conversations = copy.conversations.compactMap { c in
                var c = c
                c.historyStart = c.messages.prefix(c.historyStart).filter { !gone.contains($0.id) }.count
                c.messages.removeAll { gone.contains($0.id) }
                return syncRow(c)
            }
            return try trimmed.encoded()
        }


        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        var guess = 0, excess = data.count - maxBytes
        while excess > 0, guess < order.count {
            excess -= ((try? encoder.encode(order[guess]))?.count ?? 0) + 1
            guess += 1
        }
        var low = 0, high = guess
        var best: Data? = nil
        let first = try cut(high)
        if first.count <= maxBytes {
            best = first
        } else {
            low = high
            high = order.count
            let all = try cut(high)
            guard all.count <= maxBytes else { return all }
            best = all
        }
        while high - low > 1 {
            let mid = (low + high) / 2
            let attempt = try cut(mid)
            if attempt.count <= maxBytes { high = mid; best = attempt } else { low = mid }
        }
        return best ?? data
    }





    public static func syncUnion(_ local: Data, _ remote: Data, maxBytes: Int) -> Data? {
        guard let a = try? decode(local), let b = try? decode(remote), let joined = try? a.merged(with: b) else { return nil }
        return (try? joined.syncCopy(maxBytes: maxBytes)) ?? nil
    }



    public enum Problem: Error, Equatable {
        case damaged(String), tooLarge, newerSchema(Int)


        case conflict(String)
    }

    private struct Stored: Codable {
        var schemaVersion: Int
        var log: CoachChatLog
    }

    public func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let data = try encoder.encode(Stored(schemaVersion: Self.schemaVersion, log: self))
        guard data.count <= Self.maxEncodedBytes else { throw Problem.tooLarge }
        return data
    }



    public static func decode(_ data: Data) throws -> CoachChatLog {
        guard data.count <= maxEncodedBytes else { throw Problem.tooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        struct Version: Decodable { var schemaVersion: Int }
        guard let version = try? decoder.decode(Version.self, from: data) else { throw Problem.damaged("format") }
        guard version.schemaVersion <= schemaVersion else { throw Problem.newerSchema(version.schemaVersion) }
        guard version.schemaVersion >= 1, let stored = try? decoder.decode(Stored.self, from: data) else {
            throw Problem.damaged("format")
        }
        try stored.log.validate()
        return stored.log
    }


    public static func day(_ text: String) -> LocalDay? {
        let p = text.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return try? LocalDay(year: p[0], month: p[1], day: p[2])
    }

    public func validate() throws {
        guard conversations.count <= Self.maxMergedConversations else { throw Problem.damaged("conversations") }
        guard deletedConversations.count <= Self.maxTombstones, deletedConversations == Self.sortedIDs(deletedConversations),
              Set(deletedConversations).isDisjoint(with: conversations.map(\.id)) else { throw Problem.damaged("deleted") }
        guard Set(conversations.map(\.id)).count == conversations.count else { throw Problem.damaged("conversation id") }
        if let currentID { guard conversations.contains(where: { $0.id == currentID }) else { throw Problem.damaged("current") } }
        var messageIDs = Set<UUID>()
        for c in conversations {
            guard c.droppedMessages.count <= Self.maxTombstones, c.droppedMessages == Self.sortedIDs(c.droppedMessages),
                  Set(c.droppedMessages).isDisjoint(with: c.messages.map(\.id)) else { throw Problem.damaged("dropped") }
            guard c.messages.count <= Self.maxMessages, (0...c.messages.count).contains(c.historyStart),
                  !c.title.isEmpty, c.title.count <= Self.titleLength else { throw Problem.damaged("conversation") }
            for m in c.messages {
                guard messageIDs.insert(m.id).inserted else { throw Problem.damaged("message id") }
                guard m.text.count <= Self.maxTextLength, m.ownerText.count <= Self.maxTextLength,
                      m.mealIDs.count == m.meals.count,
                      m.accepted.allSatisfy({ m.suggestions.indices.contains($0) }),
                      m.mealsAdded.allSatisfy({ m.meals.indices.contains($0) }),
                      m.commands.count <= CoachCommand.limit,
                      m.commandResults.map({ $0.count == m.commands.count }) ?? true,
                      !(m.commandsDismissed && m.commandResults != nil) else { throw Problem.damaged("message") }
                if let origin = m.exclusionOrigin {
                    guard origin <= m.createdAt, m.excludedStudyDate != nil || m.excludedActivities != nil
                    else { throw Problem.damaged("exclusion origin") }
                }
                if let activities = m.excludedActivities {
                    guard activities.workout || activities.drums,
                          m.excludedStudyDate == nil || m.excludedStudyDate == activities.date
                    else { throw Problem.damaged("activities") }
                }
                if let d = m.excludedStudyDate ?? m.excludedActivities?.date {
                    guard m.fromCoach, m.day == nil, !m.dayApplied,
                          m.commands.isEmpty, m.actions?.isEmpty != false, m.suggestions.isEmpty,
                          m.meals.isEmpty, m.learned.isEmpty, Self.day(d)?.description == d
                    else { throw Problem.damaged("exclusion") }
                }
                if let d = m.commandsDay { guard Self.day(d)?.description == d else { throw Problem.damaged("day") } }
                if let cards = m.actions {
                    guard cards.count <= Self.maxCards, cards.allSatisfy(\.isValid),
                          Set(cards.map(\.id)).count == cards.count else { throw Problem.damaged("actions") }
                }
            }
        }
    }
}

extension CoachChatLog {

    public var holdsOwnerContent: Bool {
        !deletedConversations.isEmpty || conversations.contains(where: \.hasSyncContent)
    }






    public func joinedChoosing(_ other: CoachChatLog, setAside: (CoachChatLog) -> Bool) throws -> CoachChatLog {
        let chosen = try merged(with: other, preferringOther: true)
        let plain = try? merged(with: other, preferringOther: false)
        if plain != chosen {
            guard setAside(self) else { throw Problem.conflict("setAside") }
        }
        return chosen
    }
}

extension MemoryPilotState {

    public var holdsOwnerContent: Bool { self != MemoryPilotState() }
}
