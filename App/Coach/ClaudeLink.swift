import Foundation
import Observation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(UIKit)
import UIKit
#endif
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif
#if canImport(SyncContracts)
import SyncContracts
#endif






@MainActor
@Observable
final class ClaudeLink {
    static let serverKey = "bridge.server"
    static let deviceKey = "bridge.device"
    static let shareKey = "bridge.share"
    static let writesKey = "bridge.writes"
    static let askEachKey = "bridge.askEach"





    static let writesBuildEnabled = true




    static let deliveriesEnabled = true

    static let summaryEvery: TimeInterval = 15 * 60


    struct Share: OptionSet {
        let rawValue: Int
        static let plan = Share(rawValue: 1)
        static let study = Share(rawValue: 2)
        static let calendar = Share(rawValue: 4)
        static let notes = Share(rawValue: 8)
        static let standard: Share = [.plan]
    }

    private(set) var server: URL?
    private(set) var hasKey: Bool
    private(set) var ledger: ClaudeBridge.Ledger {

        didSet { if awaitingApproval.isEmpty { decisionNote = nil } }
    }

    private(set) var inbox = ClaudeDeliveries.Inbox()
    private(set) var lastSync: Date?
    private(set) var problem: String?
    private(set) var isSyncing = false
    var message: String?



    private(set) var decisionNote: String?

    var writesAllowed: Bool {
        didSet {
            UserDefaults.standard.set(writesAllowed, forKey: Self.writesKey)
            decisionNote = nil
            if oldValue && !writesAllowed { writesRevoked &+= 1 }
        }
    }





    var realDataToClaude: Bool {
        didSet {
            UserDefaults.standard.set(realDataToClaude, forKey: Self.realConsentKey)
            lastSummary = nil
            if oldValue && !realDataToClaude { consentRevoked &+= 1 }
            if realDataToClaude {
                problem = nil

                summaryDeletePending = false
                summaryDeleteEpoch = nil
                summaryDeleteProblem = nil
            } else if oldValue, isPaired {
                oweSummaryDelete()
                Task { [weak self] in await self?.deleteSummaryAfterRound() }
            }
        }
    }
    static let realConsentKey = ClaudeBridge.Consent.realDataKey




    private(set) var summaryDeletePending: Bool {
        get { UserDefaults.standard.bool(forKey: Self.summaryDeleteKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.summaryDeleteKey) }
    }
    static let summaryDeleteKey = "bridge.summaryDeletePending"




