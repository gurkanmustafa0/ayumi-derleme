import Foundation


extension StudyCatalog {
    public struct OutlineRow: Equatable, Sendable {
        public let topic: StudyTopicDraft
        public let depth: Int
    }


    public func outline(sourceID: UUID) -> [OutlineRow] {
        var rows: [OutlineRow] = []
        func walk(_ parent: UUID?, _ depth: Int) {
            for topic in children(sourceID: sourceID, parentID: parent) {
                rows.append(OutlineRow(topic: topic, depth: depth))
                walk(topic.id, depth + 1)
            }
        }
        walk(nil, 0)
        return rows
    }


    public func topicPath(_ topicID: UUID) -> [String]? {
        guard var current = topics.first(where: { $0.id == topicID }) else { return nil }
        var titles = [current.title]
        while let parent = current.parentID {
            guard let next = topics.first(where: { $0.id == parent }) else { return nil }
            titles.insert(next.title, at: 0)
            current = next
        }
        return titles
    }


    public func fullPath(topicID: UUID, separator: String = " › ") -> String? {
        guard let topic = topics.first(where: { $0.id == topicID }),
              let source = sources.first(where: { $0.id == topic.sourceID }),
              let titles = topicPath(topicID) else { return nil }
        return ([source.title] + titles).joined(separator: separator)
    }
}



public struct StudyContentsDraft: Equatable, Sendable {
    public enum Problem: Equatable, Sendable {
        case empty
        case firstLineIndented(line: Int)
        case skippedLevel(line: Int)

        case ambiguousIndent(line: Int)
        case emptyTitle(line: Int)
        case invalidPages(line: Int)
        case outsideBook(line: Int, bookPages: Int)
        case outsideParent(line: Int)
        case duplicateInPaste(line: Int, title: String)
        case alreadyExists(line: Int, title: String)
    }

    public struct Row: Equatable, Sendable {
        public let line: Int
        public let depth: Int
        public let title: String
        public let firstPage: Int?
        public let lastPage: Int?
    }

    public enum ApplyError: Error, Equatable, Sendable {
        case hasProblems, nothingToAdd, changedSincePreview, unknownSource, unknownParent
    }

    public let sourceID: UUID
    public let parentID: UUID?
    public let rows: [Row]
    public let problems: [Problem]

    public let overlapWarnings: [Int]
    fileprivate let basis: Int

    public var canApply: Bool { problems.isEmpty && !rows.isEmpty }



