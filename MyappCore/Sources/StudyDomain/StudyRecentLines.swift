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
