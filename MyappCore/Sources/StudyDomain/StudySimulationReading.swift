import Foundation
import SharedKernel





extension StudySimulation {
    public struct Reading: Equatable, Sendable {
        public enum Tone: Equatable, Sendable { case good, edge, late, unknown }


        public struct Row: Equatable, Sendable, Identifiable {
            public enum Kind: String, Equatable, Sendable { case left, need, finish, after, repeats, share, backlog }
            public let kind: Kind
            public let label: String
            public let value: String
            public var id: String { label }
            init(_ kind: Kind = .need, label: String, value: String) { self.kind = kind; self.label = label; self.value = value }
        }

        public struct Gap: Equatable, Sendable, Identifiable {
            public let id: String
            public let book: UUID?
            public let title: String
            public let text: String
        }
        public let tone: Tone
        public let headline: String
        public let detail: String?
        public let rows: [Row]


        public let firstFrom: Double?
        public let firstTo: Double?
        public let firstLabel: String?


        public let need: Int?
        public let usual: Int?



        public let basis: [String]
        public let gaps: [Gap]
    }





    public static func reading(_ f: Facts, ward: Int?, free: Int?, rhythm: (days: Int, of: Int)?, confirmed: Bool = false) -> Reading {
        let known = ward ?? free
        let s = Scenario(wardMinutes: ward ?? known ?? 240, freeMinutes: free ?? known ?? 420,
                         offPerYear: rhythm.map(restDays) ?? 30, reviewShare: f.reviewShare ?? 20)
        let r = simulate(f, s)
        let missing = f.books.filter { !$0.missing.isEmpty }
        let span = Double(max(f.exam.days(since: f.today), 1))
        var rows: [Reading.Row] = []
        let need = r.neededPerDay.map { Reading.Row(.need, label: "Yetişmesi için çalıştığın gün en az", value: duration($0)) }
        let late = f.backlog >= 5 ? Reading.Row(.backlog, label: "Biriken \(duration(Int(f.backlog))) tekrar",
                                                value: r.backlogDone.map { monthText($0) + " civarı biter" } ?? "sınava kadar bitmiyor") : nil


        var leans: [String] = []
        if let rhythm { leans.append("Son \(rhythm.of) günün \(rhythm.days) tanesinde süreli ders kaydın var; aynı sıklık sürer sayıldı.") }
        else { leans.append("Ne sıklıkta çalıştığın henüz ölçülemiyor; yılda 30 gün boş sayıldı.") }
        if let share = f.reviewShare { leans.append("Çalışmanın %\(share) kadarı tekrarlara gidiyor (son dört hafta).") }
        else { leans.append("Tekrarlara giden pay henüz ölçülemiyor; %20 sayıldı.") }
        let onlyBooks = "Yalnız uygulamaya eklediğin kitaplar hesapta."

        guard known != nil else {
            let left = f.books.reduce(0.0) { $0 + $1.left }
            if left > 0 { rows.append(.init(.left, label: "Eklediğin kitaplarda kalan iş", value: "kabaca " + duration(roundedMinutes(left)))) }
            if let need { rows.append(need) }

            return Reading(tone: .unknown, headline: "Henüz yeterli kayıt yok", detail: nil,
                           rows: rows, firstFrom: nil, firstTo: nil, firstLabel: nil, need: r.neededPerDay, usual: nil,
                           basis: need == nil ? [] : ["\"Günde en az\" satırı kaba bir hesap: sınava kadarki çalışma günlerine bölündü."] + leans + [onlyBooks], gaps: gaps(f))
        }

        let tone: Reading.Tone, headline: String
        var detail: String?
        if r.firstEarly == nil {
            tone = .late; headline = "Bu gidişle ilk tur sınava yetişmiyor"
        } else if r.firstLate == nil {
            tone = .edge; headline = "Sınırda: yetişebilir de yetişmeyebilir de"
        } else if missing.isEmpty {
            tone = .good; headline = "İlk tur sınava yetişiyor"
        } else {
            tone = .edge; headline = "Bilgisi tam kitaplarla ilk tur yetişiyor"
        }
        if !missing.isEmpty { detail = "\(missing.count) kitap hesapta yok." }

        var from: Double?, to: Double?, label: String?
        if let a = r.firstEarly {
            from = min(max(Double(a.days(since: f.today)) / span, 0), 1)
            to = r.firstLate.map { min(max(Double($0.days(since: f.today)) / span, 0), 1) } ?? 1
            label = range(a, r.firstLate, today: f.today)
            rows.append(.init(.finish, label: "İlk tur biter", value: label ?? ""))
        }
        if let a = r.firstEarly, let b = r.firstLate {
            let low = f.exam.days(since: b) / 30, high = f.exam.days(since: a) / 30
            if high >= 1 { rows.append(.init(.after, label: "Sonra sınava kadar kalan", value: (low == high || low < 1 ? "yaklaşık \(high)" : "\(low)–\(high)") + " ay")) }
            rows.append(.init(.repeats, label: "Bu süreye sığan tekrar turu", value: repeats(r.toursLow, r.toursHigh)))
        } else {
            let low = Int((min(r.toursLow, 1) * 100).rounded(.down)), high = Int((min(r.toursHigh, 1) * 100).rounded(.down))
            rows.append(.init(.share, label: "Sınava kadar biten", value: r.firstEarly == nil ? (low == high ? "ilk turun %\(high) kadarı" : "ilk turun %\(low)–\(high) kadarı") : "en az %\(low)"))
            if let need { rows.append(need) }
        }
        if let late { rows.append(late) }

        let source = confirmed ? "onayladığın süre; onaysız olan kayıtlarından ölçülen" : "kayıtlarından ölçülen"
        var basis: [String] = []
        if let ward, let free {
            basis.append("Staj/ders gününde \(duration(ward)), boş günde \(duration(free)) çalışıyorsun (\(source)).")
            if ward != free { basis.append("Haftanın 5 günü staj/ders, 2 günü boş sayıldı.") }
        } else { basis.append("Çalıştığın günlerde \(duration(known ?? 0)) (\(source)); öteki gün türü henüz ölçülmedi, aynı sayıldı.") }
        basis += leans
        basis.append("Sonraki turlar ilk turun yarısı kadar sürer sayıldı. " + onlyBooks)

        let usual = (s.wardMinutes * s.wardDays + s.freeMinutes * (7 - s.wardDays)) / 7
        return Reading(tone: tone, headline: headline, detail: detail, rows: rows, firstFrom: from, firstTo: to, firstLabel: label,
                       need: r.neededPerDay, usual: usual, basis: basis, gaps: gaps(f))
    }


