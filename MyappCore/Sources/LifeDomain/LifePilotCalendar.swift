import Foundation
import SharedKernel






extension LifePilotState {
    public enum DayColor: String, Codable, CaseIterable, Sendable {
        case good, okay, bad
    }

    public struct DayRatingRecord: Codable, Equatable, Sendable {
        public var day: String
        public var color: DayColor
    }

    public struct EventRecord: Codable, Equatable, Sendable {
        public var id: UUID
        public var day: String

        public var minute: Int?
        public var title: String

        public var remindEveningBefore: Bool

        public var durationMinutes: Int?
        public var travelMinutes: Int?





        public var remindKind: String?
        public var localDay: LocalDay? { try? LifePilotState.day(day) }
        public var needsTiming: Bool { minute != nil && durationMinutes == nil }


        public static func length(start: Int, end: Int, overnight: Bool) -> Int? {
            guard (0..<1440).contains(start), (0..<1440).contains(end), start != end,
                  overnight == (end < start) else { return nil }
            return end - start + (overnight ? 1440 : 0)
        }

        @discardableResult
        public mutating func applyHours(start: Int?, end: Int?, overnight: Bool, travel: Int) -> Bool {
            guard (0...360).contains(travel), start.map({ (0..<1440).contains($0) }) ?? true else { return false }
            if let end {
                guard let start, let length = Self.length(start: start, end: end, overnight: overnight) else { return false }
                durationMinutes = length
                travelMinutes = travel
            } else {
                guard !overnight, travel == 0 else { return false }
                durationMinutes = nil
                travelMinutes = nil
            }
            minute = start
            return true
        }

        public init(id: UUID = UUID(), day: LocalDay, minute: Int? = nil, title: String, remindEveningBefore: Bool = true) {
            self.id = id
            self.day = day.description
            self.minute = minute
            self.title = title
            self.remindEveningBefore = remindEveningBefore
        }
    }


    public static let eveningHour = 20

    public static let morningHour = 9


    public enum EventReminder: String, CaseIterable, Sendable {
        case none, hourBefore, eveningBefore, morning
    }

    static func checkEvent(_ e: EventRecord) throws {
        if let kind = e.remindKind {


            guard let reminder = EventReminder(rawValue: kind), reminder == .hourBefore || reminder == .morning,
                  !e.remindEveningBefore, reminder != .hourBefore || e.minute != nil else {
                throw LifePilotError.invalidInput("eventReminder")
            }
        }
        guard try cleanText(e.title, allowEmpty: false) == e.title else { throw LifePilotError.invalidInput("eventTitle") }
        _ = try day(e.day)
        if let m = e.minute { guard (0..<1440).contains(m) else { throw LifePilotError.invalidInput("eventTime") } }
        if e.durationMinutes != nil || e.travelMinutes != nil {
            guard e.minute != nil, let length = e.durationMinutes, (1...1440).contains(length),
                  let travel = e.travelMinutes, (0...360).contains(travel) else {
                throw LifePilotError.invalidInput("eventTiming")
            }
        }
    }




    public struct DaySignals: Equatable, Sendable {
        public var workout = false
        public var practice = false
        public var nutritionComplete = false

        public var externalPoints = 0

        public init(workout: Bool = false, practice: Bool = false, nutritionComplete: Bool = false, externalPoints: Int = 0) {
            self.workout = workout
            self.practice = practice
            self.nutritionComplete = nutritionComplete
            self.externalPoints = externalPoints
        }

        public var points: Int {
            (workout ? 1 : 0) + (practice ? 1 : 0) + (nutritionComplete ? 1 : 0) + max(0, min(externalPoints, 2))
        }


        public var color: DayColor { points >= 2 ? .good : points == 1 ? .okay : .bad }
    }

    public func signals(on day: LocalDay, externalPoints: Int = 0) -> DaySignals {
        let nutrition = (try? self.nutrition(on: day))?.markedComplete ?? false
        let practiced = practices.contains { $0.day == day.description && ($0.done || $0.minutes > 0) }
        return DaySignals(workout: workout(on: day) != nil, practice: practiced, nutritionComplete: nutrition,
                          externalPoints: externalPoints)
    }

    public func manualColor(on day: LocalDay) -> DayColor? {
        dayRatings.first { $0.day == day.description }?.color
    }





    public func hasRecords(on day: LocalDay, externalPoints: Int = 0, externalRecorded: Bool = false) -> Bool {
        let d = day.description
        return externalRecorded || externalPoints > 0 || workout(on: day) != nil || practices.contains { $0.day == d }
            || meals.contains { $0.day == d } || water.contains { $0.day == d }
            || ((try? nutritionMarks())?.contains { $0.day == day } ?? false)
    }





    public func color(on day: LocalDay, today: LocalDay, externalPoints: Int = 0,
                      externalRecorded: Bool = false) -> DayColor? {
        if let manual = manualColor(on: day) { return manual }
        guard day < today,
              hasRecords(on: day, externalPoints: externalPoints, externalRecorded: externalRecorded) else { return nil }
        return signals(on: day, externalPoints: externalPoints).color
    }



