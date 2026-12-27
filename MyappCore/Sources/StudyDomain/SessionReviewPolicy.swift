import Foundation




public enum SessionReviewPolicy {

    public static func isVideoOnly(_ secondsByPhase: [StudyPhase: TimeInterval]) -> Bool {
        let video = secondsByPhase[.video] ?? 0
        let other = StudyPhase.allCases.filter { $0 != .video }.reduce(0.0) { $0 + (secondsByPhase[$1] ?? 0) }
        return video > 0 && other == 0
    }


    public static func plansReview(_ record: StudyWorkRecord) -> Bool {
        !isVideoOnly(record.secondsByPhase)
    }
}
