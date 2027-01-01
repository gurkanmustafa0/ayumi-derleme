import Foundation


public enum DayPlanOffer {



    public static func isEmpty(placed: Int, replacesAcceptedPlan: Bool) -> Bool {
        placed == 0 && !replacesAcceptedPlan
    }
}