    public static func parse(_ text: String, sourceID: UUID, parentID: UUID? = nil,
                             in catalog: StudyCatalog) -> StudyContentsDraft {
        var rows: [Row] = []
        var problems: [Problem] = []
        let source = catalog.sources.first(where: { $0.id == sourceID })
        let existing = catalog.topics.filter { $0.sourceID == sourceID }
        var stack: [Int] = []
        var parents: [Int] = []
        var lineNumber = 0

        var baseRanges: [ClosedRange<Int>] = []
        var walk = parentID
        while let id = walk, let t = catalog.topics.first(where: { $0.id == id }) {
            if let f = t.firstPage, let l = t.lastPage { baseRanges.append(f...l) }
            walk = t.parentID
        }
        var ancestorRanges: [[ClosedRange<Int>]] = []
        for raw in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }) {
            lineNumber += 1
            let line = String(raw)
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            var indent = 0
            var body = Substring(line)
            while let c = body.first, c == " " || c == "\t" {
                indent += c == "\t" ? 4 : 1
                body = body.dropFirst()
            }
            var text = String(body).trimmingCharacters(in: .whitespaces)
            while let c = text.first, "-•*–".contains(c) {
                text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            let (title, first, last, pagesBad) = splitPages(text)

            var depth = 0
            if stack.isEmpty {
                if indent > 0 { problems.append(.firstLineIndented(line: lineNumber)) }
                stack = [indent]
            } else if indent > stack.last! {
                depth = stack.count
                stack.append(indent)
            } else {
                while stack.count > 1, indent < stack.last! { stack.removeLast() }
                depth = stack.count - 1
                if indent != stack.last! { problems.append(.ambiguousIndent(line: lineNumber)) }
            }
            if depth > parents.count { problems.append(.skippedLevel(line: lineNumber)); depth = parents.count }
            if title.isEmpty { problems.append(.emptyTitle(line: lineNumber)) }
            if pagesBad { problems.append(.invalidPages(line: lineNumber)) }
            if let f = first, let l = last, let count = source?.pageCount, l > count {
                problems.append(.outsideBook(line: lineNumber, bookPages: count)); _ = f
            }
            let row = Row(line: lineNumber, depth: depth, title: title, firstPage: first, lastPage: last)

            let inherited: [ClosedRange<Int>] = depth == 0 ? baseRanges : ancestorRanges[parents[depth - 1]]
            if let f = first, let l = last, inherited.contains(where: { f < $0.lowerBound || l > $0.upperBound }) {
                problems.append(.outsideParent(line: lineNumber))
            }
            var own = inherited
            if let f = first, let l = last, f <= l { own.append(f...l) }
            ancestorRanges.append(own)
            if parents.count > depth { parents.removeSubrange(depth...) }
            parents.append(rows.count)
            rows.append(row)
        }
        if rows.isEmpty { problems.append(.empty) }

        func key(_ s: String) -> String {
            s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr"))
                .trimmingCharacters(in: .whitespaces)
        }
        var seen: [String: Int] = [:]
        var parentOf: [Int] = []
        var chain: [Int] = []
        for (i, row) in rows.enumerated() {
            if chain.count > row.depth { chain.removeSubrange(row.depth...) }
            parentOf.append(row.depth == 0 ? -1 : (chain.last ?? -1))
            chain.append(i)
        }
        for (i, row) in rows.enumerated() where !row.title.isEmpty {
            let k = "\(parentOf[i])|" + key(row.title)
            if seen[k] != nil { problems.append(.duplicateInPaste(line: row.line, title: row.title)) }
            seen[k] = i
            if row.depth == 0, existing.contains(where: { $0.parentID == parentID && key($0.title) == key(row.title) }) {
                problems.append(.alreadyExists(line: row.line, title: row.title))
            }
        }

        var warnings: [Int] = []
        for i in rows.indices {
            guard let f = rows[i].firstPage, let l = rows[i].lastPage else { continue }
            for j in rows.indices where j > i && parentOf[j] == parentOf[i] && rows[j].depth == rows[i].depth {
                if let f2 = rows[j].firstPage, let l2 = rows[j].lastPage, f <= l2 && f2 <= l { warnings.append(rows[j].line) }
            }
        }
        for row in rows where row.depth == 0 {
            guard let f = row.firstPage, let l = row.lastPage else { continue }
            let clash = existing.contains { old in
                guard old.parentID == parentID, let of = old.firstPage, let ol = old.lastPage else { return false }
                return f <= ol && of <= l
            }
            if clash, !warnings.contains(row.line) { warnings.append(row.line) }
        }
        return StudyContentsDraft(sourceID: sourceID, parentID: parentID, rows: rows, problems: problems,
                                  overlapWarnings: warnings, basis: fingerprint(catalog))
    }


    public func applied(to catalog: StudyCatalog, makeID: () -> UUID = { UUID() }) throws -> StudyCatalog {
        guard problems.isEmpty else { throw ApplyError.hasProblems }
        guard !rows.isEmpty else { throw ApplyError.nothingToAdd }
        guard StudyContentsDraft.fingerprint(catalog) == basis else { throw ApplyError.changedSincePreview }
        guard catalog.sources.contains(where: { $0.id == sourceID }) else { throw ApplyError.unknownSource }
        if let parentID, !catalog.topics.contains(where: { $0.id == parentID && $0.sourceID == sourceID }) {
            throw ApplyError.unknownParent
        }
        var added: [StudyTopicDraft] = []
        var chain: [UUID] = []
        for row in rows {
            if chain.count > row.depth { chain.removeSubrange(row.depth...) }
            let parent: UUID? = row.depth == 0 ? parentID : chain.last
            let id = makeID()
            added.append(StudyTopicDraft(id: id, sourceID: sourceID, parentID: parent, title: row.title,
                                         firstPage: row.firstPage, lastPage: row.lastPage))
            chain.append(id)
        }
        return try StudyCatalog(sources: catalog.sources, topics: catalog.topics + added)
    }

    private static func fingerprint(_ catalog: StudyCatalog) -> Int {
        var h = Hasher()
        for t in catalog.topics { h.combine(t.id); h.combine(t.title); h.combine(t.firstPage); h.combine(t.lastPage); h.combine(t.parentID) }
        for s in catalog.sources { h.combine(s.id); h.combine(s.pageCount) }
        return h.finalize()
    }



    private static func splitPages(_ text: String) -> (String, Int?, Int?, Bool) {
        let plain = text.trimmingCharacters(in: .whitespaces)
        var head = plain
        var inner: String? = nil
        if plain.hasSuffix(")"), let open = plain.lastIndex(of: "(") {
            let body = String(plain[plain.index(after: open)..<plain.index(before: plain.endIndex)])
            if body.contains(where: { $0.isNumber }) && body.allSatisfy({ $0.isNumber || "-–—sS. ".contains($0) }) {
                inner = body; head = String(plain[..<open])
            }
        }
        if inner == nil {

            var chars = Array(plain)
            var end = chars.count
            func digits() -> String { var d = ""; while end > 0, chars[end - 1].isNumber { d = String(chars[end - 1]) + d; end -= 1 }; return d }
            func spaces() { while end > 0, chars[end - 1] == " " { end -= 1 } }
            let l = digits()
            guard !l.isEmpty else { return (plain, nil, nil, false) }
            spaces()
            guard end > 0, "-–—".contains(chars[end - 1]) else { return (plain, nil, nil, false) }
            end -= 1; spaces()
            let f = digits()
            guard !f.isEmpty else { return (plain, nil, nil, false) }
            head = String(chars[0..<end]); chars = []
            inner = f + "-" + l
        }
        head = head.trimmingCharacters(in: .whitespaces)
        for prefix in ["sayfa", "s.", "p."] where head.lowercased().hasSuffix(prefix) {
            head = String(head.dropLast(prefix.count)).trimmingCharacters(in: .whitespaces); break
        }
        while let c = head.last, ".:,·…".contains(c) { head = String(head.dropLast()).trimmingCharacters(in: .whitespaces) }
        let nums = inner!.split(whereSeparator: { "-–—sS. ".contains($0) }).compactMap { Int($0) }
        guard nums.count == 2, nums[0] >= 1, nums[1] >= nums[0] else { return (head, nil, nil, true) }
        return (head, nums[0], nums[1], false)
    }
}
