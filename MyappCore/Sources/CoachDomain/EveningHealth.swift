import Foundation
import SharedKernel





extension DayFeedback {
    public struct HealthToday: Equatable, Sendable {

        public var steps: Int?

        public var activeKcal: Int?


        public var readMinute: Int

        public init(steps: Int?, activeKcal: Int?, readMinute: Int) {
            self.steps = steps
            self.activeKcal = activeKcal
            self.readMinute = readMinute
        }





        public static func forEvening(figuresDay: LocalDay, steps: Int?, activeKcal: Int?, readAt: Date,
                                      now: Date, timeZone: TimeZone) -> HealthToday? {
            guard now.timeIntervalSinceReferenceDate.isFinite, readAt.timeIntervalSinceReferenceDate.isFinite,
                  readAt <= now,
                  let evening = try? LocalDay(containing: now, in: timeZone), evening == figuresDay,
                  let readDay = try? LocalDay(containing: readAt, in: timeZone), readDay == figuresDay else { return nil }


            let s = steps.flatMap { $0 > 0 ? $0 : nil }
            let k = activeKcal.flatMap { $0 > 0 ? $0 : nil }
            guard s != nil || k != nil else { return nil }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let c = calendar.dateComponents([.hour, .minute], from: readAt)
            guard let hour = c.hour, let minute = c.minute else { return nil }
            return HealthToday(steps: s, activeKcal: k, readMinute: hour * 60 + minute)
        }
    }


    public static func healthLine(_ h: HealthToday?) -> String? {
        guard let h else { return nil }
        let parts = [h.steps.flatMap { $0 > 0 ? "\(groupedNumber($0)) adım" : nil },
                     h.activeKcal.flatMap { $0 > 0 ? "aktif enerji \(groupedNumber($0)) kcal" : nil }]
            .compactMap { $0 }
        guard !parts.isEmpty, (0..<24 * 60).contains(h.readMinute) else { return nil }
        let clock = String(format: "%02d:%02d", h.readMinute / 60, h.readMinute % 60)
        return "Sağlık (son okuma \(clock)): " + parts.joined(separator: ", ") + "."
    }


    static func groupedNumber(_ value: Int) -> String {
        let digits = String(value.magnitude)
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0, (digits.count - i) % 3 == 0 { out.append(".") }
            out.append(ch)
        }
        return (value < 0 ? "-" : "") + out
    }
}
