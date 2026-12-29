import Foundation
import Observation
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
final class CoachScreenModel {
    struct Bubble: Identifiable, Equatable {
        var id = UUID()
        let fromCoach: Bool
        let text: String
        var suggestions: [CoachSuggestion] = []
        var accepted: Set<Int> = []
        var meals: [CoachMeal] = [] {
            didSet { mealIDs = meals.map { _ in UUID() } }
        }


        var mealIDs: [UUID] = []
        var mealsAdded: Set<Int> = []

        var day: DayIntent? = nil
        var dayApplied = false

        var receivedAt = Date()
        var ownerText = ""

        var learned: [Learned] = []


        var cards: [CoachActionCard] = []


        var legacy: CoachChatLog.Message? = nil
        var note: String? = nil


        var appIssues: [String] = []


        var webOffer: String? = nil

        var answers: UUID? = nil
    }


    struct Learned: Equatable {
        let noteID: UUID
        let text: String
        var undone = false
    }



    var learn: (String, String?, UUID) -> CoachNoteOutcome = { _, _, _ in .notKept }



    var runner = CoachLineRunner.unavailable


    var showSettingsRequested = false



    var undo: CoachUndo? {
        didSet { if undo !== oldValue { recoverInterruptedRuns() } }
    }



    private(set) var runningCards: Set<UUID> = []

    static let autoRunKey = "coach.autoRunSmall"




    var autoRunSmall: Bool = (UserDefaults.standard.object(forKey: CoachScreenModel.autoRunKey) as? Bool) ?? CoachScreenModel.defaultAutoRun {
        didSet { if !isRehearsal { UserDefaults.standard.set(autoRunSmall, forKey: Self.autoRunKey) } }
    }

    static let previewKey = "coach.askBeforeSend"





    var askBeforeSend: Bool = UserDefaults.standard.bool(forKey: CoachScreenModel.previewKey) {
        didSet { if !isRehearsal { UserDefaults.standard.set(askBeforeSend, forKey: Self.previewKey) } }
    }


    let appIssueStore: AppIssueStore

    static let preparedPromptKey = "coach.pendingPrompt"




    var preparedPrompt: String? = UserDefaults.standard.string(forKey: CoachScreenModel.preparedPromptKey) {
        didSet {
            guard !isRehearsal else { return }
            if let preparedPrompt { UserDefaults.standard.set(preparedPrompt, forKey: Self.preparedPromptKey) }
            else { UserDefaults.standard.removeObject(forKey: Self.preparedPromptKey) }
        }
    }



    @ObservationIgnored var sendPreparedNow = false


    func takePreparedPrompt() -> String? {
        guard let text = preparedPrompt else { return nil }
        preparedPrompt = nil
        return text
    }


    struct PendingSend: Identifiable {
        let id = UUID()
        let request: ClaudeRequest

        let ownerWords: String

        let dataShown: String

        let maxCost: Money

        let webLine: String?

        var readOnly = false
    }






    private var readOnlyOn = false
    private var readOnlyChatID: UUID?
    var readOnlySession: Bool { readOnlyOn && readOnlyChatID == chats.currentID }



    static let outboxKey = "coach.outbox"
    static let timingKey = "coach.timings"

    private(set) var outbox = CoachScreenModel.savedOutbox() {
        didSet { outboxSaved = saveOutbox() }
    }


    @ObservationIgnored private var outboxSaved = true
    private func saveOutbox() -> Bool {
        if isRehearsal { return true }
        guard CoachDisk.allows("kuyruk"), let data = try? JSONEncoder().encode(outbox) else { return false }
        UserDefaults.standard.set(data, forKey: Self.outboxKey)
        return true
    }

    @ObservationIgnored var liveContext: (() -> CoachContext)?

    @ObservationIgnored private var leavingID: UUID?

    private(set) var timings: [CoachTiming] = UserDefaults.standard.data(forKey: CoachScreenModel.timingKey)
        .flatMap { try? JSONDecoder().decode([CoachTiming].self, from: $0) } ?? [] {
        didSet { if !isRehearsal { UserDefaults.standard.set(try? JSONEncoder().encode(timings), forKey: Self.timingKey) } }
    }

    private static func savedOutbox() -> CoachOutbox {
        guard let data = UserDefaults.standard.data(forKey: outboxKey), var box = try? JSONDecoder().decode(CoachOutbox.self, from: data) else {
            return CoachOutbox()
        }
        box.restored()
        return box
    }




    func submit(_ text: String, id: UUID) -> Bool {
        guard gate.isOpen, ledger != nil else { notice(Self.describe(gate.isOpen ? .ledgerUnavailable : .gateClosed(gate.missing))); return false }
        guard outbox.add(text, id: id, chat: chats.currentID) else {
            if outbox.items.count >= CoachOutbox.limit { notice("Sırada \(CoachOutbox.limit) mesaj var; biri gidince yaz.") }
            return false
        }
        sendNextQueued()
        return true
    }

    func cancelQueued(_ id: UUID) { outbox.cancel(id); sendNextQueued() }

    @discardableResult
    func retryQueued(_ id: UUID, knowing: Bool = false) -> Bool {
        guard outbox.retry(id, knowing: knowing) else { return false }
        sendNextQueued()
        return true
    }

    func sendNextQueued() {

        guard !isSending, pending == nil, gate.isOpen, ledger != nil, let liveContext, let next = outbox.takeNext(chat: chats.currentID) else { return }
        guard outboxSaved else {
            outbox.fail(next.id, reason: "Bu cihaza yazılamadı; gönderilmedi.", mayHaveArrived: false)
            return
        }
        leavingID = next.id
        let task = self.task(for: next.text)
        send(task, text: next.text, context: liveContext(), web: task == .lesson && CoachPrompt.looksLikeWeb(next.text))

        if !isSending && pending == nil { failQueued("Gönderilemedi.", mayHaveArrived: false, dropBubble: false) }
    }



    private func failQueued(_ reason: String, mayHaveArrived: Bool, dropBubble: Bool = true) {
        guard let id = leavingID else { return }
        leavingID = nil
        if dropBubble, let i = bubbles.lastIndex(where: { !$0.fromCoach && $0.note == nil }) { bubbles.remove(at: i) }
        outbox.fail(id, reason: reason, mayHaveArrived: mayHaveArrived)
    }


    func endReadOnlySession() {
        guard readOnlySession else { return }
        readOnlyOn = false
        notice("Deneme modu kapandı; koç yeniden not kaydedebilir.")
    }


    private func updateReadOnlySession(_ ownerWords: String) {
        let was: Bool = readOnlySession
        let now: Bool = CoachReadOnlySession.next(current: was, ownerText: ownerWords)
        guard now != was else { return }
        readOnlyOn = now
        readOnlyChatID = chats.currentID
        notice(now ? "Deneme modu açık: bu sohbette not, öneri kaydı, kendiliğinden çalışan kart ve arama yok. Bitirmek için \"Deneme bitti\" yaz ya da \"Bitir\"e dokun."
                   : "Deneme modu kapandı; koç yeniden not kaydedebilir.")
    }

    static let approvalKey = "coach.ownerApproved"
    static let prepaidKey = "coach.prepaidConfirmed"
    static let balanceKey = "coach.balanceWithinLimit"
    static let rehearsalPassedKey = "coach.rehearsalPassed"
    static let rateKey = "coach.kurusPerDollar"
    static let taxKey = "coach.taxPercent"
    static let modelKey = "coach.model"

