import Foundation
import SharedKernel







public enum CoachLearning {

    public enum DayKind: String, CaseIterable, Sendable {
        case ward, library, free
        public var title: String {
            switch self {
            case .ward: return "Staj/ders günü"
            case .library: return "Kütüphane günü"
            case .free: return "Boş gün"
            }
        }
    }

    public enum Part: Int, CaseIterable, Sendable {
        case morning, afternoon, evening, night

        public var range: Range<Int> {
            switch self {
            case .morning: return 300..<720
            case .afternoon: return 720..<1020
            case .evening: return 1020..<1320
            case .night: return 1320..<1740
            }
        }
        public var title: String {
            switch self {
            case .morning: return "sabah (12:00'ye kadar)"
            case .afternoon: return "öğleden sonra (12:00–17:00)"
            case .evening: return "akşam (17:00–22:00)"
            case .night: return "gece (22:00'den sonra)"
            }
        }
        static func of(_ minute: Int) -> Part? { allCases.first { $0.range.contains(minute) } }
    }


    public struct Work: Equatable, Sendable {
        public var title: String
        public var minutes: Int
        public var isStudy: Bool
        public var kind: TimedKind?
        public var start: Int?
        public var done: Bool

        public var actual: Int?
        public init(title: String, minutes: Int, isStudy: Bool = false, kind: TimedKind? = nil, start: Int? = nil, done: Bool, actual: Int? = nil) {
            self.title = title; self.minutes = minutes; self.isStudy = isStudy; self.kind = kind; self.start = start; self.done = done; self.actual = actual
        }
    }


    public struct Day: Equatable, Sendable {
        public var day: LocalDay
        public var kind: DayKind?
        public var away: Bool

        public var studied: Int?
        public var goal: Int?

        public var runs: [Range<Int>]

        public var work: [Work]
        public var reasons: [String: Int]

        public var undone: Int
        public var plans: Int

        public var woke: Int?
        public init(day: LocalDay, kind: DayKind? = nil, away: Bool = false, studied: Int? = nil, goal: Int? = nil, runs: [Range<Int>] = [],
                    work: [Work] = [], reasons: [String: Int] = [:], undone: Int = 0, plans: Int = 0, woke: Int? = nil) {
            self.day = day; self.kind = kind; self.away = away; self.studied = studied; self.goal = goal; self.runs = runs
            self.work = work; self.reasons = reasons; self.undone = undone; self.plans = plans; self.woke = woke
        }
    }

    public struct Lesson: Equatable, Sendable, Identifiable {

        public let id: String
        public let text: String

        public let basis: String

        public let value: Int?
    }

