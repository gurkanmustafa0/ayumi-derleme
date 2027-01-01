import Foundation




public struct CoachTalkLook: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public let at: Date
        public let fromCoach: Bool
        public let text: String
    }
    public struct Talk: Equatable, Sendable {
        public let title: String
        public let lines: [Line]
    }

    public let talks: [Talk]


    public let closed: Int

    public var isEmpty: Bool { talks.isEmpty && closed == 0 }


    public static let lineLength = 600

    public static let maxFound = 12

    private func stamp(_ date: Date, _ zone: TimeZone) -> (day: String, time: String) {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        let p = c.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return (String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0), String(format: "%02d:%02d", p.hour ?? 0, p.minute ?? 0))
    }
    private func shown(_ l: Line, _ zone: TimeZone, withDay: Bool) -> String {
        let s = stamp(l.at, zone)
        let flat = l.text.split(whereSeparator: \.isNewline).joined(separator: " ")
        let text = flat.count > Self.lineLength ? String(flat.prefix(Self.lineLength)) + " (devamı kesildi)" : flat
        return "  " + (withDay ? s.day + " " : "") + s.time + (l.fromCoach ? " Koç: " : " Kişi: ") + text
    }
    private var closedLine: [String] {
        closed == 0 ? [] : ["\(closed) sohbet daha var ama okunmuyor: notların değiştiği ya da bir not silindiği için kapalı. Yok demek değildir."]
    }




    public func read(day: String, about: String, zone: TimeZone) -> CoachLook.Read {
        guard !isEmpty else { return .none }
        let wanted = CoachLook.words(about)
        if day.isEmpty, wanted.isEmpty {
            guard about.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .lines(["ne anlaşılmadı; okunmadı."]) }
            let list = talks.map { t -> String in
                let first = t.lines.first.map { stamp($0.at, zone).day } ?? "", last = t.lines.last.map { stamp($0.at, zone).day } ?? ""
                return "Sohbet «\(t.title)» · \(first == last ? first : first + " – " + last) · \(t.lines.count) mesaj"
            }
            return .lines(list + closedLine + (talks.isEmpty ? [] : ["İçini okumak için bir günü gun ile ya da geçen bir sözcüğü ne ile iste."]))
        }
        if !wanted.isEmpty, !wanted.contains(where: CoachLook.canName) { return .lines(["ne anlaşılmadı; okunmadı."]) }
        func holds(_ l: Line) -> Bool {
            if !day.isEmpty, stamp(l.at, zone).day != day { return false }
            guard !wanted.isEmpty else { return true }
            let pool = CoachLook.words(l.text)
            return wanted.allSatisfy { x in pool.contains { CoachLook.names(x, $0) } }
        }




        var hits: [(talk: Int, line: Line)] = []
        for (i, t) in talks.enumerated() { hits += t.lines.filter(holds).map { (i, $0) } }
        var left = 0
        if !wanted.isEmpty, hits.count > Self.maxFound {
            let newest = hits.enumerated().sorted { $0.element.line.at != $1.element.line.at ? $0.element.line.at > $1.element.line.at : $0.offset < $1.offset }
            let keep = Set(newest.prefix(Self.maxFound).map(\.offset))
            left = hits.count - keep.count
            hits = hits.enumerated().filter { keep.contains($0.offset) }.map(\.element)
        }
        var out: [String] = []
        for (i, t) in talks.enumerated() {
            let mine = hits.filter { $0.talk == i }.map(\.line)
            guard !mine.isEmpty else { continue }
            out.append("Sohbet «\(t.title)»:")
            out += mine.map { shown($0, zone, withDay: day.isEmpty) }
        }
        if out.isEmpty {
            let what = wanted.isEmpty ? "O gün okunabilen sohbetlerde yazılmış bir şey yok." : "Bu söz okunabilen \(talks.count) sohbette geçmiyor."
            return .lines([what] + closedLine)
        }
        if left > 0 { out.append("Gösterilmeyen \(left) eski mesaj daha var; günüyle isteyebilirsin.") }
        return .lines(out + closedLine)
    }
}

extension CoachChatLog {




    public func lookTalks() -> CoachTalkLook {
        let mark = current?.notesDigest
        var talks: [CoachTalkLook.Talk] = [], closed = 0
        for c in byRecent where c.id != currentID {
            let said = c.messages.filter { !$0.isNote && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard !said.isEmpty else { continue }
            let open = c.messages.dropFirst(c.historyStart).filter { !$0.isNote && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard let mark, c.notesDigest == mark, !open.isEmpty else { closed += 1; continue }




            let name = open.first { !$0.fromCoach }.map { Self.title(from: $0.text) } ?? "Koç yazdı"
            talks.append(.init(title: name, lines: open.map { .init(at: $0.createdAt, fromCoach: $0.fromCoach, text: $0.text) }))
        }
        return CoachTalkLook(talks: talks, closed: closed)
    }
}
