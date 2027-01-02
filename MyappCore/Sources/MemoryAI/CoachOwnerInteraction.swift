import Foundation
import SharedKernel





public enum CoachOwnerInteraction {
    public static func isOwner(_ row: CoachChatLog.Message) -> Bool {
        !row.fromCoach && !row.isNote && row.selfStart != true
    }

    private static func valid(_ date: Date, through now: Date) -> Bool {
        date.timeIntervalSinceReferenceDate.isFinite && date <= now
    }

    private static func genuineQueue(_ outbox: CoachOutbox, in chats: CoachChatLog) -> [CoachOutbox.Item] {
        guard outbox.isConsistent else { return [] }
        let deleted = Set(chats.deletedConversations)
        return outbox.items.filter { row in
            row.selfStart != true && !(row.chat.map { deleted.contains($0) } ?? false)
        }
    }





    public static func latest(in chats: CoachChatLog, outbox: CoachOutbox, through now: Date) -> Date? {
        guard now.timeIntervalSinceReferenceDate.isFinite else { return nil }
        var result: Date?
        func consider(_ date: Date) {
            guard valid(date, through: now), result.map({ date > $0 }) ?? true else { return }
            result = date
        }
        for chat in chats.conversations {
            for row in chat.messages where isOwner(row) { consider(row.createdAt) }
        }
        for row in genuineQueue(outbox, in: chats) {
            if let date = row.enqueuedAt { consider(date) }
        }
        return result
    }





    public static func pausesStudy(on day: LocalDay, now: Date, zone: TimeZone,
                                   chats: CoachChatLog, outbox: CoachOutbox) -> Bool {
        guard now.timeIntervalSinceReferenceDate.isFinite,
              (try? LocalDay(planningDayContaining: now, in: zone)) == day else { return false }
        func matches(_ date: Date, _ text: String) -> Bool {
            valid(date, through: now) && (try? LocalDay(planningDayContaining: date, in: zone)) == day
                && OwnerCondition.reportsIllness(text)
        }
        if chats.conversations.contains(where: { chat in
            chat.messages.contains { isOwner($0) && matches($0.createdAt, $0.text) }
        }) { return true }
        return genuineQueue(outbox, in: chats).contains { row in
            row.enqueuedAt.map { matches($0, row.text) } ?? false
        }
    }
}
