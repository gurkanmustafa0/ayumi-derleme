import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif








@MainActor
enum OpenWorkNotifier {
    static let unmarkedSource = "unmarked"

    private static weak var today: TodayScreenModel?

    private static var unmarkedMemo: String?


    static func attach(_ model: TodayScreenModel) { today = model }

    static func refresh() async {
        let items = unmarkedItems()
        let signature = items.map { "\($0.key)|\($0.body)|\($0.fire.timeIntervalSince1970)" }.joined(separator: "\n")
        if signature != unmarkedMemo {
            unmarkedMemo = signature
            await NotificationCoordinator.shared.update(source: unmarkedSource, items: items, askPermission: false)
        }
        await NotificationCoordinator.shared.updateHomeArrival(homeArrivalWish())
    }




    static func unmarkedItems() -> [NotificationCoordinator.Item] {


        guard DailyNotifier.hereOn, let today, let day = today.day else { return [] }
        let titles = UnmarkedTasksNudge.openTitles(tasks: today.tasksByImportance,
                                                   completed: today.completedTaskIDs, board: today.board())
        guard let message = UnmarkedTasksNudge.text(openTitles: titles) else { return [] }
        let fire = today.date(atMinute: UnmarkedTasksNudge.minute)
        guard fire > Date() else { return [] }
        return [NotificationCoordinator.Item(key: "\(day.description)", title: message.title, body: message.body,
                                             fire: fire, priority: UnmarkedTasksNudge.priority)]
    }


    static func homeArrivalWish() -> NotificationCoordinator.HomeArrival? {
        guard HomePlace.isOn, let place = HomePlace.saved, let today else { return nil }
        let open = HomeArrivalNudge.openItems(tasks: today.tasksByImportance, completed: today.completedTaskIDs,
                                              board: today.board())
        guard let message = HomeArrivalNudge.text(open: open) else { return nil }
        return NotificationCoordinator.HomeArrival(title: message.title, body: message.body,
                                                   latitude: place.latitude, longitude: place.longitude,
                                                   radius: HomeArrivalNudge.radiusMeters)
    }
}