    public func goodStreak(today: LocalDay, externalPoints: (LocalDay) -> Int = { _ in 0 },
                           externalRecorded: (LocalDay) -> Bool = { _ in false }) -> Int {
        var count = (manualColor(on: today) ?? signals(on: today, externalPoints: externalPoints(today)).color) == .good ? 1 : 0
        var day = try? today.adding(days: -1)
        while let d = day, count < 400,
              color(on: d, today: today, externalPoints: externalPoints(d), externalRecorded: externalRecorded(d)) == .good {
            count += 1
            day = try? d.adding(days: -1)
        }
        return count
    }






    public func calendarCoachPrompt(on day: LocalDay, today: LocalDay, externalPoints: Int?,
                                    externalRecorded: Bool = false) -> String? {
        guard day <= today, let first = try? today.adding(days: -366), day >= first else { return nil }
        let knownPoints = externalPoints.map { max(0, min($0, 2)) }
        let s = signals(on: day, externalPoints: knownPoints ?? 0)
        let recorded = hasRecords(on: day, externalPoints: knownPoints ?? 0,
                                  externalRecorded: externalRecorded)
        func label(_ color: DayColor) -> String {
            switch color { case .good: return "iyi (yeşil)"
            case .okay: return "orta (sarı)"
            case .bad: return "kötü (kırmızı)" }
        }
        let rule: String
        if day == today {
            rule = "Gün henüz açık; otomatik renk yok."
        } else if knownPoints == nil {
            rule = "TUS süresi doğrulanamadı; otomatik renk hesaplanmadı."
        } else if !recorded {
            rule = "Kayıt yok; otomatik renk yok."
        } else {
            rule = "Otomatik kural: " + label(s.color) + " (\(s.points) puan)."
        }
        let manual = manualColor(on: day).map(label) ?? "elle seçilmemiş"
        let tus = knownPoints.map { "\($0) puan (dakika sayısı değil)" } ?? "doğrulanamadı"
        let presence: String
        if recorded { presence = "en az bir kayıt var" }
        else if knownPoints == nil { presence = "yaşam kaydı yok; TUS kayıt durumu doğrulanamadı" }
        else { presence = "kayıt yok" }
        var lines = [
            "Takvimde \(day.description) tarihini değerlendir; yalnız bu gün için renk önerisi istiyorum.",
            "Spor tamamlandı kaydı: \(s.workout ? "var" : "yok").",
            "Bateri çalışma kaydı: \(s.practice ? "var" : "yok").",
            "Beslenme tamamlandı kaydı: \(s.nutritionComplete ? "var" : "yok").",
            "TUS: \(tus).",
            "Güne ait yaşam/TUS kaydı: \(presence).",
            "Elle seçilen mevcut renk: \(manual).",
            rule,
            "Kayıt yokluğu yapılmadığı anlamına gelmez. Yeterli bilgi yoksa bana sor, renk uydurma."
        ]
        if !recorded { lines.append("Bu güne ait değerlendirmeyi destekleyen doğrulanmış kayıt yok; önce eksik bilgiyi sor.") }
        if day == today { lines.append("Bugün açık olduğu için öneri geçici olabilir.") }
        lines.append("Renk değişikliği öneriyorsan nedeni kısaca söyle, yalnız setDayColor işlemini \(day.description) tarihi ve önerdiğin iyi/orta/kotu rengiyle onay kartı olarak hazırla. Gün planı istemiyorum; otomatiğe döndürme ya da başka işlem önerme. Mevcut renk ancak kartı onaylarsam değişsin.")
        return lines.joined(separator: "\n")
    }

    public mutating func setDayColor(_ color: DayColor?, on day: LocalDay, operationID: OperationID) throws -> Bool {
        try once(operationID) { s in
            s.dayRatings.removeAll { $0.day == day.description }
            if let color { s.dayRatings.append(DayRatingRecord(day: day.description, color: color)) }
        }
    }



    public func events(on day: LocalDay) -> [EventRecord] {
        events.filter { $0.day == day.description }.sorted { ($0.minute ?? -1, $0.title) < ($1.minute ?? -1, $1.title) }
    }


    public struct PlanningDayEvent: Equatable, Sendable, Identifiable {
        public let event: EventRecord

        public let minute: Int?

        public var isNextDate: Bool { (minute ?? 0) >= 24 * 60 }
        public var id: UUID { event.id }
        public var title: String { event.title }
    }





    public func events(inPlanningDay day: LocalDay) -> [PlanningDayEvent] {
        let night = LocalDay.planningRolloverMinutes
        let own = events(on: day).filter { ($0.minute ?? night) >= night }.map { PlanningDayEvent(event: $0, minute: $0.minute) }
        let next = (try? day.adding(days: 1)).map { events(on: $0) } ?? []
        return own + next.compactMap { e in e.minute.flatMap { $0 < night ? PlanningDayEvent(event: e, minute: $0 + 24 * 60) : nil } }
    }



