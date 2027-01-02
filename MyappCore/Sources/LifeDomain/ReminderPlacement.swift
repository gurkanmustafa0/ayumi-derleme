import Foundation
import SharedKernel







public enum ReminderPlacement {
    public enum Result: Equatable, Sendable {


        case keep(LocalDay, start: Int?)


        case keepUnverified(LocalDay, start: Int?)

        case slot(LocalDay, start: Int)

        case noRoom

        case unknown

        case overdue
    }



    public static let hours = 9 * 60..<21 * 60

    public static let scanDays = 62



    public static func firstFree(_ kept: [Range<Int>], minutes: Int, from: Int, hours: Range<Int> = ReminderPlacement.hours) -> Int? {
        let first = max(from, hours.lowerBound)
        let starts = ([first] + kept.map(\.upperBound).filter { $0 > first }).sorted()
        return starts.first { start in start + minutes <= hours.upperBound && !kept.contains { $0.overlaps(start..<start + minutes) } }
    }





    public static func fits(_ kept: [Range<Int>], loose: [Int], from: Int, hours: Range<Int> = ReminderPlacement.hours) -> Bool {
        var taken = kept
        for minutes in loose.sorted(by: >) {
            guard let start = firstFree(taken, minutes: minutes, from: from, hours: hours) else { return false }
            taken.append(start..<start + minutes)
        }
        return true
    }









    public static func place(window: ClosedRange<LocalDay>, minutes: Int, today: LocalDay, nowMinute: Int,
                             busy: [LocalDay: [Range<Int>]], loose: [LocalDay: [Int]] = [:], current: (day: LocalDay, start: Int?)? = nil,
                             hours: Range<Int> = ReminderPlacement.hours) -> Result {
        guard window.upperBound >= today else { return .overdue }
        guard minutes > 0, minutes <= hours.count else { return .noRoom }

        func from(_ day: LocalDay) -> Int { day == today ? nowMinute : 0 }
        func others(_ day: LocalDay) -> [Int] { loose[day] ?? [] }

        func slot(_ day: LocalDay, _ kept: [Range<Int>]) -> Int? {
            let first = max(from(day), hours.lowerBound)
            let starts = ([first] + kept.map(\.upperBound).filter { $0 > first }).sorted()
            return starts.first { start in
                start + minutes <= hours.upperBound && !kept.contains { $0.overlaps(start..<start + minutes) }
                    && fits(kept + [start..<start + minutes], loose: others(day), from: from(day), hours: hours)
            }
        }
        if let current, window.contains(current.day), current.day >= today {
            guard let kept = busy[current.day] else { return .keepUnverified(current.day, start: current.start) }
            if let start = current.start {




                if current.day > today || start >= nowMinute, !kept.contains(where: { $0.overlaps(start..<start + minutes) }),
                   fits(kept + [start..<start + minutes], loose: others(current.day), from: from(current.day), hours: hours) {
                    return .keep(current.day, start: start)
                }
            } else if fits(kept, loose: others(current.day) + [minutes], from: from(current.day), hours: hours) {


                return .keep(current.day, start: nil)
            }
        }
        var day = max(today, window.lowerBound), unknown = false, looked = 0
        while day <= window.upperBound {
            guard looked < scanDays else { unknown = true; break }
            looked += 1
            if let kept = busy[day] {
                if let start = slot(day, kept) { return .slot(day, start: start) }
            } else {
                unknown = true
            }
            guard let next = try? day.adding(days: 1) else { break }
            day = next
        }
        return unknown ? .unknown : .noRoom
    }

    public static var hoursText: String {
        String(format: "%02d:%02d–%02d:%02d", hours.lowerBound / 60, hours.lowerBound % 60, hours.upperBound / 60, hours.upperBound % 60)
    }



    public static func refusal(day: LocalDay, start: Int, window: ClosedRange<LocalDay>, minutes: Int, today: LocalDay, nowMinute: Int,
                               busy: [LocalDay: [Range<Int>]], loose: [Int] = []) -> String? {
        guard window.contains(day) else { return "Bu gün işin tarih aralığının dışında." }
        guard day > today || (day == today && start >= nowMinute) else { return "Bu saat geçti." }
        guard start >= LocalDay.planningRolloverMinutes, start + minutes <= 24 * 60 else { return "Bu saat güne sığmıyor (05:00 ile gece yarısı arası olmalı)." }
        guard let kept = busy[day] else { return "O günün takvimi okunamadı; boş olup olmadığı bilinmiyor." }
        guard !kept.contains(where: { $0.overlaps(start..<start + minutes) }) else { return "O saatte başka bir iş var." }
        guard fits(kept + [start..<start + minutes], loose: loose, from: day == today ? nowMinute : 0) else {
            return "O saate konursa o güne saatsiz konmuş diğer bekleyen işlere yer kalmıyor."
        }
        return nil
    }
}

