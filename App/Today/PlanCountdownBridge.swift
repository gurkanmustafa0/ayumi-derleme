import Foundation
#if canImport(CoachDomain)
import CoachDomain
#endif
#if MYAPP_WIDGET && canImport(ActivityKit)
import ActivityKit
import UIKit
import UserNotifications
#endif






@MainActor
enum PlanCountdownBridge {

    nonisolated static let key: String = "notifications.planCountdown"


    static var notices: [PlanStartNotices.Notice] = []

    static var isAvailable: Bool {
        #if MYAPP_WIDGET && canImport(ActivityKit) && compiler(>=6.2)
        if #available(iOS 26.0, *) { return UIDevice.current.userInterfaceIdiom == .phone }
        #endif
        return false
    }

    #if MYAPP_WIDGET && canImport(ActivityKit) && compiler(>=6.2)
    private static var draining = false
    private static var asked = false

    static func refresh() {
        guard #available(iOS 26.0, *), isAvailable else { return }
        asked = true
        guard !draining else { return }
        draining = true
        Task { @MainActor in

            while asked {
                asked = false
                await reconcile()
            }
            draining = false
        }
    }

    @available(iOS 26.0, *)
    private static func reconcile() async {
        typealias Shown = Activity<PlanCountdownAttributes>
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let on = (UserDefaults.standard.object(forKey: key) as? Bool) ?? true
        let allowed = on && NotificationSwitch.isOn && NotificationCoordinator.planLead > 0
            && (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional)

        let wanted = !allowed ? [] : settings.showPreviewsSetting == .never ? notices.map { $0.named("Planlı iş") } : notices
        let ringing = Set(await center.pendingNotificationRequests().map(\.identifier))
        let prefix = NotificationCoordinator.prefix + PlanNotifier.source + "."
        let held = Shown.activities.filter { [.pending, .active, .stale].contains($0.activityState) }
        let change = PlanStartNotices.countdowns(
            wanted, ringing: Set(wanted.map(\.key).filter { ringing.contains(prefix + $0) }),
            held: held.map {
                .init(key: $0.attributes.key, title: $0.content.state.title, fire: $0.content.state.fire,
                      end: $0.content.state.end, started: $0.activityState != .pending)
            }, now: Date())
        var seen = Set<String>()
        for activity in held {
            let id = activity.attributes.key
            if change.end.contains(id) || !seen.insert(id).inserted {
                await activity.end(nil, dismissalPolicy: .immediate)
            } else if let notice = change.update.first(where: { $0.key == id }) {
                await activity.update(content(notice, fire: activity.content.state.fire))
            }
        }

        guard !asked, UIApplication.shared.applicationState == .active,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        for notice in change.add {

            _ = try? Shown.request(attributes: .init(key: notice.key), content: content(notice, fire: notice.fire), pushType: nil,
                                   style: .standard,
                                   alertConfiguration: AlertConfiguration(title: "\(notice.title)", body: "\(notice.body)",
                                                                          sound: .named("sessiz.wav")),
                                   start: notice.fire)
        }
    }

    private static func content(_ notice: PlanStartNotices.Notice, fire: Date) -> ActivityContent<PlanCountdownAttributes.ContentState> {
        ActivityContent(state: .init(title: notice.title, fire: fire, start: notice.start, end: notice.end),
                        staleDate: notice.start)
    }
    #else

    static func refresh() {}
    #endif
}
