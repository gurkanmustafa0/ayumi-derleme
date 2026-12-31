import Foundation
import SharedKernel










extension CoachPilotState {

    public enum GoalMeasure: String, Codable, CaseIterable, Sendable {

        case tusHours

        case workouts

        case drumsHours

        case weightKg

        case fatPercent


        case fatKg



        case tusBookPercent





        case tusBookFillPercent


        public var namesBook: Bool { self == .tusBookPercent || self == .tusBookFillPercent }


        public var range: ClosedRange<Double> {
            switch self {
            case .tusHours: return 1...1000
            case .workouts: return 1...100
            case .drumsHours: return 1...500
            case .weightKg: return 30...300
            case .fatPercent: return 3...60
            case .fatKg: return 1...150
            case .tusBookPercent, .tusBookFillPercent: return 1...100
            }
        }
    }

    public struct LongTermGoal: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var title: String

        public var month: String?





        public var day: String?


        public var bookID: UUID?


        public var wish: Bool?


        public var fills: Bool?





        public var reviews: Bool?

        public init(id: UUID = UUID(), title: String, month: String? = nil, day: String? = nil,
                    bookID: UUID? = nil, wish: Bool? = nil, fills: Bool? = nil, reviews: Bool? = nil) {
            self.fills = fills
            self.reviews = reviews
            self.id = id
            self.title = title
            self.month = month
            self.day = day
            self.bookID = bookID
            self.wish = wish
        }


