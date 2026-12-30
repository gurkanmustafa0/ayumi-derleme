import Foundation
import SharedKernel




public struct Thought: Codable, Equatable, Sendable, Identifiable {
    public enum Turn: String, Codable, Sendable {
        case task, reminder, card, done
        public var title: String {
            switch self {
            case .task: "görev oldu"
            case .reminder: "hatırlatma oldu"
            case .card: "tekrar sorusu oldu"
            case .done: "tamam"
            }
        }
    }
    public var id: UUID
    public var day: String
    public var text: String
    public var turn: Turn?


    public var gone: Bool?

    public var kept: String?

    public var keptBy: String?
    static let all = "all"
    static let goneText = "Silinen not"

    static func answers(_ a: Thought, _ b: Thought, base: Thought?) -> [String] {
        [a, b].compactMap { $0.keptBy != base?.keptBy || $0.kept != base?.kept ? $0.kept : nil }
    }
    public init(id: UUID, day: LocalDay, text: String, turn: Turn? = nil) { self.id = id; self.day = day.description; self.text = text; self.turn = turn }

    public static let limit = 500

    static let kept = 200


    public static func clean(_ text: String) -> String? {
        let t = String(text.unicodeScalars.map { $0.properties.generalCategory == .control ? " " : Character($0) }).trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : String(t.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
    }


    public func title(_ limit: Int) -> String {
        guard text.count > limit else { return text }
        let head = text.prefix(limit - 1)
        return String(head[..<(head.lastIndex(of: " ") ?? head.endIndex)]) + "…"
    }
}






public struct ThoughtFormReceipt<Input: Equatable>: Equatable {
    public enum Retry: Equatable { case first, closeOnly, refuse }
    public let note: UUID
    public let input: Input
    public let confirmed: Bool
    public init(note: UUID, input: Input, confirmed: Bool) {
        self.note = note; self.input = input; self.confirmed = confirmed
    }
    public static func retry(_ previous: Self?, note: UUID, input: Input) -> Retry {
        guard let previous, previous.note == note else { return .first }
        return previous.confirmed && previous.input == input ? .closeOnly : .refuse
    }
}







public struct ThoughtFormBase<Life: Equatable, Cards: Equatable>: Equatable {
    public struct Trace: Equatable {
        public let life: Life, cards: Cards
        public init(life: Life, cards: Cards) { self.life = life; self.cards = cards }
    }

    public let opened: Trace?
    public init(_ opened: Trace?) { self.opened = opened }

    public func allows(_ now: Trace, agreed: Trace? = nil) -> Bool { opened == now || agreed == now }
}




public struct ThoughtOutputs: Equatable, Sendable {
    public let reminders: Set<UUID>?
    public let cards: Set<UUID>?
    public init(reminders: Set<UUID>?, cards: Set<UUID>?) { self.reminders = reminders; self.cards = cards }


    public var unknown: String? {
        let which = [reminders == nil ? "Yaşam" : nil, cards == nil ? "TUS" : nil].compactMap { $0 }
        return which.isEmpty ? nil : which.joined(separator: " ve ") + " kayıtları şu an okunamıyor; bu nottan orada bir şey yapılmış olabilir. Hiçbir şey değişmedi. Biraz sonra yeniden dene."
    }
}

extension CoachPilotState {
    public var openThoughts: [Thought] { (memory?.thoughts ?? []).filter { $0.turn == nil && $0.gone != true }.reversed() }
    public var closedThoughts: [Thought] { Array((memory?.thoughts ?? []).filter { $0.turn != nil && $0.gone != true }.reversed().prefix(20)) }