    public struct Waiting: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let have: Int
        public let need: Int
    }

    public struct Result: Equatable, Sendable {
        public var lessons: [Lesson] = []
        public var waiting: [Waiting] = []
    }


    public static let window = 56
    static let dayNeed = 5, wakeNeed = 5, hourNeed = 10, lengthNeed = 4, timedNeed = 6, reasonNeed = 5, planNeed = 7, recoveryNeed = 2

    public static func read(_ all: [Day], recoveries: [(day: LocalDay, held: Bool)] = []) -> Result {
        let days = all.filter { !$0.away }.sorted { $0.day < $1.day }


        let ticked = days.filter { d in d.work.contains(where: \.done) }
        var out = Result()
        func wait(_ id: String, _ title: String, _ have: Int, _ need: Int) { out.waiting.append(.init(id: id, title: title, have: have, need: need)) }


        for kind in DayKind.allCases {
            let own = days.filter { $0.kind == kind }.compactMap(\.studied).filter { $0 > 0 }
            guard own.count >= dayNeed else { wait("study." + kind.rawValue, kind.title + " ders süresi", own.count, dayNeed); continue }
            let m = middle(own) / 15 * 15
            guard m > 0 else { continue }
            let low = own.sorted()[own.count / 4], high = own.sorted()[own.count * 3 / 4]
            out.lessons.append(.init(id: "study." + kind.rawValue,
                text: "\(kind.title): ders çalıştığın günlerde genelde \(TodayText.duration(m)) çalışıyorsun (çoğu gün \(TodayText.duration(low))–\(TodayText.duration(high))).",
                basis: "\(own.count) günün kaydına göre", value: m))
        }



        for kind in DayKind.allCases {
            let own = days.filter { $0.kind == kind }.compactMap(\.woke).filter { (300..<1080).contains($0) }
            guard own.count >= wakeNeed else { wait("wake." + kind.rawValue, kind.title + " kalkış saati", own.count, wakeNeed); continue }
            let sorted = own.sorted(), m = middle(own) / 15 * 15
            out.lessons.append(.init(id: "wake." + kind.rawValue,
                text: "\(kind.title): genelde \(TodayText.clock(m)) civarı kalkıyorsun (çoğu gün \(TodayText.clock(sorted[own.count / 4]))–\(TodayText.clock(sorted[own.count * 3 / 4]))).",
                basis: "kalkışını söylediğin \(own.count) güne göre", value: nil))
        }



        let timed = ticked.flatMap(\.work).filter { $0.isStudy }
        let byPart = Dictionary(grouping: timed.compactMap { w in w.start.flatMap(Part.of).map { ($0, w.done) } }, by: \.0).filter { $0.value.count >= timedNeed }
        let rates = byPart.mapValues { v in Double(v.filter(\.1).count) / Double(v.count) }
        let studyDays = days.filter { !$0.runs.isEmpty }
        if rates.count >= 2, let best = rates.max(by: { ($0.value, -$0.key.rawValue) < ($1.value, -$1.key.rawValue) }), let worst = rates.min(by: { ($0.value, $0.key.rawValue) < ($1.value, $1.key.rawValue) }),
           best.value - worst.value >= 0.2 {
            out.lessons.append(.init(id: "hours",
                text: "Planlanan dersleri en çok \(best.key.title) tamamlıyorsun (%\(percent(best.value))); en az \(worst.key.title) (%\(percent(worst.value))).",
                basis: "\(byPart.values.reduce(0) { $0 + $1.count }) planlı derse göre", value: nil))
        } else if studyDays.count >= hourNeed {
            var minutes: [Part: Int] = [:]
            for r in studyDays.flatMap(\.runs) { for p in Part.allCases { minutes[p, default: 0] += max(min(r.upperBound, p.range.upperBound) - max(r.lowerBound, p.range.lowerBound), 0) } }
            let total = minutes.values.reduce(0, +)
            if total > 0, let best = minutes.max(by: { ($0.value, -$0.key.rawValue) < ($1.value, -$1.key.rawValue) }), Double(best.value) / Double(total) >= 0.4 {
                out.lessons.append(.init(id: "hours", text: "En çok \(best.key.title) çalışıyorsun (sürenin yaklaşık %\(percent(Double(best.value) / Double(total))) kadarı). Bu, o saatin daha verimli olduğunu göstermez.",
                                         basis: "\(studyDays.count) günün sayaç kaydına göre", value: nil))
            }
        } else { wait("hours", "Çalıştığın saatler", studyDays.count, hourNeed) }


        let lengths = Dictionary(grouping: days.flatMap(\.work).filter { $0.actual != nil && $0.minutes > 0 }, by: { TaskShaping.matchKey($0.title) })
        for (key, own) in lengths.sorted(by: { $0.key < $1.key }) where own.count >= lengthNeed {
            let real = middle(own.compactMap(\.actual)), plan = middle(own.map(\.minutes))
            guard abs(real - plan) * 100 >= plan * 20, abs(real - plan) >= 10 else { continue }
            let value = max((real + 2) / 5 * 5, 5)
            out.lessons.append(.init(id: "length." + key, text: "\"\(own.last!.title)\" için \(TodayText.duration(plan)) planlanıyor ama genelde \(TodayText.duration(value)) sürüyor.",
                                     basis: "\(own.count) seferin süresine göre", value: value))
        }


        let jobs = Dictionary(grouping: ticked.flatMap { d in d.work.map { (d.day, $0) } }, by: { TaskShaping.matchKey($0.1.title) })
        for (key, own) in jobs.sorted(by: { $0.key < $1.key }) {
            let planned = Dictionary(grouping: own, by: \.0), open = planned.filter { !$0.value.contains { $0.1.done } }
            guard planned.count >= 4, open.count * 4 >= planned.count * 3 else { continue }
            out.lessons.append(.init(id: "late." + key, text: "\"\(own.last!.1.title)\" çoğunlukla sonraya kalıyor: planda olduğu \(planned.count) günün \(open.count) tanesinde yapıldı işareti yok.",
                                     basis: "başka işleri işaretlediğin günlere göre", value: nil))
        }


        for (kind, name) in [(TimedKind.workout, "Spor"), (.drums, "Bateri")] {
            let own = ticked.flatMap(\.work).filter { $0.kind == kind }.compactMap { w in w.start.flatMap(Part.of).map { ($0, w.done) } }
            guard own.count >= timedNeed else { wait("time." + kind.rawValue, name + " için uygun saat", own.count, timedNeed); continue }
            let parts = Dictionary(grouping: own, by: \.0).filter { $0.value.count >= 3 }.mapValues { v in (v.filter(\.1).count, v.count) }
            guard let best = parts.max(by: { (Double($0.value.0) / Double($0.value.1), $0.value.1, -$0.key.rawValue) < (Double($1.value.0) / Double($1.value.1), $1.value.1, -$1.key.rawValue) }),
                  best.value.0 * 2 >= best.value.1, parts.count >= 2,
                  parts.contains(where: { $0.key != best.key && $0.value.0 * best.value.1 * 5 <= best.value.0 * $0.value.1 * 4 }) else { continue }
            out.lessons.append(.init(id: "time." + kind.rawValue, text: "\(name) en çok \(best.key.title) yapılıyor (\(best.value.1) planın \(best.value.0) tanesi).",
                                     basis: "\(own.count) plana göre", value: nil))
        }


        let reasons = days.reduce(into: [String: Int]()) { $0.merge($1.reasons, uniquingKeysWith: +) }
        let given = reasons.values.reduce(0, +)
        if given >= reasonNeed, let top = reasons.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), top.value * 5 >= given * 2 {
            let title = PostponeReason(rawValue: top.key)?.title.lowercased(with: Locale(identifier: "tr_TR")) ?? top.key
            out.lessons.append(.init(id: "reason", text: "İşleri en çok \"\(title)\" diye erteliyorsun (\(given) nedenin \(top.value) tanesi).", basis: "senin yazdığın nedenlere göre", value: nil))
        } else if given < reasonNeed { wait("reason", "Erteleme nedenleri", given, reasonNeed) }


        let planned = days.filter { ($0.goal ?? 0) > 0 && $0.studied != nil && !$0.work.isEmpty }
        if planned.count >= planNeed {
            let share = middle(planned.map { min(($0.studied ?? 0) * 100 / max($0.goal ?? 1, 1), 200) })
            if share < 80 {
                out.lessons.append(.init(id: "plan", text: "Yaptığım planlar fazla dolu: ders hedefinin genelde yaklaşık %\(share) kadarı gerçekleşiyor. Hedefleri buna göre küçülteyim.",
                                         basis: "\(planned.count) planlı güne göre", value: share))
            }
        } else { wait("plan", "Planların tutma oranı", planned.count, planNeed) }
        let plans = days.reduce(0) { $0 + $1.plans }, undone = days.reduce(0) { $0 + $1.undone }
        if plans >= planNeed, undone * 3 >= plans {
            out.lessons.append(.init(id: "undone", text: "Planlarımın \(undone) tanesini geri aldın (\(plans) plandan). Uygulamadan önce daha çok sorayım.", basis: "son sekiz haftaya göre", value: nil))
        }


        if recoveries.count >= recoveryNeed {
            let held = recoveries.filter(\.held).count
            out.lessons.append(.init(id: "recovery", text: held * 2 >= recoveries.count
                ? "Hafif başlayıp artan toparlanma planı sende işe yarıyor: \(recoveries.count) plandan \(held) tanesini sürdürdün."
                : "Toparlanma planlarının \(recoveries.count - held) tanesini sürdüremedin (\(recoveries.count) plandan). Daha hafif başlatayım.",
                basis: "uyguladığın toparlanma planlarına göre", value: held * 2 >= recoveries.count ? nil : 1))
        } else { wait("recovery", "Toparlanma planlarının sonucu", recoveries.count, recoveryNeed) }
        return out
    }



    public static func reworded(_ id: String, text: String, value: Int) -> String? {
        if id.hasPrefix("study."), let kind = DayKind(rawValue: String(id.dropFirst(6))) { return "\(kind.title): planda \(TodayText.duration(value)) ders kullan." }
        if id.hasPrefix("length."), let a = text.firstIndex(of: "\""), let b = text.lastIndex(of: "\""), a < b { return String(text[a...b]) + " için planda \(TodayText.duration(value)) kullan." }
        return nil
    }


    static func isReworded(_ text: String) -> Bool { text.contains("planda ") && (text.hasSuffix(" kullan.")) }

    static func middle(_ values: [Int]) -> Int { values.isEmpty ? 0 : values.sorted()[values.count / 2] }
    static func percent(_ x: Double) -> Int { Int((x * 100).rounded()) }
}

