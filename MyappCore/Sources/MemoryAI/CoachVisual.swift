import Foundation
import SharedKernel







public enum CoachVisual: Equatable, Sendable {
    case chart(Chart)
    case diagram(Diagram)

    public struct Series: Equatable, Sendable {
        public var name: String

        public var values: [Double?]
        public init(name: String, values: [Double?]) { self.name = name; self.values = values }
    }

    public struct Chart: Equatable, Sendable {
        public var title: String?
        public var unit: String?
        public var labels: [String]
        public var series: [Series]




        public var source: String?
        public init(title: String? = nil, unit: String? = nil, labels: [String], series: [Series], source: String? = nil) {
            self.title = title; self.unit = unit; self.labels = labels; self.series = series; self.source = source
        }


        public var spoken: String {
            var parts: [String] = []
            if let title { parts.append(title) }
            for s in series {
                let missing = source == nil ? "kayıt yok" : "doğrulanmış kayıt yok"
                let pairs = zip(labels, s.values).map { l, v in l + " " + (v.map(said) ?? missing) }
                parts.append((s.name.isEmpty ? "" : s.name + ": ") + pairs.joined(separator: ", "))
            }
            parts.append(source.map { "Kaynak: " + $0 } ?? CoachVisual.ownNumbers)
            return parts.joined(separator: ". ")
        }





        public func said(_ v: Double) -> String {
            guard source != nil, unit == "sa" else { return CoachVisual.number(v) + (unit.map { " " + $0 } ?? "") }
            let m = Int((v * 60).rounded())
            return m < 60 ? "\(m) dk" : m % 60 == 0 ? "\(m / 60) sa" : "\(m / 60) sa \(m % 60) dk"
        }
    }

    public struct Step: Equatable, Sendable {
        public var text: String

        public var via: String?
        public init(_ text: String, via: String? = nil) { self.text = text; self.via = via }
    }

    public struct Branch: Equatable, Sendable {
        public var depth: Int
        public var text: String
        public init(depth: Int, _ text: String) { self.depth = depth; self.text = text }
    }

    public struct Diagram: Equatable, Sendable {
        public var title: String?

        public var chains: [[Step]]

        public var tree: [Branch]
        public init(title: String? = nil, chains: [[Step]] = [], tree: [Branch] = []) { self.title = title; self.chains = chains; self.tree = tree }

        public var spoken: String {
            var parts: [String] = []
            if let title { parts.append(title) }
            parts += chains.map { c in c.enumerated().map { i, s in (i > 0 ? (s.via.map { "(\($0)) " } ?? "") : "") + s.text }.joined(separator: ", sonra ") }
            parts += tree.map(\.text)
            return parts.joined(separator: ". ")
        }
    }


    public static let ownNumbers = "Koç'un yazdığı değerler"
    public static let chartWords = ["grafik"], diagramWords = ["sema", "şema"]
    static let maxRows = 31, maxSeries = 3, maxLabel = 24, maxChains = 8, maxSteps = 12, maxNodes = 40, maxNode = 80, maxTree = 40, maxSource = 140, maxValue = 1_000_000.0


    static func kind(_ fence: String) -> String? {
        let word = fence.trimmingCharacters(in: .whitespaces).lowercased(with: Locale(identifier: "tr_TR"))
        if chartWords.contains(word) { return "grafik" }
        if diagramWords.contains(word) { return "sema" }
        return nil
    }


    public static func parse(fence: String, body: [String]) -> CoachVisual? {
        switch kind(fence) {
        case "grafik": return chart(body).map(CoachVisual.chart)
        case "sema": return diagram(body).map(CoachVisual.diagram)
        default: return nil
        }
    }