        public var dueDay: LocalDay? { day.flatMap(GoalText.day) }
    }




    public enum DatedGoalStanding: Equatable, Sendable {

        case done

        case overdue(left: Int?)

        case unknownLeft

        case unknownPace(left: Int, days: Int, needed: Double)
        case onTrack(left: Int, days: Int, needed: Double, pace: Double)
        case behind(left: Int, days: Int, needed: Double, pace: Double)





        public static func make(left: Int?, pace: Double?, samples: Int, today: LocalDay, due: LocalDay) -> Self {
            if left == 0 { return .done }
            if due < today { return .overdue(left: left) }
            guard let left, left > 0 else { return .unknownLeft }

            let days = due.days(since: today) + 1
            let needed = Double(left) / Double(days)
            guard let pace, pace.isFinite, pace > 0, samples >= 2 else { return .unknownPace(left: left, days: days, needed: needed) }
            return pace >= needed ? .onTrack(left: left, days: days, needed: needed, pace: pace)
                : .behind(left: left, days: days, needed: needed, pace: pace)
        }





        static let caveat = ". Bu yalnız takvim günü hesabı; o günlerde gerçekten ne kadar boş vakti olduğu (okul, nöbet, izin) BİLİNMİYOR, yetişir deme"



        public func line(unit: String, room: GoalRoom?, minutesNeeded: Double?) -> String? {
            guard var text = line(unit: unit) else { return nil }
            guard let room else { return text }
            switch self {
            case .done, .overdue, .unknownLeft: return text
            case .unknownPace, .onTrack, .behind:
                if text.hasSuffix(Self.caveat) { text.removeLast(Self.caveat.count) }
                return text + ". Bu yalnız takvim günü hesabı" + room.line(minutesNeeded: minutesNeeded)
            }
        }



        public func isLate(room: GoalRoom?, minutesNeeded: Double?) -> Bool {
            switch self {
            case .behind: return true
            case .onTrack, .unknownPace: return room?.cannotFit(minutesNeeded: minutesNeeded) ?? false
            case .done, .overdue, .unknownLeft: return false
            }
        }


        public func line(unit: String) -> String? {
            switch self {
            case .done: return nil
            case .overdue(let left):
                return "tarihi geçti, hedef açık" + (left.map { ", kalan \($0) \(unit)" } ?? ", kalan bilinmiyor")
            case .unknownLeft: return "kalan miktar bilinmiyor; gidişat hesaplanamadı"
            case .unknownPace(let left, let days, let needed):
                return "kalan \(left) \(unit), \(days) gün; günde ~\(GoalText.number(needed)) \(unit) gerekir; hız için yeterli kayıt yok (bilinmiyor)" + Self.caveat
            case .onTrack(let left, let days, let needed, let pace):
                return "kalan \(left) \(unit), \(days) gün; günde ~\(GoalText.number(needed)) gerekir, kayıtlı hız ~\(GoalText.number(pace)): takvim günü hesabıyla hız yetiyor" + Self.caveat
            case .behind(let left, let days, let needed, let pace):
                return "kalan \(left) \(unit), \(days) gün; günde ~\(GoalText.number(needed)) gerekir, kayıtlı hız ~\(GoalText.number(pace)): bütün takvim günleri kullanılsa bile bu hız yetmiyor (GERİDE)" + Self.caveat
            }
        }
    }








    public struct GoalRoom: Equatable, Sendable {

        public let days: Int

        public let known: Int

        public let keptMinutes: Int

        public let freeMinutes: Int

        public init(days: Int, known: Int, keptMinutes: Int, freeMinutes: Int) {
            self.days = days; self.known = known; self.keptMinutes = keptMinutes; self.freeMinutes = freeMinutes
        }


        public static let scanDays = 62

        static let span = LocalDay.planningRolloverMinutes..<24 * 60


        public static func make(today: LocalDay, nowMinute: Int, due: LocalDay, kept: (LocalDay) -> [Range<Int>]?) -> GoalRoom? {
            guard due >= today else { return nil }
            let days = due.days(since: today) + 1
            var known = 0, taken = 0, free = 0, day = today
            for index in 0..<min(days, scanDays) {
                let from = index == 0 ? min(max(nowMinute, span.lowerBound), span.upperBound) : span.lowerBound
                if let ranges = kept(day) {
                    known += 1

                    var covered = 0, cursor = from
                    for r in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                        let low = max(r.lowerBound, cursor), high = min(r.upperBound, span.upperBound)
                        if low < high { covered += high - low; cursor = high }
                    }
                    taken += covered
                    free += span.upperBound - from - covered
                }
                guard let next = try? day.adding(days: 1) else { break }
                day = next
            }
            return GoalRoom(days: days, known: known, keptMinutes: taken, freeMinutes: free)
        }



        public func cannotFit(minutesNeeded: Double?) -> Bool {
            guard let minutesNeeded, minutesNeeded.isFinite, known == days else { return false }
            return minutesNeeded > Double(freeMinutes)
        }





        public func line(minutesNeeded: Double?) -> String {
            func hours(_ minutes: Double) -> String { GoalText.number(minutes / 60) + " sa" }
            var text = known == 0 ? ". Kalan günlerin hiçbiri okunamadı; o günlerde ne kadar boş vakti olduğu BİLİNMİYOR"
                : ". Kalan \(days) günün \(known)'i okundu: taşınamayan işler (okul, sabit saat, takvim) \(hours(Double(keptMinutes))) tutuyor, geriye en çok \(hours(Double(freeMinutes))) kalıyor (uyku ve yemek düşülmedi)"
            if known > 0, known < days { text += "; \(days - known) gün okunamadı, o günler BİLİNMİYOR" }
            if let minutesNeeded, minutesNeeded.isFinite, minutesNeeded > 0 {
                text += ". Kayıtlı çalışma süresine göre kalan iş ~\(hours(minutesNeeded)) ister"
                if cannotFit(minutesNeeded: minutesNeeded) { text += ": bilinen boş vakte SIĞMIYOR (GERİDE)" }
                else { text += "; sığar demek için yetmez, yetişir deme" }
            } else {
                text += ". Sayfa başına süre kaydı yok; kalan işin kaç saat istediği BİLİNMİYOR, yetişir deme"
            }
            return text
        }
    }

    public struct PeriodGoal: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var title: String

        public var measure: GoalMeasure?

        public var target: Double?



        public var bookID: UUID?

        public init(id: UUID = UUID(), title: String, measure: GoalMeasure? = nil, target: Double? = nil,
                    bookID: UUID? = nil) {
            self.id = id
            self.title = title
            self.measure = measure
            self.target = target
            self.bookID = bookID
        }
    }

    public struct Period: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID

        public var start: String


        public var end: String?
        public var goals: [PeriodGoal]

        public init(id: UUID = UUID(), start: LocalDay, end: LocalDay? = nil, goals: [PeriodGoal] = []) {
            self.id = id
            self.start = start.description
            self.end = end?.description
            self.goals = goals
        }

        public func startDay() throws -> LocalDay { try CoachPilotState.day(fromKey: start) }


        public func endDay() throws -> LocalDay {
            if let end { return try CoachPilotState.day(fromKey: end) }
            return try startDay().adding(days: CoachPilotState.periodDays - 1)
        }


        public var length: Int {
            guard let s = try? startDay(), let e = try? endDay() else { return CoachPilotState.periodDays }
            return e.days(since: s) + 1
        }


        public func dayNumber(on today: LocalDay) -> Int? {
            guard let s = try? startDay() else { return nil }
            return today.days(since: s) + 1
        }

        public func isOver(on today: LocalDay) -> Bool {
            guard let end = try? endDay() else { return false }
            return today > end
        }
    }


    public struct PeriodResults: Codable, Equatable, Sendable {
        public struct Goal: Codable, Equatable, Sendable {
            public var goalID: UUID

            public var value: Double?

            public var met: Bool?

            public init(goalID: UUID, value: Double?, met: Bool?) {
                self.goalID = goalID
                self.value = value
                self.met = met
            }
        }


        public var tusMinutes: Int?

        public var workouts: Int?

        public var workoutsPlanned: Int?
        public var drumsMinutes: Int?

        public var weightStart: Double?
        public var weightEnd: Double?

        public var fatPercentStart: Double?
        public var fatPercentEnd: Double?



        public var fatKgStart: Double?
        public var fatKgEnd: Double?
        public var goals: [Goal]

        public init(tusMinutes: Int? = nil, workouts: Int? = nil, workoutsPlanned: Int? = nil, drumsMinutes: Int? = nil,
                    weightStart: Double? = nil, weightEnd: Double? = nil, fatPercentStart: Double? = nil,
                    fatPercentEnd: Double? = nil, fatKgStart: Double? = nil, fatKgEnd: Double? = nil,
                    goals: [Goal] = []) {
            self.tusMinutes = tusMinutes
            self.workouts = workouts
            self.workoutsPlanned = workoutsPlanned
            self.drumsMinutes = drumsMinutes
            self.weightStart = weightStart
            self.weightEnd = weightEnd
            self.fatPercentStart = fatPercentStart
            self.fatPercentEnd = fatPercentEnd
            self.fatKgStart = fatKgStart
            self.fatKgEnd = fatKgEnd
            self.goals = goals
        }

        public func result(for goalID: UUID) -> Goal? { goals.first { $0.goalID == goalID } }
    }

    public struct ClosedPeriod: Codable, Equatable, Sendable, Identifiable {
        public var period: Period

        public var closedOn: String
        public var note: String?
        public var results: PeriodResults

        public var id: UUID { period.id }
    }

    public struct GoalBook: Codable, Equatable, Sendable {

        public var longTerm: [LongTermGoal]

        public var period: Period?

        public var past: [ClosedPeriod]

        public init(longTerm: [LongTermGoal] = [], period: Period? = nil, past: [ClosedPeriod] = []) {
            self.longTerm = longTerm
            self.period = period
            self.past = past
        }

        private enum CodingKeys: String, CodingKey { case longTerm, period, past }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            longTerm = try c.decodeIfPresent([LongTermGoal].self, forKey: .longTerm) ?? []
            period = try c.decodeIfPresent(Period.self, forKey: .period)
            past = try c.decodeIfPresent([ClosedPeriod].self, forKey: .past) ?? []
        }

        func validate() throws {
            guard longTerm.count <= CoachPilotState.longTermLimit, past.count <= CoachPilotState.pastPeriodLimit else {
                throw CoachPilotError.invalidRecord("goals")
            }
            for g in longTerm { try CoachPilotState.checkLongTerm(g) }
            if let period { try CoachPilotState.checkPeriod(period) }
            for p in past {
                try CoachPilotState.checkPeriod(p.period)
                guard try CoachPilotState.day(fromKey: p.closedOn) > p.period.endDay() else {
                    throw CoachPilotError.invalidRecord("goals")
                }
                if let n = p.note, (try? CoachPilotState.cleanPeriodNote(n)) != n {
                    throw CoachPilotError.invalidRecord("goals")
                }
                try CoachPilotState.checkResults(p.results, period: p.period)
            }
            let ids = longTerm.map(\.id) + (period.map { [$0.id] } ?? []) + past.map(\.id)
            guard Set(ids).count == ids.count else { throw CoachPilotError.invalidRecord("goals") }
        }
    }


    public static let periodDays = 28
    public static let periodLengths = 7...366
    public static let longTermLimit = 3
    public static let periodGoalLimit = 5
    public static let pastPeriodLimit = 200
    public static let goalTitleLimit = 60
    public static let periodNoteLimit = 300




    static func cleanGoalText(_ text: String?, limit: Int) throws -> String? {
        guard let text else { return nil }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        guard t.count <= limit, !t.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw CoachPilotError.invalidRecord("goals")
        }
        return t
    }





    public static func cleanPeriodNote(_ text: String?) throws -> String? {
        guard let text else { return nil }
        let t = sanitizedPeriodNote(text)
        if t.isEmpty { return nil }
        guard t.count <= periodNoteLimit else { throw CoachPilotError.invalidRecord("periodNote") }
        return t
    }


    public static func periodNoteLength(_ text: String) -> Int { sanitizedPeriodNote(text).count }

    static func sanitizedPeriodNote(_ text: String) -> String {
        var t = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        t = String(String.UnicodeScalarView(t.unicodeScalars.compactMap { u -> Unicode.Scalar? in
            if u == "\n" { return u }
            if u == "\t" { return " " }
            return CharacterSet.controlCharacters.contains(u) ? nil : u
        }))
        while t.contains("\n\n\n") { t = t.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func checkMonth(_ month: String) throws {
        let parts = month.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 4, parts[1].count == 2, let y = Int(parts[0]), let m = Int(parts[1]),
              (2000...2200).contains(y), (1...12).contains(m) else { throw CoachPilotError.invalidRecord("goals") }
    }

    static func checkLongTerm(_ g: LongTermGoal) throws {
        guard try cleanGoalText(g.title, limit: goalTitleLimit) == g.title else { throw CoachPilotError.invalidRecord("goals") }
        if let m = g.month { try checkMonth(m) }
        if let d = g.day {
            guard GoalText.day(d) != nil, g.month == String(d.prefix(7)) else { throw CoachPilotError.invalidRecord("goals") }
        }
        if g.fills != nil { guard g.fills == true, g.bookID != nil else { throw CoachPilotError.invalidRecord("goals") } }
        if g.reviews != nil { guard g.reviews == true, g.day != nil, g.fills == nil else { throw CoachPilotError.invalidRecord("goals") } }
    }

    static func checkGoal(_ g: PeriodGoal) throws {
        guard try cleanGoalText(g.title, limit: goalTitleLimit) == g.title else { throw CoachPilotError.invalidRecord("goals") }
        guard (g.measure == nil) == (g.target == nil) else { throw CoachPilotError.invalidRecord("goals") }
        if let m = g.measure, let t = g.target, !(t.isFinite && m.range.contains(t)) {
            throw CoachPilotError.invalidRecord("goals")
        }
        let namesBook: Bool = g.measure?.namesBook ?? false
        guard namesBook == (g.bookID != nil) else { throw CoachPilotError.invalidRecord("goals") }
    }

    static func checkPeriod(_ p: Period) throws {
        let s = try p.startDay(), e = try p.endDay()
        guard periodLengths.contains(e.days(since: s) + 1) else { throw CoachPilotError.invalidRecord("goals") }
        guard p.goals.count <= periodGoalLimit, Set(p.goals.map(\.id)).count == p.goals.count else {
            throw CoachPilotError.invalidRecord("goals")
        }
        for g in p.goals { try checkGoal(g) }
    }





    static func checkResults(_ r: PeriodResults, period: Period) throws {
        let minutes = [r.tusMinutes, r.drumsMinutes].compactMap { $0 }
        let kg = [r.weightStart, r.weightEnd].compactMap { $0 }
        let fat = [r.fatPercentStart, r.fatPercentEnd].compactMap { $0 }
        let fatKg = [r.fatKgStart, r.fatKgEnd].compactMap { $0 }
        let known = Set(period.goals.map(\.id))
        let bookGoals: Set<UUID> = Set(period.goals.filter { $0.measure?.namesBook ?? false }.map(\.id))

        let days = period.length
        guard minutes.allSatisfy({ (0...(days * 24 * 60)).contains($0) }),
              r.workouts.map({ (0...days).contains($0) }) ?? true,
              r.workoutsPlanned.map({ (0...(14 * days / 7)).contains($0) }) ?? true,
              kg.allSatisfy({ $0.isFinite && GoalMeasure.weightKg.range.contains($0) }),
              fat.allSatisfy({ $0.isFinite && GoalMeasure.fatPercent.range.contains($0) }),
              fatKg.allSatisfy({ $0.isFinite && $0 > 0 && $0 < GoalMeasure.weightKg.range.upperBound }),
              r.goals.allSatisfy({ known.contains($0.goalID) && ($0.value.map { $0.isFinite && $0 >= 0 && $0 < 1e12 } ?? true) }),

              r.goals.allSatisfy({ !bookGoals.contains($0.goalID) || ($0.value.map { (0...100).contains($0) } ?? true) }),
              Set(r.goals.map(\.goalID)).count == r.goals.count else { throw CoachPilotError.invalidRecord("goals") }
    }


    static func cleanGoals(_ goals: [PeriodGoal]) throws -> [PeriodGoal] {
        guard goals.count <= periodGoalLimit else { throw CoachPilotError.invalidRecord("goals") }
        let clean = try goals.map { g -> PeriodGoal in
            var c = g
            guard let t = try cleanGoalText(g.title, limit: goalTitleLimit) else { throw CoachPilotError.invalidRecord("goals") }
            c.title = t
            try checkGoal(c)
            return c
        }
        guard Set(clean.map(\.id)).count == clean.count else { throw CoachPilotError.invalidRecord("goals") }
        return clean
    }








    public mutating func setLongTermGoals(_ goals: [LongTermGoal], expecting: [LongTermGoal]? = nil, operationID: OperationID) throws -> Bool {
        if let expecting, expecting != (self.goals?.longTerm ?? []), !appliedOperations.contains(operationID.rawValue) {
            throw CoachPilotError.invalidRecord("goalsChanged")
        }
        guard goals.count <= Self.longTermLimit else { throw CoachPilotError.invalidRecord("goals") }
        let clean = try goals.map { g -> LongTermGoal in
            guard let t = try Self.cleanGoalText(g.title, limit: Self.goalTitleLimit) else { throw CoachPilotError.invalidRecord("goals") }
            var c = g
            c.title = t
            try Self.checkLongTerm(c)
            return c
        }
        guard Set(clean.map(\.id)).count == clean.count else { throw CoachPilotError.invalidRecord("goals") }
        return try changeGoals(operationID) { $0.longTerm = clean }
    }



    public mutating func startPeriod(on day: LocalDay, end: LocalDay? = nil, goals: [PeriodGoal],
                                     operationID: OperationID) throws -> Bool {
        let clean = try Self.cleanGoals(goals)
        guard self.goals?.period == nil else { return false }
        return try changeGoals(operationID) { $0.period = Period(start: day, end: end, goals: clean) }
    }


    public mutating func setPeriodDays(start: LocalDay, end: LocalDay, operationID: OperationID) throws -> Bool {
        guard self.goals?.period != nil else { return false }
        return try changeGoals(operationID) {
            $0.period?.start = start.description
            $0.period?.end = end.description
        }
    }


    public mutating func setPeriodGoals(_ goals: [PeriodGoal], operationID: OperationID) throws -> Bool {
        let clean = try Self.cleanGoals(goals)
        guard self.goals?.period != nil else { return false }
        return try changeGoals(operationID) { $0.period?.goals = clean }
    }




    public mutating func closePeriod(note: String?, results: PeriodResults, on today: LocalDay,
                                     operationID: OperationID) throws -> Bool {
        guard let period = goals?.period, period.isOver(on: today) else { return false }
        let cleanNote = try Self.cleanPeriodNote(note)
        try Self.checkResults(results, period: period)
        let closed = ClosedPeriod(period: period, closedOn: today.description, note: cleanNote, results: results)
        let next = period.goals.map { PeriodGoal(title: $0.title, measure: $0.measure, target: $0.target, bookID: $0.bookID) }

        let nextEnd = period.end == nil ? nil : try? today.adding(days: period.length - 1)
        return try changeGoals(operationID) { book in
            book.past.append(closed)
            if book.past.count > Self.pastPeriodLimit { book.past.removeFirst(book.past.count - Self.pastPeriodLimit) }
            book.period = Period(start: today, end: nextEnd, goals: next)
        }
    }

    private mutating func changeGoals(_ operationID: OperationID, _ body: (inout GoalBook) -> Void) throws -> Bool {
        guard !appliedOperations.contains(operationID.rawValue) else { return false }
        var book = goals ?? GoalBook()
        body(&book)
        try book.validate()
        guard book != goals else { return false }
        goals = book
        remember(operationID)
        return true
    }
}





public struct PeriodData: Sendable {
    public struct WeighIn: Equatable, Sendable {
        public let day: LocalDay
        public let at: Date
        public let kg: Double

        public let fatPercent: Double?



        public let fatKg: Double?

        public init(day: LocalDay, at: Date, kg: Double, fatPercent: Double? = nil, fatKg: Double? = nil) {
            self.day = day
            self.at = at
            self.kg = kg
            self.fatPercent = fatPercent
            self.fatKg = fatKg
        }
    }


    public var tusMinutes: [LocalDay: Int]?

    public var workoutDays: Set<LocalDay>?
    public var weeklyWorkoutTarget: Int?

    public var drumsMinutes: [LocalDay: Int]?

    public var weighIns: [WeighIn]?




    public var bookPercent: [UUID: Int]?




    public var bookFillPercent: [UUID: Int]?

    public init(tusMinutes: [LocalDay: Int]? = [:], workoutDays: Set<LocalDay>? = [], weeklyWorkoutTarget: Int? = nil,
                drumsMinutes: [LocalDay: Int]? = [:], weighIns: [WeighIn]? = [], bookPercent: [UUID: Int]? = [:],
                bookFillPercent: [UUID: Int]? = [:]) {
        self.tusMinutes = tusMinutes
        self.workoutDays = workoutDays
        self.weeklyWorkoutTarget = weeklyWorkoutTarget
        self.drumsMinutes = drumsMinutes
        self.weighIns = weighIns
        self.bookPercent = bookPercent
        self.bookFillPercent = bookFillPercent
    }
}

extension CoachPilotState.PeriodResults {



    public static func make(_ period: CoachPilotState.Period, through: LocalDay, data: PeriodData,
                            final: Bool) -> CoachPilotState.PeriodResults {
        guard let start = try? period.startDay(), let end = try? period.endDay() else { return .init() }
        let last = min(end, through)
        func inside(_ d: LocalDay) -> Bool { d >= start && d <= last }

        func sum(_ map: [LocalDay: Int]) -> Int {
            map.reduce(0) { total, e in inside(e.key) ? total + min(max(0, e.value), 24 * 60) : total }
        }
        var r = CoachPilotState.PeriodResults()
        r.tusMinutes = data.tusMinutes.map(sum)
        r.workouts = data.workoutDays.map { $0.filter(inside).count }
        r.workoutsPlanned = data.weeklyWorkoutTarget.map { min(max($0, 0), 14) * period.length / 7 }
        r.drumsMinutes = data.drumsMinutes.map(sum)


        let kgRange = CoachPilotState.GoalMeasure.weightKg.range, fatRange = CoachPilotState.GoalMeasure.fatPercent.range
        let weighIns = (data.weighIns ?? []).filter { inside($0.day) && kgRange.contains($0.kg) }.sorted { $0.at < $1.at }
        r.weightStart = weighIns.first?.kg
        r.weightEnd = weighIns.last?.kg
        let fats = weighIns.compactMap { w in w.fatPercent.flatMap { fatRange.contains($0) ? $0 : nil } }
        r.fatPercentStart = fats.first
        r.fatPercentEnd = fats.last




        let fatKgs = weighIns.compactMap { w -> Double? in
            let raw = w.fatKg ?? w.fatPercent.map { w.kg * $0 / 100 }
            guard let raw, raw.isFinite, raw > 0, raw < w.kg else { return nil }
            return raw
        }
        r.fatKgStart = fatKgs.first
        r.fatKgEnd = fatKgs.last
        r.goals = period.goals.map {
            goal(for: $0, in: r, bookPercent: data.bookPercent, bookFillPercent: data.bookFillPercent, final: final)
        }
        return r
    }

    static func goal(for g: CoachPilotState.PeriodGoal, in r: CoachPilotState.PeriodResults,
                     bookPercent: [UUID: Int]? = nil, bookFillPercent: [UUID: Int]? = nil, final: Bool) -> Goal {
        guard let measure = g.measure, let target = g.target else { return Goal(goalID: g.id, value: nil, met: nil) }
        let value: Double?
        let reached: Bool?
        switch measure {
        case .tusHours:
            value = r.tusMinutes.map { Double($0) / 60 }
            reached = r.tusMinutes.map { $0 >= Int((target * 60).rounded()) }
        case .workouts:
            value = r.workouts.map(Double.init)
            reached = r.workouts.map { Double($0) >= target }
        case .drumsHours:
            value = r.drumsMinutes.map { Double($0) / 60 }
            reached = r.drumsMinutes.map { $0 >= Int((target * 60).rounded()) }
        case .weightKg, .fatPercent, .fatKg:
            let first = measure == .weightKg ? r.weightStart : (measure == .fatPercent ? r.fatPercentStart : r.fatKgStart)
            let latest = measure == .weightKg ? r.weightEnd : (measure == .fatPercent ? r.fatPercentEnd : r.fatKgEnd)
            value = latest

            if let first, let latest {
                reached = target <= first ? latest <= target + 1e-9 : latest >= target - 1e-9
            } else {
                reached = nil
            }
        case .tusBookPercent, .tusBookFillPercent:


            let map: [UUID: Int]? = measure == .tusBookPercent ? bookPercent : bookFillPercent
            let percent: Int? = g.bookID.flatMap { map?[$0] }.map { min(max($0, 0), 100) }
            value = percent.map(Double.init)
            reached = percent.map { Double($0) >= target - 1e-9 }
        }
        guard let reached else { return Goal(goalID: g.id, value: value, met: nil) }
        return Goal(goalID: g.id, value: value, met: reached ? true : (final ? false : nil))
    }
}


public enum GoalText {
    static let months = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran", "Temmuz", "Ağustos", "Eylül",
                         "Ekim", "Kasım", "Aralık"]


    public static func month(_ stored: String?) -> String? {
        guard let stored, (try? CoachPilotState.checkMonth(stored)) != nil else { return nil }
        let p = stored.split(separator: "-").compactMap { Int($0) }
        return "\(months[p[1] - 1]) \(p[0])"
    }


    public static func monthKey(year: Int, month: Int) -> String {
        String(format: "%04d-%02d", year, month)
    }


    public static func timeLeft(_ stored: String?, today: LocalDay) -> String? {
        guard let stored, (try? CoachPilotState.checkMonth(stored)) != nil else { return nil }
        let p = stored.split(separator: "-").compactMap { Int($0) }
        let left = (p[0] * 12 + p[1]) - (today.year * 12 + today.month)
        if left < 0 { return "geçti" }
        if left == 0 { return "bu ay" }
        return "\(left) ay kaldı"
    }


    public static func longTerm(_ g: CoachPilotState.LongTermGoal) -> String {
        if let d = g.dueDay { return "\(g.title) — \(d.day) \(months[d.month - 1]) \(d.year)" }
        return month(g.month).map { "\(g.title) — \($0)" } ?? g.title
    }


    public static func day(_ stored: String) -> LocalDay? {
        let p = stored.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 3, p[0].count == 4, p[1].count == 2, p[2].count == 2,
              let y = Int(p[0]), let m = Int(p[1]), let d = Int(p[2]), (2000...2200).contains(y) else { return nil }
        return try? LocalDay(year: y, month: m, day: d)
    }


    public static func daysLeft(_ due: LocalDay, today: LocalDay) -> String {
        let left = due.days(since: today)
        return left < 0 ? "geçti" : left == 0 ? "bugün" : "\(left) gün kaldı"
    }


    public static func number(_ value: Double) -> String {
        guard value.isFinite, abs(value) < 1e12 else { return "—" }
        let rounded = (value * 10).rounded() / 10
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        return String(format: "%.1f", rounded).replacingOccurrences(of: ".", with: ",")
    }


    public static func change(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        if rounded == 0 { return "0" }
        return (rounded < 0 ? "−" : "+") + number(abs(rounded))
    }


    public static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) dk" }
        return m == 0 ? "\(h) sa" : "\(h) sa \(m) dk"
    }





    public static func measured(_ measure: CoachPilotState.GoalMeasure, target: Double) -> String {
        switch measure {
        case .tusHours: return "TUS \(number(target)) saat"
        case .workouts: return "Spor \(number(target)) antrenman"
        case .drumsHours: return "Bateri \(number(target)) saat"
        case .weightKg: return "Kilo \(number(target)) kg"
        case .fatPercent: return "Yağ %\(number(target))"
        case .fatKg: return "Yağ \(number(target)) kg"
        case .tusBookPercent: return "TUS kitabı %\(number(target))"
        case .tusBookFillPercent: return "TUS doldurma %\(number(target))"
        }
    }



    public static func bookGoal(_ bookTitle: String, target: Double, fill: Bool = false) -> String {
        let tail = (fill ? " doldurma %" : " ilk tur %") + number(target)
        var name = bookTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        name = String(String.UnicodeScalarView(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
        if name.isEmpty { name = "TUS kitabı" }
        let room = CoachPilotState.goalTitleLimit - tail.count
        if name.count > room { name = String(name.prefix(room - 1)).trimmingCharacters(in: .whitespaces) + "…" }
        return name + tail
    }




    public static func progress(_ goal: CoachPilotState.PeriodGoal, _ result: CoachPilotState.PeriodResults.Goal?) -> String? {
        guard let measure = goal.measure, let target = goal.target, let value = result?.value else { return nil }
        switch measure {
        case .tusHours, .drumsHours: return "\(number(value))/\(number(target)) saat"
        case .workouts: return "\(number(value))/\(number(target))"
        case .weightKg, .fatKg: return "\(number(value))/\(number(target)) kg"
        case .fatPercent, .tusBookPercent, .tusBookFillPercent: return "%\(number(value))/%\(number(target))"
        }
    }


    public static func verdict(_ goal: CoachPilotState.PeriodGoal, _ result: CoachPilotState.PeriodResults.Goal?,
                               final: Bool) -> String {
        guard goal.measure != nil else { return "Kendin değerlendir" }
        switch result?.met {
        case true?: return "Tuttu"
        case false?: return "Tutmadı"
        case nil: return final || result?.value == nil ? "Ölçülemedi" : "Sürüyor"
        }
    }


    public static func lines(_ r: CoachPilotState.PeriodResults) -> [String] {
        var lines: [String] = []
        lines.append("TUS: " + (r.tusMinutes.map(duration) ?? "okunamadı"))
        if let w = r.workouts {
            lines.append("Spor: " + (r.workoutsPlanned.map { "\(w)/\($0) antrenman" } ?? "\(w) antrenman"))
        } else {
            lines.append("Spor: okunamadı")
        }
        lines.append("Bateri: " + (r.drumsMinutes.map(duration) ?? "okunamadı"))
        lines.append("Kilo: " + kgLine(r.weightStart, r.weightEnd))
        if let first = r.fatPercentStart, let last = r.fatPercentEnd {
            lines.append("Yağ: " + (first == last ? "%\(number(last))"
                                    : "%\(number(first)) → %\(number(last)) (\(change(last - first)) puan)"))
        }
        return lines
    }

    static func kgLine(_ first: Double?, _ last: Double?) -> String {
        guard let first, let last else { return "tartı yok" }
        if first == last { return "\(number(last)) kg" }
        return "\(number(first)) → \(number(last)) kg (\(change(last - first)))"
    }
}
