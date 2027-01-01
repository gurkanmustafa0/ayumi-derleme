import Foundation





struct AskedChange: Equatable {
    enum Start: Equatable { case unsaid, free, at(Set<Int>), by(Int), earlier, later, within(ClosedRange<Int>) }
    enum Length: Equatable { case unsaid, exactly(Int), by(Int), longer, shorter }
    private(set) var start = Start.unsaid
    private(set) var length = Length.unsaid

    private(set) var isUnclear = false

    private static let digits = ["bir": 1, "iki": 2, "uc": 3, "dort": 4, "bes": 5, "alti": 6, "yedi": 7, "sekiz": 8, "dokuz": 9, "on": 10, "onbir": 11, "oniki": 12]
    private static let tens = ["on": 10, "yirmi": 20, "otuz": 30, "kirk": 40, "elli": 50]
    private static let hours = ["bire": 1, "ikiye": 2, "uce": 3, "dorde": 4, "bese": 5, "altiya": 6, "yediye": 7, "sekize": 8, "dokuza": 9, "ona": 10, "onbire": 11, "onikiye": 12]

    static let numberWords = Set(digits.keys).union(tens.keys).union(hours.keys).union(["yarim", "bucuk", "bucuga", "bucukta"])
    private static let minuteUnits: Set<String> = ["dk", "dakika", "dakikalik", "dakikaya"], hourUnits: Set<String> = ["sa", "saat", "saatlik", "saate"]
    private static let earlier: Set<String> = ["erken", "erkene", "one"], later: Set<String> = ["ileri", "ileriye", "gec", "sonraya", "sonra"]
    private static func has(_ w: [String], _ stems: [String]) -> Bool { w.contains { x in stems.contains { x.hasPrefix($0) } } }



    init(_ words: [String], from: Int?) {
        for piece in Self.pieces(words) { read(piece, from: from) }
    }


    private static func pieces(_ words: [String]) -> [[String]] {
        let verbs = ["al", "alalim", "alir", "yap", "yapalim", "yapar", "koy", "koyalim", "koyar", "olsun"]
        let stems = ["cek", "tasi", "kaydir", "ertele", "otele", "degistir", "uzat", "kisalt", "dusur", "indir"]
        var out: [[String]] = [], now: [String] = []
        for w in words {
            now.append(w)
            if verbs.contains(w) || stems.contains(where: { w.hasPrefix($0) }) { out.append(now); now = [] }
        }
        if out.isEmpty || now.contains(where: { Int($0) != nil }) && now.contains(where: { minuteUnits.contains($0) || hourUnits.contains($0) }) && out.last!.contains(where: { Int($0) != nil }) {
            out.append(now)
        } else { out[out.count - 1] += now }
        return out
    }

    private mutating func set(_ s: Start) {
        if start != .unsaid, start != .free, s != start { isUnclear = true }
        start = s
    }
    private mutating func set(_ l: Length) {
        if length != .unsaid, l != length { isUnclear = true }
        length = l
    }


    static let largest = 1440

