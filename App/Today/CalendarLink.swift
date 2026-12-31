#if canImport(EventKit)
import EventKit
import Foundation
import SwiftUI
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif

















@MainActor
@Observable
final class CalendarLink {
    static let readingKey = "calendar.reading"
    static let excludedKey = "calendar.excluded"
    static let titlesKey = "calendar.titlesToCoach"
    static let legacyCalendarKey = "calendar.myappCalendarID"
    static let legacyWrittenKey = "calendar.written"
    static let ownCalendarKey = "calendar.localExportCalendarID.v1"
    static let writtenKey = "calendar.localExportWritten.v1"
    static let pendingKey = "calendar.localExportPending.v1"

    static let migrationTargetKey = "calendar.exportMoveTargetID.v1"

    static let previousLocalKey = "calendar.previousLocalExportCalendarID.v1"

    static let adoptionAcceptedKey = "calendar.adoptionAcceptedID.v1"

    static let adoptionDeclinedKey = "calendar.adoptionDeclinedIDs.v1"

    static let usageKey = "NSCalendarsFullAccessUsageDescription"

    struct Choice: Identifiable, Equatable {
        let id: String
        let title: String
        let source: String
    }

    @ObservationIgnored private let store = EKEventStore()
    private(set) var authorization: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)

    private(set) var reading = UserDefaults.standard.bool(forKey: CalendarLink.readingKey)

    private(set) var calendars: [Choice] = []

    private(set) var excluded = Set(UserDefaults.standard.stringArray(forKey: CalendarLink.excludedKey) ?? [])

    private(set) var oldCalendarNote: String?

    private(set) var todayCount = 0
    private(set) var lastRead: Date?
    private(set) var written = CalendarWriteMap.decode(UserDefaults.standard.data(forKey: CalendarLink.writtenKey))
    var message: String?


    struct AdoptionQuestion: Equatable {
        let calendarID: String
        let title: String

        var items: [CalendarWriteItem]

        var prompt: String {
            "iCloud’da uygulamanın yazdığı bir “\(title)” takvimi bulundu (başka cihazdan). Bu cihaz da oraya yazsın mı?"
        }
    }
    private(set) var adoptionQuestion: AdoptionQuestion?


    private(set) var isWriting = false


    var showTitlesToCoach = UserDefaults.standard.bool(forKey: CalendarLink.titlesKey) {
        didSet { UserDefaults.standard.set(showTitlesToCoach, forKey: Self.titlesKey) }
    }


    @ObservationIgnored var onEvents: (([CalendarEvent]) -> Void)?


    @ObservationIgnored private var markerSearches: [String: [EKEvent]] = [:]
    @ObservationIgnored private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store,
                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }



    var isAvailable: Bool { Bundle.main.object(forInfoDictionaryKey: Self.usageKey) != nil }

    var hasFullAccess: Bool { authorization == .fullAccess }

    var statusLine: String {
        guard isAvailable else { return "Bu özellik TestFlight sürümünde çalışır." }
        switch authorization {
        case .fullAccess:
            guard reading else { return "Okuma kapalı. Plana meşgul saat eklemek için “Takvimi bağla”." }
            let time = lastRead.map { " · son okuma " + $0.formatted(date: .omitted, time: .shortened) } ?? ""
            return "Bağlı · bugün \(todayCount) etkinlik" + time
        case .denied, .restricted:
            return "Takvim izni kapalı. Ayarlar › Ayumi › Takvimler'den “Tam Erişim” ver."
        case .writeOnly:
            return "Yalnız ekleme izni var; okumak için Ayarlar › Ayumi › Takvimler'den “Tam Erişim” ver."
        case .notDetermined:
            return "Bağlı değil."
        default:
            return "Takvim izni okunamadı."
        }
    }




    private func ensureAccess() async -> Bool {
        guard isAvailable else {
            message = "Bu özellik TestFlight sürümünde çalışır."
            return false
        }
        authorization = EKEventStore.authorizationStatus(for: .event)
        if authorization == .fullAccess { return true }
        guard authorization == .notDetermined else {
            message = statusLine
            return false
        }
        do {


            let asking = EKEventStore()
            let granted = try await asking.requestFullAccessToEvents()
            authorization = EKEventStore.authorizationStatus(for: .event)
            if granted { store.reset() }
            if !granted { message = "Takvim izni verilmedi; hiçbir şey okunmadı ve yazılmadı." }
            return granted && authorization == .fullAccess
        } catch {
            message = "Takvim izni istenemedi."
            return false
        }
    }


    func connect() async {
        guard await ensureAccess() else { return }
        reading = true
        UserDefaults.standard.set(true, forKey: Self.readingKey)
        message = nil
        refresh()
    }



    func disconnect() {
        reading = false
        UserDefaults.standard.set(false, forKey: Self.readingKey)
        todayCount = 0
        onEvents?([])
    }

    func isIncluded(_ id: String) -> Bool { !excluded.contains(id) }

    func setIncluded(_ id: String, _ on: Bool) {
        if on { excluded.remove(id) } else { excluded.insert(id) }
        UserDefaults.standard.set(excluded.sorted(), forKey: Self.excludedKey)
        refresh()
    }




    func refresh() {
        authorization = EKEventStore.authorizationStatus(for: .event)
        guard isAvailable, hasFullAccess else {
            calendars = []
            if reading { onEvents?([]) }
            return
        }
        let all = store.calendars(for: .event)


        let previous = UserDefaults.standard.string(forKey: Self.previousLocalKey)
        let old = previous.flatMap { id in all.first { $0.calendarIdentifier == id } }
        let note = old.map { "Eski “\($0.title)” takvimi bu cihazda duruyor; geçmiş kayıtları silinmedi. İstemezsen Apple Takvim’den kendin silebilirsin." }
        if note != oldCalendarNote { oldCalendarNote = note }
        let choices = all.map { Choice(id: $0.calendarIdentifier, title: $0.title, source: $0.source?.title ?? "") }
            .sorted { ($0.source, $0.title) < ($1.source, $1.title) }
        if choices != calendars { calendars = choices }
        guard reading else {
            onEvents?([])
            return
        }
        let zone = TimeZone.current
        guard let day = try? LocalDay(planningDayContaining: Date(), in: zone), let start = try? day.start(in: zone),
              let after = try? day.adding(days: 2), let afterStart = try? after.start(in: zone) else { return }

        let end = afterStart.addingTimeInterval(TimeInterval(LocalDay.planningRolloverMinutes * 60))
        let events = busyEvents(all, from: start, to: end)
        let busy = CalendarBusy(events: events, day: day, timeZone: zone)
        todayCount = busy.entries.count + busy.allDay.count
        lastRead = Date()
        onEvents?(events)
    }



    func busyEvents(on day: LocalDay) -> [CalendarEvent] {
        let zone = TimeZone.current
        guard isAvailable, reading, hasFullAccess, let start = try? day.start(in: zone), let after = try? day.adding(days: 1),
              let afterStart = try? after.start(in: zone) else { return [] }
        return busyEvents(store.calendars(for: .event), from: start,
                          to: afterStart.addingTimeInterval(TimeInterval(LocalDay.planningRolloverMinutes * 60)))
    }





    func freshEvents(on day: LocalDay) -> [CalendarEvent]? {
        let zone = TimeZone.current
        guard isAvailable, reading, hasFullAccess, EKEventStore.authorizationStatus(for: .event) == .fullAccess,
              let start = try? day.start(in: zone), let after = try? day.adding(days: 1),
              let afterStart = try? after.start(in: zone) else { return nil }

        return busyEvents(store.calendars(for: .event), from: start,
                          to: afterStart.addingTimeInterval(TimeInterval(LocalDay.planningRolloverMinutes * 60)), limit: Int.max)
    }

    private func busyEvents(_ all: [EKCalendar], from start: Date, to end: Date, limit: Int = 200) -> [CalendarEvent] {
        let own = verifiedCalendarID(), previous = UserDefaults.standard.string(forKey: Self.previousLocalKey)
        let chosen = all.filter { !excluded.contains($0.calendarIdentifier) }



        let ownIsICloud = own.flatMap { id in all.first { $0.calendarIdentifier == id } }.map { Self.candidate($0).isICloud } ?? false
        let adoptable = ownIsICloud ? nil
            : CalendarOwnCalendar.adoptionCandidate(all.map(Self.candidate), provenIDs: provenCalendarIDs(all),
                                                    declinedIDs: Self.declinedAdoptions())?.id
        guard !chosen.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: chosen)
        return store.events(matching: predicate).filter {
                !CalendarOwnCalendar.isExport(calendarID: $0.calendar?.calendarIdentifier, verifiedID: own, marker: $0.url)
                    && !CalendarOwnCalendar.isExport(calendarID: $0.calendar?.calendarIdentifier, verifiedID: previous, marker: $0.url)
                    && !CalendarOwnCalendar.isExport(calendarID: $0.calendar?.calendarIdentifier, verifiedID: adoptable, marker: $0.url)
            }.prefix(limit).map {
                CalendarEvent(title: $0.title ?? "", start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay)
            }
    }






    func events(onFutureDay day: LocalDay, today: LocalDay) -> [FutureDayCalendar.ReadEvent] {
        guard isAvailable, reading, EKEventStore.authorizationStatus(for: .event) == .fullAccess,
              let window = FutureDayCalendar.readWindow(for: day, today: today, timeZone: .current) else { return [] }
        let chosen = store.calendars(for: .event).filter { !excluded.contains($0.calendarIdentifier) }
        guard !chosen.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: window.start, end: window.end, calendars: chosen)
        return store.events(matching: predicate).prefix(200).map {
            FutureDayCalendar.ReadEvent(title: $0.title ?? "", start: $0.startDate, end: $0.endDate,
                                        isAllDay: $0.isAllDay, marker: $0.url)
        }
    }






    func aheadLookup(_ key: String) -> AheadPlan.CalendarLookup {
        guard isAvailable, EKEventStore.authorizationStatus(for: .event) == .fullAccess,
              let marker = CalendarOwnCalendar.marker(for: key),
              let dayText = CalendarWriteKey.day(of: key), let day = Self.localDay(dayText),
              let window = CalendarOwnCalendar.markerWindow(forDay: day, timeZone: .current) else { return .unavailable }
        let all: [EKCalendar] = store.calendars(for: .event)
        guard !all.isEmpty else { return .notFound }
        let predicate = store.predicateForEvents(withStart: window.start, end: window.end, calendars: all)
        let found: Bool = store.events(matching: predicate).contains { $0.url == marker }
        return found ? .found : .notFound
    }



    func isWritten(_ key: String) -> Bool { written.isWritten(key) }

    func isOutdated(_ item: CalendarWriteItem) -> Bool { written.isOutdated(item) }



    @discardableResult
    func write(_ items: [CalendarWriteItem]) async -> Int {
        guard !items.isEmpty, !isWriting else { return 0 }
        isWriting = true
        defer { isWriting = false }
        guard await ensureAccess() else { return 0 }
        do {
            guard Set(items.map(\.key)).count == items.count else { throw ExportError.ambiguous }
            markerSearches = [:]
            let (calendar, note) = try ownCalendar(forWriting: true, pendingItems: items)
            markerSearches = [:]
            var map = written


            let fresh = items.filter { !map.isWritten($0.key) }.count
            if let today = try? LocalDay(planningDayContaining: Date(), in: .current) {
                map.makeRoom(for: fresh, today: today)
            }
            var saved: [(CalendarWriteItem, EKEvent)] = []
            for item in items {
                guard let marker = CalendarOwnCalendar.marker(for: item.key) else { throw ExportError.ambiguous }
                let old = try existing(item.key, in: calendar, writing: item)


                let newKeys = saved.filter({ !map.isWritten($0.0.key) }).count
                guard map.isWritten(item.key) || map.records.count + newKeys < CalendarWriteMap.limit else { throw ExportError.mapUnavailable }
                if let old, let id = old.eventIdentifier,
                   old.title == item.title, old.isAllDay == item.isAllDay,
                   abs(old.startDate.timeIntervalSince(item.start)) < 1, abs(old.endDate.timeIntervalSince(item.end)) < 1 {
                    map.recordWrite(item, eventID: id)
                    continue
                }
                let event = old ?? EKEvent(eventStore: store)
                event.url = marker
                event.calendar = calendar
                event.title = item.title
                event.isAllDay = item.isAllDay
                event.startDate = item.start
                event.endDate = item.end
                try store.save(event, span: .thisEvent, commit: false)
                saved.append((item, event))
            }
            if !saved.isEmpty {
                UserDefaults.standard.set(true, forKey: Self.pendingKey)
                try store.commit()
            }
            for (item, event) in saved {
                guard let id = event.eventIdentifier else { throw ExportError.mapUnavailable }
                map.recordWrite(item, eventID: id)
            }
            save(map)
            UserDefaults.standard.removeObject(forKey: Self.pendingKey)
            let result = saved.isEmpty ? "“\(calendar.title)” takviminde zaten güncel." : "\(saved.count) iş “\(calendar.title)” takvimine yazıldı."
            message = [note, result].compactMap { $0 }.joined(separator: " ")
            return saved.count
        } catch {
            store.reset()
            message = (error as? ExportError)?.message ?? "Takvim yazımı doğrulanamadı. Tekrar aktarmadan önce Apple Takvim’i kontrol et."
            return 0
        }
    }



    func answerAdoption(_ accept: Bool) {
        guard let question = adoptionQuestion, !isWriting else { return }
        adoptionQuestion = nil
        let defaults = UserDefaults.standard
        if accept {
            defaults.set(question.calendarID, forKey: Self.adoptionAcceptedKey)
        } else {
            let declined = Self.declinedAdoptions().union([question.calendarID])
            defaults.set(declined.sorted(), forKey: Self.adoptionDeclinedKey)
        }
        guard !question.items.isEmpty else { return }
        Task { await self.write(question.items) }
    }

    private static func declinedAdoptions() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: adoptionDeclinedKey) ?? [])
    }


    func remove(_ key: String) async {
        guard !isWriting else { return }
        isWriting = true
        defer { isWriting = false }
        guard await ensureAccess() else { return }
        var map = written
        markerSearches = [:]
        do {
            guard verifiedCalendarID() != nil else { throw ExportError.ownershipLost }
            let calendar = try ownCalendar(forWriting: false).calendar
            guard let event = try existing(key, in: calendar) else { throw ExportError.ambiguous }
            UserDefaults.standard.set(true, forKey: Self.pendingKey)
            try store.remove(event, span: .thisEvent, commit: true)
            map.forget(key)
            save(map)
            UserDefaults.standard.removeObject(forKey: Self.pendingKey)
            message = "Takvimden kaldırıldı."
        } catch {
            store.reset()
            message = (error as? ExportError)?.message ?? "Takvimden kaldırma doğrulanamadı. Apple Takvim’i kontrol et."
        }
    }

    private enum ExportError: Error {
        case legacy, noSource, notMade, ownershipLost, mapUnavailable, pending, ambiguous, needsAnswer
        var message: String {
            switch self {
            case .legacy: return "Bu cihazda önceki Myapp aktarım bilgisi var. Apple Takvim’de eski kayıtlarını kontrol et. Yeni aktarıma geçiş için güvenli taşıma onayı gerekli; takvimleri silme veya uygulamayı sıfırlama."
            case .noSource: return "Bu cihazda iCloud ya da yerel takvim kaynağı bulunmuyor; hiçbir takvime yazılmadı."
            case .notMade: return "Ayumi takvimi açılamadı; hiçbir takvime yazılmadı. Ayarlar › Takvim › Hesaplar’dan iCloud Takvim’i kontrol et."
            case .ownershipLost: return "Ayumi takvimi doğrulanamadı (silinmiş ya da iCloud Takvim kapatılmış olabilir). Apple Takvim’de kayıtlarını kontrol et ve destek iste; başka takvime yazılmadı."
            case .mapUnavailable: return "Takvim kayıt eşlemesi doğrulanamadı veya dolu. Apple Takvim’de kayıtlarını kontrol et ve destek iste; uygulamayı sıfırlama."
            case .pending: return "Önceki takvim işlemi doğrulanamadı. Apple Takvim’de son aktarılan işleri kontrol et ve destek iste. Kopya oluşmaması için yeni aktarım durdu; uygulamayı sıfırlama."
            case .ambiguous: return "Takvim kaydı güvenle eşleştirilemedi. Apple Takvim’den kontrol et; otomatik değişiklik yapılmadı."
            case .needsAnswer: return "iCloud’daki “Ayumi” takvimi için cevabını bekliyorum; cevaplayana kadar hiçbir takvime yazılmadı."
            }
        }
    }




    private func markerEvents(_ key: String, in calendar: EKCalendar) throws -> [EKEvent] {
        guard let marker = CalendarOwnCalendar.marker(for: key),
              let dayText = CalendarWriteKey.day(of: key), let day = Self.localDay(dayText),
              let window = CalendarOwnCalendar.markerWindow(forDay: day, timeZone: .current) else {
            throw ExportError.ambiguous
        }
        let searchKey = calendar.calendarIdentifier + "|" + dayText
        let found: [EKEvent]
        if let cached = markerSearches[searchKey] {
            found = cached
        } else {
            let predicate = store.predicateForEvents(withStart: window.start, end: window.end, calendars: [calendar])
            found = store.events(matching: predicate).filter { CalendarOwnCalendar.isAppMarker($0.url) }
            markerSearches[searchKey] = found
        }
        return found.filter { $0.url == marker }
    }




    private func existing(_ key: String, in calendar: EKCalendar, writing item: CalendarWriteItem? = nil) throws -> EKEvent? {


        let matches = try markerEvents(key, in: calendar)
        let found = matches.map { CalendarOwnCalendar.MarkerEvent(id: $0.eventIdentifier, shape: Self.shape($0)) }
        let synced = Self.candidate(calendar).isICloud && verifiedCalendarID() == calendar.calendarIdentifier
        let id: String
        switch CalendarOwnCalendar.existingMatch(markerEvents: found, mappedID: written.eventID(for: key),
                                                 writing: item, remapAllowed: synced) {
        case .absent: return nil
        case .ambiguous: throw ExportError.ambiguous
        case .mapped(let eventID): id = eventID
        }
        guard let event = store.event(withIdentifier: id),
              CalendarOwnCalendar.ownsEvent(calendarID: event.calendar?.calendarIdentifier,
                                            verifiedID: calendar.calendarIdentifier, marker: event.url, key: key)
        else { throw ExportError.ambiguous }
        return event
    }

    private func verifiedCalendarID() -> String? {
        CalendarOwnCalendar.verifiedID(store.calendars(for: .event).map(Self.candidate),
                                       storedID: UserDefaults.standard.string(forKey: Self.ownCalendarKey))
    }

    private static func candidate(_ calendar: EKCalendar) -> CalendarOwnCalendar.Candidate {
        CalendarOwnCalendar.Candidate(id: calendar.calendarIdentifier, title: calendar.title,
                                      sourceID: calendar.source?.sourceIdentifier,
                                      isWritable: calendar.allowsContentModifications,
                                      isLocal: calendar.source?.sourceType == .local,
                                      isICloud: kind(calendar.source) == .iCloud)
    }




    private func provenCalendarIDs(_ all: [EKCalendar]) -> Set<String> {
        let window = CalendarOwnCalendar.adoptionWindow(around: Date())
        var ids = Set<String>()
        for calendar in all where CalendarOwnCalendar.isAdoptable(Self.candidate(calendar)) {
            let predicate = store.predicateForEvents(withStart: window.start, end: window.end, calendars: [calendar])
            if CalendarOwnCalendar.provesAppCalendar(markers: store.events(matching: predicate).map(\.url)) {
                ids.insert(calendar.calendarIdentifier)
            }
        }
        return ids
    }

    private static func kind(_ source: EKSource?) -> CalendarOwnCalendar.SourceKind {
        guard let source else { return .other }
        return CalendarOwnCalendar.sourceKind(isLocal: source.sourceType == .local,
                                              isCalDAV: source.sourceType == .calDAV, title: source.title)
    }





    private func ownCalendar(forWriting: Bool,
                             pendingItems: [CalendarWriteItem] = []) throws -> (calendar: EKCalendar, note: String?) {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: Self.pendingKey) == nil else { throw ExportError.pending }
        let storedID = defaults.string(forKey: Self.ownCalendarKey)
        if storedID != nil {
            guard let data = defaults.data(forKey: Self.writtenKey),
                  (try? JSONDecoder().decode(CalendarWriteMap.self, from: data)) == written else {
                throw ExportError.mapUnavailable
            }
        }


        let all = store.calendars(for: .event)
        let setup = CalendarOwnCalendar.setup(
            calendars: all.map(Self.candidate),
            sources: store.sources.map { CalendarOwnCalendar.Source(id: $0.sourceIdentifier, kind: Self.kind($0)) },
            storedID: storedID, migrationTargetID: defaults.string(forKey: Self.migrationTargetKey),
            hasLegacyState: storedID == nil && (defaults.object(forKey: Self.legacyCalendarKey) != nil
                || defaults.object(forKey: Self.legacyWrittenKey) != nil
                || defaults.object(forKey: Self.ownCalendarKey) != nil
                || defaults.object(forKey: Self.writtenKey) != nil),
            provenIDs: provenCalendarIDs(all), declinedIDs: Self.declinedAdoptions(),
            acceptedID: defaults.string(forKey: Self.adoptionAcceptedKey))
        switch setup {
        case .blocked(.ownershipLost): throw ExportError.ownershipLost
        case .blocked(.legacy): throw ExportError.legacy
        case .blocked(.noSource): throw ExportError.noSource
        case .use(let id, let renameTo):
            guard let calendar = store.calendar(withIdentifier: id) else { throw ExportError.ownershipLost }
            guard forWriting, let renameTo else { return (calendar, nil) }
            calendar.title = renameTo
            do {
                try store.saveCalendar(calendar, commit: true)
                return (calendar, nil)
            } catch {

                store.reset()
                guard let fresh = store.calendar(withIdentifier: id) else { throw ExportError.ownershipLost }
                return (fresh, nil)
            }
        case .create(let sourceID, let title):
            guard forWriting else { throw ExportError.ownershipLost }
            guard let source = store.sources.first(where: { $0.sourceIdentifier == sourceID }) else {
                throw ExportError.noSource
            }
            let calendar = try makeCalendar(title: title, in: source)
            defaults.set(calendar.calendarIdentifier, forKey: Self.ownCalendarKey)
            save(CalendarWriteMap())
            guard verifiedCalendarID() == calendar.calendarIdentifier else { throw ExportError.ownershipLost }
            refresh()
            return (calendar, Self.kind(source) == .iCloud
                    ? "“\(calendar.title)” takvimi iCloud’da açıldı; diğer cihazlarında da görünür."
                    : "“\(calendar.title)” takvimi bu cihazda açıldı (iCloud Takvim kapalı); diğer cihazlara eşitlenmez.")
        case .migrate(let fromID, let sourceID, let title):
            guard let old = store.calendar(withIdentifier: fromID) else { throw ExportError.ownershipLost }
            guard forWriting else { return (old, nil) }
            guard let source = store.sources.first(where: { $0.sourceIdentifier == sourceID }) else {
                throw ExportError.noSource
            }
            let new = try makeCalendar(title: title, in: source)
            defaults.set(new.calendarIdentifier, forKey: Self.migrationTargetKey)
            let note = try move(from: old, to: new)
            return (new, note)
        case .resumeMigration(let fromID, let toID):
            guard let old = store.calendar(withIdentifier: fromID) else { throw ExportError.ownershipLost }
            guard forWriting else { return (old, nil) }
            guard let new = store.calendar(withIdentifier: toID) else { throw ExportError.ownershipLost }
            let note = try move(from: old, to: new)
            return (new, note)
        case .adopt(let id):
            guard forWriting else { throw ExportError.ownershipLost }
            guard let calendar = store.calendar(withIdentifier: id) else { throw ExportError.ownershipLost }
            defaults.set(id, forKey: Self.ownCalendarKey)


            save(CalendarWriteMap())
            guard verifiedCalendarID() == id else { throw ExportError.ownershipLost }
            refresh()
            return (calendar, "Diğer cihazının açtığı “\(calendar.title)” takvimi kullanılıyor; ikinci takvim açılmadı.")
        case .confirmAdoption(let id, let title):

            if !forWriting, let own = verifiedCalendarID(), let calendar = store.calendar(withIdentifier: own) {
                return (calendar, nil)
            }
            if forWriting { adoptionQuestion = AdoptionQuestion(calendarID: id, title: title, items: pendingItems) }
            throw ExportError.needsAnswer
        case .migrateIntoAdopted(let fromID, let toID):
            guard let old = store.calendar(withIdentifier: fromID) else { throw ExportError.ownershipLost }
            guard forWriting else { return (old, nil) }
            guard let new = store.calendar(withIdentifier: toID) else { throw ExportError.ownershipLost }
            let note = try move(from: old, to: new, adopted: true)
            return (new, note)
        }
    }

    private func makeCalendar(title: String, in source: EKSource) throws -> EKCalendar {
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = title
        calendar.source = source
        do {
            try store.saveCalendar(calendar, commit: true)
        } catch {
            throw ExportError.notMade
        }
        return calendar
    }







    private func move(from old: EKCalendar, to new: EKCalendar, adopted: Bool = false) throws -> String {
        let defaults = UserDefaults.standard
        var map = written
        markerSearches = [:]
        let plan = CalendarOwnCalendar.movesOnMigration(map, now: Date())
        var moved: [(String, EKEvent)] = []
        var dropped = 0
        var kept = 0
        for key in plan.move {
            guard let id = map.eventID(for: key), let event = store.event(withIdentifier: id),
                  CalendarOwnCalendar.ownsEvent(calendarID: event.calendar?.calendarIdentifier,
                                                verifiedID: old.calendarIdentifier, marker: event.url, key: key),
                  let marker = CalendarOwnCalendar.marker(for: key) else {

                map.forget(key)
                continue
            }
            let targets = try markerEvents(key, in: new)
            let local = Self.shape(event)
            let found = targets.map { CalendarOwnCalendar.MarkerEvent(id: $0.eventIdentifier, shape: Self.shape($0)) }
            let link = CalendarOwnCalendar.linkAfterMove(local: local, targets: found)
            switch CalendarOwnCalendar.moveStep(local: local, targets: found.map(\.shape)) {
            case .copy:
                break
            case .dropLocal:



                try store.remove(event, span: .thisEvent, commit: false)
                if let link { map.remap(key, eventID: link) } else { map.forget(key) }
                dropped += 1
                continue
            case .keepLocal:




                if let link { map.remap(key, eventID: link) } else { map.forget(key) }
                kept += 1
                continue
            }
            let copy = EKEvent(eventStore: store)
            copy.url = marker
            copy.calendar = new
            copy.title = event.title
            copy.isAllDay = event.isAllDay
            copy.startDate = event.startDate
            copy.endDate = event.endDate

            copy.notes = event.notes
            if let place = event.structuredLocation?.copy() as? EKStructuredLocation {
                copy.structuredLocation = place
            } else {
                copy.location = event.location
            }
            let alarms: [EKAlarm] = (event.alarms ?? []).compactMap { $0.copy() as? EKAlarm }
            if !alarms.isEmpty { copy.alarms = alarms }
            try store.save(copy, span: .thisEvent, commit: false)
            try store.remove(event, span: .thisEvent, commit: false)
            moved.append((key, copy))
        }
        for key in plan.forget { map.forget(key) }
        if !moved.isEmpty || dropped > 0 {
            defaults.set(true, forKey: Self.pendingKey)
            try store.commit()
        }
        for (key, event) in moved {
            guard let id = event.eventIdentifier else { throw ExportError.mapUnavailable }
            map.remap(key, eventID: id)
        }
        save(map)
        defaults.set(new.calendarIdentifier, forKey: Self.ownCalendarKey)
        defaults.set(old.calendarIdentifier, forKey: Self.previousLocalKey)
        defaults.removeObject(forKey: Self.migrationTargetKey)
        defaults.removeObject(forKey: Self.pendingKey)
        guard verifiedCalendarID() == new.calendarIdentifier else { throw ExportError.ownershipLost }
        refresh()
        let count = moved.isEmpty ? "" : " Bitmemiş \(moved.count) kayıt oraya taşındı."
        let head = adopted ? "Diğer cihazının açtığı “\(new.title)” takvimi kullanılıyor; ikinci takvim açılmadı."
            : "“\(new.title)” takvimi iCloud’da açıldı; diğer cihazlarında da görünür."
        let warning = kept == 0 ? ""
            : " \(kept) kayıt yeni takvimdeki kopyasından farklı, birden çok kopyası var ya da senin eklediğin not, konum, alarm veya tekrar içeriyor; eski takvimde olduğu gibi bırakıldı. Eski takvimdeki bu kayıtları Apple Takvim’den kendin düzenle ya da sil; uygulama eski takvime artık yazmaz."
        return head + count + " Eski “\(old.title)” takvimi silinmedi." + warning
    }

    private static func shape(_ event: EKEvent) -> CalendarOwnCalendar.EventShape {
        let alarms: [CalendarOwnCalendar.EventAlarm] = (event.alarms ?? []).map(Self.alarm)
        let place: String? = event.location ?? event.structuredLocation?.title
        return CalendarOwnCalendar.EventShape(title: event.title ?? "", start: event.startDate, end: event.endDate,
                                              isAllDay: event.isAllDay, notes: event.notes, location: place,
                                              alarms: alarms, isRecurring: event.hasRecurrenceRules,
                                              hasMapPlace: event.structuredLocation?.geoLocation != nil)
    }



    private static func alarm(_ alarm: EKAlarm) -> CalendarOwnCalendar.EventAlarm {
        if alarm.structuredLocation != nil || alarm.proximity != .none { return .other }
        if let date = alarm.absoluteDate { return .absolute(date) }
        return .relative(alarm.relativeOffset)
    }

    private func save(_ map: CalendarWriteMap) {
        written = map
        UserDefaults.standard.set(map.encoded(), forKey: Self.writtenKey)
    }




    static func item(for event: LifePilotState.EventRecord) -> CalendarWriteItem? {
        guard let day = localDay(event.day) else { return nil }
        let key = CalendarWriteKey.make(.event, id: event.id, day: day)
        if let minute = event.minute {
            return CalendarWriteItem.timed(key: key, title: event.title, day: day, minute: minute, minutes: event.durationMinutes ?? 60, timeZone: .current)
        }
        return CalendarWriteItem.allDay(key: key, title: event.title, day: day, timeZone: .current)
    }


    static func item(for reminder: LifePilotState.ReminderRecord) -> CalendarWriteItem? {

        guard let day = (reminder.dueDay ?? reminder.plannedDay).flatMap(localDay) else { return nil }
        let key = CalendarWriteKey.make(.reminder, id: reminder.id, day: day)
        let parts = (reminder.dueTime ?? "").split(separator: ":").compactMap { Int($0) }
        if parts.count == 2 {
            return CalendarWriteItem.timed(key: key, title: reminder.title, day: day, minute: parts[0] * 60 + parts[1],
                                           minutes: 30, timeZone: .current)
        }
        return CalendarWriteItem.allDay(key: key, title: reminder.title, day: day, timeZone: .current)
    }

    private static func localDay(_ stored: String) -> LocalDay? {
        let p = stored.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return try? LocalDay(year: p[0], month: p[1], day: p[2])
    }
}