extension LifePilotState {

    public static let reminderDefaultMinutes = 30



    public var waitingJobs: [ReminderRecord] { openReminders.filter { $0.fromDay != nil || $0.plannedDay != nil || $0.dueDay == nil } }


    public func plannedRanges(on day: LocalDay, except id: UUID) -> [Range<Int>] {
        openReminders.compactMap { r -> Range<Int>? in
            guard r.id != id, let p = r.planned, p.day == day, let start = p.start else { return nil }
            return start..<start + (r.minutes ?? Self.reminderDefaultMinutes)
        }
    }


    public func plannedLoose(on day: LocalDay, except id: UUID) -> [Int] {
        openReminders.compactMap { r -> Int? in
            guard r.id != id, let p = r.planned, p.day == day, p.start == nil else { return nil }
            return r.minutes ?? Self.reminderDefaultMinutes
        }
    }

    public struct PlanRefusal: Error, Equatable, Sendable {
        public let text: String
    }





    public func planning(_ job: ReminderRecord, on day: LocalDay, start: Int?, today: LocalDay, nowMinute: Int,
                         kept: [Range<Int>]?) -> Result<ReminderRecord, PlanRefusal> {
        guard job.completedDay == nil, !job.isRepeating, let days = job.days(from: today) else {
            return .failure(.init(text: "Bu iş bir güne konamaz (tekrarlayan ya da kapanmış)."))
        }
        guard day >= today else { return .failure(.init(text: "Bu gün geçti.")) }


        let window = days.open ? days.range.lowerBound...max(day, days.range.upperBound) : days.range
        guard window.contains(day) else {
            return .failure(.init(text: days.open ? "Bu iş \(window.lowerBound) gününden önce yapılamaz."
                                  : "Bu gün işin tarih aralığının dışında (\(window.lowerBound) – \(window.upperBound))."))
        }
        var r = job
        r.plannedDay = day.description
        r.plannedStart = nil
        let minutes = job.minutes ?? Self.reminderDefaultMinutes

        guard let all = kept.map({ $0 + plannedRanges(on: day, except: job.id) }) else {
            return .failure(.init(text: "O günün takvimi okunamadı; boş olup olmadığı bilinmiyor. Hiçbir şey yazılmadı."))
        }
        let loose = plannedLoose(on: day, except: job.id)
        if let start {
            if let why = ReminderPlacement.refusal(day: day, start: start, window: window, minutes: minutes,
                                                   today: today, nowMinute: nowMinute, busy: [day: all], loose: loose) {
                return .failure(.init(text: why))
            }
            r.plannedStart = String(format: "%02d:%02d", start / 60, start % 60)
        } else if !ReminderPlacement.fits(all, loose: loose + [minutes], from: day == today ? nowMinute : 0) {
            return .failure(.init(text: "O gün \(ReminderPlacement.hoursText) arasında, o güne saatsiz konmuş diğer işlerle birlikte \(minutes) dk boş yer görünmüyor. Saat söylenirse o saate bakılır."))
        }
        return .success(r)
    }




