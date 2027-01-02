import Foundation
import SharedKernel










public enum StudyDayKind: String, CaseIterable, Hashable, Sendable {
    case classDay = "class"
    case freeDay = "free"


    public var referenceMinutes: Int {
        switch self {
        case .classDay: return 240
        case .freeDay: return 420
        }
    }

    public var title: String {
        switch self {
        case .classDay: return "Staj/ders günü"
        case .freeDay: return "Boş gün"
        }
    }



    public var referenceText: String {
        "Referans: " + title.lowercased(with: Locale(identifier: "tr_TR")) + " genelde "
            + TodayText.duration(referenceMinutes)
    }
}

extension CoachPilotState {

    public func studyDayKind(on day: LocalDay) -> StudyDayKind? {
        record(for: day).studyDay.flatMap(StudyDayKind.init(rawValue:))
    }



    public mutating func setStudyDay(_ kind: StudyDayKind?, on day: LocalDay, operationID: OperationID) -> Bool {
        guard record(for: day).studyDay != kind?.rawValue else { return false }
        return change(day, operationID) { $0.studyDay = kind?.rawValue }
    }
}



extension CoachPilotState {

    static let drumsDefault = "drums45"
    static let timeRulesDefault = "timeRules"



    static let wednesdayDrumsDefault = "wednesdayDrums"
    public static let wednesdayDrumsBlocks: [BlockRecord] = [
        BlockRecord(id: UUID(uuidString: "B47E2100-0003-4D00-8000-000000001515")!, title: "Evde bateri",
                    kind: .fixedObligation, start: 15 * 60 + 15, end: 16 * 60 + 15, weekdays: [3]),
        BlockRecord(id: UUID(uuidString: "B47E2100-0003-4D00-8000-000000001615")!, title: "Bateri dersi",
                    kind: .fixedObligation, start: 16 * 60 + 15, end: 19 * 60, weekdays: [3]),
    ]







    public static func isDrumsPractice(_ title: String) -> Bool {
        let words = TaskShaping.matchKey(title)
            .split(whereSeparator: { !$0.isLetter })
            .map(String.init)
        guard words.contains(where: drumsWords.contains) else { return false }
        return words.allSatisfy { drumsWords.contains($0) || practiceWords.contains($0) }
    }


    static let drumsWords: Set<String> = ["bateri", "baterisi", "bateride", "davul"]
    static let practiceWords: Set<String> = [
        "ev", "evde", "pratik", "pratigi", "pratigim", "calisma", "calismasi", "calis", "cal", "calma",
        "gunluk", "gunun", "serbest", "tekrar", "egzersiz", "egzersizi", "metronom", "metronomla",
    ]


    public static let drumsTitle = "Bateri"
    public static let drumsMinutes = 45



    public static let drumsItemID = UUID(uuidString: "B47E2100-0045-4D00-8000-000000000045")!



    public var ownerDefaultsPending: Bool {
        routine != nil && (!(ownerDefaults ?? []).contains(Self.timeRulesDefault) || appDrumsItemStands || appWednesdayDrumsStand
                           || markedDefaultTimesAreMissing)
    }


    static let wednesdayDrumsRemovedDefault = "wednesdayDrumsRemoved"





    var appWednesdayDrumsStand: Bool {
        let marks = ownerDefaults ?? []
        return marks.contains(Self.wednesdayDrumsDefault) && !marks.contains(Self.wednesdayDrumsRemovedDefault)
            && Self.wednesdayDrumsBlocks.allSatisfy(settings.everyDay.contains)
    }







    @discardableResult
    public mutating func keepMarkedDefaultTimes() -> Bool {
        var changed = false
        for (key, record) in days {
            let kept = markedDefaultTimesWithoutATime(key, record)
            guard !kept.isEmpty else { continue }
            days[key]?.fixed.append(contentsOf: kept)
            changed = true
        }
        return changed
    }

    private func markedDefaultTimesWithoutATime(_ key: String, _ record: DayRecord) -> [BlockRecord] {
        guard let marks = record.fixedMarks, !marks.isEmpty, let day = try? Self.day(fromKey: key) else { return [] }
        return Self.wednesdayDrumsBlocks.filter { b in
            marks[b.id.uuidString] != nil && b.isOn(day) && !record.fixed.contains { $0.id == b.id }
                && !settings.everyDay.contains { $0.id == b.id }
        }
    }






    @discardableResult
    mutating func dropDayCopiesOfDefaultTimes() -> Bool {
        var changed = false
        for (key, record) in days where defaultTimeIsTwice(key, record) {
            guard let day = try? Self.day(fromKey: key) else { continue }
            let weekly = Set(settings.fixed(on: day).map(\.id))
            days[key]?.fixed.removeAll { b in weekly.contains(b.id) && Self.wednesdayDrumsBlocks.contains { $0.id == b.id } }
            changed = true
        }
        return changed
    }