    private(set) var bubbles: [Bubble] = [] {
        didSet { saveChats() }
    }

    private(set) var chats = CoachChatLog()


    private(set) var chatsProblem: String?
    private var restoringChats = false
    private(set) var isSending = false


    private(set) var liveReply = ""

    private(set) var ledger: AIBudgetLedger?

    private(set) var ledgerStart: AILedgerStart = .unavailable
    private(set) var hasKey: Bool
    var pending: PendingSend?
    var keyMessage: String?
    var suggestionMessage: String?

    var ownerApproved: Bool {
        didSet { if !isRehearsal { UserDefaults.standard.set(ownerApproved, forKey: Self.approvalKey) } }
    }


    var prepaidConfirmed: Bool = UserDefaults.standard.bool(forKey: CoachScreenModel.prepaidKey) {
        didSet { if !isRehearsal { UserDefaults.standard.set(prepaidConfirmed, forKey: Self.prepaidKey) } }
    }


    var balanceWithinLimit: Bool = UserDefaults.standard.bool(forKey: CoachScreenModel.balanceKey) {
        didSet { if !isRehearsal { UserDefaults.standard.set(balanceWithinLimit, forKey: Self.balanceKey) } }
    }


    private(set) var rehearsalPassed: Bool = UserDefaults.standard.bool(forKey: CoachScreenModel.rehearsalPassedKey)

    func markRehearsalPassed() {
        UserDefaults.standard.set(true, forKey: Self.rehearsalPassedKey)
        rehearsalPassed = true
    }


    var canStartLedger: Bool {
        ledgerStart.ownerMayStartFresh(isRehearsal: isRehearsal,
                                       prepaidCeilingConfirmed: prepaidConfirmed && balanceWithinLimit)
    }


    var exchange: AIExchange {
        didSet {
            guard !isRehearsal else { return }
            UserDefaults.standard.set(Int(exchange.kurusPerDollar), forKey: Self.rateKey)
            UserDefaults.standard.set(Int(exchange.taxPercent), forKey: Self.taxKey)
        }
    }


    var coachModel: CoachModel = CoachScreenModel.storedModel() {
        didSet { if !isRehearsal { UserDefaults.standard.set(coachModel.rawValue, forKey: Self.modelKey) } }
    }


    static let defaultAutoRun = true

    static let defaultAskBeforeSend = false
    static let defaultModel: CoachModel = .opus
    static let opusMoveKey = "coach.modelOpus2412"



    static func storedModel() -> CoachModel {
        let d = UserDefaults.standard
        if !d.bool(forKey: opusMoveKey) {
            d.set(true, forKey: opusMoveKey)
            if d.string(forKey: modelKey) == CoachModel.sonnet.rawValue { d.removeObject(forKey: modelKey) }
        }
        return CoachModel(rawValue: d.string(forKey: modelKey) ?? "") ?? defaultModel
    }




    func clearStoredSetting(_ key: String) -> Bool {
        switch key {
        case Self.autoRunKey: autoRunSmall = Self.defaultAutoRun
        case Self.previewKey: askBeforeSend = Self.defaultAskBeforeSend
        case Self.modelKey: coachModel = Self.defaultModel
        default: return false
        }
        if !isRehearsal { UserDefaults.standard.removeObject(forKey: key) }
        return true
    }



    var chatModel: CoachModel { chats.current?.model(default: coachModel) ?? coachModel }


    var chatModelOverride: CoachModel? { chats.current?.modelOverride }




    func setChatModel(_ m: CoachModel?) {
        guard pending == nil else { return }
        guard chats.setModelOverride(m, now: Date()) else {
            chatNotice = "\(CoachChatLog.maxConversations) sohbet doldu; model seçimi için önce Sohbetler'den birini sil."
            return
        }
        saveChats()
    }


    func typicalCost(_ m: CoachModel) -> String {
        let nano = Int64((m.typicalDollars * 1_000_000_000).rounded())
        return "~" + exchange.money(nanoDollars: nano).description
    }

    private let transport: AITransport

    let rehearsal: AIRehearsalFlowTransport?
    var isRehearsal: Bool { rehearsal != nil }
    private var box: CoachVault.Box { isRehearsal ? .rehearsal : .live }



    init(transport: AITransport = PlainRetryTransport(URLSessionTransport())) {
        self.transport = transport
        self.rehearsal = nil
        self.appIssueStore = AppIssueStore(defaultsKey: AppIssueStore.liveKey)
        ownerApproved = UserDefaults.standard.bool(forKey: Self.approvalKey)
        exchange = Self.savedExchange()
        hasKey = CoachVault.apiKey() != nil
        let start = Self.openLedger(.live)
        ledgerStart = start
        ledger = start.ledger
        loadChats()
    }




    init(rehearsal: AIRehearsalFlowTransport) {
        self.transport = rehearsal
        self.rehearsal = rehearsal
        self.appIssueStore = AppIssueStore(defaultsKey: nil)
        self.preparedPrompt = nil
        ownerApproved = true
        exchange = Self.savedExchange()
        hasKey = true
        let start = Self.openLedger(.rehearsal)
        ledgerStart = start
        ledger = start.ledger
    }

    private static func savedExchange() -> AIExchange {
        let defaults = UserDefaults.standard
        let rate = defaults.integer(forKey: Self.rateKey)
        let tax = defaults.object(forKey: Self.taxKey) as? Int
        return AIExchange(kurusPerDollar: rate > 0 ? Int64(rate) : AIExchange.cautious.kurusPerDollar,
                          taxPercent: Int64(tax ?? Int(AIExchange.cautious.taxPercent)))
    }

    private static func createdKey(_ box: CoachVault.Box) -> String {
        box == .live ? "coach.ledgerCreated.live" : "coach.ledgerCreated.rehearsal"
    }





    private static func openLedger(_ box: CoachVault.Box) -> AILedgerStart {
        let stored: AILedgerStart.Stored
        switch CoachVault.ledger(box) {
        case .fresh: stored = .missing
        case .loaded(let ledger): stored = .found(ledger)
        case .unavailable: stored = .unreadable
        }
        if box == .rehearsal, case .missing = stored { return .open(AIBudgetLedger()) }
        let before = UserDefaults.standard.bool(forKey: createdKey(box))
        let start = AILedgerStart.decide(stored, createdBeforeOnThisDevice: before)
        if case .open(var recovered) = start {

            if box == .live { for reply in CoachReplyStore.load().items { recovered.settle(kept: reply.bills) } }

            if case .found(let original) = stored, original != recovered, !CoachVault.saveLedger(recovered, box) {
                return .unavailable
            }
            UserDefaults.standard.set(true, forKey: createdKey(box))
            return .open(recovered)
        }
        return start
    }



    @discardableResult
    func startLedger() -> Bool {
        guard canStartLedger else { return false }
        let fresh = AIBudgetLedger()
        guard CoachVault.saveLedger(fresh, box) else { return false }
        UserDefaults.standard.set(true, forKey: Self.createdKey(box))
        ledgerStart = .open(fresh)
        ledger = fresh
        return true
    }



    var gate: AIGate {
        isRehearsal ? AIGate(providerChecked: true, ceilingProven: true, deviceTestsPassed: true, ownerApproved: true)
                    : .device(providerChecked: prepaidConfirmed, balanceWithinLimit: balanceWithinLimit,
                              rehearsalPassed: rehearsalPassed, ownerApproved: ownerApproved)
    }

    var keyEntryEnabled: Bool { gate.isOpen && ledger != nil }

