import Foundation
import SharedKernel



























public enum ChatStudyTime {
    public static let noteMark = "Elle söylendi"

    public static let minutes = 1...720


    public static func markedNote(_ note: String) -> String {
        let t = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? noteMark : noteMark + " · " + t
    }


    static let chatMark: [UInt8] = [0xC4, 0xA7, 0x57, 0x1E]


    public static func chatStudyID(_ id: UUID) -> UUID {
        var u = id.uuid
        (u.0, u.1, u.2, u.3) = (chatMark[0], chatMark[1], chatMark[2], chatMark[3])
        return UUID(uuid: u)
    }


    public static func isChatStudyID(_ id: UUID) -> Bool {
        let u = id.uuid
        return [u.0, u.1, u.2, u.3] == chatMark
    }



    public static func hasMark(_ record: StudyWorkRecord) -> Bool {
        isChatStudyID(record.id.rawValue)
    }


    public static func isSaid(_ record: StudyWorkRecord, in projection: PilotStudyProjection) -> Bool {
        hasMark(record) && projection.coordinator.sessions[record.id] == nil
    }




    public static func isErased(_ record: StudyWorkRecord) -> Bool {
        hasMark(record) && record.note == noteMark && record.secondsByPhase.isEmpty && record.pages == nil
            && record.questions == nil && record.recall == nil
    }


    public static func minutes(of record: StudyWorkRecord) -> Int {
        Int(((record.totalSeconds ?? 0) / 60).rounded())
    }
}