    public struct EventReservation: Equatable, Sendable {
        public let event: EventRecord
        public let start: Int
        public let end: Int
        public let eventStart: Int


        public var openEnded: Bool { event.durationMinutes == nil }
    }

    public func reservations(on day: LocalDay) -> [EventReservation] {
        let lower = LocalDay.planningRolloverMinutes
        let upper = 1440 + lower
        var result: [EventReservation] = []
        for offset in -1...1 {
            guard let date = try? day.adding(days: offset) else { continue }
            for entry in events(inPlanningDay: date) {
                guard let minute = entry.minute else { continue }
                let at = minute + offset * 1440
                let start = max(lower, at - (entry.event.travelMinutes ?? 0))
                let end = min(upper, entry.event.durationMinutes.map { at + $0 } ?? (upper + offset * 1440))
                if start < end {
                    result.append(.init(event: entry.event, start: start, end: end, eventStart: at))
                }
            }
        }
        return result.sorted { ($0.start, $0.end, $0.event.id.uuidString) < ($1.start, $1.end, $1.event.id.uuidString) }
    }


    @discardableResult
    public mutating func setTiming(for original: EventRecord, endMinute: Int, travel: Int,
                                   operationID: OperationID) throws -> Bool {
        guard let start = original.minute, (0..<1440).contains(endMinute), endMinute != start,
              events.first(where: { $0.id == original.id }) == original else {
            throw LifePilotError.invalidInput("eventTiming")
        }
        var updated = original
        guard updated.applyHours(start: start, end: endMinute, overnight: endMinute < start, travel: travel) else {
            throw LifePilotError.invalidInput("eventTiming")
        }
        return try saveEvent(updated, operationID: operationID)
    }


    public func upcomingEvents(from day: LocalDay) -> [EventRecord] {
        events.filter { $0.day >= day.description }
            .sorted { ($0.day, $0.minute ?? -1, $0.title) < ($1.day, $1.minute ?? -1, $1.title) }
    }

    public mutating func saveEvent(_ event: EventRecord, operationID: OperationID) throws -> Bool {
        var e = event
        e.title = try Self.cleanText(event.title, allowEmpty: false)


        if e.reminder != .none { e.keepReminderPossible() }
        try Self.checkEvent(e)
        return try once(operationID) { s in
            if let i = s.events.firstIndex(where: { $0.id == e.id }) { s.events[i] = e } else { s.events.append(e) }
        }
    }

    public mutating func removeEvent(_ id: UUID, operationID: OperationID) throws -> Bool {
        guard events.contains(where: { $0.id == id }) else {
            if appliedOperations.contains(operationID.rawValue) { return false }
            throw LifePilotError.unknownRecord
        }
        return try once(operationID) { s in s.events.removeAll { $0.id == id } }
    }




    public static func reminderDate(for event: EventRecord, timeZone: TimeZone, now: Date) -> Date? {
        guard let day = try? day(event.day), let midnight = try? day.start(in: timeZone) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let begins: Date? = event.minute.flatMap { calendar.date(bySettingHour: $0 / 60, minute: $0 % 60, second: 0, of: midnight) }
        var fire: Date?
        switch event.reminder {
        case .none: return nil
        case .eveningBefore:
            guard let before = try? day.adding(days: -1), let start = try? before.start(in: timeZone) else { return nil }
            fire = calendar.date(bySettingHour: eveningHour, minute: 0, second: 0, of: start)
        case .hourBefore:
            fire = begins?.addingTimeInterval(-3600)
        case .morning:
            fire = calendar.date(bySettingHour: morningHour, minute: 0, second: 0, of: midnight)
            if let begins, let at = fire, at >= begins { return nil }
        }
        guard let fire, fire > now else { return nil }
        return fire
    }
}

extension LifePilotState.EventRecord {


    public var reminder: LifePilotState.EventReminder {
        get {
            if let kind = remindKind {
                let known = LifePilotState.EventReminder(rawValue: kind)
                return known == .hourBefore || known == .morning ? (known ?? .none) : .none
            }
            return remindEveningBefore ? .eveningBefore : .none
        }
        set {
            remindEveningBefore = newValue == .eveningBefore
            remindKind = newValue == .hourBefore || newValue == .morning ? newValue.rawValue : nil
        }
    }



    public var reminderChoices: [LifePilotState.EventReminder] {
        var choices: [LifePilotState.EventReminder] = [.none]
        if minute != nil { choices.append(.hourBefore) }
        choices.append(.eveningBefore)
        if (minute ?? 1440) > LifePilotState.morningHour * 60 { choices.append(.morning) }
        return choices
    }



    public mutating func keepReminderPossible() {
        if !reminderChoices.contains(reminder) { reminder = .eveningBefore }
    }
}
