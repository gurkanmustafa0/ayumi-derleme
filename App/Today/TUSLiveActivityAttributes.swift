import Foundation
#if canImport(ActivityKit)
import ActivityKit




struct TUSLiveActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Mode: String, Codable, Hashable {
            case running, paused, needsConfirmation
        }
        let mode: Mode
        let seconds: Int
        let displayStart: Date?
        let reliableUntil: Date?
    }
    let sessionID: UUID
    static let route = URL(string: "myapp-widget://tus-timer")!
}
#endif