struct CalendarSettingsSection: View {
    @Environment(CalendarLink.self) private var link: CalendarLink?

    var body: some View {
        Section {
            if let link {
                Label(link.statusLine, systemImage: "calendar")
                    .foregroundStyle(Theme.muted)
                if link.isAvailable && !(link.reading && link.hasFullAccess) {
                    Button("Takvimi bağla") { Task { await link.connect() } }
                }
                if link.reading && link.hasFullAccess {
                    ForEach(link.calendars) { c in
                        Toggle(isOn: Binding(get: { link.isIncluded(c.id) }, set: { link.setIncluded(c.id, $0) })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.title)
                                if !c.source.isEmpty { Text(c.source).font(.caption).foregroundStyle(Theme.muted) }
                            }
                        }
                    }
                    Toggle("Başlıkları koça göster", isOn: Binding(get: { link.showTitlesToCoach },
                                                                    set: { link.showTitlesToCoach = $0 }))
                    Button("Bağlantıyı kes", role: .destructive) { link.disconnect() }
                }
                if let question = link.adoptionQuestion {
                    Text(question.prompt).font(.footnote)
                    Button("Evet, onu kullan") { link.answerAdoption(true) }
                    Button("Hayır, yeni takvim aç") { link.answerAdoption(false) }
                }
                if let note = link.oldCalendarNote { Text(note).font(.footnote).foregroundStyle(Theme.muted) }
                if let message = link.message { Text(message).font(.footnote).foregroundStyle(Theme.warning) }
            } else {
                Text("Bu özellik TestFlight sürümünde çalışır.").foregroundStyle(Theme.muted)
            }
        } header: {
            Text("Takvim")
        } footer: {
            Text("Seçili takvimlerdeki etkinlikler yeni planlarda meşgul saat olur; kabul ettiğin plan kendiliğinden kaymaz. Koç ve Claude yalnız “Meşgul 14:00–15:30” görür, başlıkları görmez (açarsan görür). Takvime yalnız senin seçtiğin işler, “Ayumi” adlı ayrı takvime yazılır: iCloud Takvim açıksa iCloud’da (diğer cihazlarında da görünür), değilse yalnız bu cihazda. Diğer takvimlerine dokunulmaz.")
        }
    }
}




