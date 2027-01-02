import Foundation
import SharedKernel








public struct StudyBookDelivery: Equatable, Sendable {
    public enum Mode: Equatable, Sendable { case add, update }

    public enum Target: Equatable, Sendable {
        case existing(UUID)

        case new(title: String, course: String, group: StudyCourseGroup, pageCount: Int?)
        case none
    }


    public struct VideoNote: Equatable, Sendable {
        public let title: String?
        public let minutes: Int
    }


    public struct Notes: Equatable, Sendable {
        public var videos: [VideoNote] = []
        public var filled = false
        public var watched: Int?
        public var remaining: Int?
        public var mustKnow: Int?
        public var mustSolve: Int?
        public var isEmpty: Bool {
            videos.isEmpty && !filled && watched == nil && remaining == nil && mustKnow == nil && mustSolve == nil
        }
    }


    public struct Row: Equatable, Sendable {
        public let line: Int
        public let depth: Int
        public let title: String
        public let firstPage: Int?
        public let lastPage: Int?

        public let isNew: Bool

        public let detail: String
    }

    public enum ApplyError: Error, Equatable, Sendable {
        case hasProblems, nothingToDo, changedSincePreview
    }

    public let mode: Mode
    public let target: Target
    public let kind: PilotFillStage.BookKind?

    public let bookLines: [String]
    public let rows: [Row]

    public let problems: [String]

    public let warnings: [String]
    fileprivate let text: String
    fileprivate let selected: UUID?
    fileprivate let parent: UUID?

    public var canApply: Bool { problems.isEmpty && (!rows.isEmpty || !bookLines.isEmpty) }


    public func targetTitle(in catalog: StudyCatalog) -> String {
        switch target {
        case .existing(let id): return catalog.sources.first { $0.id == id }?.title ?? "Kitap"
        case .new(let title, _, _, _): return title
        case .none: return "Kitap seçilmedi"
        }
    }





    public static func namesBook(_ text: String) -> Bool {
        lines(text).contains { header($0)?.key == "kitap" }
    }


    public static func bookName(_ text: String) -> String? {
        lines(text).lazy.compactMap { l -> String? in
            guard let h = header(l), h.key == "kitap", !h.value.isEmpty else { return nil }
            return h.value
        }.first
    }


    public static func hasExtras(_ text: String) -> Bool {
        lines(text).contains { header($0) != nil || !split($0).notes.isEmpty }
    }