    private func defaultTimeIsTwice(_ key: String, _ record: DayRecord) -> Bool {
        let own = record.fixed.filter { b in Self.wednesdayDrumsBlocks.contains { $0.id == b.id } }
        guard !own.isEmpty, let day = try? Self.day(fromKey: key) else { return false }
        let weekly = settings.fixed(on: day)
        return own.contains { b in weekly.contains { $0.id == b.id } }
    }



    var markedDefaultTimesAreMissing: Bool {
        days.contains { !markedDefaultTimesWithoutATime($0.key, $0.value).isEmpty || defaultTimeIsTwice($0.key, $0.value) }
    }


    static let drumsRemovedDefault = "drums45Removed"





    var appDrumsItemStands: Bool {
        let marks = ownerDefaults ?? []
        return marks.contains(Self.drumsDefault) && !marks.contains(Self.drumsRemovedDefault)
            && (routine?.items.contains(Self.defaultDrumsItem) ?? false)
    }




















    public mutating func applyOwnerDefaults(today: LocalDay? = nil, operationID: OperationID) -> Bool {
        guard !appliedOperations.contains(operationID.rawValue), let current = routine else { return false }
        var done = ownerDefaults ?? []
        var changed = false, remembered = false
        if let today, appDrumsItemStands {
            var next = current
            next.items.removeAll { $0 == Self.defaultDrumsItem }

            guard (try? setRoutine(next, today: today, operationID: operationID)) != nil else { return false }
            done.append(Self.drumsRemovedDefault)
            changed = true
            remembered = true
        }




        if today != nil, appWednesdayDrumsStand {





            settings.everyDay.removeAll(where: Self.wednesdayDrumsBlocks.contains)
            done.append(Self.wednesdayDrumsRemovedDefault)
            changed = true
        }




        if today != nil, dropDayCopiesOfDefaultTimes() { changed = true }
        if today != nil, keepMarkedDefaultTimes() { changed = true }
        if !done.contains(Self.timeRulesDefault) {
            if settings.timeRules == nil { settings.timeRules = .ownerDefault }
            done.append(Self.timeRulesDefault)
            changed = true
        }
        guard changed else { return false }
        ownerDefaults = done
        if !remembered { remember(operationID) }
        return true
    }
}

extension CoachPilotState {




    public func withoutDrumsCopies(_ due: [TaskRecord], on day: LocalDay) -> [TaskRecord] {
        let rest = withoutAheadDuplicates(due, on: day)
        let locale = Locale(identifier: "tr_TR")
        guard fixedBlocks(on: day).contains(where: { $0.title.lowercased(with: locale).contains("bateri") }) else { return rest }
        return rest.filter { !TaskShaping.isDrums($0.title) }
    }
}




public enum PostponeReason: String, CaseIterable, Hashable, Sendable {
    case tired
    case noTime
    case forgot
    case unwilling
    case other

    public var title: String {
        switch self {
        case .tired: return "Yorgunluk"
        case .noTime: return "Zaman yetmedi"
        case .forgot: return "Unuttum"
        case .unwilling: return "İsteksizlik"
        case .other: return "Diğer"
        }
    }
}

extension CoachPilotState {


    public mutating func notePostponed(_ taskIDs: [UUID], reason: PostponeReason, on day: LocalDay,
                                       operationID: OperationID) -> Bool {
        let listed = Set(record(for: day).tasks.map(\.id))
        let ids = taskIDs.filter(listed.contains)
        guard !ids.isEmpty else { return false }
        return change(day, operationID) { r in
            var map = r.postponeReasons ?? [:]
            for id in ids { map[id.uuidString] = reason.rawValue }
            r.postponeReasons = map
        }
    }


    public func postponeCounts(on days: [LocalDay]) -> [PostponeReason: Int] {
        var counts: [PostponeReason: Int] = [:]
        for day in Set(days) {
            for code in (record(for: day).postponeReasons ?? [:]).values {
                if let reason = PostponeReason(rawValue: code) { counts[reason, default: 0] += 1 }
            }
        }
        return counts
    }



    public func topPostponeReason(on days: [LocalDay]) -> (reason: PostponeReason, count: Int)? {
        let counts = postponeCounts(on: days)
        var best: (reason: PostponeReason, count: Int)?
        for reason in PostponeReason.allCases {
            guard let n = counts[reason], n > 0 else { continue }
            if best.map({ n > $0.count }) ?? true { best = (reason, n) }
        }
        return best
    }
}