struct CalendarAdoptionAlert: ViewModifier {
    let link: CalendarLink

    func body(content: Content) -> some View {
        content.alert("Takvim", isPresented: Binding(get: { link.adoptionQuestion != nil }, set: { _ in })) {
            Button("Evet, onu kullan") { link.answerAdoption(true) }
            Button("Hayır, yeni takvim aç") { link.answerAdoption(false) }
        } message: {
            Text(link.adoptionQuestion?.prompt ?? "")
        }
    }
}



struct CalendarMenuButtons: View {
    let item: CalendarWriteItem?

    var addTitle = "Takvime ekle"
    @Environment(CalendarLink.self) private var link: CalendarLink?

    var body: some View {
        if let link, link.isAvailable, let item {
            Group {
                if link.isWritten(item.key) {
                    if link.isOutdated(item) {
                        Button("Takvimde güncelle", systemImage: "calendar.badge.clock") { Task { await link.write([item]) } }
                    }
                    Button("Takvimden kaldır", systemImage: "calendar.badge.minus", role: .destructive) {
                        Task { await link.remove(item.key) }
                    }
                } else {
                    Button(addTitle, systemImage: "calendar.badge.plus") { Task { await link.write([item]) } }
                }
            }

            .disabled(link.isWriting)
        }
    }
}