extension CoachMemory {

    public struct Lesson: Codable, Equatable, Sendable, Identifiable {
        public var id: String

        public var text: String
        public var value: Int?
        public var accepted: Bool

        public var day: String

        public var mine: Bool?

        public var turn: Int?
    }
    static let lessonLimit = 80, textLimit = 200





    mutating func hush(_ lesson: Lesson) { hush(lesson.id, after: lesson.turn) }

    mutating func hush(_ id: String, after turn: Int?) {
        var all = hushed ?? [:]
        guard !id.isEmpty, id.count <= Self.idLimit, all[id] != nil || all.count < Self.hushedLimit else { return }
        all[id] = min(max(all[id] ?? 0, max(turn ?? 0, 0) + 1), Self.turnLimit)
        hushed = all
    }

    var hushIsFull: Bool { (hushed ?? [:]).count >= Self.hushedLimit }
}


public struct LearnedLine: Equatable, Sendable, Identifiable {
    public enum State: Equatable, Sendable { case new, accepted, changed(CoachLearning.Lesson) }
    public let id: String
    public let text: String
    public let basis: String?
    public let value: Int?
    public let state: State
}

extension CoachPilotState {


    public func learningDay(_ day: LocalDay, studied: Int?, runs: [Range<Int>], goal: Int?) -> CoachLearning.Day {
        let r = record(for: day)
        let last = r.accepted.last
        let plan = try? acceptedPlan(for: day)
        let starts = Dictionary((plan?.items ?? []).map { ($0.taskID.rawValue, $0.range.start) }, uniquingKeysWith: { a, _ in a })
        let done = Dictionary(r.completed.map { ($0.taskID, $0) }, uniquingKeysWith: { a, _ in a })

        let clock = last?.input.form == nil || last?.input.form == PlanForm.timed.rawValue
        let work = (last?.input.tasks ?? []).map { t -> CoachLearning.Work in
            let tick = done[t.id]
            let actual: Int? = tick.flatMap { c in c.auto != nil ? nil : c.minutes ?? (c.observation != nil ? c.end - c.start : nil) }
            let module = try? Codes.module(t.module)
            return .init(title: t.title, minutes: t.minutes, isStudy: t.module == Codes.module(.study),
                         kind: module.flatMap { TaskShaping.timedKind(forTitle: t.title, module: $0) },
                         start: clock ? starts[t.id] : nil, done: tick != nil, actual: actual)
        }
        var kind: CoachLearning.DayKind?
        if r.outing?.kind == .library { kind = .library }
        else if r.outing?.kind == .internship { kind = .ward }
        else if let k = studyDayKind(on: day) { kind = k == .classDay ? .ward : .free }
        var reasons: [String: Int] = [:]
        for code in (r.postponeReasons ?? [:]).values { reasons[code, default: 0] += 1 }
        return .init(day: day, kind: kind, away: isAway(day), studied: studied, goal: goal, runs: runs, work: work, reasons: reasons,
                     undone: r.accepted.filter { $0.restores != nil }.count, plans: r.accepted.filter { $0.restores == nil }.count, woke: r.woke)
    }



