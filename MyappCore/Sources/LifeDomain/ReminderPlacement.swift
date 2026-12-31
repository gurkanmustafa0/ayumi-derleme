import Foundation
import SharedKernel







public enum ReminderPlacement {
    public enum Result: Equatable, Sendable {

        case keep(LocalDay, start: Int?)

        case slot(LocalDay, start: Int)

        case noRoom

        case unknown

        case overdue
    }


    public static let hours = 9 * 60..<21 * 60
    static let step = 15






    public static func place(window: ClosedRange<LocalDay>, minutes: Int, today: LocalDay, nowMinute: Int,
                             busy: [LocalDay: [Range<Int>]], current: (day: LocalDay, start: Int?)? = nil,
                             hours: Range<Int> = ReminderPlacement.hours) -> Result {
        guard window.upperBound >= today else { return .overdue }
        guard minutes > 0, minutes <= hours.count else { return .noRoom }
        func free(_ day: LocalDay, _ start: Int) -> Bool {
            guard let kept = busy[day] else { return false }
            return !kept.contains { $0.overlaps(start..<start + minutes) }
        }
        func inTime(_ day: LocalDay, _ start: Int) -> Bool {
            window.contains(day) && day >= today && (day > today || start >= nowMinute)
                && start >= hours.lowerBound && start + minutes <= hours.upperBound
        }
        if let current, window.contains(current.day), current.day >= today {


            guard let start = current.start else { return .keep(current.day, start: nil) }
            if inTime(current.day, start), busy[current.day] == nil || free(current.day, start) { return .keep(current.day, start: start) }
        }
        var day = max(today, window.lowerBound), unknown = false
        while day <= window.upperBound {
            if busy[day] == nil { unknown = true } else {
                var start = hours.lowerBound
                if day == today { start = max(start, (nowMinute + step - 1) / step * step) }
                while start + minutes <= hours.upperBound {
                    if inTime(day, start), free(day, start) { return .slot(day, start: start) }
                    start += step
                }
            }
            guard let next = try? day.adding(days: 1) else { break }
            day = next
        }
        return unknown ? .unknown : .noRoom
    }



    public static func refusal(day: LocalDay, start: Int, window: ClosedRange<LocalDay>, minutes: Int, today: LocalDay, nowMinute: Int,
                               busy: [LocalDay: [Range<Int>]]) -> String? {
        guard window.contains(day) else { return "Bu gün işin tarih aralığının dışında." }
        guard day > today || (day == today && start >= nowMinute) else { return "Bu saat geçti." }
        guard (0..<24 * 60).contains(start), start + minutes <= 24 * 60 else { return "Bu saat güne sığmıyor." }
        guard let kept = busy[day] else { return "O günün takvimi okunamadı; boş olup olmadığı bilinmiyor." }
        guard !kept.contains(where: { $0.overlaps(start..<start + minutes) }) else { return "O saatte başka bir iş var." }
        return nil
    }
}

extension LifePilotState {

    public static let reminderDefaultMinutes = 30



    public var waitingJobs: [ReminderRecord] { openReminders.filter { $0.fromDay != nil || $0.plannedDay != nil } }


    public func plannedRanges(on day: LocalDay, except id: UUID) -> [Range<Int>] {
        openReminders.compactMap { r -> Range<Int>? in
            guard r.id != id, let p = r.planned, p.day == day, let start = p.start else { return nil }
            return start..<start + (r.minutes ?? Self.reminderDefaultMinutes)
        }
    }

    public struct PlanRefusal: Error, Equatable, Sendable {
        public let text: String
    }





    public func planning(_ job: ReminderRecord, on day: LocalDay, start: Int?, today: LocalDay, nowMinute: Int,
                         kept: [Range<Int>]?) -> Result<ReminderRecord, PlanRefusal> {
        guard job.completedDay == nil, !job.isRepeating, let due = try? Self.day(job.dueDay) else {
            return .failure(.init(text: "Bu iş bir güne konamaz (tekrarlayan ya da kapanmış)."))
        }
        let window = job.window ?? due...due
        guard window.contains(day) else { return .failure(.init(text: "Bu gün işin tarih aralığının dışında (\(window.lowerBound) – \(window.upperBound)).")) }
        guard day >= today else { return .failure(.init(text: "Bu gün geçti.")) }
        var r = job
        r.plannedDay = day.description
        r.plannedStart = nil
        if let start {
            let busy = kept.map { [day: $0 + plannedRanges(on: day, except: job.id)] } ?? [:]
            if let why = ReminderPlacement.refusal(day: day, start: start, window: window, minutes: job.minutes ?? Self.reminderDefaultMinutes,
                                                   today: today, nowMinute: nowMinute, busy: busy) {
                return .failure(.init(text: why))
            }
            r.plannedStart = String(format: "%02d:%02d", start / 60, start % 60)
        }
        return .success(r)
    }




    public func waitingLine(_ job: ReminderRecord, today: LocalDay, nowMinute: Int, kept: (LocalDay) -> [Range<Int>]?) -> String? {
        guard job.completedDay == nil, let due = try? Self.day(job.dueDay) else { return nil }
        let window = job.window ?? due...due
        func clock(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
        var parts = ["Bekleyen iş: " + job.title,
                     window.lowerBound == window.upperBound ? "son gün \(due)" : "\(window.lowerBound) – \(window.upperBound) arası (iki gün de dahil)"]
        let minutes = job.minutes ?? Self.reminderDefaultMinutes
        parts.append(job.minutes.map { "\($0) dk" } ?? "süre söylenmedi (\(minutes) dk sayıldı)")
        if let p = job.priority, p != 2 { parts.append(p == 1 ? "önemli" : "düşük öncelik") }
        if let place = job.place { parts.append("yer: " + place) }
        if let note = job.note { parts.append("not: " + note) }
        var busy: [LocalDay: [Range<Int>]] = [:]
        var day = max(today, window.lowerBound)
        while day <= window.upperBound, busy.count < 62 {
            if let k = kept(day) { busy[day] = k + plannedRanges(on: day, except: job.id) }
            guard let next = try? day.adding(days: 1) else { break }
            day = next
        }
        let was = job.planned.map { "\($0.day)" + ($0.start.map { " " + clock($0) } ?? "") }
        switch ReminderPlacement.place(window: window, minutes: minutes, today: today, nowMinute: nowMinute, busy: busy, current: job.planned) {
        case .keep(let d, let start):
            parts.append("konduğu yer \(d)" + (start.map { " " + clock($0) } ?? " (saatsiz)") + ", yerinde")
        case .slot(let d, let start):
            parts.append((was.map { "konduğu yer \($0) artık tutmuyor; " } ?? "henüz bir güne konmadı; ") + "aralığın içinde ilk boş yer \(d) \(clock(start))")
        case .noRoom:
            parts.append((was.map { "konduğu yer \($0) artık tutmuyor; " } ?? "") + "aralığın kalan günlerinde boş yer yok")
        case .unknown:
            parts.append((was.map { "konduğu yer \($0) artık tutmuyor; " } ?? "") + "bazı günlerin takvimi okunamadı, boş yer olup olmadığı bilinmiyor")
        case .overdue:
            parts.append("son günü geçti, iş açık duruyor")
        }
        return parts.joined(separator: " · ")
    }
}