    private var month: String { AIBudgetLedger.month(of: Date(), timeZone: .current) }
    var used: Money { ledger?.used(month: month) ?? .zero }
    var operatingLimit: Money { ledger?.operatingLimit ?? .zero }
    var monthlyLimitLira: Int { Int((ledger?.monthlyLimit.kurus ?? AIBudgetLedger.defaultLimit.kurus) / 100) }


    var balanceCeilingLira: Int {
        let kurus = (ledger?.monthlyLimit.kurus ?? AIBudgetLedger.defaultLimit.kurus) + AIBudgetLedger.tolerance.kurus
        return Int(kurus / 100)
    }
    var unknownEntries: [AIBudgetLedger.Entry] { ledger?.entries.filter { $0.state == .unknown } ?? [] }



    func pasteKey(_ text: String?) {
        guard keyEntryEnabled, !isRehearsal else { return }
        guard let text, CoachVault.saveKey(text) else {
            keyMessage = "Panoda geçerli bir anahtar yok. Anahtar \"sk-ant-\" ile başlar."
            return
        }
        hasKey = true
        keyMessage = "Anahtar yalnız bu cihaza kaydedildi. Panoyu temizlemeyi unutma."
    }

    func removeKey() {
        guard !isRehearsal else { return }
        CoachVault.removeKey()
        hasKey = false
        keyMessage = "Anahtar bu cihazdan silindi."
    }



    private func commit(_ change: (inout AIBudgetLedger) throws -> Void) {

        guard !isSending, var copy = ledger else { return }
        guard (try? change(&copy)) != nil, CoachVault.saveLedger(copy, box) else { return }
        ledger = copy
    }

    func setMonthlyLimit(lira: Int) {
        let before = balanceCeilingLira
        commit { try $0.setMonthlyLimit(Money(kurus: Int64(lira) * 100)) }


        if balanceCeilingLira < before { balanceWithinLimit = false }
    }



    func resolve(_ entry: AIBudgetLedger.Entry, lira: Int, billedMonth: String) {
        commit { try $0.resolveUnknown(operationID: entry.operationID, actual: Money(kurus: Int64(lira) * 100),
                                       billedMonth: billedMonth) }
    }


    func resetRehearsal() -> Bool {
        guard isRehearsal, !isSending, CoachVault.resetRehearsalLedger() else { return false }
        ledger = AIBudgetLedger()
        pending = nil
        bubbles.removeAll()
        historyStart = 0
        return true
    }


    func billingMonths(for entry: AIBudgetLedger.Entry) -> [String] {
        let p = entry.month.split(separator: "-").compactMap { Int($0) }
        guard p.count == 2 else { return [entry.month] }
        let next = p[1] == 12 ? String(format: "%04d-01", p[0] + 1) : String(format: "%04d-%02d", p[0], p[1] + 1)
        return [entry.month, next]
    }












    var lessonMode = false




    func task(for text: String) -> CoachTask {
        CoachTask.forTyped(text, lessonMode: lessonMode)
    }


    @ObservationIgnored private var inFlightWeb = false

    @ObservationIgnored private var lastContext: CoachContext?


    @ObservationIgnored private var modesChat: UUID?

    func send(_ task: CoachTask, text: String? = nil, context: CoachContext, image: ClaudeRequest.ImageData? = nil,
              web: Bool = false, readOnly: Bool = false, onStart: (@MainActor () -> Void)? = nil) {
        guard !isSending, pending == nil else { return }
        lastContext = context




        let unchecked = chats.current?.notesDigest == nil
        if chats.checkNotes(context.profileLines) {
            historyStart = bubbles.count
            notice(unchecked ? "Güvenlik için koç bu sohbetin önceki kısmını görmeyecek."
                             : "Notların bu sohbetten sonra değişmiş; koç önceki konuşmayı artık görmeyecek.")
        }


        var history: [ClaudeRequest.Message] = []
        var note: String?
        for b in bubbles.dropFirst(historyStart) where b.note == nil {
            if b.fromCoach {
                history.append(.init(role: "assistant", content: CoachAnswer.historyText(b.text)))
                note = Self.appNote(b)
            } else {
                history.append(.init(role: "user", content: CoachPrompt.withAppNote(note, b.text)))
                note = nil
            }
        }
        guard let words = CoachPrompt.ownerWords(task: task, text: text, hasImage: image != nil),
              var request = CoachPrompt.request(task: task, text: text, history: history, context: context,
                                                model: chatModel, image: image, appNote: note, web: web) else {
            if image != nil { notice("Fotoğraf gönderilemedi (çok büyük ya da okunamadı).") }
            return
        }
        guard gate.isOpen else {
            bubbles.append(Bubble(fromCoach: false, text: words))
            notice(Self.describe(.gateClosed(gate.missing)))
            return
        }
        guard let book = ledger else { notice(Self.describe(.ledgerUnavailable)); return }

        if let roomy = CoachPrompt.request(task: task, text: text, history: history, context: context,
                                           model: chatModel, image: image, appNote: note, web: web, roomy: true),
           CoachCall.fits(roomy, exchange: exchange, ledger: book, now: Date()) { request = roomy }

        guard let maxCost = CoachCall.turnCeiling(request, exchange: exchange, ledger: book, now: Date()),
              let firstNano = request.worstCaseNanoDollars else { return }


        let owner: Int = request.messages.lastIndex(where: { (m: ClaudeRequest.Message) -> Bool in m.role == "user" })
            ?? request.messages.endIndex
        let earlier: [String] = request.messages[..<owner].map { (m: ClaudeRequest.Message) -> String in
            (m.role == "user" ? "Sen: " : "Koç: ") + m.content
        }
        let photo = image.map { ["[Fotoğraf eklendi: \(max(1, $0.byteCount / 1024)) KB, en fazla \(CoachImage.maxEdge) piksel, JPEG]"] } ?? []
        let sent = owner < request.messages.endIndex ? request.messages[owner].content : words
        let shown = ([request.sharedData] + earlier + photo + ["Sen: " + sent]).joined(separator: "\n\n")
        var webLine: String?
        if let tools = request.web {
            let continues: Bool = maxCost > exchange.money(nanoDollars: firstNano)
            let tail: String = continues ? " Duraklayıp devam ederse devamı da dahil."
                : " Bu ay kalan bütçe devamına yetmiyor; duraklarsa cevap yarıda kalır."
            webLine = tools.previewLine(exchange) + tail
        }
        var item = PendingSend(request: request, ownerWords: words, dataShown: shown, maxCost: maxCost,
                               webLine: webLine)
        item.readOnly = readOnly
        startAction = onStart.map { (item.id, $0) }
        pending = item
        if !askBeforeSend { confirmPending() }
    }


    @ObservationIgnored private var startAction: (id: UUID, run: @MainActor () -> Void)?

    func cancelPending() {
        pending = nil
        if let id = leavingID { leavingID = nil; outbox.fail(id, reason: "Gönderilmedi.", mayHaveArrived: false); outbox.cancel(id) }
    }


    private var historyStart = 0 {
        didSet { saveChats() }
    }


    private var notesGeneration = 0




