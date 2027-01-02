import Foundation
import SharedKernel





public enum MockExams {
    public struct Entry: Equatable, Sendable, Identifiable {
        public var id: RecordID { recordID }
        public let recordID: RecordID
        public let day: LocalDay
        public let title: String
        public let correct: Int
        public let incorrect: Int
        public let blank: Int
        public let net: Double

        public let change: Double?

        public let wrongCount: Int
    }


    public static let noteMark = "Deneme"

    public static func net(correct: Int, incorrect: Int) -> Double {
        Double(correct) - Double(incorrect) / 4
    }

    static func mentionsExam(_ text: String) -> Bool {
        text.lowercased(with: Locale(identifier: "tr_TR")).contains("deneme")
    }






    public static func isBookless(_ r: StudyWorkRecord) -> Bool {
        UnassignedStudy.isUnassigned(r.sourceID.rawValue)
            && (isMarked(r.note) || (r.questions != nil && mentionsExam(r.note)))
    }



    static func isMarked(_ note: String) -> Bool {
        let chat = ChatStudyTime.noteMark + " · "
        let t = note.hasPrefix(chat) ? String(note.dropFirst(chat.count)) : note
        return t == noteMark || t.hasPrefix(noteMark + " · ")
    }



    public static func markedNote(_ note: String) -> String {
        let t = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if isMarked(t) { return t }
        return t.isEmpty ? noteMark : noteMark + " · " + t
    }


    public static func list(records: [StudyWorkRecord], catalog: StudyCatalog,
                            wrongNotes: [PilotWrongNote]) -> [Entry] {
        let sources = Dictionary(catalog.sources.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var wrongsByDay: [LocalDay: Int] = [:]
        for w in wrongNotes { if let d = try? w.day.value() { wrongsByDay[d, default: 0] += 1 } }
        let exams = records.compactMap { r -> (StudyWorkRecord, QuestionResult, String)? in
            guard let q = r.questions else { return nil }
            let source = sources[r.sourceID.rawValue]
            let title = source.map { $0.title } ?? (isBookless(r) ? noteMark : "(silinmiş kaynak)")
            guard mentionsExam(r.note) || source.map({ mentionsExam($0.title) }) == true else { return nil }
            return (r, q, title)
        }

        let ordered = exams.sorted {
            $0.0.day != $1.0.day ? $0.0.day < $1.0.day : $0.0.id.rawValue.uuidString < $1.0.id.rawValue.uuidString
        }
        var result: [Entry] = []
        var previous: Double?
        for (r, q, title) in ordered {
            let n = net(correct: q.correct, incorrect: q.incorrect)
            result.append(Entry(recordID: r.id, day: r.day, title: title, correct: q.correct, incorrect: q.incorrect,
                                blank: q.blank, net: n, change: previous.map { n - $0 },
                                wrongCount: wrongsByDay[r.day] ?? 0))
            previous = n
        }
        return result.reversed()
    }


    public static func netText(_ value: Double) -> String {
        let hundredths = Int((value * 100).rounded())
        let sign = hundredths < 0 ? "-" : ""
        let whole = abs(hundredths) / 100, part = abs(hundredths) % 100
        if part == 0 { return sign + String(whole) }
        return sign + String(whole) + "," + (part % 10 == 0 ? String(part / 10) : String(format: "%02d", part))
    }
}



public enum StudyPhaseShare {
    public static func minutes(records: [StudyWorkRecord], days: Set<LocalDay>) -> (total: Int, questions: Int) {
        var total = 0.0, questions = 0.0
        for r in records where days.contains(r.day) {
            guard let t = r.totalSeconds, t.isFinite else { continue }
            total += t
            let q = r.secondsByPhase[.questions] ?? 0
            if q.isFinite { questions += q }
        }
        return (Int(total / 60), Int(questions / 60))
    }
}