    public func finishedRecoveries(before today: LocalDay, studied: (LocalDay) -> Int?) -> [(day: LocalDay, held: Bool)] {
        (memory?.recoveries ?? []).compactMap { r in
            if r.fell == true, let from = try? Self.day(fromKey: r.day) { return (from, false) }
            guard r.undone != true, let from = try? Self.day(fromKey: r.day) else { return nil }
            let days = r.added.keys.compactMap { try? Self.day(fromKey: $0) }.filter { $0 >= from }
            guard let last = days.max(), last < today, !days.isEmpty else { return nil }

            let known = days.compactMap(studied)
            guard !known.isEmpty else { return nil }
            return (from, known.filter { $0 >= 20 }.count * 3 >= known.count * 2)
        }
    }



    public func learned(_ result: CoachLearning.Result) -> [LearnedLine] {
        let mine = Dictionary((memory?.lessons ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [LearnedLine] = result.lessons.filter { mine[$0.id] == nil }.map { .init(id: $0.id, text: $0.text, basis: $0.basis, value: $0.value, state: .new) }
        let now = Dictionary(result.lessons.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for l in (memory?.lessons ?? []) where l.accepted {
            let fresh = now[l.id]
            var state = LearnedLine.State.accepted
            if l.mine != true, let fresh, let a = l.value, let b = fresh.value, abs(a - b) * 5 >= max(a, 1) { state = .changed(fresh) }
            out.append(.init(id: l.id, text: l.text, basis: fresh?.basis, value: l.value, state: state))
        }
        return out
    }


    public var refusedLessons: [CoachMemory.Lesson] { (memory?.lessons ?? []).filter { !$0.accepted } }



    @discardableResult
    public mutating func answerLesson(_ lesson: CoachLearning.Lesson, accepted: Bool, text: String? = nil, value: Int? = nil, keep: Bool = false, on day: LocalDay, operationID: OperationID) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        var text = text
        if let value, value != lesson.value, text == nil || text?.trimmingCharacters(in: .whitespacesAndNewlines) == lesson.text, memory?.lessons?.first(where: { $0.id == lesson.id })?.mine != true || CoachLearning.isReworded(lesson.text) {
            text = CoachLearning.reworded(lesson.id, text: lesson.text, value: value) ?? text
        }
        let words = text.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(CoachMemory.textLimit)) }.flatMap { $0.isEmpty ? nil : $0 }
        let changed = words.map { $0 != lesson.text } == true || (value != nil && value != lesson.value)

        let was = memory?.lessons?.first { $0.id == lesson.id }
        let his = accepted && was?.mine == true && was?.text == (words ?? lesson.text) && was?.value == (value ?? lesson.value)
        var m = memory ?? CoachMemory()
        var all = (m.lessons ?? []).filter { $0.id != lesson.id }
        all.append(.init(id: lesson.id, text: words ?? lesson.text, value: value ?? lesson.value, accepted: accepted, day: day.description, mine: changed || keep || his ? true : nil,

                         turn: m.hushed?[lesson.id]))

        for dropped in all.dropLast(CoachMemory.lessonLimit) { m.hush(dropped) }
        m.lessons = Array(all.suffix(CoachMemory.lessonLimit))
        memory = m
        remember(operationID)
        return true
    }


