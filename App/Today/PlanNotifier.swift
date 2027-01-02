import Foundation
#if canImport(CoachDomain)
import CoachDomain
#endif




enum PlanNotifier {
    static let source = "plan-item"

    static func replaceAll(_ notices: [PlanStartNotices.Notice], askPermission: Bool) async {
        let items = notices.map { r in
            NotificationCoordinator.Item(key: r.key, title: r.title, body: r.body, fire: r.fire, priority: NotificationRank.planItem)
        }
        await NotificationCoordinator.shared.update(source: source, items: items, askPermission: askPermission)


        await OpenWorkNotifier.refresh()
    }
}
