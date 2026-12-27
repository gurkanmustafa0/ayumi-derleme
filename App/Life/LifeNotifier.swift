import Foundation
#if canImport(CoachDomain)
import CoachDomain
#endif




enum LifeNotifier {
    static let prefix = "life-event-"

    struct Request: Sendable {
        let id: String
        let title: String
        let body: String
        let fire: Date
    }

    static func replaceAll(_ requests: [Request], askPermission: Bool) async {
        let items = requests.map { r in
            NotificationCoordinator.Item(key: r.id, title: r.title, body: r.body, fire: r.fire, priority: NotificationRank.event)
        }
        await NotificationCoordinator.shared.update(source: "life-event", items: items, askPermission: askPermission)
    }



    static let reminderPrefix = "life-reminder-"

    static func replaceReminders(_ requests: [Request], askPermission: Bool) async {
        let items = requests.map { r in
            NotificationCoordinator.Item(key: r.id, title: r.title, body: r.body, fire: r.fire, priority: NotificationRank.event)
        }
        await NotificationCoordinator.shared.update(source: "life-reminder", items: items, askPermission: askPermission)
    }
}