struct CalendarWriteMenu: View {
    let item: CalendarWriteItem?
    @Environment(CalendarLink.self) private var link: CalendarLink?

    var body: some View {
        if let link, link.isAvailable, let item {
            Menu {
                CalendarMenuButtons(item: item)
            } label: {
                Image(systemName: link.isWritten(item.key) ? "calendar.badge.checkmark" : "calendar.badge.plus")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(link.isWritten(item.key) ? "Takvimde: \(item.title)" : "Takvime ekle: \(item.title)")
        }
    }
}



struct CalendarOutdatedHint: View {
    let item: CalendarWriteItem?
    @Environment(CalendarLink.self) private var link: CalendarLink?

    var body: some View {
        if let link, let item, link.isOutdated(item) {
            Button { Task { await link.write([item]) } } label: {
                Label("Takvimdeki saat eski — güncelle", systemImage: "calendar.badge.exclamationmark")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .disabled(link.isWriting)
        }
    }
}



struct CalendarPlanExportButton: View {
    let items: [CalendarWriteItem]
    @Environment(CalendarLink.self) private var link: CalendarLink?
    @State private var asking = false

    var body: some View {
        if let link, link.isAvailable, !items.isEmpty {
            Button { asking = true } label: {
                Label("Planı takvime aktar", systemImage: "calendar.badge.plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).controlSize(.large)
            .disabled(link.isWriting)
            .confirmationDialog("\(items.count) iş Ayumi takvimine yazılacak", isPresented: $asking,
                                titleVisibility: .visible) {
                Button("Takvime yaz (\(items.count))") { Task { await link.write(items) } }
                    .disabled(link.isWriting)
                Button("Vazgeç", role: .cancel) {}
            } message: {
                Text("Güvenle eşleşen önceki kayıtlar güncellenir. Başka takvimlerine dokunulmaz. iCloud Takvim açıksa Ayumi takvimi iCloud’dadır ve diğer cihazlarında da görünür.")
            }
            if let message = link.message {
                Text(message).font(.footnote).foregroundStyle(Theme.muted)
            }
        }
    }
}
#endif
