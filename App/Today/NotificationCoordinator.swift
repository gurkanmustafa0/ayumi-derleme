import Foundation
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif
#if canImport(CoreLocation)
import CoreLocation
#endif
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif










@MainActor
final class NotificationCoordinator {
    static let shared = NotificationCoordinator()

    nonisolated static let prefix: String = "myapp."

    nonisolated static let legacyPrefixes: [String] = ["daily-", "plan-item-", "life-event-"]
    static let privateCategory = "myapp.private"
    nonisolated static let limitKey: String = "notifications.dailyLimit"

    static let planLeadKey = "notifications.planLead"
    static let quietStartKey = "notifications.quietStart"
    static let quietEndKey = "notifications.quietEnd"


    static let defaultLimit = NotificationLimitSetting.unlimited
    static let unlimited = NotificationLimitSetting.unlimited

    nonisolated static let limitMigratedKey: String = "notifications.dailyLimit.unlimitedMigrated"
    static let defaultQuietStart = 0
    static let defaultQuietEnd = 7 * 60



    static let firedLogKey = "notifications.firedLog"

    struct Item: Sendable {
        let key: String
        let title: String
        let body: String
        let fire: Date
        let priority: Int
        let measurement: Bool

        init(key: String, title: String, body: String, fire: Date, priority: Int, measurement: Bool = false) {
            self.key = key
            self.title = title
            self.body = body
            self.fire = fire
            self.priority = priority
            self.measurement = measurement
        }
    }





    struct HomeArrival: Equatable, Sendable {
        let title: String
        let body: String
        let latitude: Double
        let longitude: Double
        let radius: Double
    }

    nonisolated static let homeArrivalID: String = prefix + "home-arrival"


    static let homeArmedDayKey = "notifications.homeArrival.armedDay"
    static let homeFiredDayKey = "notifications.homeArrival.firedDay"

    private var sources: [String: [Item]] = [:]
    private var homeArrival: HomeArrival?


    private var homeArrivalMemo: (wish: HomeArrival?, armTime: Bool)?
    private var running = false
    private var dirty = false
    private var askNext = false

    private(set) var skippedByLimit = 0
    private(set) var skippedByQuiet = 0

    private(set) var failedAdds = 0


    static var dailyLimit: Int {
        migrateLimitIfNeeded()
        let stored = (UserDefaults.standard.object(forKey: limitKey) as? Int) ?? defaultLimit
        return NotificationLimitSetting.effectiveLimit(stored: stored)
    }



