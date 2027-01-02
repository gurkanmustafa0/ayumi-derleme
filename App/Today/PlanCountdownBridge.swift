import Foundation
#if canImport(CoachDomain)
import CoachDomain
#endif
#if MYAPP_WIDGET && canImport(ActivityKit)
import ActivityKit
import UIKit
#endif






@MainActor
enum PlanCountdownBridge {

    nonisolated static let key: String = "notifications.planCountdown"

    static var isAvailable: Bool {
        #if MYAPP_WIDGET && canImport(ActivityKit) && compiler(>=6.2)
        if #available(iOS 26.0, *) { return UIDevice.current.userInterfaceIdiom == .phone }
        #endif
        return false
    }

    #if MYAPP_WIDGET && canImport(ActivityKit) && compiler(>=6.2)
    private static var pending: [PlanStartNotices.Notice]?
    private static var draining = false

    static func refresh(_ notices: [PlanStartNotices.Notice]) {
        guard #available(iOS 26.0, *), isAvailable else { return }
        let on = (UserDefaults.standard.object(forKey: key) as? Bool) ?? true
        pending = on && NotificationSwitch.isOn && NotificationCoordinator.dailyLimit > 0 ? notices : []
        guard !draining else { return }
        draining = true
        Task { @MainActor in

            while let next = pending {
                pending = nil
                await reconcile(next)
            }
            draining = false
        }
    }

    @available(iOS 26.0, *)
    private static func reconcile(_ notices: [PlanStartNotices.Notice]) async {
        typealias Shown = Activity<PlanCountdownAttributes>
        let held = Shown.activities.filter { [.pending, .active, .stale].contains($0.activityState) }
        let now = Date()
        let change = PlanStartNotices.countdowns(notices, held: held.map {
            .init(key: $0.attributes.key, title: $0.content.state.title, fire: $0.content.state.fire,
                  end: $0.content.state.end, started: $0.activityState != .pending)
        }, now: now)
        var seen = Set<String>()
        for activity in held where change.end.contains(activity.attributes.key) || !seen.insert(activity.attributes.key).inserted {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        guard pending == nil, UIApplication.shared.applicationState == .active,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        for notice in change.add {
            let state = PlanCountdownAttributes.ContentState(title: notice.title, fire: notice.fire,
                                                             start: notice.start, end: notice.end)

            _ = try? Shown.request(attributes: .init(key: notice.key),
                                   content: ActivityContent(state: state, staleDate: notice.start), pushType: nil,
                                   style: .standard,
                                   alertConfiguration: AlertConfiguration(title: "\(notice.title)", body: "\(notice.body)",
                                                                          sound: .named("sessiz.wav")),
                                   start: notice.fire)
        }
    }
    #else

    static func refresh(_ notices: [PlanStartNotices.Notice]) {}
    #endif
}
