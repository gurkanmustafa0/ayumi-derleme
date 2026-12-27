import Foundation
import SharedKernel









public enum HomeArrivalNudge {

    public struct OpenItem: Equatable, Sendable {
        public let title: String

        public let kind: CoachPilotState.ActivityKind?


        public let upcomingStart: Int?
        public let minutes: Int

        public init(title: String, kind: CoachPilotState.ActivityKind?, upcomingStart: Int?, minutes: Int) {
            self.title = title
            self.kind = kind
            self.upcomingStart = upcomingStart
            self.minutes = minutes
        }
    }

    public struct Message: Equatable, Sendable {
        public let title: String
        public let body: String


        public var line: String { title + ". " + body }
    }

    public static let title = "Eve geldin"


    public static let radiusMeters: Double = 150


    public static let eveningCutoffMinute = 23 * 60
    public static let morningStartMinute = 6 * 60

    public static let breakBeforeStudyMinutes = 60



    public static let priority = NotificationRank.homeArrival












    public static func text(open: [OpenItem]) -> Message? {
        let dueSport = open.first { $0.kind == .sport && $0.upcomingStart == nil }
        guard let lead = dueSport ?? open.first else { return nil }
        var body: String
        if lead.kind == .sport && lead.upcomingStart == nil {
            body = "Oturma, direkt spora: \(sportLabel(lead))."
        } else {
            body = "Sırada: \(label(lead))."
        }
        if lead.kind == .study && lead.minutes >= breakBeforeStudyMinutes {
            body += " Önce 10 dakika mola, sonra başla."
        } else if let next = open.first(where: { key($0.title) != key(lead.title) }) {
            body += " Sonra: \(label(next))."
        }
        return Message(title: title, body: body)
    }



    public static func openItems(tasks: [CoachPilotState.TaskRecord], completed: Set<UUID>,
                                 board: TodayBoard?) -> [OpenItem] {
        tasks.filter { !completed.contains($0.id) }.map { task in
            let starts = (board?.items ?? [])
                .filter { $0.taskID.rawValue == task.id && $0.state == .upcoming }
                .map(\.range.start)
            return OpenItem(title: task.title, kind: CoachPilotState.activityKind(of: task),
                            upcomingStart: starts.min(), minutes: task.minutes)
        }
    }





    public static func mayArm(minuteOfDay minute: Int, quietHours: QuietHours?) -> Bool {
        guard minute >= morningStartMinute && minute < eveningCutoffMinute else { return false }
        return !(quietHours?.contains(minuteOfDay: minute) ?? false)
    }


    static func label(_ item: OpenItem) -> String {
        shortTitle(item.title) + " " + duration(item.minutes)
    }



    static func sportLabel(_ item: OpenItem) -> String {
        key(item.title) == key("Spor") ? duration(item.minutes) : label(item)
    }

    static func duration(_ minutes: Int) -> String {
        let m = max(minutes, 1)
        let h = m / 60, rest = m % 60
        if h == 0 { return "\(rest) dk" }
        return rest == 0 ? "\(h) saat" : "\(h) saat \(rest) dk"
    }


    static func shortTitle(_ title: String) -> String {
        let clean = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard clean.count > 32 else { return clean.isEmpty ? "İş" : clean }
        var cut = String(clean.prefix(32))
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) >= 12 {
            cut = String(cut[..<space])
        }
        return cut + "…"
    }

    private static func key(_ title: String) -> String {
        CoachPilotState.titleKey(title)
    }
}



extension HomeArrivalNudge {

    public struct Arming: Equatable, Sendable {


        public var armedDay: LocalDay?

        public var firedDay: LocalDay?

        public init(armedDay: LocalDay? = nil, firedDay: LocalDay? = nil) {
            self.armedDay = armedDay
            self.firedDay = firedDay
        }
    }


    public struct Slot: Equatable, Sendable {

        public let day: LocalDay

        public let firedToday: Bool


        public let removeStale: Bool



        public let request: ReminderRequest?


        public let unlistedDelivery: DeliveredReminder?


        public let arming: Arming
    }






    public static func slot(id: String, wanted: Bool, now: Date, timeZone: TimeZone, quietHours: QuietHours?,
                            pending: Bool, deliveredAt: [Date], arming: Arming) -> Slot? {
        guard now.timeIntervalSinceReferenceDate.isFinite,
              let today = try? LocalDay(containing: now, in: timeZone) else { return nil }
        let listedToday = deliveredAt.contains { (try? LocalDay(containing: $0, in: timeZone)) == today }



        let rangUnseen = arming.armedDay == today && !pending
        let fired = arming.firedDay == today || listedToday || rangUnseen
        let stale = pending && arming.armedDay != today
        var next = arming
        if fired { next.firedDay = today }
        if rangUnseen || stale { next.armedDay = nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let request = !fired && wanted && mayArm(minuteOfDay: minute, quietHours: quietHours)
            ? ReminderRequest(key: ReminderKey(id + "." + today.description), category: .plan,
                              fireAt: now.addingTimeInterval(60), priority: priority)
            : nil
        let unlisted = fired && !listedToday
            ? DeliveredReminder(deliveryID: id + "@" + today.description, key: ReminderKey(id),
                                category: .plan, deliveredAt: now)
            : nil
        return Slot(day: today, firedToday: fired, removeStale: stale, request: request,
                    unlistedDelivery: unlisted, arming: next)
    }
}
