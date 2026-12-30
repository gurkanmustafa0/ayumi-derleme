import Foundation
import SharedKernel






public enum WorkCode {
    public static func code(_ id: UUID) -> String {
        let u = LessonChain.key(id).uuid
        var hash: UInt32 = 2_166_136_261
        for b in [u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7, u.8, u.9, u.10, u.11, u.12, u.13, u.14, u.15] {
            hash = (hash ^ UInt32(b)) &* 16_777_619
        }
        return "#" + String(format: "%05x", (hash ^ (hash >> 20)) & 0xFFFFF)
    }


    public static func partIDs(_ count: Int, origin: UUID = UUID()) -> [UUID] {
        guard count > 1 else { return [origin] }
        return (0..<count).map { LessonChain.pieceID(origin, $0) }.sorted { $0.uuidString < $1.uuidString }
    }


    public static func split(_ text: String) -> (title: String, code: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let mark = t.lastIndex(of: "#") else { return (t, nil) }
        let tail = t[t.index(after: mark)...].lowercased()
        guard tail.count == 5, tail.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return (t, nil) }
        return (t[..<mark].trimmingCharacters(in: .whitespacesAndNewlines), "#" + tail)
    }



    public static func named(_ text: String, in tasks: [CoachPilotState.TaskRecord]) -> [CoachPilotState.TaskRecord] {
        let (title, code) = split(text)
        if let code {
            let hit = tasks.filter { Self.code($0.id) == code }

            return Set(hit.map { LessonChain.key($0.id) }).count == 1 ? hit : []
        }
        let key = TaskShaping.matchKey(title)
        return tasks.filter { TaskShaping.matchKey($0.title) == key }
    }



    public static func lines(_ tasks: [CoachPilotState.TaskRecord], done: Set<UUID>, shown: Set<UUID>, codes: Bool) -> [String] {
        var order: [UUID] = [], jobs: [UUID: [CoachPilotState.TaskRecord]] = [:]
        for t in tasks where !done.contains(t.id) {
            let k = codes ? LessonChain.key(t.id) : t.id
            if jobs[k] == nil { order.append(k) }
            jobs[k, default: []].append(t)
        }
        let open = order.compactMap { jobs[$0] }.map { parts -> String in
            let minutes = TodayText.duration(parts.reduce(0) { $0 + $1.minutes })
            let extra = (parts.count > 1 ? ", \(parts.count) parça" : "") + (parts[0].untimed == true ? ", saatsiz" : "")
            return "Listede: \(parts[0].title) (\(minutes)\(extra))" + (codes ? " " + code(parts[0].id) : "")
        }
        return open + tasks.filter { done.contains($0.id) && !shown.contains($0.id) }.map { "Bitti: \($0.title)" }
    }
}



public enum UntimedWork {

    public static let mark = "(saatsiz)"

    public static func split(_ title: String) -> (title: String, untimed: Bool) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard TaskShaping.fold(t).hasSuffix(mark) else { return (t, false) }
        let name = t.dropLast(mark.count).trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? (t, false) : (name, true)
    }


    public static func asked(_ ownerText: String?) -> Bool {
        guard let ownerText else { return false }
        let w = TaskShaping.words(ownerText)
        if w.contains(where: { $0 == "saatsiz" }) { return true }
        return zip(w, w.dropFirst()).contains { ["saat", "saati", "saatini", "saatleri"].contains($0) && ["koyma", "yazma", "verme", "belirtme", "ekleme"].contains($1) }
    }
}




public enum DayEnd {

    public static let latest = 36 * 60



    public static func minute(_ clock: Int) -> Int { clock <= 12 * 60 ? clock + 24 * 60 : clock }



    static func names(_ title: String) -> Bool { ["gun bitisi", "gunun bitisi"].contains(TaskShaping.matchKey(title)) }





