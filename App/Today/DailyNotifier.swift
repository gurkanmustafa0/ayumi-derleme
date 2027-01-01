import Foundation
import UIKit
#if canImport(CoachDomain)
import CoachDomain
#endif





enum DailyNotifier {
    static let prefix = "daily-"



    static let detailsKey = "notify.eveningDetails"
    static let detailsDefault = true
    static var detailsOn: Bool { (UserDefaults.standard.object(forKey: detailsKey) as? Bool) ?? detailsDefault }

    static let motivationKey = "notify.motivation"
    static var motivationOn: Bool { (UserDefaults.standard.object(forKey: motivationKey) as? Bool) ?? true }
    static let followUpKey = "notify.coachCheckIns"
    static var followUpOn: Bool { UserDefaults.standard.bool(forKey: followUpKey) }

    static let nightQuizKey = "notify.nightQuiz"
    static var nightQuizOn: Bool { (UserDefaults.standard.object(forKey: nightQuizKey) as? Bool) ?? true }



    @MainActor static var hereOn: Bool {
        CoachNotifyDevice.dailyHere(stored: UserDefaults.standard.object(forKey: CoachNotifyDevice.key) as? Bool,
                                    isPhone: UIDevice.current.userInterfaceIdiom == .phone)
    }

    struct Request: Sendable {
        let id: String
        let title: String
        let body: String
        let fire: Date
    }




    static func priority(_ id: String) -> Int { NotificationRank.daily(id) }

    static func replaceAll(_ requests: [Request], askPermission: Bool) async {
        let items = requests.map { r in
            NotificationCoordinator.Item(key: r.id, title: r.title, body: r.body, fire: r.fire, priority: priority(r.id))
        }
        await NotificationCoordinator.shared.update(source: "daily", items: items, askPermission: askPermission)
    }
}






@MainActor
enum EveningPrep {
    static var source: (() -> String?)?


    static func line() -> String? {
        guard let text = source?()?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}



final class NotificationMemo {
    var signature = ""
}
