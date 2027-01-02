import Foundation
#if canImport(CoachDomain)
import CoachDomain
#endif




enum PlanNotifier {
    static let prefix = "plan-item-"

    static func replaceAll(_ notices: [PlanStartNotices.Notice], askPermission: Bool) async {
        let items = notices.map { r in
            NotificationCoordinator.Item(key: r.key, title: r.title, body: r.body, fire: r.fire, priority: NotificationRank.planItem)
        }
        await NotificationCoordinator.shared.update(source: "plan-item", items: items, askPermission: askPermission)


        await OpenWorkNotifier.refresh()
    }
}
