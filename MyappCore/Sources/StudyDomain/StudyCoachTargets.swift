import Foundation
import SharedKernel







extension PilotStudyWorkspace {

    public func coachTimerStamp() -> String? {
        guard let projection = try? journal.projection() else { return nil }
        guard let open = StudyCoachEdit.openSession(projection) else { return "none" }
        return "timer|\(open.sessionID.rawValue.uuidString)|\(open.status)"
    }




    public func coachRecordStamp(book: String, day: LocalDay, chatOnly: Bool = false) -> String? {
        guard let projection = try? journal.projection(),
              let b = try? StudyCoachEdit.book(book, in: journal.catalog) else { return nil }
        let found = projection.records.filter {
            $0.sourceID.rawValue == b.id && $0.day == day && (!chatOnly || ChatStudyTime.isSaid($0, in: projection))
        }
        guard found.count == 1, let record = found.first else { return found.isEmpty ? "none" : "many" }
        return Self.coachFingerprint(PilotStudyRecord(record)).map { "record|" + $0 }
    }


    public func coachReviewStamp(book: String, target: StudyCoachEdit.ReviewTarget) -> String? {
        guard let b = try? StudyCoachEdit.book(book, in: journal.catalog), let subject = try? reviewSubject(b, target),
              let notebook = try? notebook() else { return nil }
        guard let open = notebook.scheduled.first(where: { $0.subject == subject }) else { return "none" }
        return Self.coachFingerprint(open).map { "review|" + $0 }
    }






    public func coachFillStamp(book: String, chapter: String?) -> String? {
        let catalog = journal.catalog
        guard let b = try? StudyCoachEdit.book(book, in: catalog) else { return "none" }
        var topic: StudyTopicDraft?
        if let chapter {
            guard let c = try? StudyCoachEdit.topic(chapter, book: b, in: catalog, mainOnly: true) else { return "none" }
            topic = c
        }
        let stage = fillStage
        let parts: [StudyTopicDraft] = topic.map { catalog.children(sourceID: b.id, parentID: $0.id) } ?? []
        let state = CoachFillTarget(book: b, chapter: topic, bookFill: stage?.book(b.id),
                                    chapterFill: topic.flatMap { stage?.topic($0.id) }, parts: parts,
                                    partFills: parts.map { stage?.topic($0.id) })
        return Self.coachFingerprint(state).map { "fill|\(b.id.uuidString)|\(topic?.id.uuidString ?? "-")|" + $0 }
    }



    static func coachFingerprint<T: Encodable>(_ value: T) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value) else { return nil }
        var h: UInt64 = 0xcbf29ce484222325
        for byte in data { h ^= UInt64(byte); h = h &* 0x100000001b3 }
        return String(h, radix: 16) + "-" + String(data.count)
    }
}


private struct CoachFillTarget: Encodable {
    let book: StudySourceDraft
    let chapter: StudyTopicDraft?
    let bookFill: PilotFillStage.Book?
    let chapterFill: PilotFillStage.Topic?
    let parts: [StudyTopicDraft]
    let partFills: [PilotFillStage.Topic?]
}