    func profileChanged(from old: [String], to new: [String]) {
        guard old != new else { return }



        let onlyAdded = Set(old).subtracting(new).isEmpty
        let pendingWeb = pending?.request.web != nil
        if !(onlyAdded && (pendingWeb || (pending == nil && inFlightWeb))) { notesGeneration += 1 }
        if pending != nil && !(onlyAdded && pendingWeb) {
            cancelPending()
            notice("Notların değişti; gönderim önizlemesi kapatıldı. İstersen yeniden hazırla.")
        }





        let openCut = chats.notesChanged(from: old, to: new)
        let removed = !Set(old).subtracting(new).isEmpty
        if removed || openCut {
            if bubbles.contains(where: { $0.note == nil }) {
                notice("Bir notu sildiğin ya da değiştirdiğin için koç önceki konuşmayı artık görmeyecek.")
            }
            historyStart = bubbles.count
        } else {
            saveChats()
        }
    }

    func confirmPending() {
        guard let item = pending, ledger != nil, !isSending else { return }
        pending = nil
        if let start = startAction, start.id == item.id { start.run() }
        startAction = nil
        let owner: ClaudeRequest.Message? = item.request.messages.last(where: { (m: ClaudeRequest.Message) -> Bool in
            m.role == "user"
        })
        bubbles.append(Bubble(fromCoach: false, text: (owner?.images.isEmpty == false ? "📷 " : "") + item.ownerWords))

        if item.request.web == nil { updateReadOnlySession(item.ownerWords) }
        let readOnlyTurn: Bool = readOnlySession || item.readOnly
        isSending = true
        inFlightWeb = item.request.web != nil
        let gate = self.gate, exchange = self.exchange, transport = self.transport, box = self.box
        let generation = notesGeneration



        let requestDay = try? LocalDay(planningDayContaining: Date(), in: .current)
        let key: String? = isRehearsal ? AIRehearsal.syntheticKey : CoachVault.apiKey()
        let started = Date()
        let shownWords = bubbles.last(where: { !$0.fromCoach && $0.note == nil })?.text ?? item.ownerWords
        let turn = CoachKeptReply.Turn(queueID: leavingID, chat: chats.currentID, ownerWords: item.ownerWords, shownWords: shownWords,
                                       day: requestDay?.description, readOnly: readOnlyTurn, web: item.request.web != nil,
                                       photo: item.request.messages.contains { !$0.images.isEmpty }, startedAt: started)
        let replyID = UUID(), keeps = !isRehearsal
        let live = LiveReply(isPlain: item.request.outputConfig.format == nil) { [weak self] text, first in
            guard let self, self.isSending else { return }
            self.liveReply = text
            if self.firstTextAt == nil { self.firstTextAt = first }
        }
        liveReply = ""
        firstTextAt = nil
        Task {
            guard let before = self.ledger else { self.isSending = false; self.failQueued("Bütçe kaydı okunamadı.", mayHaveArrived: false); return }
            var ledger = before
            let result = await CoachCall.run(request: item.request, gate: gate, apiKey: key, ledger: &ledger,
                                             exchange: exchange, now: Date(), timeZone: .current, ceiling: item.maxCost,
                                             transport: transport, onText: { live.add($0) },
                                             keep: { result, bills in

                if keeps { CoachReplyStore.change { $0.keep(CoachKeptReply(id: replyID, turn: turn, result: result, bills: bills)) } }
            }, saveLedger: { CoachVault.saveLedger($0, box) })


            let ledgerLost = result == .failure(.ledgerUnavailable) || result == .failure(.ledgerUnsavedAfterSend)
            self.ledger = ledgerLost ? nil : ledger
            if self.ledger == nil { self.ledgerStart = .unavailable }
            let mayHaveArrived = ledger.mayHaveBilled(since: before)
            let arrived = Date(), firstText = self.firstTextAt
            self.isSending = false
            self.inFlightWeb = false
            let streamed = live.stop()
            self.liveReply = ""

            defer { self.sendNextQueued() }
            switch result {
            case .success(let call):
                self.deliver(call, id: replyID, turn: turn, isFresh: true, notesHeld: generation == self.notesGeneration)
                let timing = CoachTiming(at: started, model: item.request.model, answerSeconds: arrived.timeIntervalSince(started),
                                         writeSeconds: Date().timeIntervalSince(arrived), inputTokens: call.inputTokens,
                                         outputTokens: call.outputTokens, costKurus: call.cost.kurus,
                                         firstTextSeconds: firstText.map { $0.timeIntervalSince(started) })
                self.timings = Array((self.timings + [timing]).suffix(CoachTiming.kept))
            case .failure(let error):
                if self.leavingID != nil { self.failQueued(Self.describe(error), mayHaveArrived: mayHaveArrived) } else { self.notice(Self.describe(error)) }
                if mayHaveArrived, generation == self.notesGeneration, turn.chat == self.chats.currentID,
                   error == .unreadable || error == .lost,
                   !streamed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {

                    self.notice(streamed + "\n\n(Cevabın alınabilen kısmı. Ücret doğrulanamadı; hiçbir plan veya işlem uygulanmadı. Yeniden yazmak yeni bir ücretli istek olur.)")
                    self.saveChats()
                }
            }
        }
    }

    @ObservationIgnored private var firstTextAt: Date?
    @ObservationIgnored private var broughtBack = false







    private func deliver(_ answered: CoachCallResult, id: UUID, turn: CoachKeptReply.Turn, isFresh: Bool, notesHeld: Bool) {


        let call = CoachStance.read(turn.ownerWords).allowsPlan ? answered : answered.withoutActions()
        func close() {
            if turn.queueID == leavingID { leavingID = nil }
            if let q = turn.queueID { outbox.finish(q) }
        }


        func drop(_ done: Bool = true) {
            guard !isRehearsal else { return }
            if done && outboxSaved { CoachReplyStore.change { $0.remove(id) } }
            else if done || chatIsSaved { CoachReplyStore.change { $0.markShown(id) } }
        }
        if !notesHeld || call.answer.isEmpty {


            notice(call.answer.isEmpty ? "Koçun cevabı boş geldi. Bir daha yazar mısın?"
                   : "Notların değişti; eski notlarla sorulan bu cevap konuşmaya eklenmedi. Harcama yine de işlendi.")
            close(); drop()
            return
        }
        var bubble = Bubble(fromCoach: true, text: call.answer.shownReply, suggestions: call.answer.suggestions)
        bubble.id = id
        bubble.meals = call.answer.meals
        bubble.ownerText = turn.ownerWords
        bubble.answers = turn.queueID
        if let raw = call.answer.day { bubble.day = Self.dayIntent(raw) }
        let unreadableDay = call.answer.day != nil && bubble.day == nil




        let policy: CoachKeepPolicy = CoachKeepPolicy.decide(ownerText: turn.ownerWords, rehearsal: isRehearsal,
                                                             autoRunSmall: autoRunSmall,
                                                             rememberCount: call.answer.remember.count,
                                                             readOnly: turn.readOnly)
        if let day = turn.planningDay {

            let review = CoachCommand.review(call.answer.commands, unreadable: call.answer.unreadableCommands,
                                             today: day, fromWebOrPhoto: call.usedWeb || turn.photo)
            let made = CoachActionCard.cards(for: review.kept, dropped: review.dropped, day: day)
            bubble.cards = made.map { (card: CoachActionCard) -> CoachActionCard in stamped(card) }
        }
        if !call.answer.appIssues.isEmpty, policy.storesAppIssues { bubble.appIssues = call.answer.appIssues }


        let webQuery: String? = turn.web ? nil : call.answer.webSearch
        if !policy.autoSendsWeb, let webQuery { bubble.webOffer = webQuery }
        if isFresh, policy.mayAutoRun, bubble.cards.count == 1, bubble.cards[0].runsWithoutTap {

            for i in bubble.cards[0].items.indices { bubble.cards[0].items[i].selected = true }
        }
        if !isFresh { for i in bubble.cards.indices { bubble.cards[i].untickBigSteps() } }


        let isNew = !bubbles.contains { $0.id == id }
        if isNew { bubbles.append(bubble) }
        let saved = isRehearsal || saveChats()

        guard saved || CoachReplyStore.load().items.contains(where: { $0.id == id }) else {
            if turn.queueID == leavingID { leavingID = nil }
            if let q = turn.queueID {
                outbox.fail(q, reason: "Cevap geldi ama bu cihaza kaydedilemedi; uygulama kapanırsa kaybolur.", mayHaveArrived: true)
            }
            return
        }
        close()


        var unsaved: [String] = [], known = 0
        if isNew || !isFresh, let at = bubbles.firstIndex(where: { $0.id == id }) {
            if policy.learnsNotes {
                for (n, text) in call.answer.remember.enumerated() {
                    switch learn(text, turn.ownerWords, CoachKeptReply.noteID(answer: id, index: n)) {
                    case .saved(let note), .known(let note, fromThisMessage: true):


                        if !bubbles[at].learned.contains(where: { $0.noteID == note }) { bubbles[at].learned.append(Learned(noteID: note, text: text)) }
                    case .known: known += 1
                    case .notKept: break
                    case .failed: unsaved.append(text)
                    }
                }
            }
            if policy.storesAppIssues { appIssueStore.add(call.answer.appIssues) }
        }


        drop(saved && chatIsSaved && unsaved.isEmpty)
        if !unsaved.isEmpty {
            notice("Hafızaya kaydedilemedi: \(unsaved.map { "\"\($0)\"" }.joined(separator: ", ")). Uygulama yeniden açılınca bir daha denenecek.")
        }

