import Foundation
#if canImport(CoachDomain)
import CoachDomain
#endif




enum PlanNotifier {
    static let prefix = "plan-item-"

    struct Request: Sendable {
        let id: String
        let title: String
        let body: String
        let fire: Date
    }

    static func replaceAll(_ requests: [Request], askPermission: Bool) async {
        let items = requests.map { r in
            NotificationCoordinator.Item(key: r.id, title: r.title, body: r.body, fire: r.fire, priority: NotificationRank.planItem)
        }
        await NotificationCoordinator.shared.update(source: "plan-item", items: items, askPermission: askPermission)


        await OpenWorkNotifier.refresh()
    }
}
