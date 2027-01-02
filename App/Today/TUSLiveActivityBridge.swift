import Foundation
#if canImport(StudyDomain)
import StudyDomain
#endif
#if MYAPP_WIDGET && canImport(ActivityKit)
import ActivityKit
import UIKit
#endif




@MainActor
enum TUSLiveActivityBridge {
    #if MYAPP_WIDGET && canImport(ActivityKit)
    private struct Request {
        let presentation: StudyTimerLivePresentation?
        let mayStart: Bool
    }
    private static var pending: Request?
    private static var draining = false


    private static let lastSessionKey = "tus.liveActivity.lastSession"

    static func refresh(_ timer: StudyTimer?) {

        if timer == nil, !UIApplication.shared.isProtectedDataAvailable { return }
        let now = Date()
        let display = timer.flatMap {
            StudyTimerLivePresentation.make($0, at: now, evidence: PilotStudyClockSource.evidence())
        }
        pending = Request(presentation: display, mayStart: UIApplication.shared.applicationState == .active)
        guard !draining else { return }
        draining = true
        Task { @MainActor in


            while let request = pending {
                pending = nil
                await reconcile(request)
            }
            draining = false
        }
    }

    private static func reconcile(_ request: Request) async {
        typealias TimerActivity = Activity<TUSLiveActivityAttributes>
        let live = TimerActivity.activities.filter {
            $0.activityState == .active || $0.activityState == .stale
        }
        let match = live.first { $0.attributes.sessionID == request.presentation?.sessionID }

        for activity in live where activity.id != match?.id {
            await activity.end(nil, dismissalPolicy: .immediate)
        }

        guard pending == nil, let display = request.presentation else { return }
        let mode: TUSLiveActivityAttributes.ContentState.Mode
        switch display.mode {
        case .running: mode = .running
        case .paused: mode = .paused
        case .needsConfirmation: mode = .needsConfirmation
        }
        let state = TUSLiveActivityAttributes.ContentState(mode: mode, seconds: display.seconds,
            displayStart: display.displayStart, reliableUntil: display.reliableUntil)
        let content = ActivityContent(state: state, staleDate: display.reliableUntil)
        let key = display.sessionID.uuidString
        if let match {
            UserDefaults.standard.set(key, forKey: lastSessionKey)
            if match.content.state != state || match.content.staleDate != display.reliableUntil {
                await match.update(content)
            }
            return
        }


        guard request.mayStart, UIApplication.shared.applicationState == .active,
              ActivityAuthorizationInfo().areActivitiesEnabled,
              UserDefaults.standard.string(forKey: lastSessionKey) != key else { return }
        do {
            _ = try TimerActivity.request(attributes: .init(sessionID: display.sessionID),
                                          content: content, pushType: nil)
            UserDefaults.standard.set(key, forKey: lastSessionKey)
        } catch {

        }
    }
    #else

    static func refresh(_ timer: StudyTimer?) {}
    #endif
}