        if !isNew && !isFresh { return }

        let shown = bubbles.first { $0.id == id } ?? bubble
        if let dropped = CoachCommand.droppedNotice(shown.cards.flatMap(\.dropped)) { notice(dropped) }
        if policy.saysNoteDropped {
            notice("Kaydetmememi istediğin için koçun önerdiği notu hafızaya eklemedim.")
        }
        if policy.asksToRemember, shown.learned.isEmpty, unsaved.isEmpty {
            notice(known > 0 ? "Bu zaten hafızada; yeni not eklenmedi."
                   : call.answer.remember.isEmpty ? "Koç neyi hatırlayacağını yazmadı. \"Şunu unutma: …\" diye bir daha yazar mısın?"
                   : "Not eklenmedi: aynı notu daha önce silmişsin ya da koçun not alanı dolu. Hafıza bölümünden kendin ekleyebilirsin.")
        }
        if unreadableDay { notice("Koçun gönderdiği plan okunamadı; gününü bir daha yazar mısın?") }
        if call.truncated && !call.answer.hasIncompleteWarning { notice("Cevap yarıda kesildi.") }
        guard isFresh else {
            if policy.autoSendsWeb, let webQuery {
                notice("Koç internette \"\(webQuery)\" aramak istemişti; uygulama kapandığı için aramadı. İstersen \"internette bak\" diye yaz.")
            }
            return
        }



        if policy.mayAutoRun, shown.cards.count == 1, let card = shown.cards.first, card.isPending, card.runsWithoutTap {
            runCard(id, card: card.id, autoRan: true)
        }



