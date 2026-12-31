import SharedKernel

















public enum WeeklyEvaluation {
    public struct Day: Equatable, Sendable {
        public var day: LocalDay

        public var closed: Bool

        public var away: Bool

        public var uncertain: Bool

        public var tusMinutes: Int?

        public var tusComplete: Bool

        public var tusGoal: Int?
        public var workout: Bool
        public var drums: Bool

        public init(day: LocalDay, closed: Bool, away: Bool = false, uncertain: Bool = false,
                    tusMinutes: Int? = nil, tusComplete: Bool = false, tusGoal: Int? = nil,
                    workout: Bool = false, drums: Bool = false) {
            self.day = day
            self.closed = closed
            self.away = away
            self.uncertain = uncertain
            self.tusMinutes = tusMinutes
            self.tusComplete = tusComplete
            self.tusGoal = tusGoal
            self.workout = workout
            self.drums = drums
        }
    }

    public struct Result: Equatable, Sendable {

        public let achieved: [String]

        public let slipped: [String]

        public let priority: String

        public let notes: [String]


        public var goalMet: String? = nil
        public var slips: [String] = []

        public static let achievedTitle = "Neler başardın?"
        public static let slippedTitle = "Nerede aksadın?"
        public static let priorityTitle = "Gelecek hafta neye öncelik vermelisin?"


        public var lines: [String] {
            var out: [String] = [Self.achievedTitle]
            out += achieved.map { "• " + $0 }
            out.append(Self.slippedTitle)
            out += slipped.map { "• " + $0 }
            out.append(Self.priorityTitle)
            out.append("• " + priority)
            out += notes.map { "– " + $0 }
            return out
        }
    }

    public static let noRecords = "Bu haftaya ait kayıt yok. Kaydı olmayan gün başarısızlık sayılmaz."
    public static let noSlip = "Doğrulanmış kayıtlarda bir aksama görünmüyor."
    public static let notEnough = "Aksama değerlendirmesi için yeterli doğrulanmış kayıt yok."
    public static let syncWait = "Eşitleme tamamlanmadı; öteki cihazın kayıtları gelmeden aksama yazılmadı."
    public static let keepGoing = "Bu haftaki düzeni koru."
    public static let tusPriority = "TUS: günlük hedefleri ve çalışma bloklarını ölçülen gerçek süreye göre gözden geçir."
    public static let noPriority = "Öneri için yeterli doğrulanmış kayıt yok."
    public static let syncPriority = "Önce eşitlemenin tamamlanmasını bekle; öneri ondan sonra."


    static func judged(_ d: Day) -> Bool {
        guard d.closed, !d.away, !d.uncertain, d.tusComplete, let goal = d.tusGoal, goal > 0 else { return false }
        return d.tusMinutes != nil
    }

    public static func make(days: [Day], weeklyWorkoutTarget: Int?, syncUnsettled: Bool) -> Result {
        let achieved = achievements(days, target: weeklyWorkoutTarget)
        let under: [Day] = days.filter { d in judged(d) && (d.tusMinutes ?? 0) < (d.tusGoal ?? 0) }
        let anyJudged = days.contains { judged($0) }
        var slipped: [String] = []
        let priority: String
        if syncUnsettled {
            slipped = [syncWait]
            priority = syncPriority
        } else if !under.isEmpty {
            let gap: Int = under.reduce(0) { $0 + max(0, ($1.tusGoal ?? 0) - ($1.tusMinutes ?? 0)) }
            slipped = ["TUS: \(under.count) günde ölçülen süre günlük hedefin altında kaldı (toplam \(TodayText.duration(gap)) fark)."]
            priority = tusPriority
        } else if anyJudged {
            slipped = [noSlip]
            priority = keepGoing
        } else {
            slipped = [notEnough]
            priority = achieved == [noRecords] ? noPriority : keepGoing
        }
        let met: Int = days.filter { d in judged(d) && (d.tusMinutes ?? 0) >= (d.tusGoal ?? 0) }.count
        return Result(achieved: achieved, slipped: slipped, priority: priority, notes: notes(days), goalMet: met > 0 ? goalMetLine(met) : nil,
                      slips: syncUnsettled || under.isEmpty ? [] : slipped)
    }

    static func goalMetLine(_ days: Int) -> String { "Günlük TUS hedefini \(days) günde tuttun." }

    static func achievements(_ days: [Day], target: Int?) -> [String] {
        var lines: [String] = []
        let timed: [Int] = days.compactMap { d in d.uncertain ? nil : d.tusMinutes }.filter { $0 > 0 }
        if !timed.isEmpty {
            let total: Int = timed.reduce(0, +)
            lines.append("TUS: \(timed.count) günde ölçülen \(TodayText.duration(total)).")
        }
        let met: Int = days.filter { d in judged(d) && (d.tusMinutes ?? 0) >= (d.tusGoal ?? 0) }.count
        if met > 0 { lines.append(goalMetLine(met)) }
        let workouts: Int = days.filter(\.workout).count
        if workouts > 0 {
            if let target, target > 0 {
                lines.append("Spor: " + CoachPilotState.workoutWeekText(done: workouts, target: target) + ".")
            } else {
                lines.append("Spor: \(workouts) antrenman.")
            }
        }
        let drums: Int = days.filter(\.drums).count
        if drums > 0 { lines.append("Bateri: \(drums) gün.") }
        return lines.isEmpty ? [noRecords] : lines
    }

    static func notes(_ days: [Day]) -> [String] {
        var notes: [String] = []
        let away: Int = days.filter(\.away).count
        if away > 0 { notes.append("\(away) gün izin/dinlenme olarak işaretli; bu günlerde hedef aranmadı.") }
        let uncertain: Int = days.filter { $0.uncertain && !$0.away }.count
        if uncertain > 0 { notes.append("\(uncertain) günün TUS süresi doğrulanamadı; değerlendirmeye alınmadı.") }
        let untimed: Int = days.filter { d in
            d.closed && !d.away && !d.uncertain && (d.tusGoal ?? 0) > 0 && !d.tusComplete
        }.count
        if untimed > 0 {
            notes.append("\(untimed) günde TUS hedefi vardı ama süresi tam ölçülmüş kayıt yok; aksama sayılmadı.")
        }
        if days.count < 7 || days.contains(where: { !$0.closed }) {
            notes.append("Hafta sürüyor; bugün ve sonraki günler değerlendirmeye alınmadı.")
        }
        return notes
    }
}
