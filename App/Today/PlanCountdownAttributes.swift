import Foundation
#if canImport(ActivityKit)
import ActivityKit




struct PlanCountdownAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let title: String

        let fire: Date
        let start: Date
        let end: Date
    }

    let key: String
}
#endif