        if policy.autoSendsWeb, let query = webQuery, let context = lastContext {
            send(.chat, text: "İnternette bak: " + query, context: context, web: true)
        }
    }






    func bringBackKeptReplies() {
        guard chatsProblem == nil, !isRehearsal, !broughtBack, !isSending else { return }
        broughtBack = true
        let kept = CoachReplyStore.load().items
        for reply in kept {
            guard let result = reply.result else { CoachReplyStore.change { $0.remove(reply.id) }; continue }

            if reply.shown == true, !chats.hasMessage(reply.id) {
                if let q = reply.turn.queueID { outbox.finish(q) }
                if outboxSaved { CoachReplyStore.change { $0.remove(reply.id) } }
                continue
            }
            if let chat = reply.turn.chat, chat != chats.currentID, chats.open(chat) { showCurrentChat() }
            if !bubbles.contains(where: { $0.id == reply.id }) {

                if let last = bubbles.last(where: { $0.note == nil }), !last.fromCoach, last.text == reply.turn.shownWords {} else {
                    bubbles.append(Bubble(fromCoach: false, text: reply.turn.shownWords))
                }
                notice("Uygulama kapanırken gelen cevap geri getirildi; yeniden gönderilmedi.")
            }
            deliver(result, id: reply.id, turn: reply.turn, isFresh: false, notesHeld: true)
        }

        for item in outbox.items where chats.hasAnswer(to: item.id) { outbox.finish(item.id) }
        for item in outbox.items where item.phase == .failed && item.chat == chats.currentID {
            if let i = bubbles.lastIndex(where: { $0.note == nil }), !bubbles[i].fromCoach, bubbles[i].text == item.text { bubbles.remove(at: i) }
        }
    }



    func sendWebOffer(_ bubbleID: UUID, context: CoachContext) {
        guard !isSending, pending == nil, let b = bubbles.firstIndex(where: { $0.id == bubbleID }),
              let query = bubbles[b].webOffer else { return }
        send(.chat, text: "İnternette bak: " + query, context: context, web: true, readOnly: true)
        if pending != nil || isSending, let i = bubbles.firstIndex(where: { $0.id == bubbleID }) {
            bubbles[i].webOffer = nil
        }
    }


    static func appNote(_ b: Bubble) -> String? {
        CoachActionCard.appNote(b.cards)
    }


    static func dayIntent(_ raw: JSONValue) -> DayIntent? {
        guard let data = try? JSONEncoder().encode(raw),
              let intent = try? JSONDecoder().decode(DayIntent.self, from: data),
              (try? intent.validate()) != nil else { return nil }
        return intent
    }


    func undoLearned(_ bubbleID: UUID, index: Int, remove: (UUID) -> Bool) {
        guard let b = bubbles.firstIndex(where: { $0.id == bubbleID }),
              bubbles[b].learned.indices.contains(index), !bubbles[b].learned[index].undone else { return }
        if remove(bubbles[b].learned[index].noteID) {
            bubbles[b].learned[index].undone = true
            suggestionMessage = nil
        } else {
            suggestionMessage = "Not silinemedi; bir daha dene."
        }
    }

    private func cardIndex(_ bubbleID: UUID, _ cardID: UUID) -> (Int, Int)? {
        guard let b = bubbles.firstIndex(where: { $0.id == bubbleID }),
              let c = bubbles[b].cards.firstIndex(where: { $0.id == cardID }) else { return nil }
        return (b, c)
    }


    func toggleCardItem(_ bubbleID: UUID, card cardID: UUID, item: Int) {
        guard !isSending, !runningCards.contains(cardID), let (b, c) = cardIndex(bubbleID, cardID) else { return }
        bubbles[b].cards[c].toggle(item)
    }




    private func stamped(_ card: CoachActionCard) -> CoachActionCard {
        var card = card
        for i in card.items.indices { card.items[i].expected = runner.stamp(card.items[i].command) }
        return card
    }











    func runCard(_ bubbleID: UUID, card cardID: UUID, autoRan: Bool = false) {
        guard !runningCards.contains(cardID), let (b, c) = cardIndex(bubbleID, cardID), bubbles[b].cards[c].isPending else { return }
        guard runningCards.isEmpty else {
            notice("Başka bir kart yapılıyor; o bitince bu kartı yap.")
            return
        }
        let now = try? LocalDay(planningDayContaining: Date(), in: .current)
        guard let now, now.description == bubbles[b].cards[c].day else {
            bubbles[b].cards[c].expire()
            return
        }
        let card = bubbles[b].cards[c]
        let checked: [(index: Int, command: CoachCommand)]
        switch card.runnable() {
        case .failure(let q):
            notice(q.text)
            return
        case .success(let ok):
            checked = ok
        }
        guard !checked.isEmpty else { return }

        var refused: [Int: String?] = [:]
        var lines: [(index: Int, command: CoachCommand)] = []
        for line in checked {
            if let why = runner.stale(line.command, card.items[line.index].expected) { refused[line.index] = .some(why) }
            else { lines.append(line) }
        }
        guard !lines.isEmpty else {
            bubbles[b].cards[c].finish(refused, journalID: nil, autoRan: autoRan)
            return
        }
        var entryID: UUID?
        if let undo {
            do {
                entryID = try undo.begin(lines.map(\.command), card: cardID)
            } catch let f as CoachUndo.Failure {
                notice(f.text)
                return
            } catch {
                notice(CoachUndo.Failure.notSaved.text)
                return
            }
        }
        runningCards.insert(cardID)
        let runner = self.runner
        let targets: [(index: Int, expected: String?)] = lines.map { (line: (index: Int, command: CoachCommand)) -> (index: Int, expected: String?) in
            (index: line.index, expected: card.items[line.index].expected)
        }
        Task { @MainActor in
            var results = refused
            var chain = CoachTargetChain(targets)
            for (index, command) in lines {



                if let why = runner.stale(command, chain.expected(index)) {
                    results[index] = .some(why)
                    continue
                }
                let before: [Int: String] = CoachScreenModel.stamps(lines, runner)
                let r: String? = await runner.run(command, card, index)
                results[index] = .some(r)


                if !CoachCommandRunner.waitsForServer(command) {
                    chain.advance(past: index, before: before, after: CoachScreenModel.stamps(lines, runner))
                }
            }
            self.finishRun(bubbleID, cardID, results: results, entryID: entryID, autoRan: autoRan)
        }
    }



    private static func stamps(_ lines: [(index: Int, command: CoachCommand)], _ runner: CoachLineRunner) -> [Int: String] {
        var out: [Int: String] = [:]
        for line in lines {
            if let s = runner.stamp(line.command) { out[line.index] = s }
        }
        return out
    }



    private func finishRun(_ bubbleID: UUID, _ cardID: UUID, results: [Int: String?], entryID: UUID?, autoRan: Bool) {
        runningCards.remove(cardID)
        guard let (b, c) = cardIndex(bubbleID, cardID) else { return }
        bubbles[b].cards[c].finish(results, journalID: entryID, autoRan: autoRan)
        guard let undo, let entryID else { return }
        guard saveChats() else {
            notice("Kartın sonucu sohbete kaydedilemedi; uygulama yeniden açılınca kart \"yapılmış olabilir\" diye işaretlenir.")
            return
        }
        do {
            let kept = try undo.finish(entryID)
            if kept == nil, let (b2, c2) = cardIndex(bubbleID, cardID) { bubbles[b2].cards[c2].journalID = nil }
        } catch {
            notice("Geri alma kaydı güncellenemedi; bu kart için Geri al çalışmayabilir.")
        }
    }




    private func recoverInterruptedRuns() {
        guard let undo else { return }
        if let problem = undo.loadProblem { chatNotice = problem }
        let cut = undo.interruptedRuns()
        guard !cut.isEmpty, chatsProblem == nil, !isRehearsal else { return }
        saveChats()
        var marked = 0
        for run in cut {
            if chats.interruptCard(run.card, journalID: run.journal) { marked += 1 }
        }
        showCurrentChat()
        guard saveChats() else { return }
        do { try undo.settleInterrupted() } catch { chatNotice = CoachUndo.Failure.notSaved.text }
        if marked > 0 {
            chatNotice = "Uygulama bir kart yapılırken kapanmıştı; o kart yapılmış olabilir (kartta yazıyor). Kontrol et, gerekirse elle düzelt."
        }
    }


    func dismissCard(_ bubbleID: UUID, card cardID: UUID) {
        guard !runningCards.contains(cardID), let (b, c) = cardIndex(bubbleID, cardID) else { return }
        bubbles[b].cards[c].dismiss()
    }



    func undoCard(_ bubbleID: UUID, card cardID: UUID) {
        guard let (b, c) = cardIndex(bubbleID, cardID), let undo, !bubbles[b].cards[c].undone,
              let id = bubbles[b].cards[c].journalID else { return }
        let left = undo.undo(id)
        bubbles[b].cards[c].undone = left == nil
        bubbles[b].cards[c].undoNote = left ?? "Geri alındı."


        if left != nil, !undo.has(id) { bubbles[b].cards[c].journalID = nil }
    }


    func canUndo(_ card: CoachActionCard) -> Bool {
        guard let undo, let id = card.journalID, !card.undone else { return false }
        return undo.has(id)
    }


    func dayApplied(_ bubbleID: UUID) {
        guard let b = bubbles.firstIndex(where: { $0.id == bubbleID }) else { return }
        bubbles[b].dayApplied = true
    }


    func acceptSuggestion(_ bubbleID: UUID, index: Int, add: (CoachSuggestion) -> Bool) {
        guard let b = bubbles.firstIndex(where: { $0.id == bubbleID }),
              bubbles[b].suggestions.indices.contains(index), !bubbles[b].accepted.contains(index) else { return }
        if add(bubbles[b].suggestions[index]) {
            bubbles[b].accepted.insert(index)
            suggestionMessage = nil
        } else {
            suggestionMessage = "Öneri plana eklenemedi; tekrar dene."
        }
    }



    @discardableResult
    func acceptMeal(_ bubbleID: UUID, index: Int, edited meal: CoachMeal, add: (CoachMeal, UUID) -> Bool) -> Bool {
        guard let b = bubbles.firstIndex(where: { $0.id == bubbleID }),
              bubbles[b].meals.indices.contains(index), bubbles[b].mealIDs.indices.contains(index),
              !bubbles[b].mealsAdded.contains(index) else { return false }


        guard CoachMeal.kcalRange.contains(meal.kcal), CoachMeal.proteinRange.contains(meal.protein) else {
            suggestionMessage = "Koçun hesabı makul aralığın dışında; kaydedilmedi. Ona yediğini daha açık yaz."
            return false
        }
        if add(meal, bubbles[b].mealIDs[index]) {
            bubbles[b].mealsAdded.insert(index)
            suggestionMessage = nil
            return true
        }
        suggestionMessage = "Öğün beslenmeye eklenemedi; tekrar dene."
        return false
    }


    func clear() {
        guard !isSending, pending == nil, runningCards.isEmpty else { return }
        if let id = chats.currentID { chats.delete(id) }
        chats.newConversation(now: Date())
        showCurrentChat()
    }

    #if AYUMI_SHOTS

    func showShot() {
        bubbles = []
        outbox = CoachOutbox()
        if ShotRoute.name == "koc-bekleyen" {
            let sent = UUID(), offline = UUID()
            outbox.add("Örnek: bugün 45 dk bateri çaldım.", id: sent, chat: chats.currentID)
            _ = outbox.takeNext(chat: chats.currentID)
            outbox.fail(sent, reason: Self.describe(.lost), mayHaveArrived: true)
            outbox.add("Örnek: yarın için plan yap.", id: offline, chat: chats.currentID)
            return
        }
        bubbles.append(Bubble(fromCoach: false, text: "Bugün evdeyim, 5 saat ders istiyorum."))
        if ShotRoute.name == "koc-yaziyor" {
            isSending = true
            liveReply = "## Bugün\nÖnce **spor**, sonra ders. Telefonu başka odaya bırak; ilk blok uzun, aralar on dak"
            outbox.add("Örnek: bir de akşam yemeğini unutma.", id: UUID(), chat: chats.currentID)
            return
        }
        let long = ShotRoute.name != "koc-plan"
        var answer = Bubble(fromCoach: true, text: !long ? "Planın hazır." : "## Bugün\nÖnce **spor**, sonra ders.\n\n| Bölüm | Süre |\n|---|---|\n| Sabah | 2 sa |\n| Akşam | 3 sa |\n\n- Telefon başka odada\n- Aralar 10 dk")
        answer.ownerText = "Bugün evdeyim, 5 saat ders istiyorum."
        answer.day = try? JSONDecoder().decode(DayIntent.self, from: Data(#"{"studyMinutes":300,"studyQuote":"5 saat ders","energy":"normal","fixed":[],"tasks":[],"postpone":[],"resize":[],"place":"ev"}"#.utf8))
        bubbles.append(answer)
        outbox.add("Örnek: bir de akşam yemeğini unutma.", id: UUID(), chat: chats.currentID)
    }
    #endif





    var canSwitchChats: Bool { !isSending && pending == nil && !isRehearsal }

    func newChat() {
        guard canSwitchChats, runningCards.isEmpty else { return }

        if chatSpaceLow, !(chats.current?.messages.isEmpty ?? false) {
            chatNotice = "Sohbet alanı doldu; yeni sohbet için önce Sohbetler'den eski bir sohbeti sil."
            return
        }
        guard chats.newConversation(now: Date()) else {
            chatNotice = "\(CoachChatLog.maxConversations) sohbet doldu; yeni sohbet için önce Sohbetler'den birini sil."
            return
        }
        chatNotice = nil

        lessonMode = false
        showCurrentChat()
    }

    func openChat(_ id: UUID) {
        guard canSwitchChats, runningCards.isEmpty, chats.open(id) else { return }
        showCurrentChat()
    }

    func deleteChat(_ id: UUID) {

        guard canSwitchChats, runningCards.isEmpty || id != chats.currentID else { return }
        chats.delete(id)
        if chats.currentID == nil { chats.newConversation(now: Date()) }
        showCurrentChat()
    }


    var chatNotice: String?

    private static var chatsURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("coach-chats.json")
    }

    private func loadChats() {
        guard !isRehearsal, let url = Self.chatsURL else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                chats = try CoachChatLog.decode(try Data(contentsOf: url))
            } catch CoachChatLog.Problem.newerSchema {
                chatsProblem = "Sohbetler uygulamanın daha yeni bir sürümüyle kaydedilmiş; bu cihazdaki uygulamayı güncelle. Eski sohbetlere dokunulmadı, yeni mesajlar kaydedilmiyor."
                return
            } catch {
                chatsProblem = "Kayıtlı sohbetler okunamadı; dosyaya dokunulmadı, yeni mesajlar kaydedilmiyor."
                return
            }
        }
        if chats.current == nil {

            if chats.isFull, let recent = chats.byRecent.first { _ = chats.open(recent.id) }
            else { chats.newConversation(now: Date()) }
        }
        showCurrentChat()
    }


    private func showCurrentChat() {
        restoringChats = true
        defer { restoringChats = false; saveChats() }

        if modesChat != chats.currentID {
            modesChat = chats.currentID
            lessonMode = false
        }
        guard let c = chats.current else { bubbles = []; historyStart = 0; return }
        bubbles = c.messages.map { Self.bubble($0) }
        historyStart = min(c.historyStart, bubbles.count)
    }



    private var chatBytes = 0
    var chatSpaceLow: Bool { chatBytes * 10 >= CoachChatLog.maxEncodedBytes * 8 }


    @discardableResult
    private func saveChats() -> Bool {
        chatIsSaved = writeChats()
        return chatIsSaved
    }

    @ObservationIgnored private var chatIsSaved = true

    private func writeChats() -> Bool {
        guard !restoringChats, !isRehearsal, chatsProblem == nil, let url = Self.chatsURL else { return false }
        chats.setCurrentMessages(bubbles.map { Self.message($0) }, historyStart: historyStart, now: Date())
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try chats.encoded()
            guard CoachDisk.allows("sohbet") else { return false }
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            #else
            try data.write(to: url, options: .atomic)
            #endif
            chatBytes = data.count
            if chatSpaceLow {
                chatNotice = "Sohbet alanının çoğu doldu; Sohbetler'den eski sohbetleri silersen yeni mesajlar kaydedilmeye devam eder."
            } else if chatNotice?.hasPrefix("Sohbet alan") == true || chatNotice?.hasPrefix("Sohbet bu cihaza") == true {
                chatNotice = nil
            }
            return true
        } catch CoachChatLog.Problem.tooLarge {
            chatBytes = CoachChatLog.maxEncodedBytes
            chatNotice = "Sohbet alanı doldu; son mesajlar kaydedilmiyor. Sohbetler'den eski bir sohbeti sil, sonra yazmaya devam et."
        } catch {
            chatNotice = "Sohbet bu cihaza kaydedilemedi; uygulama kapanınca bu sohbet kaybolabilir."
        }
        return false
    }






    func chatSyncRead() -> SyncLocalRead {
        if isRehearsal { return .busy("Prova açık.") }
        if let chatsProblem { return .unreadable(chatsProblem) }
        if isSending || pending != nil { return .busy("Koça giden bir istek var; cevap gelince eşitlenir.") }
        if !runningCards.isEmpty { return .busy("Bir kart yapılıyor; bitince eşitlenir.") }
        do {
            let log = chats
            guard let data = try SyncModules.fitted(schemaVersion: CoachChatLog.schemaVersion, { try log.syncCopy(maxBytes: $0) })
            else { return .missing }
            return .document(SyncDocument(schemaVersion: CoachChatLog.schemaVersion, payload: data))
        } catch {
            return .unreadable("Sohbetler eşitleme için okunamadı; bu cihazda olduğu gibi duruyor.")
        }
    }







    func joinSyncedChats(_ document: SyncDocument, preferringOther: Bool,
                         setAside: (SyncDocument) -> Bool = { _ in false }) -> String? {
        guard !isRehearsal, chatsProblem == nil, let url = Self.chatsURL else {
            return "Bu cihazdaki sohbet dosyası okunamıyor; öteki cihazın sohbetleri alınmadı."
        }
        guard !isSending, pending == nil else { return "Koça giden bir istek var; sohbetler cevap gelince birleşir." }
        guard runningCards.isEmpty else { return "Bir kart yapılıyor; sohbetler kart bitince birleşir." }
        do {
            let theirs = try CoachChatLog.decode(document.payload)
            let joined = preferringOther
                ? try chats.joinedChoosing(theirs) { whole in
                    guard let data = try? whole.encoded() else { return false }
                    return setAside(SyncDocument(schemaVersion: CoachChatLog.schemaVersion, payload: data))
                }
                : try chats.merged(with: theirs)
            let data = try joined.encoded()
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            #else
            try data.write(to: url, options: .atomic)
            #endif
            chats = joined
            chatBytes = data.count
            showCurrentChat()
            return nil
        } catch CoachChatLog.Problem.conflict {
            return "Bir sohbet mesajı iki cihazda farklı görünüyor; birleştirilmedi, iki taraf da duruyor."
        } catch CoachChatLog.Problem.tooLarge {
            return "Birleşen sohbetler bu cihazın sohbet alanına sığmıyor; eski bir sohbeti silince yeniden denenir."
        } catch {
            return "Öteki cihazın sohbetleri okunamadı ya da bu cihaza yazılamadı; alınmadı."
        }
    }

    private static func message(_ b: Bubble) -> CoachChatLog.Message {
        var day: JSONValue?
        if let intent = b.day, let data = try? JSONEncoder().encode(intent) {
            day = try? JSONDecoder().decode(JSONValue.self, from: data)
        }
        var m = CoachChatLog.Message(
            id: b.id, createdAt: b.receivedAt, fromCoach: b.fromCoach, text: b.text, isNote: b.note != nil,
            ownerText: b.ownerText, suggestions: b.suggestions, accepted: b.accepted.sorted(),
            meals: b.meals, mealIDs: b.mealIDs, mealsAdded: b.mealsAdded.sorted(), day: day, dayApplied: b.dayApplied,
            learned: b.learned.map { .init(noteID: $0.noteID, text: $0.text, undone: $0.undone) },
            commands: b.legacy?.commands ?? [], commandsDay: b.legacy?.commandsDay,
            commandResults: b.legacy?.commandResults, commandsDismissed: b.legacy?.commandsDismissed ?? false)
        m.setCards(b.cards)
        m.answers = b.answers
        return m
    }

    private static func bubble(_ m: CoachChatLog.Message) -> Bubble {
        var b = Bubble(fromCoach: m.fromCoach, text: m.text, note: m.isNote ? m.text : nil)
        b.id = m.id
        b.suggestions = m.suggestions
        b.accepted = Set(m.accepted)
        b.meals = m.meals
        b.mealIDs = m.mealIDs
        b.mealsAdded = Set(m.mealsAdded)
        b.day = m.day.flatMap { dayIntent($0) }
        b.dayApplied = m.dayApplied
        b.receivedAt = m.createdAt
        b.ownerText = m.ownerText
        b.answers = m.answers
        b.learned = m.learned.map { Learned(noteID: $0.noteID, text: $0.text, undone: $0.undone) }


        b.cards = m.cards.map { card -> CoachActionCard in
            var c = card
            c.untickBigSteps()
            return c
        }
        if m.hasLegacyCommands { b.legacy = m }
        return b
    }

    private func notice(_ text: String) {
        bubbles.append(Bubble(fromCoach: true, text: text, note: text))
    }

    static func describe(_ error: CoachCallError) -> String {
        switch error {
        case .gateClosed: return "Yapay zekâ henüz kapalı; hiçbir şey gönderilmedi. Açılması için gerekenler yukarıda yazıyor."
        case .noKey: return "Önce API anahtarını panodan yapıştır."
        case .ledgerUnavailable: return "Bütçe defteri okunamadı ya da kaydedilemedi; güvenlik için hiçbir şey gönderilmedi."
        case .ledgerUnsavedAfterSend:
            return "İstek gönderildi ama bütçe defteri kaydedilemedi; ücret oluşmuş olabilir. Koç güvenlik için kapandı. Uygulamayı kapatıp aç, sonra sonucu belli olmayan isteği faturana göre kapat."
        case .budget(.busy): return "Önceki isteğin sonucu belli değil. Ayarlardan kontrol edip kapat."
        case .budget(.overBudget(let left, let need)):
            return "Bu ayın bütçesi yetmiyor (kalan \(left), bu istek için en fazla \(need) ayrılır)."
        case .budget: return "Bütçe defteri bu isteği kabul etmedi."
        case .notSent: return "İnternet yok; istek gönderilmedi, ücret yok."
        case .lost: return "Bağlantı koptu. Ücretlendirilmiş olabilir; tutar ayrılmış olarak duruyor."
        case .refused: return "Koç bu isteğe cevap vermedi. Farklı sorabilirsin."
        case .rejected(let status, _):
            return status == 401 ? "Anahtar geçersiz görünüyor; ücret yok." : "İstek kabul edilmedi (\(status)); ücret yok."
        case .uncertain(let status):
            return "Sunucu meşgul ya da hata verdi (\(status)). Ücret belirsiz; tutar ayrılmış duruyor, ayarlardan kontrol et."
        case .unreadable: return "Cevap geldi ama ücreti doğrulanamadı; tutar ayrılmış duruyor. Yapay zekâ ayarlarından kontrol et."
        case .nothingToShow(let cost, _, 0):
            return "Koç aradı ama cevabını yazamadan durdu. Ücreti \(cost), bütçeye yazıldı."
        case .nothingToShow(let cost, let cut, let tokens):
            return cut ? "Koç'un cevap sınırı daha yazmaya başlamadan doldu (\(tokens) belirteç). Ücreti \(cost), bütçeye yazıldı. Daha kısa bir istekle ya da başka modelle dene."
                : "Koç boş cevap verdi (\(tokens) belirteç). Ücreti \(cost), bütçeye yazıldı."
        case .costAboveReservation(let cost):
            return "Cevap isteğin sınırlarını aştı (bildirilen ücret \(cost)); ücret ayrılmış sayıldı, cevap kullanılmadı. Faturayı kontrol edip ayarlardan kapatana kadar ücretli istek gönderilmez."
        }
    }
}





