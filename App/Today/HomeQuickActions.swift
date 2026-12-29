import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
#if canImport(UserNotifications)
import UserNotifications
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif






@MainActor
@Observable
final class HomeQuickActions {
    static let shared = HomeQuickActions()
    static let water500 = "myapp.quick.water500"


    nonisolated static let nightQuizPrefix = "myapp.notify.nightQuiz."


    nonisolated static func action(forNotification id: String) -> String? {

        guard let r = id.range(of: ".night-quiz-") else { return nil }
        return nightQuizPrefix + id[r.upperBound...]
    }




    static let storeKey = "quickActions.pending"




    private(set) var revision = 0



    @discardableResult
    func enqueue(_ action: String) -> Bool {
        var queue = Self.load()
        guard queue.enqueue(action, at: Date(), timeZone: .current) else { return false }
        Self.save(queue)
        revision &+= 1
        return true
    }





    func takeAll() -> (actions: [PendingActionQueue.Taken], expired: Int) {
        var queue = Self.load()
        guard !queue.entries.isEmpty else { return ([], 0) }
        let taken = queue.takeAll(now: Date(), timeZone: .current)
        Self.save(queue)
        return taken
    }

    private static func load() -> PendingActionQueue {
        PendingActionQueue(stored: UserDefaults.standard.stringArray(forKey: storeKey) ?? [])
    }

    private static func save(_ queue: PendingActionQueue) {
        let lines = queue.stored
        if lines.isEmpty {
            UserDefaults.standard.removeObject(forKey: storeKey)
        } else {
            UserDefaults.standard.set(lines, forKey: storeKey)
        }
    }

    static func install() {
        #if canImport(UIKit)
        UIApplication.shared.shortcutItems = [
            UIApplicationShortcutItem(type: water500, localizedTitle: "+500 ml su",
                                      localizedSubtitle: "Bugüne ekle",
                                      icon: UIApplicationShortcutIcon(systemImageName: "drop.fill"),
                                      userInfo: nil),
            UIApplicationShortcutItem(type: ShortcutRequest.openThoughts, localizedTitle: "Aklıma geldi",
                                      localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: "lightbulb.fill"), userInfo: nil)
        ]
        #endif
    }
}

#if canImport(UIKit)


final class QuickActionAppDelegate: NSObject, UIApplicationDelegate {

    private let notificationTaps = NotificationTapDelegate()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {

        UNUserNotificationCenter.current().delegate = notificationTaps
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let type = options.shortcutItem?.type {
            Task { @MainActor in HomeQuickActions.shared.enqueue(type) }
        }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = QuickActionSceneDelegate.self
        return config
    }
}




final class NotificationTapDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let action = HomeQuickActions.action(forNotification: response.notification.request.identifier) {
            Task { @MainActor in HomeQuickActions.shared.enqueue(action) }
        }
        completionHandler()
    }
}

final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        let type = shortcutItem.type
        Task { @MainActor in HomeQuickActions.shared.enqueue(type) }
        completionHandler(true)
    }
}
#endif
