import Foundation
import SharedKernel




public enum ClaudeBridge {



    public struct Pairing: Equatable, Sendable {
        public let server: URL
        public let key: String
    }

    public static func pairing(_ text: String?) -> Pairing? {
        let parts = (text ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count == 3, parts[0] == "myapp1", let url = URL(string: parts[1]), url.scheme == "https",
              let host = url.host, !host.isEmpty, url.path.isEmpty || url.path == "/", url.query == nil,
              parts[2].hasPrefix("mya_"), (24...200).contains(parts[2].count),
              parts[2].unicodeScalars.allSatisfy({ $0.isASCII && !CharacterSet.whitespacesAndNewlines.contains($0) }) else {
            return nil
        }
        return Pairing(server: URL(string: "https://" + host)!, key: parts[2])
    }



    public struct Snapshot: Codable, Equatable, Sendable {
        public let device: String
        public let planningDay: String
        public let timeZone: String
        public let generatedAt: String
        public let text: String
        public let openTasks: [String]

        public let shared: HelperShare.Shared?


        public let sharedRev: Int?



        public let seq: Int?




        public let basis: [String: String]?




        public let seesPlan: Bool?

        public init(device: String, planningDay: LocalDay, timeZone: TimeZone, generatedAt: Date, text: String, openTasks: [String],
                    shared: HelperShare.Shared? = nil, sharedRev: Int? = nil, seq: Int? = nil, basis: [String: String]? = nil,
                    seesPlan: Bool = false) {
            self.seesPlan = seesPlan ? true : nil
            self.seq = seq.flatMap { $0 >= 0 ? $0 : nil }
            self.basis = Self.checked(basis)
            self.shared = shared
            self.sharedRev = shared == nil ? nil : sharedRev
            self.device = device
            self.planningDay = planningDay.description
            self.timeZone = timeZone.identifier
            self.generatedAt = ISO8601DateFormatter().string(from: generatedAt)
            self.text = text.utf8.count <= Self.textLimit ? text : Self.cut(text, bytes: Self.textLimit)

            var seen = Set<String>()
            self.openTasks = openTasks.filter { $0.count <= 60 && seen.insert($0).inserted }.prefix(300).map { $0 }
        }













        public static func atOnce(device: String, now: Date, timeZone: TimeZone,
                                  screenDay: (() -> LocalDay?)? = nil,
                                  summary: (LocalDay, Date) -> (text: String, openTasks: [String])?,
                                  basis: () -> [String: String]?, seq: () -> Int,
                                  shared: HelperShare.Shared? = nil, sharedRev: Int? = nil,
                                  seesPlan: () -> Bool = { false }) -> Snapshot? {
            guard let day = try? LocalDay(planningDayContaining: now, in: timeZone) else { return nil }
            if let screenDay, screenDay() != day { return nil }
            guard let s = summary(day, now) else { return nil }
            let held = basis()
            return Snapshot(device: device, planningDay: day, timeZone: timeZone, generatedAt: now, text: s.text, openTasks: s.openTasks,
                            shared: shared, sharedRev: sharedRev, seq: seq(), basis: held, seesPlan: seesPlan())
        }




        static func checked(_ basis: [String: String]?) -> [String: String]? {
            guard let basis, !basis.isEmpty, basis.count <= 8,
                  basis.allSatisfy({ name, rev in
                      !name.isEmpty && name.count <= 24 && name.allSatisfy { ("a"..."z").contains($0) || $0 == "-" } && UUID(uuidString: rev) != nil
                  }) else { return nil }
            return basis.mapValues { $0.lowercased() }
        }


        public static let textLimit = 60 * 1024

        static func cut(_ text: String, bytes: Int) -> String {
            var out = ""
            var used = 0
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                let n = line.utf8.count + 1
                guard used + n <= bytes - 40 else { return out + "… (özet kısaltıldı)" }
                out += line + "\n"
                used += n
            }
            return out
        }
    }

    public struct Claim: Codable, Equatable, Sendable {
        public let device: String
        public let planningDay: String




        public let ahead: Bool



        public let caps: [String]
        public init(device: String, planningDay: LocalDay) {
            self.device = device; self.planningDay = planningDay.description; self.ahead = true
            self.caps = ClaudeBridge.capabilities
        }
    }














    public static let capabilities = ["duzelt", "taskStart", "aheadTask", "planAhead", "askAgain", "dayFields"]


