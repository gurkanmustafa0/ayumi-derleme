import Foundation
import SharedKernel







public enum DailyStudyGoal: Equatable, Sendable {




    case planned(Int)

    case notSet

    public static func resolve(planned: Int?) -> DailyStudyGoal {
        planned.map { .planned(max(0, $0)) } ?? .notSet
    }



    public var minutes: Int? {
        switch self {
        case .planned(let m): return m > 0 ? m : nil
        case .notSet: return nil
        }
    }






    public var sizingMinutes: Int? {
        switch self {
        case .planned(let m): return m
        case .notSet: return nil
        }
    }


    public var noGoalText: String? {
        switch self {
        case .planned(let m): return m > 0 ? nil : "Bu planda TUS süresi yok"
        case .notSet: return "Bugün için süre belirlenmedi"
        }
    }
}

extension CoachPilotState {


    public func dailyStudyGoal(on day: LocalDay, runs: [StudyRun] = []) -> DailyStudyGoal {
        .resolve(planned: plannedStudyMinutes(on: day, runs: runs))
    }






    public func plannedStudyMinutes(on day: LocalDay, runs: [StudyRun] = []) -> Int? {
        guard hasOwnPlan(on: day) else { return nil }

        return (study(on: day, runs: runs)?.todayGoal ?? 0) + (record(for: day).studyBefore ?? 0)
    }







    public func morningStudyPrefill(on day: LocalDay) -> Int? {
        guard hasOwnPlan(on: day) else { return nil }

        let night = carriedStudy(on: day).reduce(0) { $0 + $1.minutes }
        let chosen = record(for: day).studyAsked ?? max((study(on: day)?.accepted ?? 0) - night, 0)
        return chosen > 0 ? chosen : nil
    }
}