    static func field(_ line: String, _ names: String...) -> String? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased(with: Locale(identifier: "tr_TR"))
        guard names.contains(key) else { return nil }
        return line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }


    static func value(_ cell: String) -> Double?? { measured(cell).map(\.value) }



    static func measured(_ cell: String) -> (value: Double?, unit: String?)? {
        let t = cell.trimmingCharacters(in: .whitespaces)
        if t.isEmpty || t == "-" || t == "—" || t == "–" || t.lowercased() == "yok" { return (nil, nil) }

        var unit: String?
        var digits = t
        if digits.hasPrefix("%") { unit = "%"; digits.removeFirst() } else if digits.hasSuffix("%") { unit = "%"; digits.removeLast() }
        digits = digits.trimmingCharacters(in: .whitespaces)
        guard !digits.contains("%") else { return nil }

        if let space = digits.firstIndex(of: " ") {
            let rest = digits[digits.index(after: space)...]
            guard rest.count <= 8, !rest.contains(" "), rest.allSatisfy(\.isLetter), unit == nil else { return nil }
            unit = String(rest)
            digits = String(digits[..<space])
        }
        digits = digits.replacingOccurrences(of: ",", with: ".")
        guard let v = Double(digits), v.isFinite, abs(v) <= maxValue else { return nil }
        return (v, unit)
    }

    static func folded(_ unit: String) -> String { unit.trimmingCharacters(in: .whitespaces).lowercased(with: Locale(identifier: "tr_TR")) }



    static func chart(_ body: [String], trusted: Bool = false) -> Chart? {
        var chart = Chart(labels: [], series: [])
        var names: [String] = []
        var rows: [(String, [Double?])] = []



        var written = Set<String>()
        for raw in body {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if !line.contains("|") {
                if let t = field(line, "başlık", "baslik") { chart.title = t.isEmpty ? nil : String(t.prefix(maxNode)); continue }
                if let u = field(line, "birim") { chart.unit = u.isEmpty ? nil : String(u.prefix(maxLabel)); continue }
                if let s = field(line, "kaynak") { if trusted { chart.source = s.isEmpty ? nil : String(s.prefix(maxSource)) }; continue }

                if let n = field(line, "seri") { names = n.isEmpty ? [] : [String(n.prefix(maxLabel))]; continue }


                return nil
            }
            let cells = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            if let first = cells.first, let head = field(first, "seri") {
                names = ([head] + cells.dropFirst()).filter { !$0.isEmpty }.map { String($0.prefix(maxLabel)) }
                continue
            }
            guard cells.count >= 2, let label = cells.first, !label.isEmpty else { return nil }
            var values: [Double?] = []
            for cell in cells.dropFirst() {
                guard let m = measured(cell) else { return nil }
                if let u = m.unit { written.insert(folded(u)) }
                values.append(m.value)
            }
            rows.append((String(label.prefix(maxLabel)), values))
        }
        let width = rows.map(\.1.count).max() ?? 0
        guard (1...maxRows).contains(rows.count), (1...maxSeries).contains(width), names.count <= width,
              rows.contains(where: { $0.1.contains { $0 != nil } }) else { return nil }

        guard Set(rows.map(\.0)).count == rows.count, Set(names).count == names.count else { return nil }
        guard written.count <= 1 else { return nil }
        if let one = written.first {
            if let unit = chart.unit { guard folded(unit) == one else { return nil } } else { chart.unit = one }
        }
        chart.labels = rows.map(\.0)
        chart.series = (0..<width).map { i in
            Series(name: i < names.count ? names[i] : "", values: rows.map { i < $0.1.count ? $0.1[i] : nil })
        }
        return chart
    }

    static func diagram(_ body: [String]) -> Diagram? {
        var out = Diagram()
        var nodes = 0
        for raw in body {
            let line = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "→", with: "->")
            if line.isEmpty { continue }
            if !line.contains("->"), out.chains.isEmpty, out.tree.isEmpty, let t = field(line, "başlık", "baslik") {
                out.title = t.isEmpty ? nil : String(t.prefix(maxNode)); continue
            }
            if line.contains("->") {
                var steps: [Step] = []
                var via: String?
                for piece in line.components(separatedBy: "->") {
                    var text = piece.trimmingCharacters(in: .whitespaces)
                    var next: String?

                    if text.hasSuffix(")"), let open = text.range(of: "-(", options: .backwards) {
                        next = String(text[open.upperBound...].dropLast()).trimmingCharacters(in: .whitespaces)
                        text = text[..<open.lowerBound].trimmingCharacters(in: .whitespaces)
                    }
                    guard !text.isEmpty else { return nil }
                    steps.append(Step(String(text.prefix(maxNode)), via: via.flatMap { $0.isEmpty ? nil : String($0.prefix(maxLabel)) }))
                    via = next
                }
                guard (2...maxSteps).contains(steps.count) else { return nil }
                out.chains.append(steps)
                nodes += steps.count
            } else {
                let indent = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
                var text = line
                for mark in ["- ", "* ", "• "] where text.hasPrefix(mark) { text = String(text.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
                guard !text.isEmpty else { return nil }
                out.tree.append(Branch(depth: min(indent / 2, 4), String(text.prefix(maxNode))))
                nodes += 1
            }
        }
        guard nodes >= 2, nodes <= maxNodes, out.chains.count <= maxChains, out.tree.count <= maxTree else { return nil }

        if !out.tree.isEmpty, let first = out.tree.map(\.depth).min(), first > 0 { out.tree = out.tree.map { Branch(depth: $0.depth - first, $0.text) } }
        return out
    }




    static func number(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e15 { return String(Int(v)) }
        var text = "\(v)"
        if !text.contains("e"), text.count > 12 {
            text = String(format: "%.6f", v)
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        return text.replacingOccurrences(of: ".", with: ",")
    }




    public enum Record: String, CaseIterable, Sendable {
        case studyDaily = "tus-gunluk", studyWeekly = "tus-haftalik", sportWeekly = "spor-haftalik"

        public var span: (usual: Int, most: Int) { self == .studyDaily ? (7, 30) : (6, 12) }
    }



    public struct Request: Equatable, Sendable {
        public let record: Record
        public let count: Int

        public var key: String { "\(record.rawValue) \(count)" }
    }

    static func request(_ body: [String]) -> Request? {



        var found: Request?
        for raw in body {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || field(line, "başlık", "baslik") != nil { continue }
            guard found == nil, !line.contains("|"), let words = field(line, "veri")?.split(separator: " "), (1...2).contains(words.count),
                  let record = Record(rawValue: words[0].lowercased()) else { return nil }
            var asked = record.span.usual
            if words.count == 2 {
                guard let n = Int(words[1]), n > 0 else { return nil }
                asked = n
            }
            found = Request(record: record, count: min(max(asked, 2), record.span.most))
        }
        return found
    }







    public static func sanitized(_ charts: [String: [String]]?, text: String, ofCoachAnswer: Bool) -> [String: [String]] {
        kept(charts, conflicts: nil, text: text, ofCoachAnswer: ofCoachAnswer).charts
    }





    public struct Kept: Equatable, Sendable {
        public var charts: [String: [String]] = [:]
        public var conflicts: [String] = []
    }

    public static func kept(_ charts: [String: [String]]?, conflicts: [String]?, text: String, ofCoachAnswer: Bool) -> Kept {
        guard ofCoachAnswer else { return Kept() }
        var out = Kept()
        let marked = Set(conflicts ?? [])
        for r in requests(in: text).prefix(maxRequests) {
            if marked.contains(r.key) { out.conflicts.append(r.key); continue }
            guard let lines = charts?[r.key], lines.count <= maxRows + 4, lines.allSatisfy({ $0.count <= 200 }),
                  let chart = frozen(lines), isOfRecords(chart, r), lines == self.lines(chart) else { continue }
            out.charts[r.key] = lines
        }
        return out
    }





    public static func joined(_ a: Kept, text aText: String, _ b: Kept, text bText: String, chosen text: String, ofCoachAnswer: Bool) -> Kept {
        let a = kept(a.charts, conflicts: a.conflicts, text: aText, ofCoachAnswer: ofCoachAnswer)
        let b = kept(b.charts, conflicts: b.conflicts, text: bText, ofCoachAnswer: ofCoachAnswer)
        guard aText == bText else { return text == aText ? a : text == bText ? b : Kept() }
        var marked = Set(a.conflicts).union(b.conflicts)
        for (key, lines) in a.charts { if let other = b.charts[key], other != lines { marked.insert(key) } }
        return kept(a.charts.merging(b.charts) { first, _ in first }, conflicts: Array(marked), text: text, ofCoachAnswer: ofCoachAnswer)
    }





    static func isOfRecords(_ chart: Chart, _ r: Request) -> Bool {
        let n = chart.labels.count
        guard n >= 1, n <= r.count, let source = chart.source, source.hasPrefix("kayıt · ") else { return false }
        let parts = source.dropFirst("kayıt · ".count).components(separatedBy: " · ")
        let span = parts[0].components(separatedBy: "–")
        func day(_ s: String) -> LocalDay? {
            let f = s.split(separator: ".").compactMap { Int($0) }
            return f.count == 3 && s.count == 10 ? try? LocalDay(year: f[2], month: f[1], day: f[0]) : nil
        }
        guard span.count == 2, let first = day(span[0]), let last = day(span[1]) else { return false }
        let study = r.record != .sportWeekly
        guard chart.series.map(\.name) == (study ? ["Gerçekleşen"] : [""]) || (study && chart.series.map(\.name) == ["Gerçekleşen", "Hedef"]),
              chart.unit == (study ? "sa" : "kayıtlı antrenman") else { return false }
        let most: Double = r.record == .studyDaily ? 24 : study ? 168 : 7
        guard chart.series.allSatisfy({ $0.values.count == n && $0.values.allSatisfy { $0.map { $0.isFinite && $0 >= 0 && $0 <= most } ?? true } }),
              let observed = chart.series.first, observed.values.contains(where: { $0 != nil }) else { return false }
        switch r.record {
        case .studyDaily:
            guard parts.count == 1 || (parts.count == 2 && parts[1] == invalidDailyNote),
                  chart.title == "TUS, son \(n) gün", (try? first.adding(days: n - 1)) == last else { return false }
            return chart.labels.enumerated().allSatisfy { i, label in
                (try? first.adding(days: i)).map { "\(weekdays[$0.isoWeekday - 1]) \(short($0))" } == label
            }
        case .studyWeekly, .sportWeekly:
            guard first.isoWeekday == 1, let lastStart = try? first.adding(days: 7 * (n - 1)), let lastEnd = try? lastStart.adding(days: 6),
                  last >= lastStart, last <= lastEnd else { return false }
            guard chart.title == (study ? "TUS, son \(n) hafta" : "Kayıtlı antrenman, son \(n) hafta"),
                  study ? parts.count == 2 && weeklyNotes.contains(parts[1]) : parts.count == 1 else { return false }
            return chart.labels.enumerated().allSatisfy { i, label in
                guard let start = try? first.adding(days: 7 * i) else { return false }
                let available = (0..<7).compactMap { try? start.adding(days: $0) }.filter { $0 <= last }.count
                guard available > 0 else { return false }
                if !study {
                    guard label == short(start) + " haftası" else { return false }
                    guard let value = observed.values[i] else { return true }
                    return value >= 1 && value <= Double(available) && value == value.rounded()
                }
                guard let known = (0...available).first(where: { label == short(start) + " (\($0) gün)" }) else { return false }



                if known == 0 {
                    guard observed.values[i] == nil else { return false }
                } else {
                    guard let value = observed.values[i], value <= Double(known * 24) else { return false }
                }



                let ofRecorded = parts[1] == weeklyNote || parts[1] == invalidWeeklyNote
                if chart.series.count == 2, let goal = chart.series[1].values[i] {
                    if ofRecorded { guard known > 0, goal <= Double(known * 24) else { return false } }
                    else if goal > Double(available * 24) { return false }
                }
                return true
            }
        }
    }


    public static func requests(in reply: String) -> [Request] {
        guard reply.contains("```") else { return [] }
        let lines = reply.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var out: [Request] = []
        var i = 0
        while i < lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("```") else { i += 1; continue }
            guard let end = lines[(i + 1)...].firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }) else { break }
            if kind(String(t.dropFirst(3))) == "grafik", lines[end].trimmingCharacters(in: .whitespaces) == "```",
               let r = request(Array(lines[(i + 1)..<end])), !out.contains(r) { out.append(r) }
            i = end + 1
        }
        return out
    }


    public static let maxRequests = 2






    public static func snapshot(of reply: String, records: (Request) -> Chart?) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for r in requests(in: reply).prefix(maxRequests) {
            if let chart = records(r), chart.source != nil { out[r.key] = lines(chart) }
        }
        return out
    }


    public static func frozen(_ lines: [String]) -> Chart? {
        guard let chart = chart(lines, trusted: true), chart.source != nil else { return nil }
        return chart
    }

    static func lines(_ chart: Chart) -> [String] {
        var out: [String] = []
        if let source = chart.source { out.append("kaynak: " + source) }
        if let title = chart.title { out.append("başlık: " + title) }
        if let unit = chart.unit { out.append("birim: " + unit) }
        if chart.series.contains(where: { !$0.name.isEmpty }) { out.append("seri: " + chart.series.map(\.name).joined(separator: " | ")) }
        for (i, label) in chart.labels.enumerated() {
            out.append(([label] + chart.series.map { s in s.values[i].map(number) ?? "-" }).joined(separator: " | "))
        }
        return out
    }


    public static let drawing = "Çizim hazırlanıyor…"


    public static let noRecords = "(Bu grafik için o ana ait kayıt görüntüsü yok.)"


    public static let instruction = """
    Görsel anlatım: reply içinde uygulamanın çizdiği iki blok yazabilirsin. Yalnız anlamayı gerçekten kolaylaştırıyorsa kullan; sohbette, dertleşmede, kısa cevapta ve kayıt onayında kullanma. Bir cevapta en çok iki blok. Bloktan önce ya da sonra bir iki cümleyle ne gösterdiğini söyle.
    - Kişi'nın kendi kayıtlarının grafiği: sayıları sen yazma, uygulama koyar.
    ```grafik
    veri: tus-gunluk 14
    ```
    veri adları: tus-gunluk (gün sayısı, en çok 30), tus-haftalik ve spor-haftalik (hafta sayısı, en çok 12). Kaydı olmayan gün boş kalır; onu sıfır gibi yorumlama. Başka bir kayıt için grafik isteme, tabloyla ya da yazıyla anlat.
    - Kendi yazdığın değerler (bir karşılaştırma, bir konudaki oranlar): her satır "etiket | sayı", istersen "başlık:", "birim:" ve iki üç seri için "seri: Ad1 | Ad2". Uygulama bunu "Koç'un yazdığı değerler" diye gösterir; kayıtlarını bu yolla yazma, sayı uydurma.
    ```grafik
    başlık: Örnek
    birim: %
    A | 40
    B | 25
    ```
    - Şema (mekanizma, tanı ya da tedavi akışı, sınıflama): her satır bir akış, oklar "->", ok üstü yazı "-(etki)->". Sınıflama için girintili satırlar. En çok 8 akış, kutu yazıları kısa. Nedenselliği kronolojiyle karıştırma.
    ```sema
    başlık: Örnek
    Uyaran -> Reseptör -(aktive eder)-> Yanıt
    ```
    - Yan yana karşılaştırma için Markdown tablosu yeterlidir. Resim üretemezsin; istenirse bunu söyle ve şema ya da tablo öner.
    """
}