    static func lines(_ text: String) -> [String] {
        text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }).map(String.init)
    }

    static func key(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr"))
            .replacingOccurrences(of: "ı", with: "i")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static let headerKeys: Set<String> = ["kitap", "ders", "grup", "tur", "sayfa", "video", "izlendi", "kalan",
                                         "dolduruldu", "guncelleme"]
    static let noteKeys: Set<String> = ["video", "izlendi", "kalan", "dolduruldu", "bilmeden", "cozmeden"]


    static func header(_ line: String) -> (key: String, value: String)? {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("#") else { return nil }
        let body = t.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
        let name: String, value: String
        if let colon = body.firstIndex(of: ":") {
            name = String(body[..<colon]); value = String(body[body.index(after: colon)...])
        } else if let space = body.firstIndex(where: \.isWhitespace) {
            name = String(body[..<space]); value = String(body[space...])
        } else {
            name = body; value = ""
        }
        let k = key(name)
        guard headerKeys.contains(k) else { return nil }
        return (k, value.trimmingCharacters(in: .whitespaces))
    }






    static func split(_ line: String) -> (rest: String, notes: [(key: String, value: String)], unread: String?) {
        var rest = line
        var found: [(String, String)] = []
        var unread: String?
        while true {
            let t = rest.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            guard t.hasSuffix("]"), let open = t.lastIndex(of: "[") else { break }
            let inner = String(t[t.index(after: open)..<t.index(before: t.endIndex)]).trimmingCharacters(in: .whitespaces)
            let word = inner.prefix { $0.isLetter }
            let k = key(String(word))
            guard noteKeys.contains(k) else { break }
            var value = String(inner.dropFirst(word.count)).trimmingCharacters(in: .whitespaces)
            if value.hasPrefix(":") { value = String(value.dropFirst()).trimmingCharacters(in: .whitespaces) }
            guard reads(k, value) else { unread = String(t[open...]); break }
            found.append((k, value))
            rest = String(t[..<open])
        }
        return (rest, found.reversed(), unread)
    }



    static func reads(_ key: String, _ value: String) -> Bool {
        switch key {
        case "video":
            if let m = minutes(value), m > 0 { return true }
            guard let colon = value.range(of: ": ", options: .backwards) else { return false }
            return (minutes(String(value[colon.upperBound...])) ?? 0) > 0
        case "izlendi", "kalan": return minutes(value) != nil
        case "dolduruldu": return value.isEmpty || self.key(value) == "evet"
        case "bilmeden", "cozmeden": return count(value) != nil
        default: return false
        }
    }






    public static func minutes(_ text: String) -> Int? {
        let t = key(text).trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count <= 40 else { return nil }
        let parts = t.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2, parts.allSatisfy({ $0.allSatisfy(\.isNumber) && !$0.isEmpty }), parts[1].count == 2,
           let h = Int(parts[0]), let m = Int(parts[1]), m < 60, h <= 1000 {
            return h * 60 + m
        }
        guard let regex = try? NSRegularExpression(pattern: #"(\d+(?:[.,]\d+)?)\s*(saat|sa|dakika|dak|dk)(?![a-z])\.?"#) else { return nil }
        let ns = t as NSString
        let found = regex.matches(in: t, range: NSRange(location: 0, length: ns.length))
        guard !found.isEmpty, found.count <= 2 else { return nil }

        var covered = IndexSet()
        for m in found { covered.insert(integersIn: m.range.location..<(m.range.location + m.range.length)) }
        for i in 0..<ns.length where !covered.contains(i) {
            guard let u = Unicode.Scalar(ns.character(at: i)), CharacterSet.whitespaces.contains(u) else { return nil }
        }
        var total = 0.0
        var sawHours = false, sawMinutes = false
        for (i, m) in found.enumerated() {
            let amount = ns.substring(with: m.range(at: 1))
            guard let value = Double(amount.replacingOccurrences(of: ",", with: ".")),
                  value.isFinite, value >= 0, value <= 100_000 else { return nil }
            let unit = ns.substring(with: m.range(at: 2))
            if unit == "saat" || unit == "sa" {
                guard i == 0, !sawHours else { return nil }
                sawHours = true; total += value * 60
            } else {
                guard !sawMinutes, !amount.contains(where: { $0 == "," || $0 == "." }) else { return nil }
                sawMinutes = true; total += value
            }
        }
        guard total.isFinite, total <= Double(PilotFillStage.minutesLimit) else { return nil }
        return Int(total.rounded())
    }


    public static func short(_ minutes: Int) -> String {
        let m = max(0, minutes)
        let h = m / 60, r = m % 60
        if h == 0 { return String(r) + " dk" }
        return r == 0 ? String(h) + " sa" : String(h) + " sa " + String(r) + " dk"
    }

    static func count(_ text: String) -> Int? {
        var t = key(text)
        if t.hasSuffix("soru") { t = String(t.dropLast(4)).trimmingCharacters(in: .whitespaces) }
        guard !t.isEmpty, t.count <= 6, t.allSatisfy(\.isNumber), let n = Int(t), n <= PilotFillStage.questionLimit else { return nil }
        return n
    }




    static func courseGroup(_ text: String, _ groupOf: (String) -> StudyCourseGroup) -> StudyCourseGroup {
        let course = lines(text).compactMap { l -> String? in
            guard let h = header(l), h.key == "ders" else { return nil }
            return h.value
        }.first ?? ""
        return groupOf(course)
    }





    public static func parse(_ text: String, workspace: PilotStudyWorkspace, today: LocalDay,
                             selected: UUID? = nil, parent: UUID? = nil,
                             groupOf: (String) -> StudyCourseGroup = { _ in .basic }) -> StudyBookDelivery {
        var parser = Parser(text: text, workspace: workspace, today: today, selected: selected, parent: parent,
                            courseGroup: courseGroup(text, groupOf))
        return parser.run()
    }




    public func apply(to workspace: inout PilotStudyWorkspace, today: LocalDay,
                      groupOf: (String) -> StudyCourseGroup = { _ in .basic },
                      makeID: () -> UUID = { UUID() }) throws {
        guard problems.isEmpty else { throw ApplyError.hasProblems }
        guard canApply else { throw ApplyError.nothingToDo }
        var parser = Parser(text: text, workspace: workspace, today: today, selected: selected, parent: parent,
                            courseGroup: Self.courseGroup(text, groupOf))
        let again = parser.run()
        guard again == self else { throw ApplyError.changedSincePreview }
        let (catalog, stage, _) = try parser.build(makeID: makeID)
        try workspace.updateCatalog(catalog, fillStage: stage)
    }
}



private struct Parser {
    let text: String
    let workspace: PilotStudyWorkspace
    let today: LocalDay
    let selected: UUID?
    let parent: UUID?
    let courseGroup: StudyCourseGroup

    var catalog: StudyCatalog { workspace.journal.catalog }
    var stage: PilotFillStage { workspace.fillStage ?? PilotFillStage() }


    var problems: [String] = []
    var warnings: [String] = []
    var headers: [String: (line: Int, value: String)] = [:]
    var book = StudyBookDelivery.Notes()
    var notes: [Int: StudyBookDelivery.Notes] = [:]
    var cleaned = ""
    var mode = StudyBookDelivery.Mode.add
    var target = StudyBookDelivery.Target.none
    var kind: PilotFillStage.BookKind?
    var pageCount: Int?
    var draftRows: [StudyContentsDraft.Row] = []

    var matched: [Int: UUID] = [:]

    var under: UUID?

    var filledAt: [Int: Int] = [:]

    init(text: String, workspace: PilotStudyWorkspace, today: LocalDay, selected: UUID?, parent: UUID?,
         courseGroup: StudyCourseGroup) {
        self.text = text; self.workspace = workspace; self.today = today; self.selected = selected
        self.parent = parent; self.courseGroup = courseGroup
    }

    typealias D = StudyBookDelivery

    mutating func read(_ k: String, _ v: String, line: Int, into n: inout D.Notes, bookLevel: Bool) {
        func bad(_ what: String) { problems.append("Satır \(line): \(what) okunamadı.") }
        switch k {
        case "video":
            if let m = D.minutes(v), m > 0 {
                if bookLevel { n.videos = [D.VideoNote(title: nil, minutes: m)] }
                else { n.videos.append(D.VideoNote(title: nil, minutes: m)) }
            } else if !bookLevel, let colon = v.range(of: ": ", options: .backwards) {
                let title = String(v[..<colon.lowerBound]).trimmingCharacters(in: .whitespaces)
                guard let m = D.minutes(String(v[colon.upperBound...])), m > 0 else { return bad("video süresi") }
                n.videos.append(D.VideoNote(title: title.isEmpty ? nil : String(title.prefix(PilotFillStage.titleLimit)), minutes: m))
            } else { bad("video süresi") }
            if let last = n.videos.last, last.minutes > (bookLevel ? PilotFillStage.minutesLimit : PilotFillStage.videoLimit) {
                problems.append("Satır \(line): video süresi çok uzun.")
            }
        case "izlendi":
            guard let m = D.minutes(v) else { return bad("izlenen süre") }
            n.watched = m
        case "kalan":
            guard let m = D.minutes(v) else { return bad("kalan süre") }
            n.remaining = m
        case "dolduruldu":
            guard v.isEmpty || D.key(v) == "evet" else { return bad("[dolduruldu] işareti") }
            n.filled = true
        case "bilmeden":
            guard let c = D.count(v) else { return bad("Bilmeden Olmaz soru sayısı") }
            n.mustKnow = c
        case "cozmeden":
            guard let c = D.count(v) else { return bad("Çözmeden Olmaz soru sayısı") }
            n.mustSolve = c
        default: break
        }
    }

    mutating func run() -> StudyBookDelivery {

        var out: [String] = []
        var lastRow: Int?
        for (i, raw) in D.lines(text).enumerated() {
            let n = i + 1
            if let h = D.header(raw) {
                if headers[h.key] != nil { problems.append("Satır \(n): '# \(h.key)' iki kez yazılmış.") }
                headers[h.key] = (n, h.value)
                out.append("")
                continue
            }
            let (rest, found, unread) = D.split(raw)
            var bare = rest.trimmingCharacters(in: .whitespaces)
            while let c = bare.first, "-•*–".contains(c) { bare = String(bare.dropFirst()).trimmingCharacters(in: .whitespaces) }
            if let unread {
                if bare.hasPrefix("[") && bare.hasSuffix("]") {

                    problems.append("Satır \(n): '\(unread)' işareti okunamadı.")
                    out.append(""); continue
                }
                warnings.append("Satır \(n): '\(unread)' işaret olarak okunamadı; başlığın parçası kaldı.")
            }
            if bare.isEmpty && !found.isEmpty {

                guard let row = lastRow else {
                    problems.append("Satır \(n): işaret bir başlığın altında değil."); out.append(""); continue
                }
                var notesOf = notes[row] ?? D.Notes()
                for f in found { read(f.key, f.value, line: n, into: &notesOf, bookLevel: false) }
                if found.contains(where: { $0.key == "dolduruldu" }) { filledAt[row] = filledAt[row] ?? n }
                notes[row] = notesOf
                out.append("")
                continue
            }
            if !bare.isEmpty {
                lastRow = n
                if !found.isEmpty {
                    var notesOf = D.Notes()
                    for f in found { read(f.key, f.value, line: n, into: &notesOf, bookLevel: false) }
                    if found.contains(where: { $0.key == "dolduruldu" }) { filledAt[n] = n }
                    notes[n] = notesOf
                }
            }
            out.append(found.isEmpty ? raw : rest)
        }
        cleaned = out.joined(separator: "\n")


        for (k, h) in headers.sorted(by: { $0.value.line < $1.value.line }) {
            switch k {
            case "video", "izlendi", "kalan", "dolduruldu":
                var b = book; read(k, h.value, line: h.line, into: &b, bookLevel: true); book = b
            case "tur":
                switch D.key(h.value) {
                case "konu", "konu kitabi", "konu anlatimi": kind = .subject
                case "soru", "soru kitabi", "soru bankasi": kind = .questions
                default: problems.append("Satır \(h.line): kitap türü 'konu' ya da 'soru' olmalı.")
                }
            case "sayfa":
                if let p = Int(D.key(h.value)), p > 0, p <= 20_000 { pageCount = p }
                else { problems.append("Satır \(h.line): sayfa sayısı okunamadı.") }
            case "guncelleme":
                mode = .update
            default: break
            }
        }
        let named = headers["kitap"]?.value.trimmingCharacters(in: .whitespaces) ?? ""
        if let h = headers["kitap"] {
            if named.isEmpty || named.count > 80 {
                problems.append("Satır \(h.line): kitap adı boş ya da çok uzun.")
            } else {
                let hits = catalog.sources.filter { s in
                    D.key(s.title) == D.key(named) || D.key(s.course + " · " + s.title) == D.key(named)
                }
                if hits.count == 1, let only = hits.first { target = .existing(only.id) }
                else if hits.count > 1 { problems.append("Aynı adla birden çok kitap var (\(named)); kitap adını değiştirip yeniden gönder.") }
                else if mode == .update { problems.append("Güncellenecek kitap bulunamadı: \(named). Hiçbir şey eklenmez.") }
                else {
                    let course = headers["ders"]?.value.trimmingCharacters(in: .whitespaces) ?? ""
                    if course.isEmpty || course.count > 80 {
                        problems.append("Yeni kitap için '# ders:' satırı gerekli.")
                    } else {
                        var group = courseGroup
                        if let g = headers["grup"] {
                            switch D.key(g.value) {
                            case "temel", "temel bilimler": group = .basic
                            case "klinik", "klinik bilimler": group = .clinical
                            default: problems.append("Satır \(g.line): grup 'temel' ya da 'klinik' olmalı.")
                            }
                        }
                        target = .new(title: named, course: course, group: group, pageCount: pageCount)
                    }
                }
            }
        } else if let selected, catalog.sources.contains(where: { $0.id == selected }) {
            target = .existing(selected)
        } else {
            problems.append("Hangi kitap olduğu yazmıyor: ilk satıra '# kitap: Kitabın adı' yaz ya da kitabı seç.")
        }


        let existingKind: PilotFillStage.BookKind? = {
            if case .existing(let id) = target { return stage.book(id)?.kind }
            return nil
        }()
        let finalKind = kind ?? existingKind ?? .subject
        let hasRows = cleaned.split(separator: "\n").contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if hasRows {
            var parseCatalog = catalog
            var source: UUID?
            switch target {
            case .existing(let id): source = id
            case let .new(title, course, group, pages):
                let temp = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
                if let c = try? StudyCatalog(sources: catalog.sources + [StudySourceDraft(id: temp, title: title, course: course,
                                                                                          group: group, pageCount: pages)],
                                             topics: catalog.topics) {
                    parseCatalog = c; source = temp
                } else { problems.append("Yeni kitap eklenemiyor (ad, ders ya da sayfa sayısı).") }
            case .none: break
            }
            if let source {
                under = { if case .existing(let id) = target, headers["kitap"] == nil,
                              let p = parent, catalog.topics.contains(where: { $0.id == p && $0.sourceID == id }) { return p }
                          return nil }()
                let draft = StudyContentsDraft.parse(cleaned, sourceID: source, parentID: under, in: parseCatalog)
                draftRows = draft.rows
                for p in draft.problems {
                    switch (mode, p) {
                    case (.update, .alreadyExists), (.update, .outsideBook), (.update, .outsideParent),
                         (.update, .invalidPages), (_, .empty): continue
                    default: problems.append(StudyBookDelivery.text(p))
                    }
                }
                if mode == .add, !draft.overlapWarnings.isEmpty {
                    warnings.append("Bazı kardeş aralıkları çakışıyor (satır \(draft.overlapWarnings.map(String.init).joined(separator: ", "))); hiçbiri silinmez.")
                }
                if mode == .update { matchRows(source: source, under: under) }
            }
        }

        for row in draftRows {
            guard let n = notes[row.line] else { continue }
            if n.mustKnow != nil || n.mustSolve != nil {
                if finalKind != .questions { problems.append("Satır \(row.line): soru sayıları yalnız soru kitabında ('# tür: soru').") }
                else if row.depth != 0 || under != nil { problems.append("Satır \(row.line): soru sayıları bölüm satırına yazılır.") }
            }
        }
        foldIntoChapters()
        if mode == .update, kind == nil, pageCount == nil, book.isEmpty, notes.values.allSatisfy(\.isEmpty) {
            problems.append("Güncellemede değişecek bir şey yok.")
        }
        if case .existing(let id) = target, let p = pageCount, let s = catalog.sources.first(where: { $0.id == id }),
           s.pageCount != nil, s.pageCount != p {
            warnings.append("Kitabın sayfa sayısı (\(s.pageCount ?? 0)) değişmez; gerekirse kitap sayfasından değiştir.")
        }
        if case .existing = target, headers["ders"] != nil || headers["grup"] != nil {
            warnings.append("Var olan kitabın dersi ve grubu değişmez.")
        }

        let lines = bookLines(finalKind)
        let rows = previewRows(finalKind)

        if problems.isEmpty && (!rows.isEmpty || !lines.isEmpty) { dryRun() }
        return StudyBookDelivery(mode: mode, target: target, kind: kind, bookLines: lines,
                                 rows: rows, problems: problems, warnings: warnings,
                                 text: text, selected: selected, parent: parent)
    }






    mutating func foldIntoChapters() {
        guard !notes.isEmpty else { return }
        var folded: [Int: D.Notes] = [:]
        var main: Int?
        for row in draftRows {
            if row.depth == 0 { main = row.line }
            guard let n = notes[row.line], !n.isEmpty else { continue }
            let isMain = row.depth == 0 && under == nil
            if under != nil, !n.videos.isEmpty || n.watched != nil || n.remaining != nil || n.filled {
                problems.append("Satır \(row.line): video ve doldurma işaretleri yalnız kitabın ana bölümlerine yazılır; alt başlık eklerken işaret yazma.")
                continue
            }
            if !isMain && n.filled {
                problems.append("Satır \(filledAt[row.line] ?? row.line): Dolduruldu yalnız ana bölüme konur ('\(row.title)' bir alt başlık).")
            }
            guard let into = isMain ? row.line : main else { continue }
            var f = folded[into] ?? D.Notes()
            for v in n.videos {
                f.videos.append(isMain ? v : D.VideoNote(title: v.title ?? String(row.title.prefix(PilotFillStage.titleLimit)), minutes: v.minutes))
            }
            if let w = n.watched { f.watched = isMain ? w : (f.watched ?? 0) + w }
            if let r = n.remaining { f.remaining = isMain ? r : (f.remaining ?? 0) + r }
            if isMain {
                f.filled = f.filled || n.filled
                f.mustKnow = n.mustKnow ?? f.mustKnow
                f.mustSolve = n.mustSolve ?? f.mustSolve
            }
            folded[into] = f
        }
        notes = folded
    }



    mutating func dryRun() {
        do {
            let (catalog, stage, ids) = try build(makeID: { UUID() })
            for row in draftRows {
                guard let id = ids[row.line], let count = stage?.topic(id)?.videos.count,
                      count > PilotFillStage.videosPerTopic else { continue }
                problems.append("Satır \(row.line): '\(row.title)' bölümüne en çok \(PilotFillStage.videosPerTopic) video yazılabilir (\(count) olurdu); videoları birleştirip yeniden gönder.")
            }
            guard problems.isEmpty else { return }
            var copy = workspace
            try copy.updateCatalog(catalog, fillStage: stage)
        } catch {
            problems.append(StudyBookDelivery.text(applying: error))
        }
    }


    mutating func matchRows(source: UUID, under: UUID?) {
        var chain: [UUID?] = []
        for row in draftRows {
            if chain.count > row.depth { chain.removeSubrange(row.depth...) }
            let parentID: UUID? = row.depth == 0 ? under : (chain.last ?? nil)
            let hit = catalog.topics.filter { $0.sourceID == source && $0.parentID == parentID && D.key($0.title) == D.key(row.title) }
            if hit.count == 1, let t = hit.first, row.depth == 0 || parentID != nil {
                matched[row.line] = t.id
                chain.append(t.id)
            } else {
                problems.append("Satır \(row.line): '\(row.title)' bu kitapta bulunamadı; güncellemede yeni konu eklenmez.")
                chain.append(nil)
            }
        }
    }



    func bookLines(_ finalKind: PilotFillStage.BookKind) -> [String] {
        var lines: [String] = []
        let existing: PilotFillStage.Book? = { if case .existing(let id) = target { return stage.book(id) }; return nil }()
        if let kind, kind != (existing?.kind ?? .subject) || existing == nil && kind == .questions {
            lines.append("Kitap türü: " + (kind == .questions ? "soru kitabı (Bilmeden Olmaz / Çözmeden Olmaz)" : "konu kitabı"))
        }
        if case .new = target, let pageCount { lines.append("Sayfa sayısı: \(pageCount)") }
        if case .existing(let id) = target, let p = pageCount,
           catalog.sources.first(where: { $0.id == id })?.pageCount == nil {
            lines.append("Sayfa sayısı: \(p)")
        }
        if let v = book.videos.first?.minutes {
            lines.append("Kitabın video süresi: " + change(existing?.videoMinutes, v))
        }
        if let w = book.watched { lines.append("Uygulamadan önce izlenen: " + change(existing?.watchedBefore, w) + " (çalışma süresine sayılmaz)") }
        if let r = book.remaining {
            let id: UUID? = { if case .existing(let id) = target { return id }; return nil }()
            lines.append("Kalan süre: " + remainingText(r, note: existing?.remaining,
                                                        leftNow: { id.flatMap { progressNow().book(RecordID($0))?.left } }))
        }
        if book.filled && existing?.filled == nil { lines.append("Kitabın tamamı: Dolduruldu") }
        return lines
    }


    func progressNow() -> StudyFillProgress {
        StudyFillProgress.make(catalog: catalog, records: (try? workspace.journal.projection().records) ?? [],
                               stage: workspace.fillStage, plan: workspace.bookPlan, today: today)
    }





    func remainingText(_ r: Int, note: PilotFillStage.Remaining?, leftNow: () -> Int?) -> String {
        guard let note else { return D.short(r) }
        let now = leftNow() ?? note.minutes
        if note.minutes == r { return D.short(r) + " (aynı not, değişmez" + (now != r ? "; şu an " + D.short(now) : "") + ")" }
        return change(now, r)
    }

    func change(_ old: Int?, _ new: Int) -> String {
        if let old, old != new { return D.short(old) + " → " + D.short(new) }
        return D.short(new)
    }

    func previewRows(_ finalKind: PilotFillStage.BookKind) -> [D.Row] {
        var rows: [D.Row] = []
        for row in draftRows {
            let n = notes[row.line] ?? D.Notes()
            var parts: [String] = []
            let existing = matched[row.line].flatMap { stage.topic($0) }
            if !n.videos.isEmpty {
                let total = n.videos.reduce(0) { $0 + $1.minutes }
                if mode == .update, let old = existing?.videos, !old.isEmpty {
                    parts.append(videoChange(old, n.videos))
                } else {
                    parts.append("video " + D.short(total) + (n.videos.count > 1 ? " (\(n.videos.count) video)" : ""))
                }
            }
            if let w = n.watched { parts.append("önceden izlenen " + change(existing?.watchedBefore, w)) }
            if let r = n.remaining {
                let source: UUID? = { if case .existing(let id) = target { return id }; return nil }()
                parts.append("kalan " + remainingText(r, note: existing?.remaining, leftNow: {
                    guard let source, let topic = matched[row.line] else { return nil }
                    return progressNow().book(RecordID(source))?.chapters.first { $0.id.rawValue == topic }?.left
                }))
            }

            if n.filled && (existing?.filled == nil || existing?.filled?.isByBook == true) { parts.append("Dolduruldu") }
            if finalKind == .questions && row.depth == 0 {
                for (part, value) in [(PilotFillStage.Part.mustKnow, n.mustKnow), (.mustSolve, n.mustSolve)] {
                    if let value {
                        let old = matched[row.line].flatMap { partTopic($0, part) }.flatMap { stage.topic($0)?.questions }
                        parts.append(part.title + " " + (old.map { $0 != value ? "\($0) → \(value)" : "\(value)" } ?? "\(value)") + " soru")
                    } else if mode == .add {
                        parts.append(part.title)
                    }
                }
            }
            if mode == .update && parts.isEmpty { continue }
            rows.append(D.Row(line: row.line, depth: row.depth, title: row.title,
                              firstPage: mode == .add ? row.firstPage : nil, lastPage: mode == .add ? row.lastPage : nil,
                              isNew: mode == .add, detail: parts.joined(separator: " · ")))
        }
        return rows
    }



    static func merged(_ videos: [PilotFillStage.Video], _ written: [D.VideoNote],
                       makeID: () -> UUID) -> [PilotFillStage.Video] {
        merge(videos, written, makeID: makeID).videos
    }

    enum VideoMerge: Equatable { case added, same, changed(from: Int) }







    static func merge(_ videos: [PilotFillStage.Video], _ written: [D.VideoNote],
                      makeID: () -> UUID) -> (videos: [PilotFillStage.Video], did: [VideoMerge]) {
        func name(_ title: String?) -> String? { title.map(D.key) }
        var result = videos
        var did = [VideoMerge](repeating: .added, count: written.count)
        var free = Array(videos.indices), open: [Int] = []
        for (n, w) in written.enumerated() {
            if let at = free.firstIndex(where: { videos[$0].minutes == w.minutes && name(videos[$0].title) == name(w.title) }) {
                free.remove(at: at); did[n] = .same
            } else { open.append(n) }
        }
        for key in Set(open.compactMap { name(written[$0].title) }) {
            let lines = open.filter { name(written[$0].title) == key }
            let there = free.filter { name(videos[$0].title) == key }
            let watched = there.filter { videos[$0].watched != nil }.count
            guard lines.count == there.count, there.count == 1 || watched == 0,


                  there.allSatisfy({ videos[$0].isAlone(in: videos) }) else { continue }
            for (n, i) in zip(lines, there) {
                let old = videos[i]
                result[i] = PilotFillStage.Video(id: old.id, title: old.title, minutes: written[n].minutes, watched: old.watched)
                did[n] = .changed(from: old.minutes)
            }
        }
        for n in written.indices where did[n] == .added {
            result.append(PilotFillStage.Video(id: makeID(), title: written[n].title, minutes: written[n].minutes))
        }
        return (result, did)
    }


    func videoChange(_ old: [PilotFillStage.Video], _ written: [D.VideoNote]) -> String {
        var added: [String] = [], changed: [String] = []
        let (current, did) = Self.merge(old, written, makeID: { UUID() })
        for (w, did) in zip(written, did) {
            let named = w.title.map { $0 + " " } ?? ""
            switch did {
            case .added: added.append(named + D.short(w.minutes))
            case .changed(let from): changed.append(named + D.short(from) + " → " + D.short(w.minutes))
            case .same: break
            }
        }
        let before = old.reduce(0) { $0 + $1.minutes }, after = current.reduce(0) { $0 + $1.minutes }
        var notes: [String] = []
        if !added.isEmpty { notes.append("eklenen: " + added.joined(separator: ", ")) }
        if !changed.isEmpty { notes.append("değişen: " + changed.joined(separator: ", ")) }
        return "video " + change(before, after) + (notes.isEmpty ? " (değişiklik yok)" : " (" + notes.joined(separator: "; ") + ")")
    }


    func partTopic(_ chapter: UUID, _ part: PilotFillStage.Part, in cat: StudyCatalog? = nil) -> UUID? {
        let c = cat ?? catalog
        guard let chapterTopic = c.topics.first(where: { $0.id == chapter }) else { return nil }
        let kids = c.children(sourceID: chapterTopic.sourceID, parentID: chapter)
        if let tagged = kids.first(where: { stage.topic($0.id)?.part == part }) { return tagged.id }
        return kids.first { D.key($0.title) == D.key(part.title) }?.id
    }




    func build(makeID: () -> UUID) throws -> (StudyCatalog, PilotFillStage?, [Int: UUID]) {
        var catalog = self.catalog
        var stage = self.stage
        let day = PilotStudyDay(today)
        let records = (try? workspace.journal.projection().records) ?? []
        let progress = StudyFillProgress.make(catalog: catalog, records: records,
                                              stage: workspace.fillStage, plan: workspace.bookPlan, today: today)
        let source: UUID
        switch target {
        case .existing(let id): source = id
        case let .new(title, course, group, pages):
            source = makeID()
            catalog = try StudyCatalog(sources: catalog.sources + [StudySourceDraft(id: source, title: title, course: course,
                                                                                     group: group, pageCount: pages)],
                                       topics: catalog.topics)
        case .none: throw StudyBookDelivery.ApplyError.hasProblems
        }
        if case .existing = target, let p = pageCount, let s = catalog.sources.first(where: { $0.id == source }), s.pageCount == nil {
            let updated = StudySourceDraft(id: s.id, title: s.title, course: s.course, group: s.group, pageCount: p)
            catalog = try StudyCatalog(sources: catalog.sources.map { $0.id == source ? updated : $0 }, topics: catalog.topics)
        }
        let finalKind = kind ?? stage.book(source)?.kind ?? .subject


        var ids: [Int: UUID] = matched
        if mode == .add && !draftRows.isEmpty {
            let draft = StudyContentsDraft.parse(cleaned, sourceID: source, parentID: under, in: catalog)
            var made: [UUID] = []
            catalog = try draft.applied(to: catalog, makeID: { let id = makeID(); made.append(id); return id })
            for (row, id) in zip(draft.rows, made) { ids[row.line] = id }
        }


        func note(_ minutes: Int, app: Int, chapter: UUID?) -> PilotFillStage.Remaining {
            .init(minutes: minutes, baseline: app, day: day,
                  dayBaseline: StudyFillProgress.videoMinutes(on: today, source: source, chapter: chapter,
                                                              catalog: catalog, records: records))
        }


        let bookApp = progress.book(RecordID(source))?.appMinutes ?? 0
        if kind != nil || !book.isEmpty {
            stage = stage.updatingBook(source) { b in
                if let kind { b.kind = kind == .subject ? nil : kind }
                if let v = book.videos.first?.minutes { b.videoMinutes = v }
                if let w = book.watched { b.watchedBefore = w }

                if let r = book.remaining, b.remaining?.minutes != r { b.remaining = note(r, app: bookApp, chapter: nil) }
                if book.filled && b.filled == nil { b.filled = .init(day: day, beforeApp: true) }
            }
        }
        if book.filled {
            for t in catalog.children(sourceID: source) where stage.topic(t.id)?.filled == nil {
                stage = stage.updatingTopic(t.id) { $0.filled = .init(day: day, beforeApp: true, byBook: true) }
            }
        }

        for row in draftRows {
            guard let id = ids[row.line] else { continue }
            let n = notes[row.line] ?? D.Notes()
            let chapterApp = progress.book(RecordID(source))?.chapters.first { $0.id.rawValue == id }?.appMinutes ?? 0
            if !n.videos.isEmpty || n.watched != nil || n.remaining != nil || n.filled {
                stage = stage.updatingTopic(id) { t in

                    if !n.videos.isEmpty { t.replaceVideos(Self.merged(mode == .update ? t.videos : [], n.videos, makeID: makeID)) }
                    if let w = n.watched { t.watchedBefore = w }
                    if let r = n.remaining, t.remaining?.minutes != r { t.remaining = note(r, app: chapterApp, chapter: id) }




                    if n.filled { t.filled = PilotFillStage.Filled.explicit(t.filled, day: day, beforeApp: true) }
                }
            }
            guard finalKind == .questions, row.depth == 0 else { continue }
            if mode == .update && n.mustKnow == nil && n.mustSolve == nil { continue }
            for (part, value) in [(PilotFillStage.Part.mustKnow, n.mustKnow), (.mustSolve, n.mustSolve)] {
                var partID = partTopic(id, part, in: catalog)
                if partID == nil {
                    let newID = makeID()
                    catalog = try StudyCatalog(sources: catalog.sources, topics: catalog.topics + [
                        StudyTopicDraft(id: newID, sourceID: source, parentID: id, title: part.title)])
                    partID = newID
                }
                guard let pid = partID else { continue }
                stage = stage.updatingTopic(pid) { t in
                    t.part = part
                    if let value { t.questions = value }
                }
            }
        }
        return (catalog, stage.isEmpty ? nil : stage, ids)
    }
}

extension StudyBookDelivery {

    static func merged(_ videos: [PilotFillStage.Video], _ written: [VideoNote], makeID: () -> UUID) -> [PilotFillStage.Video] {
        Parser.merged(videos, written, makeID: makeID)
    }


    public static func text(applying error: Error) -> String {
        switch error {
        case ApplyError.hasProblems: return "Önizlemede sorun var; hiçbir şey yazılmadı."
        case ApplyError.nothingToDo: return "Eklenecek ya da değişecek bir şey yok."
        case ApplyError.changedSincePreview: return "Kitap verisi önizlemeden sonra değişti; önizleme yenilendi, yeniden bak."
        case PilotFillStage.Problem.invalidValue: return "Bir süre ya da sayı sınırı aşıyor (bir video en çok 24 saat, bir bölümde en çok \(PilotFillStage.videosPerTopic) video, video adı en çok \(PilotFillStage.titleLimit) harf); hiçbir şey yazılmadı."
        case PilotFillStage.Problem.invalidDay: return "Bir tarih okunamadı; hiçbir şey yazılmadı."
        case is PilotFillStage.Problem: return "Doldurma bilgisi kitapla uyuşmuyor; hiçbir şey yazılmadı."
        default: return "Kitap kaydedilemedi; hiçbir şey yazılmadı."
        }
    }


    public static func text(_ problem: StudyContentsDraft.Problem) -> String {
        switch problem {
        case .empty: return "Eklenecek başlık yok."
        case .firstLineIndented(let l): return "Satır \(l): ilk başlık içeriden başlayamaz."
        case .skippedLevel(let l): return "Satır \(l): bir düzey atlanmış (girinti çok fazla)."
        case .ambiguousIndent(let l): return "Satır \(l): girinti üstteki düzeylerden hiçbirine uymuyor."
        case .emptyTitle(let l): return "Satır \(l): başlık boş."
        case .invalidPages(let l): return "Satır \(l): sayfa aralığı geçersiz."
        case let .outsideBook(l, pages): return "Satır \(l): sayfa kitabın sonunu (\(pages)) geçiyor."
        case .outsideParent(let l): return "Satır \(l): sayfalar üst başlığın aralığının dışında."
        case let .duplicateInPaste(l, title): return "Satır \(l): '\(title)' aynı yerde iki kez var."
        case let .alreadyExists(l, title): return "Satır \(l): '\(title)' bu kitapta zaten var; var olan kitabı güncellemek için '# güncelleme' satırı ekle."
        }
    }
}



extension StudyBookDelivery {


    public struct Queued: Equatable, Sendable {
        public let book: String
        public let text: String
    }


    public struct Refusal: Error, Equatable, Sendable {
        public let message: String
    }






    public static func prepareForInbox(_ raw: String, workspace: PilotStudyWorkspace, today: LocalDay,
                                       groupOf: (String) -> StudyCourseGroup = { _ in .basic }) -> Result<Queued, Refusal> {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(Refusal(message: "Kitap metni boş."))
        }
        guard let book = bookName(text) else {
            return .failure(Refusal(message: "Metinde '# kitap: Kitabın adı' satırı yok; hangi kitap olduğu yazmalı."))
        }
        let preview = parse(text, workspace: workspace, today: today, groupOf: groupOf)
        if !preview.problems.isEmpty {
            let shown = preview.problems.prefix(3).joined(separator: " ")
            let more = preview.problems.count > 3 ? " (ve \(preview.problems.count - 3) sorun daha)" : ""
            return .failure(Refusal(message: "Kitap metni gelen kutusuna konmadı: " + shown + more))
        }
        guard preview.canApply else { return .failure(Refusal(message: "Kitap metninde eklenecek bir şey yok.")) }
        return .success(Queued(book: book, text: text))
    }
}
