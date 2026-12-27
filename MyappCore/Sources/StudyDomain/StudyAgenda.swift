import SharedKernel







public struct StudyAgenda: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case overdue(days: Int)
        case dueToday
        case newBlock(PageSpan)
    }

    public struct Item: Equatable, Sendable {
        public let kind: Kind

        public let entry: StudyReviewEntry?
        public let minutes: Int
    }

    public let fits: [Item]
    public let later: [Item]
    public let capacityMinutes: Int
    public var plannedMinutes: Int { Self.sum(fits.map(\.minutes)) }
    public var neededMinutes: Int { Self.sum((fits + later).map(\.minutes)) }


    private static func sum(_ values: [Int]) -> Int {
        values.reduce(0) { total, v in
            let (r, overflow) = total.addingReportingOverflow(v)
            return overflow ? Int.max : r
        }
    }


    private static func clampMinutes(_ m: Int) -> Int { min(max(1, m), 1440) }




    public static func make(queue: ReviewQueueSnapshot, on day: LocalDay, nextBlock: PageSpan?,
                            capacityMinutes: Int, reviewMinutes: Int, newBlockMinutes: Int) -> StudyAgenda {
        let overdue = queue.overdue.sorted { $0.dueDay < $1.dueDay }.map {
            Item(kind: .overdue(days: max(1, day.days(since: $0.dueDay))), entry: $0, minutes: clampMinutes(reviewMinutes))
        }
        let today = queue.today.map { Item(kind: .dueToday, entry: $0, minutes: clampMinutes(reviewMinutes)) }
        let new = nextBlock.map { [Item(kind: .newBlock($0), entry: nil, minutes: clampMinutes(newBlockMinutes))] } ?? []
        let all = overdue + today + new
        let capacity = max(0, capacityMinutes)
        var used = 0
        var cut = all.count
        for (index, item) in all.enumerated() {
            let (next, overflow) = used.addingReportingOverflow(item.minutes)
            guard !overflow, next <= capacity else { cut = index; break }
            used = next
        }
        return StudyAgenda(fits: Array(all[..<cut]), later: Array(all[cut...]), capacityMinutes: capacity)
    }







    public static func nextBlock(after records: [StudyWorkRecord], source: RecordID,
                                 pageCount: Int?, size: Int) -> PageSpan? {
        nextBlock(spans: records.filter { $0.sourceID == source }.compactMap(\.pages), pageCount: pageCount, size: size)
    }


    static func nextBlock(spans covered: [PageSpan], pageCount: Int?, size: Int) -> PageSpan? {
        guard size > 0 else { return nil }
        let spans = covered.sorted { ($0.first, $0.last) < ($1.first, $1.last) }
        var cursor = 1
        var nextRead: Int?
        for span in spans {
            if span.first > cursor { nextRead = span.first; break }
            guard span.last < Int.max else { return nil }
            cursor = max(cursor, span.last + 1)
        }
        if let pageCount, cursor > pageCount { return nil }
        let (end, overflow) = cursor.addingReportingOverflow(size - 1)
        var last = overflow ? Int.max : end
        if let nextRead { last = min(last, nextRead - 1) }
        if let pageCount { last = min(last, pageCount) }
        return try? PageSpan(first: cursor, last: last)
    }

    public enum BookChoice: Equatable, Sendable {
        case book(RecordID)

        case ambiguous
        case none
    }




    public static func book(records: [StudyWorkRecord], on day: LocalDay,
                            selected: RecordID?, known: Set<RecordID>) -> BookChoice {
        if let selected, known.contains(selected) { return .book(selected) }
        let paged = records.filter { $0.pages != nil && $0.day <= day && known.contains($0.sourceID) }
        guard let latest = paged.map(\.day).max() else { return .none }
        let ids = Set(paged.filter { $0.day == latest }.map(\.sourceID))
        guard ids.count == 1, let only = ids.first else { return .ambiguous }
        return .book(only)
    }
}