    public func waitingLine(_ job: ReminderRecord, today: LocalDay, nowMinute: Int, kept: (LocalDay) -> [Range<Int>]?) -> String? {
        guard job.completedDay == nil, let days = job.days(from: today) else { return nil }
        var window = days.range

        if days.open, let p = job.planned, p.day > window.upperBound { window = window.lowerBound...p.day }
        let first = job.fromDay.flatMap { try? Self.day($0) }
        func clock(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
        var parts = ["Bekleyen iş: " + job.title,
                     days.open ? "son günü yok" + (first.map { " (en erken \($0))" } ?? "")
                     : window.lowerBound == window.upperBound ? "son gün \(window.upperBound)" : "\(window.lowerBound) – \(window.upperBound) arası (iki gün de dahil)"]
        let minutes = job.minutes ?? Self.reminderDefaultMinutes
        parts.append(job.minutes.map { "\($0) dk" } ?? "süre söylenmedi (\(minutes) dk sayıldı)")
        if let p = job.priority, p != 2 { parts.append(p == 1 ? "önemli" : "düşük öncelik") }
        if let place = job.place { parts.append("yer: " + place) }
        if let note = job.note { parts.append("not: " + note) }
        var busy: [LocalDay: [Range<Int>]] = [:], loose: [LocalDay: [Int]] = [:]
        var day = max(today, window.lowerBound), looked = 0
        while day <= window.upperBound, looked < ReminderPlacement.scanDays {
            looked += 1
            if let k = kept(day) { busy[day] = k + plannedRanges(on: day, except: job.id) }
            loose[day] = plannedLoose(on: day, except: job.id)
            guard let next = try? day.adding(days: 1) else { break }
            day = next
        }
        if let p = job.planned, p.day >= today, busy[p.day] == nil, window.contains(p.day) {
            if let k = kept(p.day) { busy[p.day] = k + plannedRanges(on: p.day, except: job.id) }
            loose[p.day] = plannedLoose(on: p.day, except: job.id)
        }
        let was = job.planned.map { "\($0.day)" + ($0.start.map { " " + clock($0) } ?? "") }
        switch ReminderPlacement.place(window: window, minutes: minutes, today: today, nowMinute: nowMinute, busy: busy, loose: loose, current: job.planned) {
        case .keep(let d, let start):
            parts.append("konduğu yer \(d)" + (start.map { " " + clock($0) + ", o saatte başka kayıt yok" } ?? " (saatsiz; saati belli değil), o gün saatsiz konmuş diğer işlerle birlikte \(minutes) dk boş yer var"))
        case .keepUnverified(let d, let start):
            parts.append("konduğu yer \(d)" + (start.map { " " + clock($0) } ?? " (saatsiz)") + "; o günün takvimi okunamadı, yerinin tutup tutmadığı bilinmiyor")
        case .slot(let d, let start):
            parts.append((was.map { "konduğu yer \($0) artık tutmuyor; " } ?? "henüz bir güne konmadı; ") + (days.open ? "" : "aralığın içinde ") + "ilk boş yer \(d) \(clock(start))")
        case .noRoom:
            parts.append((was.map { "konduğu yer \($0) artık tutmuyor; " } ?? "") + "\(days.open ? "bakılan \(ReminderPlacement.scanDays) günde" : "aralığın kalan günlerinde") \(ReminderPlacement.hoursText) arasında \(minutes) dk boş yer bulunamadı (bu saatlerin dışına bakılmadı)")
        case .unknown:
            parts.append((was.map { "konduğu yer \($0) artık tutmuyor; " } ?? "") + "bakılabilen günlerde boş yer bulunamadı, bazı günlerin takvimi okunamadı: boş yer olup olmadığı bilinmiyor")
        case .overdue:
            parts.append("son günü geçti, iş açık duruyor")
        }
        return parts.joined(separator: " · ")
    }
}

extension LifePilotState {



    public func jobReservations(on day: LocalDay) -> [(id: UUID, title: String, start: Int, end: Int)] {
        openReminders.compactMap { r in
            guard let p = r.planned, p.day == day, let start = p.start else { return nil }
            return (r.id, r.title, start, min(24 * 60, start + (r.minutes ?? Self.reminderDefaultMinutes)))
        }.sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
    }
}

extension LifePilotState {



    public func heldRanges(on day: LocalDay) -> [Range<Int>] {
        reservations(on: day).filter { $0.start < $0.end }.map { $0.start..<$0.end }
            + jobReservations(on: day).filter { $0.start < $0.end }.map { $0.start..<$0.end }
    }
}

extension LifePilotState {







    public mutating func saveReminder(_ reminder: ReminderRecord, from original: ReminderRecord?, today: LocalDay, nowMinute: Int,
                                      kept: (LocalDay) -> [Range<Int>]?, operationID: OperationID) throws -> Bool {
        if appliedOperations.contains(operationID.rawValue) { return false }
        if let place = reminder.planned, place.day >= today, reminder.completedDay == nil {
            var bare = reminder
            bare.plannedDay = nil; bare.plannedStart = nil
            switch planning(bare, on: place.day, start: place.start, today: today, nowMinute: nowMinute, kept: kept(place.day)) {
            case .success: break
            case .failure(let why): throw LifePilotError.invalidInput("reminderPlace:" + why.text)
            }
        }
        if let original { return try editReminder(reminder, from: original, operationID: operationID) }
        return try saveReminder(reminder, operationID: operationID)
    }
}