    @discardableResult
    public mutating func addThought(_ text: String, id: UUID, on day: LocalDay, operationID: OperationID) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue), let text = Thought.clean(text), !(memory?.thoughts ?? []).contains(where: { $0.id == id }) else { return false }
        setThoughts((memory?.thoughts ?? []) + [Thought(id: id, day: day, text: text)])
        remember(operationID)
        return true
    }

    @discardableResult
    public mutating func editThought(_ id: UUID, text: String? = nil, turn: Thought.Turn?? = nil, operationID: OperationID) -> Bool {
        var all = memory?.thoughts ?? []
        guard !appliedOperations.contains(operationID.rawValue), let i = all.firstIndex(where: { $0.id == id }), all[i].gone != true else { return false }
        if let text { guard let t = Thought.clean(text) else { return false }; all[i].text = t }
        if let turn {


            guard all[i].turn == nil || (all[i].turn == .done && turn == nil) else { return false }
            all[i].turn = turn
        }
        guard all[i] != memory?.thoughts?[i] else { return false }
        setThoughts(all)
        remember(operationID)
        return true
    }





    @discardableResult
    public mutating func turnThoughtIntoTask(_ id: UUID, operationID: OperationID, _ make: (inout CoachPilotState) throws -> Bool) rethrows -> Bool {
        guard !appliedOperations.contains(operationID.rawValue), openThoughts.contains(where: { $0.id == id }) else { return false }
        var copy = self
        guard try make(&copy), copy.editThought(id, turn: .some(.task), operationID: operationID) else { return false }
        copy.showThoughtLeftovers(since: self)
        self = copy
        return true
    }





    @discardableResult
    public mutating func removeThought(_ id: UUID, _ outputs: ThoughtOutputs, operationID: OperationID) -> Bool {
        guard outputs.unknown == nil else { return false }
        return removeThought(id, made: outputs.cards?.contains(id) == true ? .card : outputs.reminders?.contains(id) == true ? .reminder : nil, operationID: operationID)
    }

    @discardableResult
    mutating func removeThought(_ id: UUID, made: Thought.Turn? = nil, operationID: OperationID) -> Bool {
        let all = memory?.thoughts ?? []
        guard !appliedOperations.contains(operationID.rawValue), all.contains(where: { $0.id == id }) else { return false }
        setThoughts(all.compactMap { t in
            guard t.id == id else { return t }
            guard let turn = t.turn.flatMap({ $0 == .done ? nil : $0 }) ?? made, t.gone != true else { return nil }
            var left = t
            left.turn = turn
            left.text = Thought.goneText; left.gone = true
            return left
        })
        remember(operationID)
        return true
    }



    static func isWork(_ task: UUID, of id: UUID) -> Bool { LessonChain.key(task) == LessonChain.key(id) || AheadPlan.sameLine(task, DayIntent.aheadTaskID(id)) }



    public func hasThoughtWork(_ id: UUID, today: LocalDay) -> Bool {
        !openThoughtWork(id, today: today).isEmpty || unfinished(before: today).contains { Self.isWork($0.task.id, of: id) }
    }


    func openThoughtWork(_ id: UUID, today: LocalDay) -> [LocalDay] {
        days.compactMap { key, r -> LocalDay? in
            guard let d = try? Self.day(fromKey: key), d >= today else { return nil }
            let done = Set(r.completed.map(\.taskID)), marked = Set((r.fixedMarks ?? [:]).keys)
            return r.tasks.contains { Self.isWork($0.id, of: id) && !done.contains($0.id) } || r.fixed.contains { Self.isWork($0.id, of: id) && !marked.contains($0.id.uuidString) } ? d : nil
        }.sorted()
    }






    public func thoughtRefusal(_ id: UUID, _ kind: Thought.Turn, today: LocalDay, _ outputs: ThoughtOutputs) -> String? {
        if let unknown = outputs.unknown { return unknown }
        let reminders = outputs.reminders ?? [], cards = outputs.cards ?? []
        guard let t = memory?.thoughts?.first(where: { $0.id == id }), t.gone != true else { return "Bu not bu arada silinmiş. Hiçbir şey yazılmadı." }
        if let turn = t.turn { return "Bu not bu arada " + (turn == .done ? "kapatılmış" : turn.title) + ". İkinci bir kayıt yazılmadı." }
        let there: [(Thought.Turn, Bool)] = [(.task, hasThoughtWork(id, today: today)), (.reminder, reminders.contains(id)), (.card, cards.contains(id))]
        if let other = there.first(where: { $0.1 && $0.0 != kind })?.0 { return "Bu not zaten " + other.title + ". İkinci bir kayıt yazılmadı." }
        return nil
    }



    public struct ThoughtDouble: Equatable, Sendable, Identifiable {
        public let thought: Thought
        public let kinds: [Thought.Turn]
        public var id: UUID { thought.id }
    }


    public func thoughtDoubles(today: LocalDay, _ outputs: ThoughtOutputs) -> [ThoughtDouble] {
        guard let reminders = outputs.reminders, let cards = outputs.cards else { return [] }
        return (memory?.thoughts ?? []).compactMap { t in

            guard t.kept != Thought.all, reminders.contains(t.id) || cards.contains(t.id) else { return nil }
            var kinds: [Thought.Turn] = []
            if hasThoughtWork(t.id, today: today) { kinds.append(.task) }
            if reminders.contains(t.id) { kinds.append(.reminder) }
            if cards.contains(t.id) { kinds.append(.card) }
            return kinds.count > 1 ? .init(thought: t, kinds: kinds) : nil
        }
    }





    @discardableResult
    public mutating func settleThought(_ id: UUID, keep: Thought.Turn?, words: String = "", today: LocalDay, operationID: OperationID) -> Bool {
        var all = memory?.thoughts ?? []
        guard !appliedOperations.contains(operationID.rawValue), let i = all.firstIndex(where: { $0.id == id }) else { return false }
        all[i].keptBy = operationID.rawValue.uuidString
        if let keep {
            all[i].turn = keep
            all[i].kept = keep.rawValue
            if all[i].gone == true, let t = Thought.clean(words) { all[i].text = t }
            for d in keep == .task ? [] : openThoughtWork(id, today: today) {
                let done = Set(record(for: d).completed.map(\.taskID))
                _ = change(d, OperationID(UUID())) { r in
                    for t in r.tasks.map(\.id) + r.fixed.map(\.id) where Self.isWork(t, of: id) && !done.contains(t) { Self.clear(t, in: &r) }
                }
            }

            if keep != .task {
                hideThoughtLeftovers(id, today: today)
            }
        } else { all[i].kept = Thought.all }
        setThoughts(all)
        remember(operationID)
        return true
    }



    private mutating func hideThoughtLeftovers(_ id: UUID, today: LocalDay) {
        let finished = Set(days.values.flatMap { $0.completed.map(\.taskID) })
        var map = leftoversDismissed ?? [:]
        for back in 1...Self.leftoverDays {
            guard let d = try? today.adding(days: -back), let r = days[d.description] else { continue }
            let mine = r.tasks.map(\.id).filter { Self.isWork($0, of: id) && !finished.contains($0) }
            if !mine.isEmpty { map[d.description] = Set((map[d.description] ?? []) + mine.map(\.uuidString)).sorted() }
        }
        leftoversDismissed = map.isEmpty ? nil : map
    }




    private mutating func showThoughtLeftovers(since old: CoachPilotState) {
        guard let was = leftoversDismissed else { return }
        let new = Set(days.flatMap { key, r in Set(r.tasks.map(\.id)).subtracting((old.days[key]?.tasks ?? []).map(\.id)).map(\.uuidString) })
        let map = was.mapValues { ids in ids.filter { !new.contains($0) } }.filter { !$0.value.isEmpty }
        leftoversDismissed = map.isEmpty ? nil : map
    }

    private mutating func setThoughts(_ list: [Thought]) {
        var all = list, over = list.count { $0.gone != true } - Thought.kept
        if over > 0 { all.removeAll { t in guard over > 0, t.turn != nil, t.gone != true else { return false }; over -= 1; return true } }

        var traces = all.count { $0.gone == true } - Thought.kept
        if traces > 0 { all.removeAll { t in guard traces > 0, t.gone == true else { return false }; traces -= 1; return true } }
        var m = memory ?? CoachMemory()
        m.thoughts = all.isEmpty ? nil : all
        memory = m.isEmpty ? nil : m
    }


    public var thoughtLines: [String] {
        let open = openThoughts
        return open.isEmpty ? [] : ["Aklıma geldi notları (\(open.count) açık): " + open.prefix(5).map { "\"" + $0.title(80) + "\"" }.joined(separator: ", ")]
    }
}
