import Foundation
import SharedKernel







extension StudyFillProgress.Book {






























    public var fillPercent: Int? {
        guard kind == .subject else { return nil }
        if isDone { return 100 }
        if let total = videoMinutes, total > 0 {
            if let left, !leftIsApproximate { return Self.percent(total - min(total, max(0, left)), of: total) }
            return Self.percent(covered(within: total), of: total)
        }
        let byCount: Int? = byChapter && !chapters.isEmpty ? Self.percent(filledChapters, of: chapters.count) : nil
        guard let left else {

            if let total = videoCount, let seen = watchedVideoCount { return Self.percent(seen, of: total) }
            return byCount
        }
        let done = covered(within: nil)
        let whole = StudyFillProgress.adding(done, max(0, left))
        let minutes: Int? = whole > 0 ? Self.percent(done, of: whole) : nil
        let unknownFilled = chapters.contains { $0.filled != nil && $0.videoMinutes == nil }
        if unknownFilled { return max(minutes ?? 0, byCount ?? 0) }
        return minutes ?? byCount
    }






    func covered(within total: Int?) -> Int {
        var done = 0
        var knownLength = 0
        var unknown = 0
        var unknownCount = 0, unknownFilled = 0
        var noted = 0
        for c in chapters {
            if let length = c.videoMinutes {

                let cap = max(0, length)
                knownLength = StudyFillProgress.adding(knownLength, cap)




                let chapterLeft = c.filled != nil ? 0 : max(0, c.left ?? cap)
                done = StudyFillProgress.adding(done, cap - (total == nil ? min(cap, chapterLeft) : chapterLeft))
            } else {
                unknownCount += 1
                unknown = StudyFillProgress.adding(unknown, max(0, c.seenToMark))
                if c.filled != nil { unknownFilled += 1 } else if let l = c.left { noted = StudyFillProgress.adding(noted, l) }
            }
        }
        unknown = StudyFillProgress.adding(unknown, StudyFillProgress.adding(max(0, bookWatchedBefore), max(0, unchapteredMinutes)))
        guard let total else { return StudyFillProgress.adding(done, unknown) }
        let rest = max(0, total - knownLength)
        if unknownCount > 0 && unknownFilled == unknownCount { return StudyFillProgress.adding(done, rest) }



        return max(0, StudyFillProgress.adding(done, min(rest - noted, unknown)))
    }



    static func percent(_ part: Int, of whole: Int) -> Int {
        guard whole > 0 else { return 0 }
        let p = min(max(part, 0), whole)
        let q = whole.dividingFullWidth(p.multipliedFullWidth(by: 100)).quotient
        return min(q, 99)
    }
}

extension StudyFillProgress {


    public var fillPercents: [UUID: Int] {
        var map: [UUID: Int] = [:]
        for b in books {
            if let p = b.fillPercent { map[b.id.rawValue] = p }
        }
        return map
    }



    public static func fillPercent(_ facts: StudyBookFacts) -> [UUID: Int] {
        make(facts).fillPercents
    }
}