    @discardableResult
    public mutating func deleteLesson(_ id: String, operationID: OperationID) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue), memory?.lessons?.contains(where: { $0.id == id }) == true else { return false }
        if let lesson = memory?.lessons?.first(where: { $0.id == id }) { memory?.hush(lesson) }
        memory?.lessons?.removeAll { $0.id == id }
        if memory?.lessons?.isEmpty == true { memory?.lessons = nil }
        if memory?.isEmpty == true { memory = nil }
        remember(operationID)
        return true
    }


    public func lesson(_ id: String) -> CoachMemory.Lesson? {
        guard let memory else { return nil }
        return memory.lessons?.first { $0.id == id && $0.accepted && memory.lives($0) }
    }



    public func learnedStudy(free: Bool, library: Bool) -> Int? {
        let kind: CoachLearning.DayKind = library ? .library : free ? .free : .ward
        guard let m = lesson("study." + kind.rawValue)?.value, (30...840).contains(m) else { return nil }
        return m
    }



    func fittedGuess(_ minutes: Int) -> Int {
        guard let share = lesson("plan")?.value, (30..<100).contains(share) else { return minutes }
        return max(minutes * share / 100 / 15 * 15, 30)
    }


    public var wantsGentleRecovery: Bool { lesson("recovery")?.value == 1 }



    public var learnsFromRecords: Bool { memory?.learning?.off != true }

    @discardableResult
    public mutating func setLearnsFromRecords(_ on: Bool, operationID: OperationID) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue), learnsFromRecords != on else { return false }
        var m = memory ?? CoachMemory()

        m.learning = .init(off: !on, turn: min(max(m.learning?.turn ?? 0, 0), CoachMemory.turnLimit - 1) + 1)
        memory = m
        remember(operationID)
        return true
    }



    static func mayBeObserved(_ id: String) -> Bool {
        id == "hours" || id == "reason" || ["time.", "wake.", "late."].contains { id.hasPrefix($0) }
    }







    public func observationLines(_ result: CoachLearning.Result?) -> [String] {
        guard learnsFromRecords, memory?.hushIsFull != true, let result else { return [] }
        let answered = Set((memory?.lessons ?? []).map(\.id)).union((memory?.hushed ?? [:]).keys)
        let open = result.lessons.filter { !answered.contains($0.id) && Self.mayBeObserved($0.id) }
        guard !open.isEmpty else { return [] }
        return ["Kayıtlardan gözlemler (Kişi henüz doğrulamadı; kesin tercih ya da neden değil, ilişkiyi neden gibi sunma. Plan önerirken gözetebilirsin, gözettiğinde kısaca neye dayandığını söyle. Açık isteği, kuralları ve doğruladıkları bunlardan önce gelir; hedefi, ders süresini ya da bir işin süresini bunlarla değiştirme): "
                + open.prefix(8).map { $0.text + " [" + $0.basis + "]" }.joined(separator: " ")]
    }





    public var withdrawnLearning: String? {
        let gone = (memory?.hushed ?? [:]).sorted { $0.key < $1.key }.flatMap { [$0.key, String($0.value)] }
        let refused = (memory?.lessons ?? []).filter { !$0.accepted }.map(\.id).sorted()

        let reworded = (memory?.lessons ?? []).filter { $0.accepted && $0.mine == true }.sorted { $0.id < $1.id }.flatMap { [$0.id, $0.text, $0.value.map(String.init) ?? ""] }

        let turn = memory?.learning?.turn ?? 0
        guard !gone.isEmpty || !refused.isEmpty || !reworded.isEmpty || turn > 0 else { return nil }




        let parts: [String] = [String(gone.count)] + gone + [String(refused.count)] + refused + [String(reworded.count)] + reworded + [String(turn), learnsFromRecords ? "açık" : "kapalı"]
        var h: UInt64 = 0xcbf29ce484222325
        for part in parts {
            for b in "\(part.utf8.count):".utf8 + Array(part.utf8) { h ^= UInt64(b); h = h &* 0x100000001b3 }
        }
        return "öğrenme-" + String(h, radix: 16)
    }


    public var lessonLines: [String] {
        let all = (memory?.lessons ?? []).filter { $0.accepted && memory?.lives($0) == true }
        guard !all.isEmpty else { return [] }
        return ["Kişi hakkında öğrenilenler (kendisi doğruladı; açık isteği ve kuralları bunlardan önce gelir): " + all.prefix(20).map { l in l.text + (l.mine == true && !CoachLearning.isReworded(l.text) && l.id != "plan" && l.id != "recovery" ? l.value.map { " (planda: \(TodayText.duration($0)))" } ?? "" : "") }.joined(separator: " ")]
    }
}
