import Foundation





public enum NotificationRank {



    public static let event = 8

    public static let longTimer = 8

    public static let planItem = 6

    public static let review = 6

    public static let morning = 4


    public static let homeArrival = 4


    public static let evening = 4


    public static let nightQuiz = 3

    public static let unmarkedTasks = 2

    public static let weekly = 2

    public static let motivation = 0



    public static func daily(_ id: String) -> Int {
        if id.hasPrefix("motivation-") { return motivation }
        if id.hasPrefix("review-") { return review }
        if id.hasPrefix("morning-") || id.hasPrefix("study-gap-") { return morning }
        if id.hasPrefix("evening-") { return evening }
        if id.hasPrefix(DailyNudges.nightQuizPrefix) { return nightQuiz }
        return weekly
    }
}