@MainActor
@Observable
final class AppIssueStore {
    static let liveKey = "coach.appIssues"
    private let defaultsKey: String?
    private(set) var list: AppIssueList


    init(defaultsKey: String?) {
        self.defaultsKey = defaultsKey
        if let defaultsKey, let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode(AppIssueList.self, from: data) {
            list = saved
        } else {
            list = AppIssueList()
        }
    }

    var items: [AppIssueList.Item] { list.newestFirst }

    func add(_ texts: [String]) {
        var copy = list
        guard copy.add(texts, at: Date()) > 0 else { return }
        list = copy
        save()
    }

    func remove(_ id: UUID) {
        list.remove(id)
        save()
    }

    private func save() {
        guard let defaultsKey, let data = try? JSONEncoder().encode(list) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
    }
}



final class LiveReply: @unchecked Sendable {
    private let lock = NSLock()
    private var reader: CoachReplyReader?
    private var text = ""
    private var first: Date?
    private var waiting = false
    private var stopped = false
    private let show: @MainActor (String, Date) -> Void

    init(isPlain: Bool, show: @escaping @MainActor (String, Date) -> Void) {
        reader = isPlain ? nil : CoachReplyReader()
        self.show = show
    }

    func add(_ raw: String) {
        lock.lock()
        let words = reader?.take(raw) ?? raw
        guard !words.isEmpty, !stopped else { lock.unlock(); return }
        text += words
        let isFirst = first == nil
        if isFirst { first = Date() }
        guard !waiting else { lock.unlock(); return }
        waiting = true
        lock.unlock()
        Task { @MainActor in
            if !isFirst { try? await Task.sleep(nanoseconds: 100_000_000) }
            if let (text, first) = self.taken() { self.show(text, first) }
        }
    }

    func stop() -> String {
        lock.lock()
        defer { lock.unlock() }
        stopped = true
        return text
    }

    private func taken() -> (String, Date)? {
        lock.lock()
        defer { lock.unlock() }
        waiting = false
        guard !stopped, let first else { return nil }
        return (text, first)
    }
}