    private var summaryDeleteEpoch: Int? {
        get { UserDefaults.standard.object(forKey: Self.summaryDeleteEpochKey) as? Int }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: Self.summaryDeleteEpochKey) }
            else { UserDefaults.standard.removeObject(forKey: Self.summaryDeleteEpochKey) }
        }
    }
    static let summaryDeleteEpochKey = "bridge.summaryDeleteEpoch"


    private func oweSummaryDelete() {
        summaryDeleteEpoch = ClaudeBridge.newerEpoch(summaryDeletePending ? summaryDeleteEpoch : nil, dataEpoch)
        summaryDeletePending = true
    }




    private(set) var leftSummaryDelete: ClaudeBridge.LeftSummaryDelete? {
        didSet {
            if let leftSummaryDelete, let data = try? JSONEncoder().encode(leftSummaryDelete) {
                UserDefaults.standard.set(data, forKey: Self.leftDeleteKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.leftDeleteKey)
            }
        }
    }
    static let leftDeleteKey = "bridge.leftSummaryDelete"


    func dismissLeftSummaryDelete() { leftSummaryDelete = nil }

    private(set) var summaryDeleteProblem: String?




    var consent: ClaudeBridge.Consent {
        ClaudeBridge.Consent.retireTrialAnswer(.standard)
        return ClaudeBridge.Consent(realData: realDataToClaude)
    }




    func realDataStarted() {
        ClaudeBridge.Consent.retireTrialAnswer(.standard)
        lastSummary = nil
    }



    var askEach: Bool {
        didSet {
            UserDefaults.standard.set(askEach, forKey: Self.askEachKey)
            if !oldValue && askEach { askTightened &+= 1 }
        }
    }


    var writesOn: Bool { Self.writesBuildEnabled && writesAllowed && share.contains(.plan) }



    var mayApprove: Bool { ClaudeBridge.mayApprove(consent: .init(realData: realDataToClaude), writesOn: writesOn) }

    var approvalOffNote: String? {
        if !realDataToClaude { return Self.approvalConsentOff }
        if !writesOn { return Self.approvalWritesOff }
        return nil
    }
    static let approvalConsentOff = "\"Gerçek verilerim Claude'a gitsin\" kapalıyken onaylanamaz; \"Vazgeç\" çalışır."
    static let approvalWritesOff = "Onay için \"Claude iş bırakabilsin\" ve \"Günün planı\" açık olmalı; \"Vazgeç\" çalışır."

    static let needsItsOwnTap = "Bu iş planla birlikte onaylanmaz; kendi \"Onayla\"sıyla tek başına onayla."

    var share: Share {
        didSet {
            UserDefaults.standard.set(share.rawValue, forKey: Self.shareKey)
            lastSummary = nil
            decisionNote = nil
            if oldValue.contains(.plan) && !share.contains(.plan) { writesRevoked &+= 1 }
        }
    }



    @ObservationIgnored private var consentRevoked = 0
    @ObservationIgnored private var writesRevoked = 0
    @ObservationIgnored private var askTightened = 0
    private var roundGate: ClaudeBridge.RoundGate {
        .init(maySend: consent.maySend, writes: writesOn, askEach: askEach,
              consentRevoked: consentRevoked, writesRevoked: writesRevoked, askTightened: askTightened)
    }





    var summary: (Share, LocalDay, Date) -> (text: String, openTasks: [String])? = { _, _, _ in nil }

    var screenDay: (() -> LocalDay?)?



    func summaryPreview() -> String? {
        let now = Date()
        guard let day = try? LocalDay(planningDayContaining: now, in: .current) else { return nil }
        if let screenDay, screenDay() != day { return nil }
        return summary(share, day, now)?.text
    }

    var summaryBasis: () -> [String: String]? = { nil }


    static let summarySeqKey = "bridge.summarySeq"
    private func nextSummarySeq() -> Int {
        let next = max(0, UserDefaults.standard.integer(forKey: Self.summarySeqKey)) + 1
        UserDefaults.standard.set(next, forKey: Self.summarySeqKey)
        return next
    }
    var run: (CoachCommand) -> String? = { _ in "Uygulama hazır değil." }




    private(set) var isWired = false
    func markWired() { isWired = true }



    var stamp: (CoachCommand) -> String? = { _ in nil }



    var proposeDay: (DayIntent, LocalDay) -> TodayScreenModel.DayProposal? = { _, _ in nil }
    var confirmDay: (TodayScreenModel.DayProposal) -> Bool = { _ in false }
    var dayMessage: () -> String? = { nil }



    var isPlanInForce: (String, LocalDay) -> Bool = { _, _ in false }
    var undoPlan: (String, LocalDay) -> String? = { _, _ in "Uygulama hazır değil." }




    var aheadDay: (UUID) -> LocalDay? = { _ in nil }
    var undoAhead: (UUID, CoachCommand?) -> String? = { _, _ in "Uygulama hazır değil." }

    private var lastSummary: String?
    private var lastShared: HelperShare.Shared?




    private(set) var gptOn: Bool?
    private(set) var gptMessage: String?
    private(set) var gptBusy = false



    private(set) var gptShare: HelperShare.Fields = []
    private var gptRev = 0


    private var gptHeld: HelperShare.Fields = HelperShare.Fields(rawValue: UserDefaults.standard.integer(forKey: ClaudeLink.gptHeldKey)) {
        didSet { UserDefaults.standard.set(gptHeld.rawValue, forKey: Self.gptHeldKey) }
    }
    private static let gptHeldKey = "bridge.gptHeld"

    var gptLines: (HelperShare.Fields) -> HelperShare.Shared? = { _ in nil }

    private func take(_ s: HelperShare.State) {
        if gptOn != s.on || gptShare != s.fields { lastSummary = nil }
        gptOn = s.on; gptShare = s.fields; gptRev = s.rev
    }

    func loadGpt() async {
        guard isPaired, consent.maySend else { gptOn = nil; gptShare = []; return }
        let gen = generation
        do {
            let s: HelperShare.State = try await send("GET", "/app/gpt", Optional<Ack>.none)
            if gen == generation { take(s); gptMessage = nil }
        } catch {
            guard gen == generation else { return }
            gptOn = nil; gptShare = []
            gptMessage = (error as? LinkError)?.status == 404 ? "Sunucu güncellenince açılır." : "Durum öğrenilemedi: " + ((error as? LinkError)?.text ?? "bağlantı yok") 
        }
    }




    func setGpt(_ on: Bool) async {
        guard isPaired, !gptBusy else { return }
        gptBusy = true
        defer { gptBusy = false }
        let gen = generation
        do {
            if on {
                let s: HelperShare.State = try await send("PUT", "/app/gpt", HelperShare.Change(on: true, rev: gptRev))
                if gen == generation { take(s); gptHeld = []; gptMessage = nil }
            } else {
                gptShare = []
                gptHeld = [.plan, .study, .daily]
                guard let server, let key = LinkVault.key() else { return }
                try await sendAck("DELETE", "/app/gpt", Optional<Ack>.none, to: (server, key))
                if gen == generation { gptOn = false; gptHeld = []; await loadGpt(); gptMessage = "GPT bağlantısı kesildi." }
            }
            lastSummary = nil
        } catch {
            guard gen == generation else { return }
            if on, (error as? LinkError)?.status == 409 { await loadGpt(); gptMessage = Self.gptMoved; return }
            gptMessage = (on ? "Açılamadı: " : "Kesilemedi; bağlantı hâlâ açık olabilir, tekrar dene. ") + ((error as? LinkError)?.text ?? "")
        }
    }
    static let gptMoved = "Bu ayar başka bir cihazda değişmiş; şimdiki hâli burada. İstersen yeniden aç."



    func setGptField(_ field: HelperShare.Fields, _ on: Bool) async {
        guard isPaired, !gptBusy else { return }
        gptBusy = true
        defer { gptBusy = false }
        let gen = generation, before = gptShare
        if on { gptHeld.remove(field) } else { gptShare.remove(field); gptHeld.insert(field) }
        do {
            let s: HelperShare.State = try await send("PUT", "/app/gpt", HelperShare.Change(field, on, rev: gptRev))
            if gen == generation { take(s); gptHeld.remove(field); gptMessage = nil }
        } catch {
            guard gen == generation else { return }
            if on, (error as? LinkError)?.status == 409 { await loadGpt(); gptMessage = Self.gptMoved; return }

            if !on { gptShare = before }
            gptMessage = (on ? "Açılamadı: " : "Kapatılamadı; ChatGPT bu alanı hâlâ görebilir, tekrar dene. ") + ((error as? LinkError)?.text ?? "")
        }
    }
    private var lastSummaryAt: Date?


    private var generation = 0


    private var ledgerBroken = false



    private var ledgerUnsaved: Bool {
        get { UserDefaults.standard.bool(forKey: Self.ledgerUnsavedKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.ledgerUnsavedKey) }
    }
    static let ledgerUnsavedKey = "bridge.ledgerUnsaved"

    private var isWiping = false

    var isPaired: Bool { server != nil && hasKey }

    init() {
        let d = UserDefaults.standard
        server = d.string(forKey: Self.serverKey).flatMap(URL.init(string:))
        hasKey = LinkVault.key() != nil
        share = Share(rawValue: d.object(forKey: Self.shareKey) as? Int ?? Share.standard.rawValue)
        writesAllowed = d.bool(forKey: Self.writesKey)
        askEach = d.bool(forKey: Self.askEachKey)


        realDataToClaude = ClaudeBridge.Consent.load(d).realData
        leftSummaryDelete = d.data(forKey: Self.leftDeleteKey).flatMap { try? JSONDecoder().decode(ClaudeBridge.LeftSummaryDelete.self, from: $0) }
        ledger = ClaudeBridge.Ledger()
        let inboxURL = Self.inboxURL
        switch ClaudeDeliveries.load(inboxURL.flatMap { try? Data(contentsOf: $0) }, savedBefore: d.bool(forKey: Self.inboxSavedKey),
                                     fileExists: inboxURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false) {
        case .fresh: break
        case .inbox(let i): inbox = i
        case .broken:
            inboxBroken = true
            problem = Self.inboxBrokenProblem
        }


        if server != nil, hasKey {
            if d.bool(forKey: Self.ledgerUnsavedKey) {

                ledgerBroken = true
                problem = Self.ledgerBrokenProblem
            } else if let data = try? Data(contentsOf: Self.ledgerURL), let l = try? JSONDecoder().decode(ClaudeBridge.Ledger.self, from: data) {
                ledger = l
            } else {
                ledgerBroken = true
                problem = Self.ledgerBrokenProblem
            }
        }
    }

    static let inboxBrokenProblem = "Claude'dan gelenlerin dosyası (içindekiler, kart desteleri) okunamadı; yeni gelenler alınmıyor. Ayarlardan gelen kutusunu sıfırla."
    static let ledgerBrokenProblem = "Claude işlerinin kayıt defteri okunamadı; güvenlik için işler durduruldu. Bağlantıyı kaldırıp yeniden bağlan."


    private var standingProblem: String? {
        ledgerBroken ? Self.ledgerBrokenProblem : (inboxBroken ? Self.inboxBrokenProblem : nil)
    }



    static var ledgerURL: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("claude-bridge-ledger.json")
    }



    static var inboxURL: URL? {
        (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))?
            .appendingPathComponent("claude-deliveries.json")
    }
    static let inboxSavedKey = "bridge.inboxSaved"



    private(set) var inboxBroken = false

    private(set) var waitingOnServer = 0


    func resetInbox() {
        let empty = ClaudeDeliveries.Inbox()
        guard saveInbox(empty) else { message = "Gelen kutusu yazılamadı; yer açıp yeniden dene."; return }
        inbox = empty
        inboxBroken = false
        message = "Gelen kutusu sıfırlandı. Kaybolan içindekiler ya da kart desteleri için Claude'dan yeniden göndermesini iste."
    }


    var deliveries: [ClaudeDeliveries.Item] { inbox.items }

    var contentsDeliveries: [ClaudeDeliveries.Item] { inbox.contents }

    var cardDeliveries: [ClaudeDeliveries.Item] { inbox.cardDecks }


    @discardableResult
    func finishDelivery(_ id: String) -> Bool {
        var next = inbox
        next.finish(id)
        guard !inboxBroken, saveInbox(next) else { message = "Gelen kutusu yazılamadı; yer açıp tekrar dene."; return false }
        inbox = next
        return true
    }




    func queueLocalDelivery(book: String, text: String, id: UUID = UUID()) -> String? {
        guard !inboxBroken else { return "Gelen kutusu okunamıyor; Ayarlardan gelen kutusunu sıfırla." }
        var next = inbox
        if let refusal = next.queueLocal(book: book, text: text, at: Date(), id: id) { return refusal }
        guard next != inbox else { return nil }
        guard saveInbox(next) else { return "Gelen kutusu yazılamadı; yer açıp tekrar dene." }
        inbox = next
        return nil
    }


    private func saveInbox(_ i: ClaudeDeliveries.Inbox) -> Bool {
        guard let data = try? JSONEncoder().encode(i), let url = Self.inboxURL else { return false }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            let handle = try FileHandle(forWritingTo: url)
            try handle.synchronize()
            try handle.close()
            guard (try? Data(contentsOf: url)) == data else { return false }
            UserDefaults.standard.set(true, forKey: Self.inboxSavedKey)
            return true
        } catch {
            return false
        }
    }







    private func fetchDeliveries(_ gen: Int) async -> String? {
        for _ in 0..<Self.deliveryParts {
            let part = await fetchDeliveryPart(gen)
            guard part.problem == nil, part.more > 0, gen == generation, consent.maySend else { return part.problem }
        }
        return nil
    }


    static let deliveryParts = 4

    private func fetchDeliveryPart(_ gen: Int) async -> (problem: String?, more: Int) {
        guard Self.deliveriesEnabled else { return (nil, 0) }
        if inboxBroken { return ("Claude'dan gelenlerin dosyası okunamıyor; yeni gelenler alınmıyor. Ayarlardan gelen kutusunu sıfırla.", 0) }
        let listed: ClaudeDeliveries.Listed
        do {
            listed = try await send("GET", "/app/deliveries", Optional<Ack>.none)
        } catch let e as LinkError {

            return (e.status == 404 ? nil : e.text, 0)
        } catch {
            return ("Sunucuya ulaşılamadı; Claude'dan gelenler kontrol edilemedi.", 0)
        }
        guard gen == generation, isPaired, consent.maySend else { return (nil, 0) }
        waitingOnServer = listed.offered + listed.more
        guard listed.offered > 0 else { return (nil, 0) }
        var next = inbox
        let hold = next.take(listed.deliveries, at: Date())
        if next != inbox {

            guard saveInbox(next) else { return ("Claude'dan gelenler cihaza yazılamadı; yer açıp tekrar dene. Sunucuda duruyor, kaybolmadı.", 0) }
            inbox = next
        }
        var acked: [String]?
        if !hold.isEmpty, consent.maySend {
            do {
                let answer: ClaudeDeliveries.Acked = try await send("POST", "/app/deliveries/ack", ClaudeDeliveries.Ack(ids: hold))
                acked = answer.acked
            } catch {
                acked = nil
            }
        }
        let outcome = ClaudeDeliveries.outcome(offered: listed.offered, held: hold, acked: acked, more: listed.more)
        guard gen == generation else { return (nil, 0) }
        waitingOnServer = outcome.waiting
        return (outcome.problem, listed.more)
    }




    var awaitingApproval: [ClaudeBridge.Ledger.Entry] {
        guard let day = try? LocalDay(planningDayContaining: Date(), in: .current) else { return [] }
        return ledger.awaitingApproval.filter { $0.planningDay == day.description || laterDay($0) != nil }
    }


    func twin(of e: ClaudeBridge.Ledger.Entry) -> ClaudeBridge.Ledger.Entry? { ledger.twin(of: e) }









    @discardableResult



    func decide(_ id: String, approve: Bool, using: ((CoachCommand) -> String?)? = nil,
                usingDay: ((CoachCommand, LocalDay) -> ClaudeBridge.DayPlanOutcome)? = nil, retryable: Bool = false,
                viaDayPlan: Bool = false) -> Bool {
        guard !ledgerBroken else { refuse("Kayıt defteri okunamadı; yeniden bağlan."); return false }
        guard isWired else { refuse("Uygulama daha açılıyor; birkaç saniye sonra yeniden dokun."); return false }



        let allowed = ClaudeBridge.mayApprove(consent: consent, writesOn: writesOn)
        if approve, !allowed {
            refuse(approvalOffNote ?? Self.approvalWritesOff)
            return false
        }
        decisionNote = nil
        var working = ledger
        var outcome: String?? = .none
        let today = try? LocalDay(planningDayContaining: Date(), in: .current)

        let decision = ClaudeBridge.decide(id, approve: approve, today: today, ledger: &working, at: { Date() },
                                           keepWaitingOnFailure: retryable, mayApprove: allowed,
                                           viaDayPlan: viaDayPlan,
                                           planningDayNow: { try? LocalDay(planningDayContaining: Date(), in: .current) },
                                           stamp: { [weak self] c in self?.stamp(c) },
                                           runDayPlan: usingDay.map { save in
                                               { (c: CoachCommand, day: LocalDay) -> ClaudeBridge.DayPlanOutcome in
                                                   let out = save(c, day)
                                                   outcome = .some(out.failure)
                                                   return out
                                               }
                                           },
                                           persist: { [weak self] l in self?.persist(l) ?? false },
                                           run: { [weak self] c in
                                               let r = using.map { $0(c) } ?? (self?.run(c) ?? "Uygulama hazır değil.")
                                               outcome = .some(r)
                                               return r
                                           })
        if working != ledger { ledger = working }
        switch decision {
        case .decided: break
        case .notWaiting: return false
        case .notSaved: refuse("Kayıt defteri yazılamadı; işlem yapılmadı, onay bekliyor.")
        case .failedStillWaiting: return false
        case .approvalOff: refuse(approvalOffNote ?? Self.approvalWritesOff); return false
        case .needsItsOwnTap: refuse(Self.needsItsOwnTap); return false
        }


        if approve, outcome == nil, ledger.entry(id)?.reason == ClaudeBridge.staleTargetReason {
            refuse(ClaudeBridge.staleTargetReason)
        }
        Task { await self.sync(force: true) }
        if case .some(let reason) = outcome { return CoachLineResult.isDone(reason) }
        return false
    }



    func dayIntent(of entry: ClaudeBridge.Ledger.Entry) -> DayIntent? {
        guard let c = entry.awaiting, c.kind == .dayPlan, let raw = c.day else { return nil }
        return CoachScreenModel.dayIntent(raw)
    }




    func proposeWaitingDay(_ intent: DayIntent, for entry: ClaudeBridge.Ledger.Entry) -> TodayScreenModel.DayProposal? {
        guard let day = CoachCommand.day(entry.planningDay) else { return nil }
        return proposeDay(intent, day)
    }





    func approveDay(_ id: String, _ p: TodayScreenModel.DayProposal) -> Bool {
        var problem: String?





        let planDay = ledger.entry(id)?.planningDay
        let ok = decide(id, approve: true, usingDay: { [weak self] c, day in
            guard c.kind == .dayPlan else { return .init(failure: "Bu bir gün planı değil.") }
            guard planDay == p.day.description, p.day == day else { return .init(failure: ClaudeBridge.dayChangedReason) }
            if self?.confirmDay(p) == true {
                return .init(note: ClaudeLink.planNote(p), revision: p.revision.rawValue.uuidString)
            }
            let why = self?.dayMessage() ?? "Plan kaydedilemedi."
            problem = why
            return .init(failure: why)
        }, retryable: true, viaDayPlan: true)
        if !ok {
            if let problem, ledger.entry(id)?.awaiting != nil {
                refuse("Plan uygulanamadı: \(problem) Plan onayını bekliyor; tekrar deneyebilirsin.")
            } else if decisionNote == nil {


                refuse("Plan uygulanamadı: " + (ledger.entry(id)?.reason ?? "Bu plan artık beklemiyor."))
            }
        }
        return ok
    }









    private func applyDay(_ c: CoachCommand, _ day: LocalDay) -> ClaudeBridge.DayPlanOutcome {
        guard c.kind == .dayPlan, let raw = c.day, let intent = CoachScreenModel.dayIntent(raw) else {
            return .init(failure: "Plan okunamadı.")
        }
        guard let p = proposeDay(intent, day) else { return .init(failure: dayMessage() ?? "Plan hazırlanamadı.") }
        guard p.day == day else { return .init(failure: ClaudeBridge.dayChangedReason) }


        if p.draft.isReturned {
            return .init(failure: ClaudeBridge.returnedReason(p.draft.problems), waits: false)
        }

        if p.draft.changesNothing, !p.draft.unmet.isEmpty {
            return .init(failure: p.draft.unmet.joined(separator: " "), waits: false)
        }
        guard confirmDay(p) else { return .init(failure: dayMessage() ?? "Plan kaydedilemedi.") }
        return .init(note: Self.planNote(p), revision: p.revision.rawValue.uuidString)
    }





    static func planNote(_ p: TodayScreenModel.DayProposal) -> String? {
        let shortfall = p.shortfallLine.map { [$0] } ?? []
        let rest = ClaudeBridge.planNote(unplaced: p.plan.overflow.map { p.title($0.taskID) },
                                         notes: p.draft.notes.filter { !p.draft.unmet.contains($0) } + shortfall)
        guard !p.draft.unmet.isEmpty else { return rest }

        let text = (["Yapılamayan: " + p.draft.unmet.joined(separator: " ")] + [rest].compactMap { $0 }).joined(separator: " ")
        return text.count <= ClaudeBridge.noteLimit ? text : String(text.prefix(ClaudeBridge.noteLimit - 1)) + "…"
    }



    func canUndo(_ e: ClaudeBridge.Ledger.Entry) -> Bool { undoTarget(e) != nil || aheadUndo(e) != nil }



    private func aheadUndo(_ e: ClaudeBridge.Ledger.Entry) -> UUID? {
        guard e.reason == nil, e.revision == nil else { return nil }
        let request = ClaudeBridge.requestID(e.id)
        return aheadDay(request) == nil ? nil : request
    }




    private func undoTarget(_ e: ClaudeBridge.Ledger.Entry) -> (revision: String, day: LocalDay)? {
        guard e.reason == nil, let rev = e.revision,
              let today = try? LocalDay(planningDayContaining: Date(), in: .current),
              let day = ClaudeBridge.targetDay(e.planningDay, kind: .dayPlan, today: today),
              isPlanInForce(rev, day) else { return nil }
        return (rev, day)
    }

    func undo(_ e: ClaudeBridge.Ledger.Entry) {
        if undoTarget(e) == nil, let request = aheadUndo(e) {
            if let problem = undoAhead(request, ClaudeBridge.aheadOriginal(of: e)) {
                refuse("Plan kaldırılamadı: \(problem)")
            } else {
                message = "Claude'un eklediği ileri gün planı kaldırıldı."
                decisionNote = nil
            }
            return
        }
        guard let target = undoTarget(e) else { return }


        if let problem = undoPlan(target.revision, target.day) {
            refuse("Plan geri alınamadı: \(problem)")
        } else {
            message = "Claude'un planı geri alındı; önceki plan geçerli."
            decisionNote = nil
        }
    }


    private func refuse(_ text: String) {
        message = text
        decisionNote = text
    }


    var doneToday: [ClaudeBridge.Ledger.Entry] {
        guard let day = try? LocalDay(planningDayContaining: Date(), in: .current) else { return [] }
        return ledger.done(on: day)
    }


    func laterDay(_ e: ClaudeBridge.Ledger.Entry) -> LocalDay? {
        guard let today = try? LocalDay(planningDayContaining: Date(), in: .current),
              let day = CoachCommand.day(e.planningDay), day > today else { return nil }
        return day
    }



    var doneAhead: [ClaudeBridge.Ledger.Entry] {
        ledger.entries.filter { laterDay($0) != nil }.sorted { ($0.planningDay, $0.at) < ($1.planningDay, $1.at) }
    }



    private var device: String {
        if let d = UserDefaults.standard.string(forKey: Self.deviceKey) { return d }
        let d = Self.kind + "-" + UUID().uuidString.prefix(8).lowercased()
        UserDefaults.standard.set(d, forKey: Self.deviceKey)
        return d
    }





    var pairingStamp: String { "\(server?.absoluteString ?? "")|\(generation)" }



    var uploadsHeld: Bool {
        get { UserDefaults.standard.bool(forKey: Self.heldKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.heldKey) }
    }
    static let heldKey = "bridge.uploadsHeld"




    static let epochKey = "bridge.dataEpoch"
    private var dataEpoch: Int? {
        get { UserDefaults.standard.object(forKey: Self.epochKey) as? Int }
        set {
            if let newValue { UserDefaults.standard.set(newValue, forKey: Self.epochKey) }
            else { UserDefaults.standard.removeObject(forKey: Self.epochKey) }
        }
    }



    func releaseUploadHold() {
        uploadsHeld = false
        dataEpoch = nil
        UserDefaults.standard.set(true, forKey: Self.mayAdoptKey)
    }

    private struct EpochAnswer: Decodable { let epoch: Int }




    static let mayAdoptKey = "bridge.mayAdoptEpoch"





    private func ensureEpoch() async throws {
        guard dataEpoch == nil else { return }
        let gen = generation
        let adopt = UserDefaults.standard.bool(forKey: Self.mayAdoptKey)
        let found: Int
        do {
            let answer: EpochAnswer = try await send("GET", "/app/epoch", Optional<Ack>.none)
            found = answer.epoch
        } catch let e as LinkError where e.status == 404 {
            found = 1
        }



        guard gen == generation, isPaired else { throw LinkError(text: "Bağlantı değişti; bu cevap kullanılmadı.") }
        if adopt || found == 1 {
            dataEpoch = found
            UserDefaults.standard.removeObject(forKey: Self.mayAdoptKey)
        } else {
            uploadsHeld = true
            throw LinkError(text: "Sunucudaki veriler daha önce silinmiş; bu cihaz kendiliğinden bir şey göndermiyor. Bağlantıyı yeniden kurarsan devam eder.")
        }
    }


    @discardableResult
    func pair(_ text: String?) -> Bool {
        guard let p = ClaudeBridge.pairing(text) else {
            message = "Panoda bağlantı satırı yok. Kurulum sayfasındaki \"Kopyala\"ya bas, sonra tekrar dene."
            return false
        }
        guard !isWiping else { message = "Sunucudaki veriler siliniyor; bitince tekrar dene."; return false }
        let oldServer = server
        guard LinkVault.save(p.key) else { message = "Anahtar bu cihaza kaydedilemedi."; return false }
        generation += 1
        uploadsHeld = false
        realDataToClaude = false




        let owed = ClaudeBridge.summaryDeleteOnPair(pending: summaryDeletePending, pendingEpoch: summaryDeleteEpoch,
                                                    from: oldServer, left: leftSummaryDelete, to: p.server)
        summaryDeletePending = owed.pending
        summaryDeleteEpoch = owed.epoch
        leftSummaryDelete = owed.left
        summaryDeleteProblem = nil
        ledgerUnsaved = false
        dataEpoch = nil
        UserDefaults.standard.set(true, forKey: Self.mayAdoptKey)
        UserDefaults.standard.set(p.server.absoluteString, forKey: Self.serverKey)
        UserDefaults.standard.removeObject(forKey: Self.deviceKey)
        ledger = ClaudeBridge.Ledger()
        ledgerBroken = false


        guard persist(ledger) else {

            unpair()
            message = "Kayıt defteri bu cihaza yazılamadı; bağlanmadı."
            return false
        }
        server = p.server
        hasKey = true
        problem = nil
        lastSummary = nil
        message = "Bağlandı: \(p.server.host ?? ""). Neyin paylaşılacağını aşağıdan seç."
        return true
    }

    func unpair() {


        let wasSending = realDataToClaude

        let epoch = ClaudeBridge.newerEpoch(summaryDeletePending ? summaryDeleteEpoch : nil, wasSending ? dataEpoch : nil)
        let leftServer = server
        generation += 1
        dataEpoch = nil
        realDataToClaude = false
        let lastDelete = ClaudeBridge.summaryDeleteOnUnpair(pending: summaryDeletePending || wasSending,
                                                            server: server, key: LinkVault.key())
        summaryDeletePending = false
        summaryDeleteEpoch = nil
        summaryDeleteProblem = nil


        let left = ClaudeBridge.leftAfterUnpair(lastDelete, server: leftServer, epoch: epoch)
        if let left { leftSummaryDelete = left }
        ledgerUnsaved = false
        writesAllowed = false
        LinkVault.remove()
        UserDefaults.standard.removeObject(forKey: Self.serverKey)
        UserDefaults.standard.removeObject(forKey: Self.deviceKey)
        try? FileManager.default.removeItem(at: Self.ledgerURL)
        ledger = ClaudeBridge.Ledger()
        server = nil
        hasKey = false
        lastSync = nil
        problem = nil
        message = "Bağlantı kaldırıldı. Sunucudaki veriler duruyor; silmek için önce \"Sunucudaki verileri sil\"."
        switch lastDelete {
        case .nothingPending: break
        case .cannotSend: message = ClaudeBridge.unpairDeleteFailed
        case let .sendOnce(target, key):
            message = ClaudeBridge.unpairDeleteSending
            let gen = generation
            Task { [weak self] in
                guard let self else { return }
                let ok: Bool
                do {
                    try await self.sendAck("DELETE", "/app/snapshot", Optional<Ack>.none, to: (target, key),
                                           epoch: .fixed(epoch))
                    ok = true
                } catch {
                    ok = false
                }

                if ok, self.leftSummaryDelete == left { self.leftSummaryDelete = nil }

                if gen == self.generation { self.message = ok ? ClaudeBridge.unpairDeleteSent : ClaudeBridge.unpairDeleteFailed }
            }
        }
    }



    func sync(force: Bool = false) async {
        guard isPaired, !isSyncing, isWired else { return }





        if !consent.maySend {
            await deleteSummaryIfAsked()
            problem = summaryDeleteProblem ?? standingProblem
            return
        }
        guard !ledgerBroken else { return }

        if ledgerUnsaved {
            guard persist(ledger) else { problem = ClaudeBridge.ledgerUnsavedProblem; return }
            ledgerUnsaved = false
        }
        if uploadsHeld {
            problem = "Sunucudaki veriler silinmişti; bu cihaz karar verilene kadar bir şey göndermiyor. \"İki cihazda ortak veri\" bölümünden seç ya da bağlantıyı yeniden kur."
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        let gen = generation
        let device = self.device



        func current() -> Bool { gen == generation && isPaired && consent.maySend }
        do {
            try await ensureEpoch()
            guard current() else { return }
            try await report(device, gen)
            guard current() else { return }
            guard current(), var day = try? LocalDay(planningDayContaining: Date(), in: .current) else { return }
            let gateBefore = roundGate
            let writes = gateBefore.writes
            let claimed: ClaudeBridge.Claimed = writes
                ? try await send("POST", "/app/claim", ClaudeBridge.Claim(device: device, planningDay: day))
                : ClaudeBridge.Claimed(commands: [])



            let verdict = ClaudeBridge.afterClaim(before: gateBefore, now: roundGate)





            if gen == generation, isPaired, !claimed.commands.isEmpty, case .decline(let reason) = verdict {
                var working = ledger
                let outcome = ClaudeBridge.decline(claimed.commands, ledger: &working, at: Date(), reason: reason,
                                                   persist: { [weak self] l in self?.persist(l) ?? false })
                if working != ledger { ledger = working }
                if outcome == .notSaved {
                    ledgerUnsaved = true
                    problem = ClaudeBridge.ledgerUnsavedProblem
                }
                return
            }
            guard current() else { return }
            var ask = true
            if case .run(let a) = verdict { ask = a }
            var did = false
            var working = ledger



            if !writes, let now = try? LocalDay(planningDayContaining: Date(), in: .current) {
                ClaudeBridge.expireAwaiting(before: now, ledger: &working, at: Date(),
                                            persist: { [weak self] l in self?.persist(l) ?? false })
            }
            if writes { ClaudeBridge.apply(claimed.commands, today: { try? LocalDay(planningDayContaining: Date(), in: .current) },
                               ledger: &working, at: { Date() }, askEach: ask,
                               stamp: { [weak self] c in self?.stamp(c) },
                               runDayPlan: { [weak self] c, day in
                guard let self, current() else { return .init(failure: "Bağlantı değişti; yapılmadı.") }
                return self.applyDay(c, day)
            },
                               persist: { [weak self] l in self?.persist(l) ?? false },
                               run: { [weak self] c in
                guard let self, current() else { return "Bağlantı değişti; yapılmadı." }
                return self.run(c)
            }) }
            if working != ledger { ledger = working; did = true }
            if did, current() { try await report(device, gen) }
            guard current() else { return }
            let deliveryProblem = await fetchDeliveries(gen)
            guard current() else { return }
            if let fresh = try? LocalDay(planningDayContaining: Date(), in: .current) { day = fresh }

            if !uploadsHeld, current(), let s = summary(share, day, Date()) {
                let stale = lastSummaryAt.map { Date().timeIntervalSince($0) > Self.summaryEvery } ?? true
                var shared = gptOn == true ? gptLines(gptShare.subtracting(gptHeld)) : nil
                if force || did || stale || s.text != lastSummary || shared != lastShared {




                    if gptOn != false || stale {
                        await loadGpt()
                        guard current() else { return }
                        shared = gptOn == true ? gptLines(gptShare.subtracting(gptHeld)) : nil
                    }




                    if !uploadsHeld,
                          let snapshot = ClaudeBridge.Snapshot.atOnce(device: device, now: Date(), timeZone: .current,
                                                                      screenDay: screenDay,
                                                                      summary: { self.summary(share, $0, $1) }, basis: { self.summaryBasis() },
                                                                      seq: { self.nextSummarySeq() }, shared: shared, sharedRev: gptRev,
                                                                      seesPlan: { share.contains(.plan) }) {
                    do {
                        try await sendAck("PUT", "/app/snapshot", snapshot)
                    } catch {


                        if gen == generation, isPaired,
                           ClaudeBridge.needsSummaryDelete(afterUploadStatus: (error as? LinkError)?.status, consentNow: consent) {
                            oweSummaryDelete()
                        }
                        throw error
                    }
                    guard current() else { return }
                    lastSummary = snapshot.text
                    lastShared = shared
                    lastSummaryAt = Date()
                    }
                }
            }
            if let deliveryProblem {
                problem = deliveryProblem
            } else {
                lastSync = Date()
                problem = nil
            }
        } catch let e as LinkError {
            if current() { problem = e.text }
        } catch {
            if current() { problem = "Sunucuya ulaşılamadı; internet gelince yeniden denenir." }
        }
    }



    private func deleteSummaryAfterRound() async {
        var waited = 0
        while isSyncing, waited < 100 { try? await Task.sleep(nanoseconds: 100_000_000); waited += 1 }
        await sync()
    }




    private func deleteSummaryIfAsked() async {
        guard summaryDeletePending, !consent.maySend, isPaired, !isSyncing, !isWiping,
              let target = server, let key = LinkVault.key() else { return }
        isSyncing = true
        defer { isSyncing = false }
        let gen = generation
        do {
            try await sendAck("DELETE", "/app/snapshot", Optional<Ack>.none, to: (target, key),
                              epoch: .fixed(summaryDeleteEpoch))
            guard gen == generation else { return }
            summaryDeletePending = false
            summaryDeleteEpoch = nil
            summaryDeleteProblem = nil
            if consent.maySend { lastSummary = nil } else { message = "Sunucudaki son özet silindi; Claude onu artık okuyamaz." }
        } catch let e as LinkError {
            guard gen == generation, summaryDeletePending else { return }
            let why = e.status == 404 ? "Sunucu bu silmeyi tanımıyor; sunucuyu güncelle ya da \"Sunucudaki verileri sil\"i kullan." : e.text
            summaryDeleteProblem = "Sunucudaki son özet silinemedi: \(why) Bir sonraki eşitlemede yeniden denenir; veri gönderilmez."
        } catch {
            guard gen == generation, summaryDeletePending else { return }
            summaryDeleteProblem = "Sunucudaki son özet silinemedi (sunucuya ulaşılamadı). İnternet gelince yeniden denenir; veri gönderilmez."
        }
    }





    @discardableResult
    func wipeServer() async -> String? {
        guard isPaired, !isWiping, let target = server, let key = LinkVault.key() else {
            return isWiping ? "Silme zaten sürüyor; sonucu Claude bağlantısı ekranında." : "Bu cihaz bağlı değil; sunucuda silinecek bir şey yok."
        }


        isWiping = true
        defer { isWiping = false }
        generation += 1
        let gen = generation
        var waited = 0
        while isSyncing, waited < 100 { try? await Task.sleep(nanoseconds: 100_000_000); waited += 1 }
        guard !isSyncing else { message = "Eşitleme sürüyor; biraz sonra tekrar dene."; return message }
        isSyncing = true
        defer { isSyncing = false }
        do {


            try await sendAck("DELETE", "/app/data", Optional<Ack>.none, to: (target, key))
            guard gen == generation, server == target else {
                message = "Eşleme sırasında değişti; yeni bağlantıya dokunulmadı."
                return message
            }


            realDataToClaude = false
            summaryDeletePending = false
            if let left = leftSummaryDelete, ClaudeBridge.sameServer(left.server, target) { leftSummaryDelete = nil }
            unpair()
            message = "Sunucudaki özet ve işler silindi; bağlantı kaldırıldı. Yeniden göndermek için bilerek yeniden bağlan."
            return nil
        } catch let e as LinkError {
            message = e.text
        } catch {
            message = "Sunucuya ulaşılamadı; silinmedi."
        }
        return message ?? "Silinmedi."
    }

    private func persist(_ l: ClaudeBridge.Ledger) -> Bool {
        guard let data = try? JSONEncoder().encode(l) else { return false }
        let url = Self.ledgerURL
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])


            let handle = try FileHandle(forWritingTo: url)
            try handle.synchronize()
            try handle.close()
            return (try? Data(contentsOf: url)) == data
        } catch {
            return false
        }
    }

    private func report(_ device: String, _ gen: Int) async throws {
        let pending = ledger.unreported
        guard !pending.isEmpty else { return }
        for chunk in stride(from: 0, to: pending.count, by: 50).map({ Array(pending[$0..<min($0 + 50, pending.count)]) }) {
            guard gen == generation, consent.maySend else { return }
            let answer: Updated = try await send("POST", "/app/results", ClaudeBridge.Results(device: device, results: chunk))
            guard gen == generation else { return }




            guard let acked = answer.acked else { return }
            ledger.markReported(Set(acked))


            ledger.markUnknownToServer(Set(answer.unknown ?? []).union(answer.differs ?? []))
            _ = persist(ledger)
        }
    }




    private typealias Ack = ClaudeBridge.Ack
    private struct WipedAnswer: Decodable { let wiped: Bool? }
    private struct Updated: Decodable {
        let updated: Int
        let acked: [String]?
        let unknown: [String]?

        let differs: [String]?
    }

    struct LinkError: Error {
        let text: String
        var status: Int?
    }



    private enum EpochHeader { case current, fixed(Int?) }



    private func sendAck<Body: Encodable>(_ method: String, _ path: String, _ body: Body?,
                                          to pinned: (URL, String)? = nil,
                                          epoch named: EpochHeader = .current) async throws {
        let answer: Ack = try await send(method, path, body, to: pinned, epoch: named)
        guard answer.confirmed else { throw LinkError(text: ClaudeBridge.unconfirmedAnswer) }
    }

    private func send<Body: Encodable, Answer: Decodable>(_ method: String, _ path: String, _ body: Body?,
                                                          to pinned: (URL, String)? = nil,
                                                          epoch named: EpochHeader = .current) async throws -> Answer {
        guard let server = pinned?.0 ?? self.server, let key = pinned?.1 ?? LinkVault.key(),
              let url = URL(string: path, relativeTo: server) else {
            throw LinkError(text: "Bağlantı ayarı eksik.")
        }


        let gen = generation



        let gate = consent
        guard ClaudeBridge.mayRequest(path: path, method: method, pinned: pinned != nil, hasBody: body != nil, consent: gate) else {
            throw LinkError(text: gate.stopReason ?? "Bu istek Claude bağlantısında tanımlı değil; gönderilmedi.")
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")


        request.setValue(Self.bridgeProtocol, forHTTPHeaderField: "X-Myapp-Bridge")
        let epoch: Int?
        switch named {
        case .current: epoch = dataEpoch
        case .fixed(let e): epoch = e
        }
        if path != "/app/epoch", let epoch { request.setValue(String(epoch), forHTTPHeaderField: "X-Data-Epoch") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: break
        case 401: throw LinkError(text: "Anahtar geçersiz. Kurulum sayfasından yeni bağlantı satırı alıp yeniden yapıştır.", status: 401)
        case 426: throw LinkError(text: "Sunucu bu uygulamayı eski buluyor; Claude bağlantısı için uygulamayı güncelle.", status: 426)
        case 409 where (try? JSONDecoder().decode(WipedAnswer.self, from: data))?.wiped == true:



            if pinned == nil, gen == generation { uploadsHeld = true }
            throw LinkError(text: "Sunucudaki veriler silinmiş; bu cihaz bir şey göndermiyor. Karar için \"İki cihazda ortak veri\" bölümüne bak ya da bağlantıyı yeniden kur.", status: 409)
        default: throw LinkError(text: "Sunucu isteği kabul etmedi (\(status)).", status: status)
        }
        do { return try JSONDecoder().decode(Answer.self, from: data) } catch { throw LinkError(text: "Sunucunun cevabı okunamadı.") }
    }


    static let bridgeProtocol = "2"

    static var kind: String {
        #if canImport(UIKit)
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
        return "iPad"
        #endif
    }
}
