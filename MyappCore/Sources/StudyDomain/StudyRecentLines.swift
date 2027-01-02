import Foundation
import SharedKernel






public enum StudyRecentLines {
    public static let noteLimit = 80

    public static func lines(records: [StudyWorkRecord], catalog: StudyCatalog, endingOn day: LocalDay,
                             days: Int = 7, limit: Int = 60) -> [String] {
        guard days > 0, limit > 0, let first = try? day.adding(days: -(days - 1)) else { return [] }
        let sources = Dictionary(catalog.sources.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let topics = Dictionary(catalog.topics.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        let recent = records.enumerated()
            .filter { $0.element.day >= first && $0.element.day <= day }
            .sorted { $0.element.day != $1.element.day ? $0.element.day > $1.element.day : $0.offset < $1.offset }
            .map(\.element)
        return recent.prefix(limit).map { r in
            var parts = [r.day.description]
            if let s = sources[r.sourceID.rawValue] {
                let title = clean(s.title), course = clean(s.course)
                parts.append(title.localizedCaseInsensitiveContains(course) ? title : course + " · " + title)
            } else if MockExams.isBookless(r) {
                parts.append(MockExams.noteMark)
            } else if UnassignedStudy.isUnassigned(r.sourceID.rawValue) {
                parts.append("kitap atanmadı")
            } else {
                parts.append("(silinmiş kaynak)")
            }
            if let id = r.topicID?.rawValue, let t = topics[id] { parts[parts.count - 1] += " › " + clean(t.title) }
            if let p = r.pages { parts.append(p.first == p.last ? "s. \(p.first)" : "s. \(p.first)–\(p.last)") }
            if let seconds = r.totalSeconds, seconds >= 60 { parts.append(duration(seconds)) }
            if let q = r.questions { parts.append("soru \(q.correct) doğru, \(q.incorrect) yanlış, \(q.blank) boş") }
            let note = clean(r.note)
            if !note.isEmpty { parts.append("not: " + String(note.prefix(noteLimit))) }
            return parts.joined(separator: " · ")
        }
    }






    public static func dayLines(records: [StudyWorkRecord], catalog: StudyCatalog, on day: LocalDay) -> [String] {
        let sources = Dictionary(catalog.sources.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let topics = Dictionary(catalog.topics.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        struct Key: Hashable { let source: UUID; let topic: UUID?; let exam: Bool }
        var order: [Key] = [], groups: [Key: [StudyWorkRecord]] = [:]
        for r in records where r.day == day {
            let key = Key(source: r.sourceID.rawValue, topic: r.topicID?.rawValue, exam: MockExams.isBookless(r))
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(r)
        }
        return order.map { key in
            let rows = groups[key] ?? []
            var name: String
            if let s = sources[key.source] {
                let title = clean(s.title), course = clean(s.course)
                name = title.localizedCaseInsensitiveContains(course) ? title : course + " · " + title
            } else if key.exam {
                name = MockExams.noteMark
            } else if UnassignedStudy.isUnassigned(key.source) {
                name = "kitap atanmadı"
            } else {
                name = "(silinmiş kaynak)"
            }
            if let id = key.topic, let t = topics[id] { name += " › " + clean(t.title) }
            var parts = [name]
            var pages: [String] = []
            for p in rows.compactMap(\.pages) {
                let text = p.first == p.last ? "\(p.first)" : "\(p.first)–\(p.last)"
                if !pages.contains(text) { pages.append(text) }
            }
            if !pages.isEmpty { parts.append("s. " + pages.joined(separator: ", ")) }


            let seconds = rows.compactMap(\.totalSeconds).reduce(0, +)
            if !seconds.isFinite || seconds < 0 || seconds >= 366 * 86_400 {
                parts.append("süre doğrulanamadı")
            } else if seconds >= 60 {
                let minutes = Int((seconds / 60).rounded(.down)), h = minutes / 60, m = minutes % 60
                parts.append(h == 0 ? "\(m) dk" : (m == 0 ? "\(h) sa" : "\(h) sa \(m) dk"))
            } else if seconds > 0 {

                parts.append("1 dk'dan az")
            }
            let asked = rows.compactMap(\.questions)
            if !asked.isEmpty {
                func sum(_ values: [Int]) -> Int? {
                    var total = 0
                    for v in values {
                        let (next, overflow) = total.addingReportingOverflow(v)
                        if overflow { return nil }
                        total = next
                    }
                    return total
                }
                if let c = sum(asked.map(\.correct)), let i = sum(asked.map(\.incorrect)), let b = sum(asked.map(\.blank)) {
                    parts.append("soru \(c) doğru, \(i) yanlış, \(b) boş")
                } else {
                    parts.append("soru sayısı doğrulanamadı")
                }
            }
            var notes: [String] = []
            for note in rows.map({ clean($0.note) }) where !note.isEmpty && !notes.contains(note) { notes.append(note) }
            if !notes.isEmpty { parts.append("not: " + String(notes.joined(separator: "; ").prefix(noteLimit))) }
            return parts.joined(separator: " · ")
        }
    }


    public static func lines(workspace: PilotStudyWorkspace, endingOn day: LocalDay, days: Int = 7, limit: Int = 60) -> [String] {
        guard let projection = try? workspace.journal.projection() else { return [] }
        return lines(records: projection.records, catalog: workspace.journal.catalog, endingOn: day, days: days, limit: limit)
    }

    static func clean(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        let h = minutes / 60, m = minutes % 60
        return h == 0 ? "\(m) dk" : (m == 0 ? "\(h) sa" : "\(h) sa \(m) dk")
    }
}