    nonisolated static func migrateLimitIfNeeded() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: limitMigratedKey) else { return }
        d.set(NotificationLimitSetting.migrated(stored: d.object(forKey: limitKey) as? Int), forKey: limitKey)
        d.set(true, forKey: limitMigratedKey)
    }

    static var quietHours: QuietHours? {
        let d = UserDefaults.standard
        let start = (d.object(forKey: quietStartKey) as? Int) ?? defaultQuietStart
        let end = (d.object(forKey: quietEndKey) as? Int) ?? defaultQuietEnd
        return try? QuietHours(startMinute: start, endMinute: end)
    }

    static var planLead: Int {
        PlanStartNotices.lead(stored: UserDefaults.standard.object(forKey: planLeadKey) as? Int)
    }

    func update(source: String, items: [Item], askPermission: Bool) async {
        sources[source] = items
        if askPermission { askNext = true }
        await rebuild()
    }



    func clearDelivered(source: String) async {
        let center = UNUserNotificationCenter.current()
        let ids = await center.deliveredNotifications().map(\.request.identifier)
            .filter { $0.hasPrefix(Self.prefix + source + ".") }
        if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
    }





    func updateHomeArrival(_ wish: HomeArrival?) async {
        let armTime = Self.homeArrivalTime(Date())
        if let memo = homeArrivalMemo, memo.wish == wish, memo.armTime == armTime { return }
        homeArrivalMemo = (wish, armTime)
        homeArrival = wish
        await rebuild()
    }

    private static func homeArrivalTime(_ now: Date) -> Bool {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
        return HomeArrivalNudge.mayArm(minuteOfDay: (parts.hour ?? 0) * 60 + (parts.minute ?? 0), quietHours: quietHours)
    }


    func rebuild() async {
        if running { dirty = true; return }
        running = true
        repeat {
            dirty = false
            await rebuildOnce()
        } while dirty
        running = false

        PlanCountdownBridge.refresh()
    }

    private func rebuildOnce() async {
        let started = NotificationSwitch.generation
        let center = UNUserNotificationCenter.current()
        guard NotificationSwitch.isOn else {
            NotificationPermissionState.shared.denied = false


            if NotificationSwitch.generation > 0 {
                await NotificationSwitch.removeNow()

                var arming = Self.homeArming()
                arming.armedDay = nil
                Self.saveHomeArming(arming)

                let now = Date()
                Self.saveFiredLog(Self.firedLog().filter { $0.value <= now })
            }
            return
        }


        var settings = await center.notificationSettings()
        if askNext || settings.authorizationStatus == .notDetermined {
            askNext = false
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            settings = await center.notificationSettings()
        }
        NotificationPermissionState.shared.denied = settings.authorizationStatus == .denied
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        center.setNotificationCategories([UNNotificationCategory(
            identifier: Self.privateCategory, actions: [], intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: "Ayumi hatırlatması", options: [])])

        let pendingAll = await center.pendingNotificationRequests()
        let legacy = pendingAll.map(\.identifier).filter { id in Self.legacyPrefixes.contains { id.hasPrefix($0) } }
        let pending: [PendingReminder] = pendingAll.compactMap { r in
            guard r.identifier.hasPrefix(Self.prefix),
                  let fire = (r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() else { return nil }
            return PendingReminder(key: ReminderKey(r.identifier), category: Self.category(r.content.userInfo), fireAt: fire,
                                   contentDigest: Self.digest(r.content))
        }
        let now = Date()
        let deliveredAll = await center.deliveredNotifications()
        var delivered: [DeliveredReminder] = deliveredAll.compactMap { n in
            let id = n.request.identifier
            guard id.hasPrefix(Self.prefix) else { return nil }
            return DeliveredReminder(deliveryID: Self.deliveryID(id, n.date),
                                     key: ReminderKey(id), category: Self.category(n.request.content.userInfo),
                                     deliveredAt: n.date)
        }


        var log = Self.firedLog().filter { now.timeIntervalSince($0.value) < 2 * 86_400 }
        let pendingIDs = Set(pendingAll.map(\.identifier))
        let seen = Set(delivered.map(\.deliveryID))
        for (id, fire) in log where fire <= now && !pendingIDs.contains(id) {
            let deliveryID = Self.deliveryID(id, fire)
            guard !seen.contains(deliveryID), !delivered.contains(where: { $0.key.rawValue == id }) else { continue }
            delivered.append(DeliveredReminder(deliveryID: deliveryID, key: ReminderKey(id), category: .plan, deliveredAt: fire))
        }

        var byKey: [String: Item] = [:]
        var requests: [ReminderRequest] = []
        for (source, items) in sources {
            for item in items {
                let key = Self.prefix + source + "." + item.key
                byKey[key] = item



                requests.append(ReminderRequest(key: ReminderKey(key), category: item.measurement ? .measurement : .plan,
                                                fireAt: item.fire, priority: item.priority,
                                                contentDigest: Self.digest(item)))
            }
        }




        let homePending = pendingAll.first { $0.identifier == Self.homeArrivalID }
        let home = HomeArrivalNudge.slot(
            id: Self.homeArrivalID, wanted: homeArrival != nil && HomePlace.locationProblem() == nil,
            now: now, timeZone: .current, quietHours: Self.quietHours, pending: homePending != nil,
            deliveredAt: deliveredAll.filter { $0.request.identifier == Self.homeArrivalID }.map(\.date),
            arming: Self.homeArming())
        if let home {
            Self.saveHomeArming(home.arming)
            if let ring = home.unlistedDelivery { delivered.append(ring) }
            if let stand = home.request { requests.append(stand) }
        }
        guard let policy = try? NotificationPolicy(dailyLimit: Self.dailyLimit, quietHours: Self.quietHours,
                                                   timeZone: .current),
              let plan = try? NotificationQuota.plan(requests: requests, pending: pending, delivered: delivered,
                                                     now: now, policy: policy,
                                                     device: NotificationDeviceID("this-iphone"), role: .authority)
        else { return }

        guard NotificationSwitch.mayAdd(started) else { return }
        center.removePendingNotificationRequests(withIdentifiers: plan.cancel.map(\.rawValue) + legacy)
        for id in plan.cancel.map(\.rawValue) where (log[id] ?? .distantPast) > now { log[id] = nil }
        var failed = 0
        for request in plan.schedule {
            guard let item = byKey[request.key.rawValue], NotificationSwitch.mayAdd(started) else { continue }
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default
            content.categoryIdentifier = Self.privateCategory
            content.userInfo = ["category": Self.categoryName(item)]
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: item.fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: request.key.rawValue, content: content, trigger: trigger))
                log[request.key.rawValue] = item.fire
            } catch {
                failed += 1
            }
        }
        if let home {
            let armed = home.request.map { plan.skipped[$0.key] == nil } ?? false
            let result = await applyHomeArrival(armed ? homeArrival : nil,
                                                existing: home.removeStale ? nil : homePending,
                                                stale: home.removeStale ? homePending : nil, started: started)
            if !result.ok { failed += 1 }
            var arming = home.arming
            arming.armedDay = result.waiting ? home.day : nil
            Self.saveHomeArming(arming)
        }
        Self.saveFiredLog(log)
        failedAdds = failed
        skippedByLimit = plan.skipped.values.filter { $0 == .dailyLimitReached }.count
        skippedByQuiet = plan.skipped.values.filter { $0 == .quietHours }.count
    }







    private func applyHomeArrival(_ wish: HomeArrival?, existing: UNNotificationRequest?, stale: UNNotificationRequest?,
                                  started: Int) async -> (waiting: Bool, ok: Bool) {
        let center = UNUserNotificationCenter.current()
        func removeWaiting() { center.removePendingNotificationRequests(withIdentifiers: [Self.homeArrivalID]) }
        guard let wish else {
            if existing != nil || stale != nil { removeWaiting() }
            return (false, true)
        }
        #if canImport(CoreLocation) && os(iOS)
        if let existing, Self.sameHomePlace(existing, wish) { return (true, true) }
        guard NotificationSwitch.mayAdd(started) else {
            if stale != nil { removeWaiting() }
            return (existing != nil, true)
        }
        let content = UNMutableNotificationContent()
        content.title = wish.title
        content.body = wish.body
        content.sound = .default
        content.categoryIdentifier = Self.privateCategory
        content.userInfo = ["category": "plan"]
        let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: wish.latitude, longitude: wish.longitude),
                                      radius: wish.radius, identifier: Self.homeArrivalID)
        region.notifyOnEntry = true
        region.notifyOnExit = false


        let trigger = UNLocationNotificationTrigger(region: region, repeats: false)
        do {


            try await center.add(UNNotificationRequest(identifier: Self.homeArrivalID, content: content, trigger: trigger))
            return (true, true)
        } catch {
            if stale != nil { removeWaiting() }
            return (existing != nil, false)
        }
        #else
        if stale != nil { removeWaiting() }
        return (false, true)
        #endif
    }

    #if canImport(CoreLocation) && os(iOS)

    private static func sameHomePlace(_ request: UNNotificationRequest, _ wish: HomeArrival) -> Bool {
        guard let trigger = request.trigger as? UNLocationNotificationTrigger,
              let region = trigger.region as? CLCircularRegion else { return false }
        return abs(region.center.latitude - wish.latitude) < 0.000_001
            && abs(region.center.longitude - wish.longitude) < 0.000_001
            && abs(region.radius - wish.radius) < 1
    }
    #endif

    private static func homeArming() -> HomeArrivalNudge.Arming {
        let d = UserDefaults.standard
        return HomeArrivalNudge.Arming(armedDay: d.string(forKey: homeArmedDayKey).flatMap(storedDay),
                                       firedDay: d.string(forKey: homeFiredDayKey).flatMap(storedDay))
    }

    private static func saveHomeArming(_ arming: HomeArrivalNudge.Arming) {
        let d = UserDefaults.standard
        d.set(arming.armedDay?.description, forKey: homeArmedDayKey)
        d.set(arming.firedDay?.description, forKey: homeFiredDayKey)
    }


    nonisolated private static func storedDay(_ text: String) -> LocalDay? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return try? LocalDay(year: parts[0], month: parts[1], day: parts[2])
    }

    private static func deliveryID(_ id: String, _ date: Date) -> String {
        id + "@" + String(Int(date.timeIntervalSince1970 / 60))
    }

    private static func firedLog() -> [String: Date] {
        let raw = UserDefaults.standard.dictionary(forKey: firedLogKey) as? [String: Double] ?? [:]
        return raw.mapValues { Date(timeIntervalSince1970: $0) }
    }

    private static func saveFiredLog(_ log: [String: Date]) {
        UserDefaults.standard.set(log.mapValues(\.timeIntervalSince1970), forKey: firedLogKey)
    }

    private static func categoryName(_ item: Item) -> String {
        item.measurement ? "measurement" : "plan"
    }



    private static func digest(_ item: Item) -> String {
        ReminderContent.digest(title: item.title, body: item.body, category: categoryName(item), extra: privateCategory)
    }


    private static func digest(_ content: UNNotificationContent) -> String {
        ReminderContent.digest(title: content.title, body: content.body,
                               category: (content.userInfo["category"] as? String) ?? "",
                               extra: content.categoryIdentifier)
    }

    private static func category(_ info: [AnyHashable: Any]) -> ReminderCategory {
        (info["category"] as? String) == "measurement" ? .measurement : .plan
    }
}
