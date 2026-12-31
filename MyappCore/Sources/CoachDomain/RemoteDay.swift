import Foundation
import SharedKernel

extension DayIntent {






    public func remoteDay(on day: LocalDay, in state: CoachPilotState, nowMinute: Int, facts: CoachDayFacts,
                          studyTimerRunning: Bool = false, replacingEarlierPlan: Bool = true,
                          calendar: CalendarBusy = .none, nextCalendar: CalendarBusy = .none,
                          planningAhead: Bool = false, makeID: () -> UUID = { UUID() }) throws
        -> (draft: DayDraft, question: String?, placedByApp: Bool) {
        guard isWhole else {




            if carriesNewFields {
                try validate()
                let made = try refused([Self.newFieldsNeedWholeProblem], nil, on: day, in: state, nowMinute: nowMinute,
                                       studied: facts.studiedMinutes ?? 0, makeID: makeID)
                return (made.draft, made.question, false)
            }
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



    var carriesNewFields: Bool {
        place != nil || leave != nil || returnFrom != nil || returnBy != nil || back != nil || breakFrom != nil
            || breakTo != nil || travel != nil || woke != nil || form != nil || workout != nil || drums != nil
            || transfer != nil || energy == "hasta"
    }

    static let newFieldsNeedWholeProblem = "Yer, dönüş, mola, plan biçimi, spor/bateri ya da hastalık bilgisi taşıyan plan günün tamamı olarak yazılır (whole true, bütün işler saatleriyle). Hiçbir şey kaydedilmedi."
}
