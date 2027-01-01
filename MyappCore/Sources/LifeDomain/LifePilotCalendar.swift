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



        public var remindAt: String?



        public var repeatEvery: Int?
        public var repeatUnit: String?

        public var repeatUntil: String?

        public var skippedDays: [String]?
        public var isRepeating: Bool { repeatEvery != nil && repeatUnit != nil }
        public var repeatUntilDay: LocalDay? { repeatUntil.flatMap { try? LifePilotState.day($0) } }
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

    public enum EventRepeat: String, CaseIterable, Sendable { case day, week, month, year }
    public static let repeatEveryRange = 1...99

    public static let maximumSkippedDays = 200


    public enum EventReminder: String, CaseIterable, Sendable {
        case none, hourBefore, eveningBefore, morning, weekBefore, custom



        var isWrittenKind: Bool { self == .hourBefore || self == .morning || self == .weekBefore || self == .custom }
    }


    public static func reminderMoment(_ text: String) -> (day: LocalDay, minute: Int)? {
        let halves = text.split(separator: "T", omittingEmptySubsequences: false)
        guard halves.count == 2, halves[1].count == 5, let day = try? day(String(halves[0])) else { return nil }
        let clock = halves[1].split(separator: ":", omittingEmptySubsequences: false)
        guard clock.count == 2, clock.allSatisfy({ $0.count == 2 }), let hour = Int(clock[0]), let minute = Int(clock[1]),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return (day, hour * 60 + minute)
    }

    public static func reminderMoment(day: LocalDay, minute: Int) -> String {
        let m = min(max(minute, 0), 1439)
        return day.description + "T" + (m / 60 < 10 ? "0" : "") + "\(m / 60):" + (m % 60 < 10 ? "0" : "") + "\(m % 60)"
    }

    static func checkEvent(_ e: EventRecord) throws {
        if let kind = e.remindKind {


            guard let reminder = EventReminder(rawValue: kind), reminder.isWrittenKind,
                  !e.remindEveningBefore, reminder != .hourBefore || e.minute != nil,
                  (reminder == .custom) == (e.remindAt != nil), e.remindAt.map({ reminderMoment($0) != nil }) ?? true else {
                throw LifePilotError.invalidInput("eventReminder")
            }
        } else if e.remindAt != nil { throw LifePilotError.invalidInput("eventReminder") }
        if e.repeatEvery != nil || e.repeatUnit != nil {
            guard let every = e.repeatEvery, repeatEveryRange.contains(every), e.repeatUnit.flatMap(EventRepeat.init(rawValue:)) != nil else {
                throw LifePilotError.invalidInput("eventRepeat")
            }
            if let until = e.repeatUntil { guard (try? day(until)) != nil, until >= e.day else { throw LifePilotError.invalidInput("eventRepeat") } }
            let skipped = e.skippedDays ?? []
            guard skipped.count <= maximumSkippedDays, Set(skipped).count == skipped.count,
                  skipped.allSatisfy({ (try? day($0)) != nil }) else { throw LifePilotError.invalidInput("eventRepeat") }
        } else if e.repeatUntil != nil || e.skippedDays != nil { throw LifePilotError.invalidInput("eventRepeat") }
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
        events.compactMap { e -> EventRecord? in
            e.occurs(on: day) ? e.row(on: day) : nil
        }.sorted { ($0.minute ?? -1, $0.title) < ($1.minute ?? -1, $1.title) }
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
        events.compactMap { e -> EventRecord? in
            guard let next = e.nextOccurrence(from: day) else { return nil }
            var row = e
            row.day = next.description
            return row
        }
            .sorted { ($0.day, $0.minute ?? -1, $0.title) < ($1.day, $1.minute ?? -1, $1.title) }
    }

    public mutating func saveEvent(_ event: EventRecord, operationID: OperationID) throws -> Bool {
        var e = event
        e.title = try Self.cleanText(event.title, allowEmpty: false)


        if e.reminder != .none { e.keepReminderPossible() }
        if !e.isRepeating { e.repeatUntil = nil; e.skippedDays = nil }
        else if e.skippedDays?.isEmpty == true { e.skippedDays = nil }
        try Self.checkEvent(e)



        if let stored = events.first(where: { $0.id == e.id }), stored.isRepeating, stored.day != e.day {
            throw LifePilotError.invalidInput("eventOccurrence")
        }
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


    public mutating func skipEvent(_ id: UUID, on day: LocalDay, operationID: OperationID) throws -> Bool {
        guard let i = events.firstIndex(where: { $0.id == id }) else {
            if appliedOperations.contains(operationID.rawValue) { return false }
            throw LifePilotError.unknownRecord
        }
        if appliedOperations.contains(operationID.rawValue) { return false }
        guard events[i].isRepeating, events[i].occurs(on: day) else { throw LifePilotError.invalidInput("eventOccurrence") }
        guard (events[i].skippedDays ?? []).count < Self.maximumSkippedDays else { throw LifePilotError.invalidInput("eventSkips") }
        return try once(operationID) { s in s.events[i].skippedDays = (s.events[i].skippedDays ?? []) + [day.description] }
    }





    public static func freshReminder(day: LocalDay, minute: Int?, timeZone: TimeZone, now: Date) -> EventReminder {
        var event = EventRecord(day: day, minute: minute, title: "-")
        for choice in [EventReminder.eveningBefore, .hourBefore] where event.reminderChoices.contains(choice) {
            event.reminder = choice
            if reminderDate(for: event, timeZone: timeZone, now: now) != nil { return choice }
        }
        return .none
    }






    public static func reminderAtSave(shown: EventReminder, formChose: Bool, isNew: Bool, day: LocalDay, minute: Int?,
                                      timeZone: TimeZone, now: Date) -> EventReminder {
        guard formChose, isNew, shown != .none else { return shown }
        var event = EventRecord(day: day, minute: minute, title: "-")
        if event.reminderChoices.contains(shown) {
            event.reminder = shown
            if reminderDate(for: event, timeZone: timeZone, now: now) != nil { return shown }
        }
        return freshReminder(day: day, minute: minute, timeZone: timeZone, now: now)
    }


    public static func nextReminder(for event: EventRecord, timeZone: TimeZone, now: Date) -> (fire: Date, row: EventRecord)? {
        upcomingReminders(for: event, timeZone: timeZone, now: now, limit: 1).first
    }







    public static func upcomingReminders(for event: EventRecord, timeZone: TimeZone, now: Date,
                                         limit: Int) -> [(fire: Date, row: EventRecord)] {
        guard limit > 0, event.reminder != .none else { return [] }
        guard event.isRepeating else { return reminderDate(for: event, timeZone: timeZone, now: now).map { [($0, event)] } ?? [] }
        guard let today = try? LocalDay(containing: now, in: timeZone), let first = event.localDay else { return [] }

        let lead: Int
        switch event.reminder {
        case .none, .hourBefore, .morning: lead = 0
        case .eveningBefore: lead = 1
        case .weekBefore: lead = 7
        case .custom: lead = event.remindAt.flatMap(reminderMoment).map { first.days(since: $0.day) } ?? 0
        }

        guard var from = try? today.adding(days: lead - 1) else { return [] }
        var found: [(fire: Date, row: EventRecord)] = []


        var misses = 0
        while found.count < limit, misses < 4 {
            guard let next = event.nextOccurrence(from: from) else { break }
            let row = event.row(on: next)
            if let fire = reminderDate(for: row, timeZone: timeZone, now: now) { found.append((fire, row)) } else { misses += 1 }
            guard let after = try? next.adding(days: 1) else { break }
            from = after
        }
        return found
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
        case .weekBefore:

            guard let before = try? day.adding(days: -7), let start = try? before.start(in: timeZone) else { return nil }
            let at = event.minute ?? morningHour * 60
            fire = calendar.date(bySettingHour: at / 60, minute: at % 60, second: 0, of: start)
        case .custom:
            guard let moment = event.remindAt.flatMap(reminderMoment), let start = try? moment.day.start(in: timeZone) else { return nil }
            fire = calendar.date(bySettingHour: moment.minute / 60, minute: moment.minute % 60, second: 0, of: start)
        }
        guard let fire, fire > now else { return nil }
        return fire
    }
}