    public static func returnedReason(_ problems: [String]) -> String {
        let text = problems.isEmpty ? "Plan yazıldığı gibi uygulanamadı." : problems.joined(separator: " ")
        return text.count <= noteLimit ? text : String(text.prefix(noteLimit - 1)) + "…"
    }


    public struct Item: Decodable, Equatable, Sendable {
        public let id: String
        public let planningDay: String
        public let line: String
        public let command: CoachCommand?

        public let source: String?

        static let gptMark = "GPT: "
        var by: String { source == "gpt" ? Self.gptMark : "" }

        private enum Keys: String, CodingKey { case id, planningDay, line, command, source }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            id = try c.decode(String.self, forKey: .id)
            planningDay = try c.decode(String.self, forKey: .planningDay)
            line = (try? c.decode(String.self, forKey: .line)) ?? ""
            command = try? c.decode(CoachCommand.self, forKey: .command)
            source = try? c.decode(String.self, forKey: .source)
        }
        public init(id: String, planningDay: String, line: String, command: CoachCommand?, source: String? = nil) {
            self.source = source; self.id = id; self.planningDay = planningDay; self.line = line; self.command = command
        }
    }

    public struct Claimed: Decodable, Equatable, Sendable {
        public let commands: [Item]
        public init(commands: [Item]) { self.commands = commands }
    }

    public struct Result: Codable, Equatable, Sendable {
        public let id: String
        public let ok: Bool
        public let reason: String?
    }





    public struct Ack: Codable, Equatable, Sendable {
        public let ok: Bool?
        public init(ok: Bool?) { self.ok = ok }
        public var confirmed: Bool { ok == true }
    }
    public static let unconfirmedAnswer = "Sunucu isteği onaylamadı; yapılmış sayılmadı."

    public struct Results: Codable, Equatable, Sendable {
        public let device: String
        public let results: [Result]
        public init(device: String, results: [Result]) { self.device = device; self.results = results }
    }





    public struct Ledger: Codable, Equatable, Sendable {
        public struct Entry: Codable, Equatable, Sendable, Identifiable {
            public let id: String
            public let line: String
            public let planningDay: String

            public let reason: String?
            public let at: Date

            public var reported: Bool


            public var serverUnknown: Bool?


            public var awaiting: CoachCommand?











            public var target: String?



            public var note: String?


            public var revision: String?

            public init(id: String, line: String, planningDay: String, reason: String?, at: Date, reported: Bool,
                        serverUnknown: Bool? = nil, awaiting: CoachCommand? = nil, target: String? = nil,
                        note: String? = nil, revision: String? = nil) {
                self.id = id; self.line = line; self.planningDay = planningDay; self.reason = reason
                self.at = at; self.reported = reported; self.serverUnknown = serverUnknown; self.awaiting = awaiting
                self.target = target; self.note = note; self.revision = revision
            }
        }
        public private(set) var entries: [Entry] = []
        public static let limit = 300

        public init() {}

        public func entry(_ id: String) -> Entry? { entries.first { $0.id == id } }

        public mutating func add(_ e: Entry) {
            entries.removeAll { $0.id == e.id }
            entries.append(e)


            if entries.count > Self.limit {
                var excess = entries.count - Self.limit
                entries.removeAll { e in
                    guard excess > 0, e.reported || e.serverUnknown == true else { return false }
                    excess -= 1
                    return true
                }
            }
        }

        public mutating func markReported(_ ids: Set<String>) {
            for i in entries.indices where ids.contains(entries[i].id) { entries[i].reported = true }
        }


        public mutating func markUnknownToServer(_ ids: Set<String>) {
            for i in entries.indices where ids.contains(entries[i].id) && !entries[i].reported { entries[i].serverUnknown = true }
        }

        public var unreported: [Result] {
            entries.filter { !$0.reported && $0.serverUnknown != true && $0.awaiting == nil }.map { Result(id: $0.id, ok: $0.reason == nil, reason: $0.reason ?? $0.note) }
        }


        public func done(on day: LocalDay) -> [Entry] { entries.filter { $0.planningDay == day.description } }


        public var awaitingApproval: [Entry] { entries.filter { $0.awaiting != nil } }




        public func twin(of e: Entry) -> Entry? {
            entries.first { $0.id != e.id && $0.line == e.line && $0.planningDay == e.planningDay
                && ($0.awaiting != nil || $0.reason == nil) }
        }
    }



    public static func requestID(_ id: String) -> UUID {
        UUID(uuidString: id) ?? UUID(uuidString: CoachActionCard.stableID("bridge|" + id)) ?? UUID()
    }

    public static let notFromAfarReason = "Bu işlem uzaktan yapılmaz; uygulamadaki koça söyle."








    public static func remoteRefusal(_ ok: CoachCommand) -> String? {
        guard ok.spec.bridge, ok.manualOnlyReason == nil, ok.tier == .a || ok.tier == .b else { return notFromAfarReason }
        if ok.kind == .editStudyRecord, ok.minutes == nil || !CoachCommand.onlyChatTimeArgs(ok.args) { return chatTimeOnlyReason }



        if ok.kind == .addEvent, CoachCommand.appOnlyEventArgs.contains(where: { ok.args[$0] != nil }) { return appOnlyFieldsReason }
        if ok.kind == .addMeal, ok.date != nil { return appOnlyFieldsReason }
        return nil
    }

    public static let appOnlyFieldsReason = "Yineleme, hatırlatma ve geçmiş güne öğün uzaktan yazılmaz; uygulamadaki Koç'a söyle ya da ekrandan gir."

    public static let chatTimeOnlyReason = "Uzaktan yalnız sohbetten yazılan TUS süresi düzeltilir (yalnız kitap, tarih ve minutes); sayfa, soru ve notu uygulamada düzelt."




    public static func isSmallStudyRecord(_ command: CoachCommand) -> Bool {
        smallStudyRecords.contains(command.kind) && !isDeletion(command)
            && !(command.kind == .logStudy && command.minutes != nil)
    }









    public static let deletionKinds: Set<CoachCommand.Kind> = [.removeTask, .removeMeal, .removeReminder, .removeGoal,
                                                               .removePeriodGoal]



    public static func isDeletion(_ command: CoachCommand) -> Bool {
        switch command.kind {
        case .setWatched, .setBookVideo:
            return command.minutes == 0
        case .setRemaining:
            return command.bool("clear") == true
        case .setFilled, .habitDone:
            return command.bool("done") == false
        case .editStudyRecord:
            return command.minutes == 0
        default:
            return deletionKinds.contains(command.kind)
        }
    }




    public static let smallStudyRecords: Set<CoachCommand.Kind> = [.logStudy, .addWrongQuestion, .askAgain, .completeReview,
                                                                   .setFilled]








    public static let needsApproval: Set<CoachCommand.Kind> = [.sleep, .morningPlan, .closeDay, .doneTask, .addWater, .practice,
                                                               .dayPlan, .addMeal, .logWeight, .addReminder, .addEvent,
                                                               .completeReminder, .editReminder, .addGoal, .addPeriodGoal,
                                                               .habitDone, .addVideo, .setWatched, .setRemaining,
                                                               .setBookVideo, .setQuestionCounts]






    public static let replacesOwnWords: Set<CoachCommand.Kind> = [.sleep, .morningPlan, .closeDay, .dayPlan, .editReminder,
                                                                  .setWatched, .setRemaining, .setBookVideo,
                                                                  .setQuestionCounts]











    public static func waits(_ kind: CoachCommand.Kind, askEach: Bool) -> Bool {
        guard askEach, !smallStudyRecords.contains(kind) else { return false }
        return needsApproval.contains(kind) || deletionKinds.contains(kind) || CoachCommand.spec(kind).tier == .b
    }




    public static func waits(_ command: CoachCommand, askEach: Bool) -> Bool {
        if askEach, isDeletion(command) || command.tier == .b { return true }
        if askEach, command.kind == .logStudy, command.minutes != nil { return true }
        return waits(command.kind, askEach: askEach)
    }



    public struct DayPlanOutcome: Equatable, Sendable {

        public var failure: String?

        public var note: String?

        public var revision: String?


        public var waits = true
        public init(failure: String? = nil, note: String? = nil, revision: String? = nil, waits: Bool = true) {
            self.waits = waits
            self.failure = failure; self.note = note; self.revision = revision
        }
    }

    public static let dayPlanFailedPrefix = "Doğrudan uygulanamadı: "
    public static let dayPlanFailedSuffix = " Plan onayını bekliyor."


    public static let dayChangedReason = "Gün değişti; yapılmadı."


    public static let notYetReason = "Yarının işi; yalnız gün planı önceden uygulanır. Yapılmadı."


    public static let maxDaysAhead = 366






    public static func targetDay(_ planningDay: String, kind: CoachCommand.Kind?, today: LocalDay) -> LocalDay? {
        if planningDay == today.description { return today }
        if kind == .askAgain, let day = CoachCommand.day(planningDay), day < today { return today }
        guard kind == .dayPlan, let day = CoachCommand.day(planningDay),
              case let ahead = day.days(since: today), (1...maxDaysAhead).contains(ahead) else { return nil }
        return day
    }





    static func isOver(target: LocalDay, readAt day: LocalDay, after: LocalDay) -> Bool {
        target == day ? after != day : after > target
    }


    public static let noteLimit = 200





    public static func planNote(unplaced: [String], notes: [String], limit: Int = noteLimit) -> String? {
        let tail = notes.joined(separator: " ")
        func joined(_ head: String?) -> String {
            [head, tail.isEmpty ? nil : tail].compactMap { $0 }.joined(separator: " ")
        }
        func names(_ shown: Int) -> String? {
            guard !unplaced.isEmpty else { return nil }
            let rest = unplaced.count - shown
            if shown == 0 { return "Plana sığmadı: \(rest) iş." }
            let list = unplaced.prefix(shown).joined(separator: ", ")
            return rest == 0 ? "Plana sığmadı: \(list)." : "Plana sığmadı: \(list) … ve \(rest) iş daha."
        }
        guard !unplaced.isEmpty || !tail.isEmpty else { return nil }

        for shown in stride(from: unplaced.count, through: 0, by: -1) {
            let text = joined(names(shown))
            if text.count <= limit { return text }
        }


        let text = joined(names(0))
        return text.count <= limit ? text : String(text.prefix(max(0, limit - 1))) + "…"
    }










    public static func isTargetBound(_ command: CoachCommand) -> Bool {
        switch command.kind {
        case .removeTask, .doneTask, .removeEvent, .removeMeal, .editMeal, .completeReminder, .editReminder, .removeReminder,
             .removeGoal, .removePeriodGoal, .habitDone, .addVideo, .setWatched, .setRemaining, .setBookVideo,
             .setFilled, .setQuestionCounts, .completeReview, .editStudyRecord:
            return true
        default:
            return false
        }
    }


    public static let noTarget = "none"
    public static let manyTargets = "many"



    public static let targetMissingReason = "Yapılmadı: hedef kayıt bu cihazda tek olarak bulunamadı ya da okunamadı. Claude'dan güncel listeyle yeniden iste."

    public static let staleTargetReason = "Yapılmadı: hedef kayıt bu istek geldiğinden beri değişti, silindi ya da yerine aynı adla başkası geldi. Claude'dan yeni bir istek iste."



    public static func fingerprint<T: Encodable>(_ value: T) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(value) else { return nil }
        var h: UInt64 = 0xcbf29ce484222325
        for byte in data { h ^= UInt64(byte); h = h &* 0x100000001b3 }
        return String(h, radix: 16) + "-" + String(data.count)
    }



    public static func stampOne<T: Encodable>(_ tag: String, _ found: [T]) -> String? {
        guard found.count == 1, let one = found.first else { return found.isEmpty ? noTarget : manyTargets }
        return fingerprint(one).map { tag + "|" + $0 }
    }



    static func unusableStamp(_ stamp: String?) -> Bool {
        guard let stamp else { return true }
        return stamp.isEmpty || stamp == noTarget || stamp == manyTargets
    }

    public static let awaitingReason = "Onayını bekliyor."
    public static let dismissedReason = "Onaylamadın; yapılmadı."
    public static let expiredReason = "Gün değişti; onaylanmadığı için yapılmadı."




    public static let uncertain = "Sonucu belirsiz: işlem başlamıştı ama bitişi kaydedilmedi. Kontrol et; kendiliğinden tekrarlanmadı."





















    public static func apply(_ items: [Item], today: () -> LocalDay?, ledger: inout Ledger, at now: () -> Date,
                             askEach: Bool = true, stamp: ((CoachCommand) -> String?)? = nil,
                             runDayPlan: ((CoachCommand, LocalDay) -> DayPlanOutcome)? = nil,
                             persist: (Ledger) -> Bool, run: (CoachCommand) -> String?) {

        var first = today()
        if let day = first { expireAwaiting(before: day, ledger: &ledger, at: now(), persist: persist) }
        for item in items where ledger.entry(item.id) == nil {
            let reading = first ?? today()
            first = nil
            guard let day = reading else { return }
            let line = item.by + (item.command?.checked(today: day)?.line() ?? (item.line.isEmpty ? "Bilinmeyen işlem" : item.line))

            if item.source == "gpt", let kind = item.command?.kind, !HelperShare.mayDo.contains(kind) {
                ledger.add(.init(id: item.id, line: line, planningDay: item.planningDay, reason: HelperShare.notAllowed, at: now(), reported: false))
                _ = persist(ledger)
                continue
            }
            func record(_ result: String?, original: String? = nil) {

                let (reason, note) = CoachLineResult.split(result)
                ledger.add(.init(id: item.id, line: line, planningDay: item.planningDay,
                                 reason: reason.map { String($0.prefix(200)) }, at: now(), reported: false,
                                 target: reason == nil ? original : nil, note: note.map { String($0.prefix(200)) }))
            }
            let target = targetDay(item.planningDay, kind: item.command?.kind, today: day)
            if target == nil, let next = try? day.adding(days: 1), item.planningDay == next.description {
                record(notYetReason)
            } else if target == nil {
                record(dayChangedReason)
            } else if let raw = item.command, let target {
                guard let ok = raw.checked(today: target) else { record("Uygulamanın kuralına uymadı; yapılmadı."); _ = persist(ledger); continue }


                if let why = Self.remoteRefusal(ok) { record(why); _ = persist(ledger); continue }
                if Self.waits(ok, askEach: askEach) || (ok.kind == .dayPlan && runDayPlan == nil) {
                    var target: String?
                    if let stamp, isTargetBound(ok) {
                        target = stamp(ok)
                        if unusableStamp(target) { record(targetMissingReason); _ = persist(ledger); continue }
                    }
                    ledger.add(.init(id: item.id, line: line, planningDay: item.planningDay, reason: awaitingReason,
                                     at: now(), reported: false, awaiting: ok, target: target))
                    _ = persist(ledger)
                    continue
                }
                record(uncertain)


                guard persist(ledger) else {
                    record("Kayıt defteri yazılamadı; işlem yapılmadı.")
                    return
                }
                if ok.kind == .dayPlan, let runDayPlan {
                    let out = runDayPlan(ok, target)
                    if out.failure != nil, let after = today(), isOver(target: target, readAt: day, after: after) {


                        record(dayChangedReason)
                    } else if let failure = out.failure, !out.waits {
                        record(failure)
                    } else if let failure = out.failure {

                        let why = String(failure.prefix(150))
                        ledger.add(.init(id: item.id, line: line, planningDay: item.planningDay,
                                         reason: dayPlanFailedPrefix + why + dayPlanFailedSuffix,
                                         at: now(), reported: false, awaiting: ok))
                    } else {
                        ledger.add(.init(id: item.id, line: line, planningDay: item.planningDay, reason: nil, at: now(),
                                         reported: false, note: out.note.map { String($0.prefix(noteLimit)) },
                                         revision: out.revision))
                    }
                } else {
                    record(run(ok.with(requestID: requestID(item.id), onlyNew: item.source == "gpt")), original: aheadOriginal(ok))
                }
            } else {
                record("Bu sürüm bu işlemi tanımıyor; uygulamayı güncelle.")
            }
            _ = persist(ledger)
        }
    }




    public static func expireAwaiting(before day: LocalDay, ledger: inout Ledger, at now: Date, persist: (Ledger) -> Bool) {
        var changed = false
        for e in ledger.awaitingApproval where targetDay(e.planningDay, kind: e.awaiting?.kind, today: day) == nil {
            ledger.add(.init(id: e.id, line: e.line, planningDay: e.planningDay, reason: expiredReason, at: now, reported: false))
            changed = true
        }
        if changed { _ = persist(ledger) }
    }

    public enum Decision: Equatable, Sendable {
        case decided

        case notWaiting


        case notSaved


        case failedStillWaiting(String)


        case approvalOff



        case needsItsOwnTap
    }




    public static func mayApprove(consent: Consent, writesOn: Bool) -> Bool {
        consent.maySend && writesOn
    }







    @discardableResult












    public static func decide(_ id: String, approve: Bool, today: LocalDay?, ledger: inout Ledger, at now: () -> Date,
                              keepWaitingOnFailure: Bool = false, mayApprove: Bool = true, viaDayPlan: Bool = false,
                              planningDayNow: (() -> LocalDay?)? = nil,
                              stamp: ((CoachCommand) -> String?)? = nil,
                              runDayPlan: ((CoachCommand, LocalDay) -> DayPlanOutcome)? = nil,
                              persist: (Ledger) -> Bool, run: (CoachCommand) -> String?) -> Decision {
        if approve, !mayApprove { return .approvalOff }
        if let today { expireAwaiting(before: today, ledger: &ledger, at: now(), persist: persist) }
        guard let e = ledger.entry(id), let command = e.awaiting else { return .notWaiting }
        if approve, viaDayPlan, command.kind != .dayPlan || isDeletion(command) { return .needsItsOwnTap }
        func record(_ result: String?, original: String? = nil) {
            let (reason, note) = CoachLineResult.split(result)
            ledger.add(.init(id: e.id, line: e.line, planningDay: e.planningDay,
                             reason: reason.map { String($0.prefix(200)) }, at: now(), reported: false,
                             target: reason == nil ? original : nil, note: note.map { String($0.prefix(200)) }))
        }
        guard approve else {




            let waiting = ledger
            record(dismissedReason)
            guard persist(ledger) else { ledger = waiting; return .notSaved }
            return .decided
        }
        guard let today, let target = targetDay(e.planningDay, kind: command.kind, today: today) else {
            record(expiredReason); _ = persist(ledger); return .decided
        }
        guard let ok = command.checked(today: target) else {
            record("Uygulamanın kuralına uymadı; yapılmadı."); _ = persist(ledger); return .decided
        }


        if let why = remoteRefusal(ok) { record(why); _ = persist(ledger); return .decided }



        if let stamp, isTargetBound(ok) {
            let now = stamp(ok)
            guard let expected = e.target, !unusableStamp(expected), now == expected else {
                record(staleTargetReason); _ = persist(ledger); return .decided
            }
        }
        record(uncertain)
        guard persist(ledger) else {

            ledger.add(e)
            return .notSaved
        }
        var saved: DayPlanOutcome?
        let reason: String?
        if ok.kind == .dayPlan, let runDayPlan {
            let out = runDayPlan(ok, target)
            reason = out.failure
            if out.failure == nil { saved = out }
        } else {
            reason = run(ok.with(requestID: requestID(e.id), onlyNew: e.line.hasPrefix(Item.gptMark)))
        }


        let failed = reason.map { !CoachLineResult.isDone($0) } ?? false
        if failed, let after = planningDayNow?(), isOver(target: target, readAt: today, after: after) {


            record(dayChangedReason)
        } else if keepWaitingOnFailure, let reason, failed {

            ledger.add(e)
            _ = persist(ledger)
            return .failedStillWaiting(reason)
        } else if let saved {
            ledger.add(.init(id: e.id, line: e.line, planningDay: e.planningDay, reason: nil, at: now(), reported: false,
                             note: saved.note.map { String($0.prefix(noteLimit)) }, revision: saved.revision))
        } else {
            record(reason, original: aheadOriginal(ok))
        }
        _ = persist(ledger)
        return .decided
    }



    static let aheadOriginalPrefix = "aheadTask:"




    public static func aheadOriginal(_ ok: CoachCommand) -> String? {
        guard ok.kind == .aheadTask else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(ok), let text = String(data: data, encoding: .utf8) else { return nil }
        return aheadOriginalPrefix + text
    }



    public static func aheadOriginal(of e: Ledger.Entry) -> CoachCommand? {
        guard e.reason == nil, let t = e.target, t.hasPrefix(aheadOriginalPrefix),
              let c = try? JSONDecoder().decode(CoachCommand.self, from: Data(t.dropFirst(aheadOriginalPrefix.count).utf8)),
              c.kind == .aheadTask else { return nil }
        return c
    }


    public static func apply(_ items: [Item], today: LocalDay, ledger: inout Ledger, at now: Date,
                             askEach: Bool = true, stamp: ((CoachCommand) -> String?)? = nil,
                             runDayPlan: ((CoachCommand, LocalDay) -> DayPlanOutcome)? = nil, run: (CoachCommand) -> String?) {
        apply(items, today: { today }, ledger: &ledger, at: { now }, askEach: askEach, stamp: stamp, runDayPlan: runDayPlan,
              persist: { _ in true }, run: run)
    }







    public static func summaryText(context: CoachContext, plan: Bool = true, study: [String]?, notes: [String]?,
                                   calendar: [String]? = [], version: String? = nil) -> String {
        func block(_ title: String, _ lines: [String]?) -> String {
            guard let lines else { return title + ": paylaşılmıyor" }
            return title + ":\n" + (lines.isEmpty ? "- (yok)" : lines.map { "- " + $0.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n"))
        }

        let parts = ["Tarih: " + context.dateLine,
                block("Bugünün planı ve listesi", plan ? context.planLines : nil),
                block("Özet", plan ? context.highlightLines : nil),
                block("Bu hafta / geçen hafta", plan ? context.weekLines : nil),
                block("TUS çalışmaları (son 7 gün)", study),
                block("Takvim (yaklaşan)", calendar),
                block("Sahibinin notları", notes)]
        return ((version.map { ["Uygulama sürümü: " + $0] } ?? []) + parts).joined(separator: "\n\n")
    }
}



extension ClaudeBridge {







    public struct Consent: Equatable, Sendable {

        public var realData: Bool

        public init(realData: Bool) {
            self.realData = realData
        }

        public var maySend: Bool { realData }


        public var stopReason: String? {
            maySend ? nil : "Claude'a hiçbir şey gitmiyor. Göndermek istersen \"Gerçek verilerim Claude'a gitsin\"i aç."
        }


        public static let realDataKey = "bridge.realDataConsent"



        public static let realStartedKey = "bridge.realDataStarted"

        public static let retiredTrialKey = "bridge.trialSpaceConfirmed"




        public static func retireTrialAnswer(_ defaults: UserDefaults) {
            defaults.removeObject(forKey: retiredTrialKey)
            if !defaults.bool(forKey: realStartedKey) { defaults.set(true, forKey: realStartedKey) }
        }



        public static func load(_ defaults: UserDefaults) -> Consent {
            retireTrialAnswer(defaults)
            return Consent(realData: defaults.bool(forKey: realDataKey))
        }
    }
}



extension ClaudeBridge {

    public static let routes: Set<String> = [
        "GET /app/epoch", "PUT /app/snapshot", "POST /app/claim", "POST /app/results",
        "GET /app/deliveries", "POST /app/deliveries/ack",
        "DELETE /app/snapshot", "DELETE /app/data",
        "GET /app/gpt", "PUT /app/gpt", "DELETE /app/gpt",
    ]






    public static let consentExempt: Set<String> = ["DELETE /app/data", "DELETE /app/snapshot", "DELETE /app/gpt"]





    public static func mayRequest(path: String, method: String, pinned: Bool, hasBody: Bool, consent: Consent) -> Bool {
        let route = method.uppercased() + " " + path
        guard routes.contains(route) else { return false }
        if consentExempt.contains(route) { return pinned && !hasBody }
        return consent.maySend
    }



    public static let consentOffReason = "Yapılmadı — Claude bağlantısı kapatıldı."











    @discardableResult
    public static func decline(_ items: [Item], ledger: inout Ledger, at now: Date, reason: String = consentOffReason) -> Bool {
        var changed = false
        for item in items where ledger.entry(item.id) == nil {
            let line = item.by + (item.line.isEmpty ? (item.command?.line() ?? "Bilinmeyen işlem") : item.line)
            ledger.add(.init(id: item.id, line: line, planningDay: item.planningDay, reason: reason,
                             at: now, reported: false))
            changed = true
        }
        return changed
    }

    public enum DeclineOutcome: Equatable, Sendable {

        case nothingNew
        case saved





        case notSaved
    }


    public static func decline(_ items: [Item], ledger: inout Ledger, at now: Date, reason: String = consentOffReason,
                               persist: (Ledger) -> Bool) -> DeclineOutcome {
        guard decline(items, ledger: &ledger, at: now, reason: reason) else { return .nothingNew }
        return persist(ledger) ? .saved : .notSaved
    }



    public static let writesOffReason = "Yapılmadı — \"Claude iş bırakabilsin\" kapatıldı."






    public struct RoundGate: Equatable, Sendable {
        public var maySend: Bool
        public var writes: Bool
        public var askEach: Bool
        public var consentRevoked: Int
        public var writesRevoked: Int
        public var askTightened: Int

        public init(maySend: Bool, writes: Bool, askEach: Bool, consentRevoked: Int = 0, writesRevoked: Int = 0, askTightened: Int = 0) {
            self.maySend = maySend; self.writes = writes; self.askEach = askEach
            self.consentRevoked = consentRevoked; self.writesRevoked = writesRevoked; self.askTightened = askTightened
        }
    }

    public enum ClaimVerdict: Equatable, Sendable {

        case run(askEach: Bool)


        case decline(String)
    }



    public static func afterClaim(before: RoundGate, now: RoundGate) -> ClaimVerdict {
        if !before.maySend || !now.maySend || now.consentRevoked != before.consentRevoked { return .decline(consentOffReason) }
        if !before.writes || !now.writes || now.writesRevoked != before.writesRevoked { return .decline(writesOffReason) }
        return .run(askEach: before.askEach || now.askEach || now.askTightened != before.askTightened)
    }
    public static let ledgerUnsavedProblem = "Claude işlerinin kayıt defteri yazılamadı; yer açılana kadar Claude'dan iş alınmıyor."




    public static func uploadMayHaveLanded(status: Int?) -> Bool {
        guard let status else { return true }
        return status >= 500 || (200..<300).contains(status)
    }




    public static func needsSummaryDelete(afterUploadStatus status: Int?, consentNow: Consent) -> Bool {
        !consentNow.maySend && uploadMayHaveLanded(status: status)
    }




    public static func sameServer(_ a: URL?, _ b: URL?) -> Bool {
        guard let a, let b, let ha = a.host?.lowercased(), let hb = b.host?.lowercased() else { return false }
        return a.scheme?.lowercased() == b.scheme?.lowercased() && ha == hb && a.port == b.port
    }






    public static func keepsSummaryDelete(pending: Bool, from old: URL?, to new: URL) -> Bool {
        pending && sameServer(old, new)
    }

    public enum UnpairDelete: Equatable, Sendable {
        case nothingPending


        case sendOnce(server: URL, key: String)

        case cannotSend
    }

    public static func summaryDeleteOnUnpair(pending: Bool, server: URL?, key: String?) -> UnpairDelete {
        guard pending else { return .nothingPending }
        guard let server, let key, !key.isEmpty else { return .cannotSend }
        return .sendOnce(server: server, key: key)
    }

    public static func newerEpoch(_ a: Int?, _ b: Int?) -> Int? {
        switch (a, b) {
        case let (x?, y?): return max(x, y)
        default: return a ?? b
        }
    }






    public struct LeftSummaryDelete: Codable, Equatable, Sendable {
        public let server: URL?


        public let epoch: Int?
        public init(server: URL?, epoch: Int?) { self.server = server; self.epoch = epoch }
    }



    public static func leftAfterUnpair(_ d: UnpairDelete, server: URL?, epoch: Int?) -> LeftSummaryDelete? {
        d == .nothingPending ? nil : LeftSummaryDelete(server: server, epoch: epoch)
    }

    public struct OwedOnPair: Equatable, Sendable {

        public let pending: Bool

        public let epoch: Int?

        public let left: LeftSummaryDelete?
    }




    public static func summaryDeleteOnPair(pending: Bool, pendingEpoch: Int?, from old: URL?,
                                           left: LeftSummaryDelete?, to new: URL) -> OwedOnPair {
        let keep = keepsSummaryDelete(pending: pending, from: old, to: new)
        let leftHere = left.map { sameServer($0.server, new) } ?? false
        if keep || leftHere {
            let epoch = newerEpoch(keep ? pendingEpoch : nil, leftHere ? left?.epoch : nil)
            return OwedOnPair(pending: true, epoch: epoch, left: leftHere ? nil : left)
        }

        if pending, let old { return OwedOnPair(pending: false, epoch: nil, left: LeftSummaryDelete(server: old, epoch: pendingEpoch)) }
        return OwedOnPair(pending: false, epoch: nil, left: left)
    }


    public static let summaryDeleteUnverified = "Sunucudaki özetin silindiği doğrulanamadı."
    public static let unpairDeleteSending = "Bağlantı kaldırıldı; sunucudaki son özet siliniyor, silindiği henüz doğrulanmadı."

    public static let unpairDeleteSent = "Bağlantı kaldırıldı; sunucudaki son özet silindi. İşler ve gönderiler sunucuda duruyor; onları silmek için yeniden bağlanıp \"Sunucudaki verileri sil\"i kullan."
    public static let unpairDeleteFailed = "Bağlantı kaldırıldı, ama sunucudaki özetin silindiği doğrulanamadı; Claude onu hâlâ okuyabilir. Aynı sunucuya yeniden bağlanırsan silme yeniden denenir; ya da \"Sunucudaki verileri sil\"i kullan."
}
