import Foundation
import SharedKernel









extension AheadPlan.Kind {

    public init?(wire: String) {
        switch wire {
        case "staj": self = .internship
        case "randevu": self = .appointment
        case "spor": self = .sport
        case "tus": self = .tus
        case "bateri": self = .drums
        case "diger": self = .other
        default: return nil
        }
    }




    public var defaultMinutes: Int? {
        switch self {
        case .tus: return nil
        case .internship: return 360
        case .appointment, .sport: return 60
        case .drums, .other: return 30
        }
    }
}

extension AheadPlan {

    public static let editedSinceMessage = "Bu plan sonradan düzenlendi; geri alınmadı. Değiştirmek ya da silmek için İlerleme'de o güne dokun."


    public static let onCalendarMessage = "Bu plan Ayumi takvimine yazılmış; takvimdeki kayıt kendiliğinden silinmez. Türünü değiştirmek ya da silmek için İlerleme'de o güne dokun: “Planı sil” takvim kaydını da sorar."


    public static let noOriginalMessage = "Bu plan geri alınamıyor: Claude'un gönderdiği hâli bu cihazda kayıtlı değil. İlerleme'den o güne dokunup silebilirsin."

    public static let calendarUnverifiedMessage = "Ayumi takvimi bu cihazda kontrol edilemedi (takvim için tam erişim yok); plan başka cihazından takvime yazılmış olabilir. Türü değiştirilmedi, geri alınmadı; başlığı ve saati değiştirebilirsin. Takvime erişen cihazda İlerleme'den o güne dokun."


    public static let claudeAlreadyThere = "O gün aynı plan zaten vardı; ikinci satır eklenmedi."



    public static func claudeMessage(_ problem: Problem, kind: Kind) -> String {
        switch problem {
        case .notFuture:
            return "Yapılmadı: ileri gün planı yalnız yarından itibaren eklenir; bugün ya da geçmiş bir gün olmaz (bugünün işi için addTask)."
        case .tooFar:
            return "Yapılmadı: en çok \(maxDaysAhead) gün sonrasına plan eklenir."
        case .title:
            return "Yapılmadı: işin adı boş ya da çok uzun (en çok 80 harf)."
        case .minutes:
            if kind == .tus {
                return "Yapılmadı: TUS planı için süre gerekli (5 dk – 12 sa); kullanıcıya sor, uygulama kendiliğinden süre koymaz."
            }
            return "Yapılmadı: süre 5 dakika ile 12 saat arasında olmalı."
        case .time:
            return "Yapılmadı: saat 05:00'ten sonra olmalı ve iş gece 05:00'e kadar bitmeli."
        case .notAhead:
            return "Yapılmadı: bu kayıt önceden girilmiş bir plan değil."
        case .editedSince:
            return editedSinceMessage
        case .onCalendar:
            return onCalendarMessage
        case .noOriginal:
            return noOriginalMessage
        case .calendarUnverified:
            return calendarUnverifiedMessage
        }
    }





    public struct ClaudeOriginal: Equatable, Sendable {
        public let kind: Kind
        public let title: String?
        public let minutes: Int?
        public let start: Int?
        public let day: LocalDay

        public init(kind: Kind, title: String?, minutes: Int?, start: Int?, day: LocalDay) {
            self.kind = kind
            self.title = title
            self.minutes = minutes
            self.start = start
            self.day = day
        }
    }



    static func claudeItem(kind: Kind, title: String?, minutes: Int?, start: Int?) throws -> Item {
        guard let length = minutes ?? kind.defaultMinutes else { throw Problem.minutes }
        let given = Item(kind: kind, title: title, minutes: length, start: start)
        return Item(kind: kind, title: try check(given), minutes: length, start: start)
    }
}

extension CoachPilotState {




    @discardableResult
    public mutating func addAheadFromClaude(kind: AheadPlan.Kind, title: String?, minutes: Int?, start: Int?,
                                            on day: LocalDay, today: LocalDay, requestID: UUID,
                                            operationID: OperationID) throws -> Bool {
        try AheadPlan.checkDay(day, today: today)
        let item = try AheadPlan.claudeItem(kind: kind, title: title, minutes: minutes, start: start)

        if aheadLineFromClaude(requestID: requestID, on: day) != nil { return false }
        return try addAhead(item, on: day, today: today, id: AheadPlan.claudeLineID(requestID, item: item),
                            operationID: operationID)
    }



    func aheadLineFromClaude(requestID: UUID, on day: LocalDay) -> UUID? {
        guard let r = days[day.description] else { return nil }
        let base = DayIntent.aheadTaskID(requestID)
        let ids: [UUID] = r.tasks.map(\.id) + r.fixed.map(\.id)
        return ids.first { DayIntent.isAheadTaskID($0) && AheadPlan.sameLine($0, base) }
    }




    public func aheadDayFromClaude(requestID: UUID, today: LocalDay) -> LocalDay? {
        for n in 1...AheadPlan.maxDaysAhead {
            guard let d = try? today.adding(days: n) else { continue }
            if aheadLineFromClaude(requestID: requestID, on: d) != nil { return d }
        }
        return nil
    }













    @discardableResult
    public mutating func undoAheadFromClaude(requestID: UUID, original: AheadPlan.ClaudeOriginal?, today: LocalDay,
                                             operationID: OperationID,
                                             calendar: (UUID, LocalDay) -> AheadPlan.CalendarState = { _, _ in .free })
    throws -> Bool {
        guard let day = aheadDayFromClaude(requestID: requestID, today: today),
              let id = aheadLineFromClaude(requestID: requestID, on: day) else { return false }
        guard let original else { throw AheadPlan.Problem.noOriginal }
        guard let item = aheadItem(id, on: day),
              !record(for: day).completed.contains(where: { $0.taskID == id }),
              original.day == day, AheadPlan.taggedKind(id) == original.kind,
              let sent = try? AheadPlan.claudeItem(kind: original.kind, title: original.title,
                                                   minutes: original.minutes, start: original.start),
              item == sent,

              AheadPlan.isAsClaudeLeft(id, item)
        else { throw AheadPlan.Problem.editedSince }
        try AheadPlan.requireOffCalendar(calendar(id, day))
        return try removeAhead(id, on: day, today: today, operationID: operationID)
    }
}
