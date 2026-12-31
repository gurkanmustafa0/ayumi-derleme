import Foundation
import SharedKernel






extension CoachPilotSession {
    public func wakeOffer(_ intent: DayIntent, ownerText: String, receivedOn: LocalDay?, currentDay: LocalDay,
                          currentMinute: Int) -> WakeRecordConfirmation? {
        guard receivedOn == currentDay, state.record(for: currentDay).woke == nil,
              let clock = intent.woke, let minute = try? DayIntent.minute(clock) else { return nil }
        do {
            guard try intent.laterDay(saidOn: currentDay, ownerText: ownerText) == nil else { return nil }
        } catch { return nil }
        return prepareWakeConfirmation(day: currentDay, proposedMinute: minute, currentDay: currentDay, currentMinute: currentMinute)
    }
}
