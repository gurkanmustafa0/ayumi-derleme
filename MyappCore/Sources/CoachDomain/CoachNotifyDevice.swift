import Foundation








public enum CoachNotifyDevice {
    public static let key = "notify.coachDailyHere"



    public static func dailyHere(stored: Bool?, isPhone: Bool) -> Bool { stored ?? isPhone }
}
