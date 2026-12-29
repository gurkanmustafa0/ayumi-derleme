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

extension CoachPilotState {
    public var openThoughts: [Thought] { (memory?.thoughts ?? []).filter { $0.turn == nil }.reversed() }
    public var closedThoughts: [Thought] { Array((memory?.thoughts ?? []).filter { $0.turn != nil }.reversed().prefix(20)) }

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
        guard !appliedOperations.contains(operationID.rawValue), let i = all.firstIndex(where: { $0.id == id }) else { return false }
        if let text { guard let t = Thought.clean(text) else { return false }; all[i].text = t }
        if let turn { all[i].turn = turn }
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
        self = copy
        return true
    }

    @discardableResult
    public mutating func removeThought(_ id: UUID, operationID: OperationID) -> Bool {
        let all = memory?.thoughts ?? []
        guard !appliedOperations.contains(operationID.rawValue), all.contains(where: { $0.id == id }) else { return false }
        setThoughts(all.filter { $0.id != id })
        remember(operationID)
        return true
    }

    private mutating func setThoughts(_ list: [Thought]) {
        var all = list, over = list.count - Thought.kept
        if over > 0 { all.removeAll { t in guard over > 0, t.turn != nil else { return false }; over -= 1; return true } }
        var m = memory ?? CoachMemory()
        m.thoughts = all.isEmpty ? nil : all
        memory = m.isEmpty ? nil : m
    }


    public var thoughtLines: [String] {
        let open = openThoughts
        return open.isEmpty ? [] : ["Aklıma geldi notları (\(open.count) açık): " + open.prefix(5).map { "\"" + $0.title(80) + "\"" }.joined(separator: ", ")]
    }
}