    public static func said(_ ownerText: String?, now: Int) -> Int? {
        guard let ownerText else { return nil }
        guard !ownerText.contains(where: { "?“”\"".contains($0) }) else { return nil }
        var text = TaskShaping.fold(ownerText)
        for (i, hour) in ["bire", "ikiye", "uce", "dorde", "bese", "altiya", "yediye", "sekize", "dokuza", "ona", "on bire", "on ikiye"].enumerated() {
            for prefix in ["gece", "sabah"] {
                text = text.replacingOccurrences(of: "\(prefix) \(hour) kadar", with: "\(prefix) \(i + 1)'e kadar")
            }
        }
        guard let match = text.range(of: #"(sabah|gece)( saat)? [0-9]{1,2}([:.][0-9]{2})?[’' ]*(y?[ea]) kadar"#, options: .regularExpression)
        else { return nil }
        func words(_ s: Substring) -> [String] { s.split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let after = text[match.upperBound...].prefix { !",.;!?\n".contains($0) }
        let before = text[..<match.lowerBound].split(omittingEmptySubsequences: false) { ",.;!?\n".contains($0) }.last ?? ""
        let near = words(after).isEmpty ? Array(words(before).suffix(3)) : Array(words(after).prefix(4))
        func works(_ w: String) -> Bool { ["calis", "ders", "ayakta", "uyanik", "tus", "uyumay", "uyumam"].contains { w.hasPrefix($0) } }
        func past(_ w: String) -> Bool {
            ["calist", "calismis", "calismayaca", "calismiyo", "ayaktayd", "uyaniktim", "yaptim", "yapmad", "yok", "uyu"].contains { w.hasPrefix($0) } && !["uyumay", "uyumam"].contains { w.hasPrefix($0) }
        }
        guard near.contains(where: works), !near.contains(where: past),
              !near.contains(where: { ["mi", "mu", "demedim", "olmaz", "calisamam", "calismam"].contains($0) }) else { return nil }
        let lead = words(before[...]).last
        if lead == "dun" || (lead == "yarin" && text[match].hasPrefix("sabah")) { return nil }
        if text[match].hasPrefix("sabah"), now < 18 * 60, !words(text[...]).contains("gece") { return nil }
        let numbers = text[match].split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard let h = numbers.first, (0...12).contains(h), case let m = numbers.count > 1 ? numbers[1] : 0, m < 60 else { return nil }
        return minute((h == 12 ? 0 : h) * 60 + m)
    }
}

extension CoachPilotState {


    public func windowEnd(on day: LocalDay) -> Int {
        max(settings.windowEnd, min(record(for: day).until ?? 0, MinuteRange.maxEnd))
    }


    public func studyEnd(on day: LocalDay) -> Int {
        max(Self.studyLatestEnd, min(record(for: day).until ?? 0, MinuteRange.maxEnd))
    }



    @discardableResult
    public mutating func setUntil(_ minute: Int?, on day: LocalDay, operationID: OperationID) throws -> Bool {
        if let minute, !(settings.windowStart + 1...DayEnd.latest).contains(minute) { throw CoachPilotError.invalidRecord("until") }
        guard record(for: day).until != minute else { return false }
        return change(day, operationID) { $0.until = minute }
    }



    @discardableResult
    public mutating func setUntimed(_ ids: Set<UUID>, _ untimed: Bool, on day: LocalDay, operationID: OperationID) -> Bool {
        let done = Set(record(for: day).completed.map(\.taskID))
        let hit = record(for: day).tasks.filter { ids.contains($0.id) && !done.contains($0.id) && ($0.untimed == true) != untimed }.map(\.id)
        guard !hit.isEmpty else { return false }
        return change(day, operationID) { r in
            for i in r.tasks.indices where hit.contains(r.tasks[i].id) { r.tasks[i].untimed = untimed ? true : nil }
            if untimed { r.locks.removeAll { hit.contains($0.taskID) } }
        }
    }



    @discardableResult
    public mutating func resizeJob(_ ids: Set<UUID>, to minutes: Int, on day: LocalDay, timed: Bool = false,
                                   operationID: OperationID) throws -> Bool {
        guard (5...720).contains(minutes) else { throw CoachPilotError.invalidTask("minutes") }
        let r = record(for: day)

        let held = Set(r.completed.map(\.taskID) + (timed ? [] : r.locks.map(\.taskID)))
        let open = r.tasks.filter { ids.contains($0.id) && !held.contains($0.id) }
        guard !open.isEmpty else { throw CoachPilotError.unknownTask }
        let cut = JobResize(open, to: minutes, used: Set(r.tasks.map(\.id)))
        guard !cut.isEmpty else { return false }
        let fixedNow = fixedBlocks(on: day)
        return change(day, operationID) { r in
            r.tasks.removeAll { cut.dropped.contains($0.id) }
            for i in r.tasks.indices { if let m = cut.minutes[r.tasks[i].id] { r.tasks[i].minutes = m } }
            r.tasks.append(contentsOf: cut.added)
            guard timed else { return }
            r.locks.removeAll { cut.dropped.contains($0.taskID) }
            for i in r.locks.indices { if let m = cut.minutes[r.locks[i].taskID] { r.locks[i].end = r.locks[i].start + m } }

            let fixed = fixedNow.map { ($0.start, $0.end) }
            let clash = r.locks.filter { l in
                cut.minutes[l.taskID] != nil && (l.end > MinuteRange.maxEnd || fixed.contains { l.start < $0.1 && $0.0 < l.end }
                    || r.locks.contains { $0.taskID != l.taskID && l.start < $0.end && $0.start < l.end })
            }.map(\.taskID)
            r.locks.removeAll { clash.contains($0.taskID) }
        }
    }
}


struct JobResize: Equatable, Sendable {

    var minutes: [UUID: Int] = [:]
    var dropped: [UUID] = []
    var added: [CoachPilotState.TaskRecord] = []
    var isEmpty: Bool { minutes.isEmpty && dropped.isEmpty && added.isEmpty }

    init(_ open: [CoachPilotState.TaskRecord], to total: Int, used: Set<UUID>) {
        guard let first = open.first, open.reduce(0, { $0 + $1.minutes }) != total else { return }
        let parts = first.module == Codes.module(.study) && open.count + total > 1 && (open.count > 1 || total > first.minutes)
            ? TaskShaping.blocks(for: total) : [total]
        for (i, t) in open.enumerated() {
            guard i < parts.count else { dropped.append(t.id); continue }
            if t.minutes != parts[i] { minutes[t.id] = parts[i] }
        }
        var ids = used
        for m in parts.dropFirst(open.count) {
            var t = first
            t.id = LessonChain.nextPiece(of: first.id, avoiding: ids)
            t.minutes = m
            ids.insert(t.id)
            added.append(t)
        }
    }
}