extension LifePilotState.EventRecord {


    public var reminder: LifePilotState.EventReminder {
        get {
            if let kind = remindKind {
                guard let known = LifePilotState.EventReminder(rawValue: kind), known.isWrittenKind else { return .none }
                return known == .custom && remindAt.flatMap(LifePilotState.reminderMoment) == nil ? .none : known
            }
            return remindEveningBefore ? .eveningBefore : .none
        }
        set {
            remindEveningBefore = newValue == .eveningBefore
            remindKind = newValue.isWrittenKind ? newValue.rawValue : nil


            if newValue != .custom { remindAt = nil }
            else if remindAt.flatMap(LifePilotState.reminderMoment) == nil, let own = localDay, let week = try? own.adding(days: -7) {
                remindAt = LifePilotState.reminderMoment(day: week, minute: LifePilotState.morningHour * 60)
            }
        }
    }

    public var repeatRule: (every: Int, unit: LifePilotState.EventRepeat)? {
        guard let every = repeatEvery, every >= 1, let unit = repeatUnit.flatMap(LifePilotState.EventRepeat.init(rawValue:)) else { return nil }
        return (every, unit)
    }




    public func occurs(on date: LocalDay) -> Bool {
        guard let first = localDay, date >= first, !(skippedDays ?? []).contains(date.description) else { return false }
        if date == first { return true }
        guard let rule = repeatRule else { return false }
        if let until = repeatUntil, date.description > until { return false }
        switch rule.unit {
        case .day: return date.days(since: first) % rule.every == 0
        case .week: return date.days(since: first) % (7 * rule.every) == 0
        case .month:
            let months = (date.year - first.year) * 12 + date.month - first.month
            return date.day == first.day && months % rule.every == 0
        case .year:
            return date.month == first.month && date.day == first.day && (date.year - first.year) % rule.every == 0
        }
    }