    private mutating func read(_ w: [String], from: Int?) {

        guard !w.contains(where: { x in !x.isEmpty && x.allSatisfy(\.isNumber) && (Int(x).map { $0 > Self.largest } ?? true) }) else { isUnclear = true; return }

        func number(_ i: Int) -> (Int, Int)? {
            guard i < w.count else { return nil }
            if let n = Int(w[i]) { return (n, i + 1) }
            if let ten = Self.tens[w[i]] {
                if i + 1 < w.count, let one = Self.digits[w[i + 1]] ?? Self.hours[w[i + 1]], one < 10 { return (ten + one, i + 2) }
                return (ten, i + 1)
            }
            return (Self.digits[w[i]] ?? Self.hours[w[i]]).map { ($0, i + 1) }
        }
        func hasUnit(_ i: Int) -> Bool { i < w.count && (Self.minuteUnits.contains(w[i]) || Self.hourUnits.contains(w[i])) }
        var clocks: [(hour: Int, minute: Int, exact: Bool)] = [], amounts: [Int] = [], reaches = false, i = 0
        var joined = false
        while i < w.count {
            if w[i] == "yarim" {

                if i + 1 < w.count, Self.hourUnits.contains(w[i + 1]) { amounts.append(30); reaches = reaches || w[i + 1] == "saate"; i += 2; joined = false; continue }
                isUnclear = true; i += 1; continue
            }
            guard let (n, after) = number(i) else { i += 1; continue }
            var j = after, half = false
            if j < w.count, ["bucuk", "bucuga", "bucukta"].contains(w[j]) { half = true; j += 1 }

            let clockWord = i > 0 && w[i - 1] == "saat" && !(i > 1 && number(i - 2) != nil)
            if j < w.count, Self.minuteUnits.contains(w[j]) {
                if joined, let last = amounts.popLast() { amounts.append(last + n) } else { amounts.append(n) }
                reaches = reaches || w[j] == "dakikaya"; joined = false
                i = j + 1; continue
            }
            if j < w.count, Self.hourUnits.contains(w[j]), !clockWord {
                amounts.append(n * 60 + (half ? 30 : 0))
                reaches = reaches || w[j] == "saate"; joined = true
                i = j + 1; continue
            }

            if w[i] == "bir", !clockWord { i = j; continue }
            joined = false
            var minute = half ? 30 : 0, exact = false
            if !half, j < w.count, w[j].count == 2, let m = Int(w[j]), m < 60, !hasUnit(j + 1) { minute = m; exact = true; j += 1 }

            clocks.append((n, minute, exact || w[i].hasPrefix("0"))); i = j
        }
        let lengthens = Self.has(w, ["uzat"]), shortens = Self.has(w, ["kisalt", "dusur", "indir"])
        let back = w.contains(where: Self.earlier.contains)
        let on = w.contains(where: Self.later.contains) || Self.has(w, ["ertele", "otele"]) || (Self.has(w, ["kaydir"]) && !back)
        let part = Self.part(w)
        if clocks.count > 1 || amounts.count > 1 { isUnclear = true; return }
        if let c = clocks.first {
            guard (0...24).contains(c.hour) else { isUnclear = true; return }
            set(.at(Self.minutes(c, part: part, from: from)))
        }
        if let n = amounts.first {
            if lengthens || shortens { set(reaches ? Length.exactly(n) : Length.by(lengthens ? n : -n)) }
            else if clocks.isEmpty, back || on {
                if back && w.contains(where: Self.later.contains) { isUnclear = true }
                set(Start.by(back ? -n : n))
            } else if Self.has(w, ["cek", "tasi", "degistir"]) && !reaches && clocks.isEmpty { isUnclear = true }
            else { set(Length.exactly(n)) }
        } else if lengthens || shortens {
            set(lengthens ? Length.longer : .shorter)
        }
        guard clocks.isEmpty, amounts.isEmpty, !lengthens, !shortens else { return }
        if back { set(.earlier) }
        else if let part { set(.within(part)) }
        else if w.contains(where: Self.later.contains) || Self.has(w, ["ertele", "otele"]) { set(.later) }
        else if w.contains("gece") { set(.later) }
        else if start == .unsaid, Self.has(w, ["kaydir", "tasi", "cek", "degistir", "yerini", "saatini", "saatine"]) || w.contains("al") { start = .free }
    }

    private static func part(_ w: [String]) -> ClosedRange<Int>? {
        if has(w, ["sabah"]) { return 300...720 }
        if has(w, ["ogleden"]) { return 720...1080 }
        if has(w, ["ogle"]) { return 660...900 }
        if has(w, ["ikindi"]) { return 840...1080 }
        if has(w, ["aksam"]) { return 1020...1439 }
        return nil
    }

    private static func minutes(_ c: (hour: Int, minute: Int, exact: Bool), part: ClosedRange<Int>?, from: Int?) -> Set<Int> {
        let early = (c.hour % 24) * 60 + c.minute
        guard (1...12).contains(c.hour), !c.exact else { return [early] }
        let noon = c.hour == 12 ? 720 + c.minute : early + 720
        let both: Set<Int> = c.hour == 12 ? [noon, c.minute] : [early, noon]
        if let part { let fit = both.filter(part.contains); return fit.isEmpty ? both : fit }

        if (1...5).contains(c.hour), (from ?? 0) < 1200 { return [noon] }
        return both
    }





    func allows(from: (start: Int?, minutes: Int), to: (start: Int?, minutes: Int), inBlocks: Bool = false) -> Bool {
        guard !isUnclear else { return false }
        switch length {
        case .unsaid: guard to.minutes == from.minutes else { return false }
        case .exactly(let n): guard to.minutes == n else { return false }
        case .by(let n): guard to.minutes == from.minutes + n else { return false }
        case .longer: guard to.minutes > from.minutes else { return false }
        case .shorter: guard to.minutes < from.minutes else { return false }
        }
        if start == .unsaid { return length != .unsaid && (inBlocks || from.start == nil || to.start == from.start) }
        guard let new = to.start else { return false }
        if case .at(let hours) = start { return hours.contains(new % 1440) }
        guard let old = from.start else { return true }
        switch start {
        case .by(let n): return new == old + n
        case .earlier: return new < old
        case .later: return new > old
        case .within(let r): return r.contains(new % 1440)
        default: return true
        }
    }


    var isSpecific: Bool { isUnclear || (start != .unsaid && start != .free) || length != .unsaid }


    func contradicts(start new: Int?, minutes: Int) -> Bool {
        if case .at(let hours) = start, let new, !hours.contains(new % 1440) { return true }
        if case .exactly(let n) = length, n != minutes { return true }
        return false
    }
}
