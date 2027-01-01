import SharedKernel






public struct StudyFinishEstimate: Equatable, Sendable {
    public let pageCount: Int
    public let pagesRead: Int

    public let pagesPerDay: Double?

    public let finishDay: LocalDay?
    public var pagesLeft: Int { max(0, pageCount - pagesRead) }
    public var isDone: Bool { pagesLeft == 0 }


    public var percent: Int {
        guard pageCount > 0, pagesRead > 0 else { return 0 }
        if pagesRead >= pageCount { return 100 }


        let product = pagesRead.multipliedFullWidth(by: 100)
        let quotient = pageCount.dividingFullWidth(product).quotient
        return min(99, max(0, quotient))
    }

    public static func make(records: [StudyWorkRecord], source: RecordID, pageCount: Int,
                            today: LocalDay, window: Int = 14) -> StudyFinishEstimate? {
        guard pageCount > 0, window > 0 else { return nil }
        let mine = records.filter { $0.sourceID == source && $0.day <= today }
        let read = covered(mine.compactMap(\.pages), within: pageCount)

        let start = (try? today.adding(days: -(window - 1))) ?? today
        let before = covered(mine.filter { $0.day < start }.compactMap(\.pages), within: pageCount)
        let newPages = read - before
        let pace: Double? = newPages > 0 ? Double(newPages) / Double(window) : nil
        var finish: LocalDay?
        let left = max(0, pageCount - read)
        if left > 0, let pace {
            let days = (Double(left) / pace).rounded(.up)
            if days.isFinite, days < 36_500 { finish = try? today.adding(days: Int(days)) }
        }
        return StudyFinishEstimate(pageCount: pageCount, pagesRead: read, pagesPerDay: pace, finishDay: finish)
    }



    public static func paceDays(records: [StudyWorkRecord], source: RecordID, today: LocalDay, window: Int = 14) -> Int {
        guard window > 0 else { return 0 }
        let start = (try? today.adding(days: -(window - 1))) ?? today
        return Set(records.filter { $0.sourceID == source && $0.day <= today && $0.day >= start && $0.pages != nil }.map(\.day)).count
    }


    static func covered(_ spans: [PageSpan], within limit: Int) -> Int {
        var total = 0
        var cursor = 1
        for span in spans.sorted(by: { ($0.first, $0.last) < ($1.first, $1.last) }) {
            let first = max(span.first, cursor)
            let last = min(span.last, limit)
            guard first <= last else { continue }
            total += last - first + 1
            guard last < Int.max else { break }
            cursor = last + 1
        }
        return total
    }
}
