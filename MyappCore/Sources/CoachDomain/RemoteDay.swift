import Foundation
import SharedKernel

extension DayIntent {






    public func remoteDay(on day: LocalDay, in state: CoachPilotState, nowMinute: Int, facts: CoachDayFacts,
                          studyTimerRunning: Bool = false, replacingEarlierPlan: Bool = true,
                          calendar: CalendarBusy = .none, nextCalendar: CalendarBusy = .none,
                          planningAhead: Bool = false, makeID: () -> UUID = { UUID() }) throws
        -> (draft: DayDraft, question: String?, placedByApp: Bool) {
        guard isWhole else {
            let draft = try self.draft(on: day, in: state, nowMinute: nowMinute, ownerText: "",
                                       studyTimerRunning: studyTimerRunning, replacingEarlierPlan: replacingEarlierPlan,
                                       fromClaude: true, calendar: calendar, makeID: makeID)
            return (draft, nil, true)
        }
        let made = try coachedDay(on: day, in: state, nowMinute: nowMinute, ownerText: "", facts: facts,
                                  studyTimerRunning: studyTimerRunning, calendar: calendar, nextCalendar: nextCalendar,
                                  planningAhead: planningAhead, makeID: makeID)
        return (made.draft, planningAhead ? made.aheadQuestion : made.question, false)
    }
}