    static func repeats(_ low: Double, _ high: Double) -> String {
        let a = max(Int(low - 1), 0), b = max(Int(high - 1), 0)
        if a > 6 { return "6'dan fazla" }
        if b == 0 { return "tam bir tur sığmıyor" }
        if b > 6 { return a == 0 ? "belirsiz" : "en az \(a)" }
        return a == b ? "\(a)" : "\(a)–\(b)"
    }


    static func gaps(_ f: Facts) -> [Reading.Gap] {
        let out: [Reading.Gap] = f.books.filter { !$0.missing.isEmpty }.map { b in
            .init(id: b.id.uuidString, book: b.id, title: b.title, text: b.missing.map(missingText).joined(separator: ", "))
        }
        return out
    }

    private static func missingText(_ m: String) -> String { m == "soru sayısı girilmemiş" ? "soru sayısı" : m }

    static let months = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
    static func monthText(_ d: LocalDay) -> String { "\(months[d.month - 1]) \(d.year)" }
    static func dayText(_ d: LocalDay) -> String { "\(d.day) \(months[d.month - 1])" }


    static func range(_ a: LocalDay, _ b: LocalDay?, today: LocalDay) -> String {
        guard let b else { return "en erken \(monthText(a))" }
        if a == b { return a == today ? "bitti" : dayText(a) + " \(a.year)" }
        if b.days(since: today) <= 60 { return "\(dayText(a)) – \(dayText(b))" }
        return monthText(a) == monthText(b) ? "\(monthText(a)) civarı" : a.year == b.year ? "\(months[a.month - 1]) – \(monthText(b))" : "\(monthText(a)) – \(monthText(b))"
    }

    static func roundedMinutes(_ m: Double) -> Int { m >= 600 ? Int((m / 60).rounded()) * 60 : Int(m.rounded()) }
    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return h == 0 ? "\(m) dk" : m == 0 ? "\(h) sa" : "\(h) sa \(m) dk"
    }
}