    public func nextOccurrence(from day: LocalDay) -> LocalDay? {
        guard let first = localDay else { return nil }
        let start = day > first ? day : first
        guard let rule = repeatRule else { return start == first ? first : nil }
        let last: LocalDay? = repeatUntilDay
        if repeatUntil != nil, last == nil { return nil }
        let skipped = Set(skippedDays ?? [])
        func stands(_ date: LocalDay) -> Bool? {
            if let last, date > last { return nil }
            return !skipped.contains(date.description)
        }



        let most = LifePilotState.maximumSkippedDays + 1
        switch rule.unit {
        case .day, .week:
            let step = rule.unit == .day ? rule.every : rule.every * 7
            let gone = start.days(since: first)
            var k = (gone + step - 1) / step
            for _ in 0..<most {
                guard let date = try? first.adding(days: k * step) else { return nil }
                guard let ok = stands(date) else { return nil }
                if ok { return date }
                k += 1
            }
            return nil
        case .month, .year:
            let step = rule.unit == .month ? rule.every : rule.every * 12
            let gone = (start.year - first.year) * 12 + start.month - first.month
            var k = max(0, gone / step)
            var steps = 0
            while steps < most + 9999 * 12 / step {
                steps += 1
                let months = first.month - 1 + k * step
                k += 1
                let year = first.year + months / 12
                if year > 9999 { return nil }
                guard let date = try? LocalDay(year: year, month: months % 12 + 1, day: first.day) else { continue }
                if date < start { continue }
                guard let ok = stands(date) else { return nil }
                if ok { return date }
            }
            return nil
        }
    }



    public var reminderChoices: [LifePilotState.EventReminder] {
        var choices: [LifePilotState.EventReminder] = [.none]
        if minute != nil { choices.append(.hourBefore) }
        choices.append(.eveningBefore)
        if (minute ?? 1440) > LifePilotState.morningHour * 60 { choices.append(.morning) }
        choices.append(.weekBefore)
        choices.append(.custom)
        return choices
    }



    public mutating func keepReminderPossible() {
        if !reminderChoices.contains(reminder) { reminder = .eveningBefore }
    }
}

public extension LifePilotState.EventRecord {



    func row(on date: LocalDay) -> LifePilotState.EventRecord {
        var row = self
        row.day = date.description
        if let own = localDay, own != date, let moment = remindAt.flatMap(LifePilotState.reminderMoment),
           let moved = try? moment.day.adding(days: date.days(since: own)) {
            row.remindAt = LifePilotState.reminderMoment(day: moved, minute: moment.minute)
        }
        return row
    }
}
