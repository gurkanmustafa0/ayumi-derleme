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
#if canImport(LifeDomain)
import LifeDomain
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

        var selfStart = false

        var day: DayIntent? = nil
        var dayApplied = false

        var excludedStudyDate: String?
        var excludedActivities: CoachChatLog.ActivityExclusion?
        var exclusionOrigin: Date?
        var hasExclusion: Bool { excludedStudyDate != nil || excludedActivities != nil }

        mutating func storeExclusions(_ scope: DayIntent?) {
            guard let scope, let date = scope.forDate else { return }
            if scope.studyMinutes == 0 { excludedStudyDate = date }
            if scope.workout == "hayir" || scope.drums == "hayir" {
                excludedActivities = .init(date: date, workout: scope.workout == "hayir", drums: scope.drums == "hayir")
            }
        }

        func refusalScope(on day: LocalDay, at time: Date) -> DayIntent? {
            let origin = exclusionOrigin ?? receivedAt
            guard origin <= receivedAt, receivedAt <= time, time.timeIntervalSince(origin) <= 1800,
                  (try? LocalDay(planningDayContaining: origin, in: .current)) == day,
                  let date = excludedStudyDate ?? excludedActivities?.date,
                  date == day.description || date == (try? day.adding(days: 1))?.description else { return nil }
            var scope = DayIntent()
            scope.forDate = date
            if excludedStudyDate != nil { scope.studyMinutes = 0 }
            if excludedActivities?.workout == true { scope.workout = "hayir" }
            if excludedActivities?.drums == true { scope.drums = "hayir" }
            return scope
        }
        func matchesPendingPlan(_ shown: Bubble) -> Bool {
            fromCoach && shown.fromCoach && id == shown.id && receivedAt == shown.receivedAt
                && ownerText == shown.ownerText && day != nil && day == shown.day
                && !dayApplied && !shown.dayApplied
        }





        func mealNeedsHisWord(_ index: Int) -> Bool {
            meals.indices.contains(index) && !ownerText.isEmpty && !CoachTurn(ownerText).saysEaten(meals[index].title, among: meals.count)
        }



        func cameToday(at now: Date) -> Bool {
            guard let today = try? LocalDay(planningDayContaining: now, in: .current) else { return false }
            return (try? LocalDay(planningDayContaining: receivedAt, in: .current)) == today
        }

        func permitsCurrentEntries(at now: Date) -> Bool {
            guard let today = try? LocalDay(planningDayContaining: now, in: .current) else { return false }
            return permitsCurrentEntries(on: today)
        }

        func permitsCurrentEntries(on today: LocalDay) -> Bool {
            guard (try? LocalDay(planningDayContaining: receivedAt, in: .current)) == today else { return false }
            do { return try (day ?? DayIntent()).laterDay(saidOn: today, ownerText: ownerText) == nil }
            catch { return false }
        }


        var receivedAt = Date()
        var ownerText = ""

        var learned: [Learned] = []


        var cards: [CoachActionCard] = []


        var legacy: CoachChatLog.Message? = nil
        var note: String? = nil


        var appIssues: [String] = []


        var webOffer: String? = nil

        var answers: UUID? = nil


        var charts: [String: [String]] = [:]

        var chartConflicts: [String] = []



        private static let interruption = "\n\n(Cevabın alınabilen kısmı. Ücret doğrulanamadı; hiçbir plan veya işlem uygulanmadı. Yeniden yazmak yeni bir ücretli istek olur.)"

        static func interruptedText(_ words: String) -> String {
            var kept = String(words.prefix(CoachChatLog.maxTextLength - interruption.count))
            if kept.last == "\r" { kept.removeLast() }
            return kept + interruption
        }

        var interruptedWords: String? {
            guard fromCoach, note != nil, text.hasSuffix(Self.interruption) else { return nil }
            return String(text.dropLast(Self.interruption.count))
        }
    }


    struct Learned: Equatable {
        let noteID: UUID
        let text: String
        var undone = false
    }



    var learn: (String, String?, UUID, Date) -> CoachNoteOutcome = { _, _, _, _ in .notKept }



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
    let faults: CoachFaultCounts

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


    struct ComposerDrafts {
        private var values: [UUID?: String] = [:]
        subscript(chat: UUID?) -> String {
            get { values[chat] ?? "" }
            set { values[chat] = newValue.isEmpty ? nil : newValue }
        }
        mutating func discard(_ deleted: [UUID]) {
            for id in deleted { values.removeValue(forKey: id) }
        }
    }


    struct PhotoSelection {
        private(set) var id: UUID?
        private var chat: UUID?
        private(set) var loading = false

        mutating func begin(in chat: UUID) -> UUID {
            let token = UUID()
            id = token
            self.chat = chat
            loading = true
            return token
        }

        mutating func finish(_ token: UUID, in current: UUID?) -> Bool {
            guard loading, id == token, chat == current else { return false }
            loading = false
            return true
        }

        func ready(in current: UUID?) -> Bool { id != nil && !loading && chat == current }
    }





    var lookSource: @MainActor () -> CoachLook.Source? = { nil }

    struct PendingSend: Identifiable {
        let id = UUID()
        let preparedDay = try? LocalDay(planningDayContaining: Date(), in: .current)
        let request: ClaudeRequest

        let ownerWords: String

        let dataShown: String

        let maxCost: Money

        let webLine: String?

        var readOnly = false
        var learnedAtPreparation: String?
        var withdrawnAtPreparation: String?
        var learningPaused = false
        var requiresApproval = false
        var hasPhoto = false
        var profileAtPreparation: [String] = []


        var safetyHold = false

        var importOnly = false
        var sourceDraftID: UUID?
        var queueSeconds: Double?
        var preparationSeconds: Double = 0
    }






    private var readOnlyChats: Set<UUID?> = []
    var readOnlySession: Bool { readOnlyChats.contains(chats.currentID) }



    static let outboxKey = "coach.outbox"
    static let timingKey = "coach.timings"




    static let cancelHoldKey = "coach.queue.cancelHolds"
    private static var cancelHolds: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: cancelHoldKey) ?? []) }
        set {
            if newValue.isEmpty { UserDefaults.standard.removeObject(forKey: cancelHoldKey) }
            else { UserDefaults.standard.set(newValue.sorted(), forKey: cancelHoldKey) }
        }
    }
    private static let cancellationWarning = "İptal kaydedilemedi. Uygulamayı yeniden açmadan önce İptal’e tekrar dokun. Eski kuyrukta bu mesaj hâlâ bekliyor olabilir."

    private(set) var outbox: CoachOutbox {
        didSet { outboxSaved = saveOutbox() }
    }


    @ObservationIgnored private var outboxSaved = true


    private(set) var outboxProblem: String?
    @ObservationIgnored private var outboxBytes: Data?
    @ObservationIgnored private var unreadableOutbox = false
    static var outboxURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent("coach-outbox.json")
    }

    private static func readOutboxBytes() throws -> Data? {
        guard let url = outboxURL else { throw CocoaError(.fileReadUnknown) }
        do { return try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {

            let defaults = UserDefaults.standard
            guard defaults.object(forKey: outboxKey) != nil else { return nil }
            guard let data = defaults.data(forKey: outboxKey) else { throw CocoaError(.fileReadCorruptFile) }
            return data
        }
    }



    @ObservationIgnored private var peerAttempt: UUID?
    private var peerIsSending: Bool {
        guard let peerAttempt else { return false }
        return Self.liveAttempts.contains(peerAttempt)
    }

    private func saveOutbox() -> Bool {
        if isRehearsal { return true }
        guard !unreadableOutbox else { return false }
        if peerIsSending, CoachReplyStore.busy || outbox.items.contains(where: { $0.attemptID == peerAttempt }) {
            outboxProblem = "Başka bir pencerede mesaj gönderiliyor. Sırayı o pencereden yönet."
            return false
        }
        do {
            guard CoachDisk.allows("kuyruk"), let url = Self.outboxURL,
                  try Self.readOutboxBytes() == outboxBytes else { throw CocoaError(.fileWriteUnknown) }
            let data = try JSONEncoder().encode(outbox)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            #else
            try data.write(to: url, options: .atomic)
            #endif
            outboxBytes = data
            if !Self.cancelHolds.isEmpty {
                Self.cancelHolds.subtract(outbox.handled.map(\.uuidString))
            }
            UserDefaults.standard.removeObject(forKey: Self.outboxKey)
            outboxProblem = nil
            return true
        } catch {
            outboxProblem = "Kuyruk kaydedilemedi veya başka bir pencerede değişti. Uygulamayı yeniden açıp mesajları kontrol et."
            return false
        }
    }

    @ObservationIgnored var liveContext: (() -> CoachContext)?

    @ObservationIgnored var chartRecords: ((CoachVisual.Request) -> CoachVisual.Chart?)?
    @ObservationIgnored var chatLearningAllowed: () -> Bool = { true }


    @ObservationIgnored var preparationProfile: (() -> (lines: [String], learningAllowed: Bool)?)?
    @ObservationIgnored var currentProfile: (() -> [String]?)?

    private(set) var awaitingProfile = false
    private func profileStatus(_ item: PendingSend, arrived: Bool = false) -> Bool? {
        guard !isRehearsal, let currentProfile else { return true }





        if let learnedWithdrawn {
            guard let now = learnedWithdrawn() else { return nil }
            if now != item.withdrawnAtPreparation { return false }
        }
        if !arrived, let learnedSent {
            guard let now = learnedSent() else { return nil }
            if now != item.learnedAtPreparation { return false }
        }
        guard let lines = currentProfile() else { return nil }
        if item.request.web != nil {
            return Set(item.profileAtPreparation).isSubset(of: Set(lines))
        }
        return lines == item.profileAtPreparation
    }




    private func lookNow() -> CoachLook.Source? {
        guard let source = lookSource() else { return nil }
        guard var book = source as? CoachDayBook, chatsProblem == nil else { return source }
        let talks = chats.lookTalks()
        if !talks.isEmpty { book.talks = talks }
        return book
    }

    private func lookStands(_ was: CoachLook.Source?) -> Bool {
        guard let was else { return true }
        guard let now = lookNow() else { return false }
        if let a = was as? CoachDayBook { return (now as? CoachDayBook) == a }
        return now.topics == was.topics
    }

    private func permitsTurn(_ reading: CoachLook.Source?, _ item: PendingSend, generation: Int, day: LocalDay, key: String?, replyID: UUID,
                             expectedLedger: AIBudgetLedger) -> Bool {
        lookStands(reading) && permitsTransport(item, generation: generation, day: day, key: key, replyID: replyID, expectedLedger: expectedLedger)
    }

    private func permitsTransport(_ item: PendingSend, generation: Int, day: LocalDay, key: String?, replyID: UUID, expectedLedger: AIBudgetLedger) -> Bool {
        guard chatSnapshotIsCurrent() else { return false }
        guard isRehearsal || (hasKey && key != nil && CoachVault.apiKey() == key) else { return false }
        if !isRehearsal {
            if (item.hasPhoto || leavingID != nil || item.request.web != nil) && queuePath != .available { return false }


            if let id = leavingID {
                guard !Self.cancelHolds.contains(id.uuidString),
                      let row = outbox.items.first(where: { $0.id == id }),
                      row.phase == .sending, row.attemptID != nil, row.previewOnly != true,
                      row.chat == chats.currentID, let snapshot = outboxBytes,
                      (try? Self.readOutboxBytes()) == snapshot,

                      row.isStillItsDay(now: Date(), zone: .current) else { return false }
            }
        }
        if !isRehearsal, !CoachReplyStore.owns(replyID) {
            guard !CoachReplyStore.busy, case .loaded(let saved) = CoachVault.ledger(),
                  saved == expectedLedger else { return false }
        }
        guard gate.isOpen && generation == notesGeneration &&
            (try? LocalDay(planningDayContaining: Date(), in: .current)) == day &&
            profileStatus(item) == true else { return false }






        if let row = leavingID.flatMap({ id in outbox.items.first { $0.id == id } }), row.selfStart == true {






            if countedCheckIn?.row == row.id {
                return false
            } else {
                guard let due = checkIn?(), !askBeforeSend, !ownerIsTyping,
                      row.enqueuedAt.map({ abs(Date().timeIntervalSince($0)) < 60 }) == true,
                      CoachSelfStart.message(noticed: due.noticed) == row.text, due.left() else { return false }
                countedCheckIn = (row.id, due.back)
            }
        }



        return isRehearsal || CoachReplyStore.claim(replyID)
    }


    @ObservationIgnored private var leavingID: UUID?

    private static var liveAttempts: Set<UUID> = []

    private(set) var timings: [CoachTiming] {
        didSet { if !isRehearsal { UserDefaults.standard.set(try? JSONEncoder().encode(timings), forKey: Self.timingKey) } }
    }


    private func queuedDelivery(for text: String) -> CoachOutbox.Delivery {
        guard task(for: text) == .lesson else { return .chat }
        return CoachPrompt.looksLikeWeb(text) ? .webLesson : .lesson
    }




    private var queuedPlanDay: String? {
        guard let leavingID else { return nil }
        return outbox.items.first { $0.id == leavingID }?.planDay
    }






    struct CheckIn { let id: String; let noticed: String; let left: () -> Bool; let back: () -> Void }

    @ObservationIgnored private var countedCheckIn: (row: UUID, back: () -> Void)?



    @ObservationIgnored var checkIn: (() -> CheckIn?)?



    @ObservationIgnored var learnedSent: (() -> String?)?



    @ObservationIgnored var learnedWithdrawn: (() -> String?)?
    nonisolated static let noWithdrawal = "-"

    @ObservationIgnored var ownerIsTyping = false

    private var queuedSelfStart: Bool {
        guard let leavingID else { return false }
        return outbox.items.first { $0.id == leavingID }?.selfStart == true
    }




    private func dropWaitingSelfStarts() {
        let stale = outbox.items.filter { $0.selfStart == true && $0.phase != .sending && $0.mayHaveArrived != true }
        guard !stale.isEmpty, !peerIsSending else { return }
        let before = outbox
        for row in stale { _ = outbox.cancel(row.id) }
        if !outboxSaved { outbox = before }
    }







    func startCheckIn(typing: Bool) {
        dropWaitingSelfStarts()
        ownerIsTyping = typing
        guard !isRehearsal, !typing, !askBeforeSend, queuePath == .available, !awaitingProfile, unknownEntries.isEmpty,
              draftHandoff.waitingFor == nil, gate.isOpen, ledger != nil, liveContext != nil, !isSending, pending == nil,
              !lessonMode, !readOnlySession, !unreadableOutbox, !peerIsSending, outbox.items.isEmpty, visibleDraft == nil,
              bubbles.last.map({ Date().timeIntervalSince($0.receivedAt) >= 30 * 60 }) ?? true,
              let due = checkIn?() else { return }
        _ = submit(CoachSelfStart.message(noticed: due.noticed), id: UUID(), selfStart: true)
        dropWaitingSelfStarts()
    }

    func submit(_ text: String, id: UUID, planDay: LocalDay? = nil, selfStart: Bool = false) -> Bool {
        guard chatSnapshotIsCurrent() else { return false }
        guard gate.isOpen, ledger != nil else { notice(Self.describe(gate.isOpen ? .ledgerUnavailable : .gateClosed(gate.missing))); return false }
        guard !unreadableOutbox else { return false }
        guard !peerIsSending else {
            outboxProblem = "Başka bir pencerede mesaj gönderiliyor. Sırayı o pencereden yönet."
            return false
        }
        let before = outbox



        let previous = outbox.items.last { $0.chat == chats.currentID && $0.delivery != .webLesson && $0.modeSuperseded != true }
        let protected = previous?.readOnlyAtEnqueue ?? readOnlySession

        let own = selfStart
        let trial = own ? protected : CoachReadOnlySession.next(current: protected, ownerText: text)
        let delivery: CoachOutbox.Delivery = planDay == nil && !own ? queuedDelivery(for: text.trimmingCharacters(in: .whitespacesAndNewlines)) : .chat
        let saidBefore: [String] = bubbles.filter { !$0.fromCoach && $0.note == nil }.map(\.text)
            + outbox.items.filter { $0.chat == chats.currentID }.map(\.text)
        guard outbox.add(text, id: id, chat: chats.currentID, readOnly: trial, delivery: delivery,
                         exitsTrial: protected && !trial && delivery != .webLesson,
                         learningPaused: planDay != nil || own || (!isRehearsal && !chatLearningAllowed()), planDay: planDay?.description,
                         safetyHold: !own && !CoachStance.read(text, after: saidBefore).allowsPlan, selfStart: own) else {
            if own { return false }
            if outbox.items.count >= CoachOutbox.limit { notice("Sırada \(CoachOutbox.limit) mesaj var; biri gidince yaz.") }
            return false
        }
        guard outboxSaved else {
            outbox = before
            return false
        }
        sendNextQueued()
        return true
    }

    func cancelQueued(_ id: UUID) {
        if peerIsSending, CoachReplyStore.busy || !outbox.items.contains(where: { $0.id == id && $0.attemptID == peerAttempt }) {
            outboxProblem = "Başka bir pencerede mesaj gönderiliyor. Sırayı o pencereden yönet."
            return
        }
        let before = outbox
        guard outbox.cancel(id) else { return }
        if draftHandoff.messageID == id { draftHandoff.clear() }
        guard outboxSaved else {
            var held = before
            held.fail(id, reason: "İptal kaydedilemedi. İptal’e yeniden dokun.", mayHaveArrived: before.items.first { $0.id == id }?.mayHaveArrived == true)
            outbox = held
            if outboxSaved { return }
            if !isRehearsal { Self.cancelHolds.insert(id.uuidString) }
            outboxProblem = Self.cancellationWarning
            return
        }
        sendNextQueued()
    }
    private static let recoveryWarning = "Kayıtlı yanıtlar okunamadı. Mesajlar korundu. Cihazın kilidini açıp tekrar kontrol et."

    private static let receiptWarning = "Kayıtlı yanıtın bütçe kaydı doğrulanamadı. Yanıt korundu. Yeniden göndermeden kayıtları kontrol et."




    struct ReceiptDifference: Equatable {
        let bill: CoachBill
        let recorded: AIBudgetLedger.Entry
    }
    private(set) var receiptDifferences: [ReceiptDifference] = []

    private func reconcileRecoveredBills(_ kept: [CoachKeptReply], reviewed: [ReceiptDifference]) -> Bool {
        receiptDifferences = []
        guard !kept.isEmpty else { return true }
        guard case .loaded(let latest) = CoachVault.ledger() else { return false }
        var copy = latest
        copy.recoverAfterRestart()
        for reply in kept { copy.settle(kept: reply.bills) }


        let differences = kept.flatMap(\.bills).compactMap { bill -> ReceiptDifference? in
            guard let entry = copy.entries.first(where: { $0.operationID == bill.operationID }),
                  entry.state == .settled, entry.actual?.kurus != bill.kurus else { return nil }
            return ReceiptDifference(bill: bill, recorded: entry)
        }
        if !differences.isEmpty && differences != reviewed {
            receiptDifferences = differences
            return false
        }
        if copy != latest && !CoachVault.saveLedger(copy, .live) { return false }
        ledger = copy
        ledgerStart = .open(copy)
        return true
    }

    private func checkedRecovery() -> CoachReplyBox? {
        guard let saved = CoachReplyStore.checkedLoad() else {
            chatNotice = Self.recoveryWarning
            awaitingProfile = true
            broughtBack = false
            return nil
        }
        return saved
    }


    func hasKeptReply(for queueID: UUID) -> Bool {
        guard !isRehearsal else { return false }
        guard let saved = checkedRecovery() else { return true }
        return saved.items.contains { $0.turn.queueID == queueID }
    }


    @discardableResult
    func retryQueued(_ id: UUID, knowing: Bool = false, confirmCharge: () -> Void = {}) -> Bool {
        guard ledger != nil, unknownEntries.isEmpty else {
            showSettingsRequested = true
            return false
        }


        guard let item = outbox.items.first(where: { $0.id == id }), item.phase == .failed, item.selfStart != true,
              item.chat == chats.currentID, !peerIsSending, chatSnapshotIsCurrent() else { return false }
        if let attempt = item.attemptID, Self.liveAttempts.contains(attempt) { return false }


        guard !hasQueuedAnswer(item), !hasKeptReply(for: id) else { return false }
        if !knowing, item.mayHaveArrived == true {
            confirmCharge()
            return false
        }
        if let attempt = item.attemptID, bubbles.contains(where: { $0.id == attempt }) {
            removeAttemptCopy(item)
            guard chatIsSaved else { return false }
        }
        let delivery = item.delivery ?? queuedDelivery(for: item.text)
        let before = outbox
        guard outbox.retry(id, knowing: knowing, legacyDelivery: delivery) else { return false }
        guard outboxSaved else {
            outbox = before
            outboxProblem = !isRehearsal && Self.cancelHolds.contains(id.uuidString)
                ? Self.cancellationWarning : "Tekrar deneme kaydedilemedi. Mesaj gönderilmedi. Kuyruğu kontrol et."
            return false
        }
        if !isRehearsal { Self.cancelHolds.remove(id.uuidString) }
        sendNextQueued()
        return true
    }



    enum QueuePath { case checking, offline, available }
    private(set) var queuePath: QueuePath = .available
    func updateQueuePath(_ path: QueuePath) {
        guard !isRehearsal else { return }
        queuePath = path
        if path == .available { sendNextQueued() }
    }

    func sendNextQueued() {
        guard !awaitingProfile, queuePath == .available, unknownEntries.isEmpty else { return }




        if ledger != nil, !peerIsSending, !isSending, pending == nil {

            var closed = outbox
            if closed.closeFailedSelfStart(aheadOf: chats.currentID) {
                let before = outbox
                outbox = closed
                if !outboxSaved { outbox = before; return }
            }
        }
        guard let first = outbox.items.first(where: { $0.chat == chats.currentID }), first.phase == .waiting else { return }
        if !isRehearsal, Self.cancelHolds.contains(first.id.uuidString) {
            outbox.fail(first.id, reason: Self.cancellationWarning, mayHaveArrived: false)
            return
        }


        if first.selfStart == true {
            guard let due = checkIn?(), !askBeforeSend, !ownerIsTyping, !isSending, pending == nil, draftHandoff.waitingFor == nil,
                  first.enqueuedAt.map({ abs(Date().timeIntervalSince($0)) < 60 }) == true,
                  CoachSelfStart.message(noticed: due.noticed) == first.text else {
                dropWaitingSelfStarts()
                return
            }
        }
        guard draftHandoff.waitingFor == nil, gate.isOpen, ledger != nil, liveContext != nil, chatSnapshotIsCurrent() else { return }
        if !isSending, pending == nil, !isRehearsal, !readOnlySession, first.selfStart != true,
           let current = recentCard(at: Date()), visibleDraft?.id != current.id, unavailableDraftID != current.id {
            awaitCardIfQueued(current.id)
            if draftHandoff.waitingFor != nil { return }
        }

        guard !isSending, pending == nil, gate.isOpen, ledger != nil, let liveContext, let next = outbox.takeNext(chat: chats.currentID, awaitingApproval: askBeforeSend) else { return }
        guard outboxSaved else {
            outbox.fail(next.id, reason: "Bu cihaza yazılamadı; gönderilmedi.", mayHaveArrived: false)
            return
        }
        leavingID = next.id
        let contextStarted = Date()
        let task: CoachTask = next.delivery == .chat ? .chat : .lesson
        send(task, text: next.text, context: liveContext(), web: next.delivery == .webLesson,
             readOnly: next.readOnlyAtEnqueue != false, contextStarted: contextStarted)

        if !isSending && pending == nil { failQueued("Gönderilemedi.", mayHaveArrived: false) }
    }



    private func failQueued(_ reason: String, mayHaveArrived: Bool) {
        guard let id = leavingID else { return }
        leavingID = nil
        if let row = outbox.items.first(where: { $0.id == id }) { removeAttemptCopy(row) }
        outbox.fail(id, reason: reason, mayHaveArrived: mayHaveArrived)
        if let counted = countedCheckIn, counted.row == id {
            if !mayHaveArrived, outbox.items.first(where: { $0.id == id })?.mayHaveArrived != true { counted.back() }
            countedCheckIn = nil
        }
        dropWaitingSelfStarts()
    }



    private func removeAttemptCopy(_ row: CoachOutbox.Item) {
        guard row.chat == chats.currentID, let attempt = row.attemptID,
              let index = bubbles.firstIndex(where: {
                  $0.id == attempt && !$0.fromCoach && $0.note == nil && ($0.text == row.text || (row.selfStart == true && $0.selfStart))
              }) else { return }

        restoringChats = true
        bubbles.remove(at: index)
        if index < historyStart { historyStart -= 1 }
        restoringChats = false
        saveChats()
    }


    func endReadOnlySession() {
        guard readOnlySession else { return }
        if outbox.items.contains(where: { $0.chat == chats.currentID }) {
            let before = outbox
            outbox.endTrial(in: chats.currentID)
            guard outboxSaved else {
                outbox = before
                notice("Kuyruk kaydedilemedi. Deneme modu açık kaldı.")
                return
            }
        }
        readOnlyChats.remove(chats.currentID)
        notice("Deneme modu kapandı; koç yeniden not kaydedebilir.")
    }


    func consumePreparedPrompt(context: () -> CoachContext) -> String? {
        guard let text = takePreparedPrompt() else { return nil }
        let immediate = sendPreparedNow
        sendPreparedNow = false
        guard immediate, !isSending, !awaitingProfile, pending == nil, gate.isOpen, ledger != nil else { return text }
        let started = Date()
        send(.chat, text: text, context: context(), contextStarted: started)
        return isSending || pending != nil ? nil : text
    }


    private func updateReadOnlySession(_ ownerWords: String) {
        let was: Bool = readOnlySession
        let now: Bool = CoachReadOnlySession.next(current: was, ownerText: ownerWords)
        guard now != was else { return }
        if now { readOnlyChats.insert(chats.currentID) }
        else { readOnlyChats.remove(chats.currentID) }
        notice(now ? "Deneme modu açık: bu sohbette not, öneri kaydı, kendiliğinden çalışan kart ve arama yok. Bitirmek için \"Deneme bitti\" yaz ya da \"Bitir\"e dokun."
                   : "Deneme modu kapandı; koç yeniden not kaydedebilir.")
    }

    static let approvalKey = "coach.ownerApproved"
    static let prepaidKey = "coach.prepaidConfirmed"
    static let balanceKey = "coach.balanceWithinLimit"
    static let rehearsalPassedKey = "coach.rehearsalPassed"
    static let rehearsalSpecKey = "coach.rehearsalSpec"

    static let rehearsalSpec = 2
    static let rateKey = "coach.kurusPerDollar"
    static let taxKey = "coach.taxPercent"
    static let modelKey = "coach.model"





    struct OvernightPass {
        let answer: UUID
        let target: LocalDay
        let issued: Date
        private(set) var consumed = false

        init(answer: UUID, target: LocalDay, issued: Date) {
            self.answer = answer
            self.target = target
            self.issued = issued
        }

        mutating func take(_ id: UUID, day: LocalDay, now: Date) -> Bool {
            guard !consumed, id == answer else { return false }
            consumed = true
            return day == target && now >= issued && now.timeIntervalSince(issued) <= 30
        }
    }
    @ObservationIgnored private var overnightPass: OvernightPass?

    func consumeOvernightPlan(_ id: UUID, day: LocalDay) -> Bool {
        let now = Date()
        guard overnightPass?.take(id, day: day, now: now) == true,
              !isRehearsal, autoRunSmall, !readOnlySession, !isSending, pending == nil,
              queuePath == .available, runningCards.isEmpty, chatIsSaved, outboxSaved,
              !outbox.items.contains(where: { $0.chat == chats.currentID }),
              let latest = recentCard(at: now), latest.id == id,
              (try? LocalDay(containing: now, in: .current)) == day,
              let source = try? LocalDay(planningDayContaining: now, in: .current),
              (try? source.adding(days: 1)) == day else { return false }
        return chatSnapshotIsCurrent()
    }

    @ObservationIgnored private var visibleDraft: (id: UUID, preview: CoachPlanPreview)?

    @ObservationIgnored private var draftHandoff = CoachDraftHandoff()
    @ObservationIgnored private var unavailableDraftID: UUID?

    private func priorTurn(before words: String, throughAcknowledgements: Bool = false) -> Bubble? {
        let history = bubbles.dropFirst(historyStart)
        guard let sent = history.lastIndex(where: { $0.note == nil }),
              !history[sent].fromCoach, history[sent].text == words else { return nil }
        var end = sent
        while let index = history[..<end].lastIndex(where: { $0.note == nil || $0.hasExclusion }) {
            let previous = history[index]



            guard throughAcknowledgements, previous.fromCoach, previous.day == nil,
                  !previous.hasExclusion, !previous.dayApplied,
                  DayIntent.acknowledges(previous.ownerText),
                  let owner = history[..<index].lastIndex(where: { $0.note == nil || $0.hasExclusion }),
                  !history[owner].fromCoach, history[owner].text == previous.ownerText else { return previous }
            end = owner
        }
        return nil
    }




    private func unresolvedAddition(_ turn: CoachKeptReply.Turn, on day: LocalDay, at now: Date) -> Bool {
        func additive(_ words: String) -> Bool {
            guard let direct = DayIntent.refusalScope(in: words, saidOn: day),
                  !DayIntent.hasExplicitPlanDay(words) else { return false }
            return direct.addingRefusal(words, saidOn: day) != nil
        }
        let adding = additive(turn.ownerWords)
        guard adding || DayIntent.acknowledges(turn.ownerWords),
              let prior = priorTurn(before: turn.shownWords, throughAcknowledgements: true),
              prior.fromCoach, !prior.dayApplied else { return false }


        if prior.day == nil, !prior.hasExclusion, additive(prior.ownerText) { return true }
        guard adding, prior.hasExclusion || prior.day != nil || DayIntent.hasExplicitPlanDay(prior.ownerText),
              previousOwnerScope(turn, on: day, at: now) == nil else { return false }
        if prior.hasExclusion || prior.receivedAt > now || now.timeIntervalSince(prior.receivedAt) > 1800
            || (try? LocalDay(planningDayContaining: prior.receivedAt, in: .current)) != day
            || Self.expiredOwnerScope(through: prior, in: bubbles.dropFirst(historyStart), on: day, at: now) { return true }
        do { return try (prior.day ?? DayIntent()).laterDay(saidOn: day, ownerText: prior.ownerText) != nil }
        catch { return true }
    }



    private func ownerExclusions(_ turn: CoachKeptReply.Turn, on day: LocalDay, at now: Date) -> (DayIntent, Date)? {
        let direct = DayIntent.refusalScope(in: turn.ownerWords, saidOn: day)
        if direct != nil, unresolvedAddition(turn, on: day, at: now) { return nil }


        let originTime = Date(timeIntervalSince1970: floor(turn.startedAt.timeIntervalSince1970 * 1000) / 1000)
        let fallback = direct.map { ($0, originTime) }
        guard direct != nil || DayIntent.acknowledges(turn.ownerWords),
              let (prior, origin) = previousOwnerScope(turn, on: day, at: now) else { return fallback }
        if direct == nil { return (prior, origin) }
        if let combined = prior.addingRefusal(turn.ownerWords, saidOn: day) { return (combined, origin) }
        return fallback
    }

    private func previousOwnerScope(_ turn: CoachKeptReply.Turn, on day: LocalDay, at now: Date) -> (DayIntent, Date)? {
        guard let prior = priorTurn(before: turn.shownWords), prior.fromCoach, !prior.dayApplied else { return nil }
        if let scope = prior.refusalScope(on: day, at: now) {
            return (scope, prior.exclusionOrigin ?? prior.receivedAt)
        }
        guard recentCard(at: now)?.id == prior.id else { return nil }
        return Self.ownerScope(through: prior, in: bubbles.dropFirst(historyStart), on: day)
    }




    static func ownerScope(through prior: Bubble, in history: ArraySlice<Bubble>, on day: LocalDay) -> (DayIntent, Date)? {
        guard var index = history.lastIndex(where: { $0.id == prior.id }) else { return nil }
        var linkTime = prior.receivedAt
        var edits: [String] = []
        var target: String?
        var result: (DayIntent, Date)?
        while true {
            let entry = history[index]
            guard entry.fromCoach, !entry.dayApplied, entry.receivedAt <= linkTime,
                  linkTime.timeIntervalSince(entry.receivedAt) <= 1800,
                  (try? LocalDay(planningDayContaining: entry.receivedAt, in: .current)) == day else { break }
            if let stored = entry.refusalScope(on: day, at: linkTime) {
                if target == nil || target == stored.forDate { result = (stored, entry.exclusionOrigin ?? entry.receivedAt) }
                break
            }
            guard let draft = entry.day else { break }
            let date: LocalDay
            do { date = try draft.laterDay(saidOn: day, ownerText: entry.ownerText) ?? day }
            catch { break }
            guard date == day || date == (try? day.adding(days: 1)),
                  target == nil || target == date.description else { break }
            target = date.description
            if var direct = DayIntent.refusalScope(in: entry.ownerText, saidOn: day) {
                direct.forDate = date.description
                result = (direct, entry.receivedAt)
                guard direct.addingRefusal(entry.ownerText, saidOn: day) != nil else { break }
                edits.append(entry.ownerText)
            } else if !DayIntent.acknowledges(entry.ownerText) { break }
            guard let owner = history[..<index].lastIndex(where: { $0.note == nil || $0.hasExclusion }),
                  !history[owner].fromCoach, history[owner].text == entry.ownerText,
                  let older = history[..<owner].lastIndex(where: { $0.note == nil || $0.hasExclusion }),
                  history[older].receivedAt <= entry.receivedAt else { break }
            linkTime = entry.receivedAt
            index = older
        }
        guard let (base, origin) = result else { return nil }
        var scope = base
        for edit in edits.reversed() {
            guard let next = scope.addingRefusal(edit, saidOn: day) else { return nil }
            scope = next
        }
        return (scope, origin)
    }

    static func expiredOwnerScope(through prior: Bubble, in history: ArraySlice<Bubble>,
                                  on day: LocalDay, at now: Date) -> Bool {
        guard let (_, origin) = ownerScope(through: prior, in: history, on: day) else { return false }
        return origin > now || now.timeIntervalSince(origin) > 1800
    }




    static func activityRevision(_ latest: Bubble, after history: ArraySlice<Bubble>, at now: Date) -> DayIntent? {
        guard var draft = latest.day?.withoutActivityEvidence() else { return nil }
        if let source = try? LocalDay(planningDayContaining: latest.receivedAt, in: .current),
           (try? LocalDay(planningDayContaining: now, in: .current)) == source,
           let current = history.last, !current.fromCoach, current.text == latest.ownerText,
           current.receivedAt <= latest.receivedAt, latest.receivedAt <= now {
            let turns = history.dropLast()
            for i in turns.indices.reversed() {
                let previous = turns[i]
                guard previous.fromCoach, previous.note == nil else { continue }
                guard previous.receivedAt <= current.receivedAt,
                      (try? LocalDay(planningDayContaining: previous.receivedAt, in: .current)) == source,
                      !previous.dayApplied, i > turns.startIndex else { break }
                let owner = turns[i - 1]
                guard !owner.fromCoach, owner.text == previous.ownerText, owner.receivedAt <= previous.receivedAt,
                      (try? LocalDay(planningDayContaining: owner.receivedAt, in: .current)) == source else { break }
                do {
                    let target = try draft.laterDay(saidOn: source, ownerText: latest.ownerText) ?? source
                    let earlier = try (previous.day ?? DayIntent()).laterDay(saidOn: source, ownerText: owner.text) ?? source
                    if earlier != target { continue }
                    if let plan = previous.day, let n = plan.studyMinutes,
                       StudyQuote.verdict(quote: plan.studyQuote, minutes: n, ownerText: owner.text) == .accepted { break }
                    let recent = i == turns.index(before: turns.endIndex) && now.timeIntervalSince(previous.receivedAt) <= 1800
                    let revised = draft.followingStudyLimit(owner.text, offer: recent ? previous.text : nil,
                                                           reply: current.text, on: target)
                    if revised != draft { draft = revised; break }
                } catch { break }
            }
        }
        guard DayIntent.acknowledges(latest.ownerText),
              let day = try? LocalDay(planningDayContaining: now, in: .current) else { return draft }
        let target: LocalDay
        do { target = try draft.laterDay(saidOn: day, ownerText: latest.ownerText) ?? day }
        catch { return draft }
        var entry = latest
        var rest = history
        var limit = now
        while entry.fromCoach, !entry.dayApplied, entry.note == nil, let plan = entry.day,
              entry.receivedAt <= limit, now.timeIntervalSince(entry.receivedAt) <= 1800,
              (try? LocalDay(planningDayContaining: entry.receivedAt, in: .current)) == day,
              let owner = rest.last, !owner.fromCoach, owner.note == nil, owner.text == entry.ownerText,
              owner.receivedAt <= entry.receivedAt, now.timeIntervalSince(owner.receivedAt) <= 1800,
              (try? LocalDay(planningDayContaining: owner.receivedAt, in: .current)) == day {
            do {
                let date = try plan.laterDay(saidOn: day, ownerText: entry.ownerText) ?? day
                guard date == target else { break }
            } catch { break }
            if !DayIntent.acknowledges(entry.ownerText) {
                return draft.withActivityEvidence(owner.text, for: target)
            }
            rest = rest.dropLast()
            guard let prior = rest.last else { break }
            limit = owner.receivedAt
            entry = prior
            rest = rest.dropLast()
        }
        return draft
    }

    private func recentCard(at now: Date) -> Bubble? {
        guard let latest = bubbles.dropFirst(historyStart).last(where: { $0.fromCoach && ($0.note == nil || $0.hasExclusion) }),
              latest.day != nil, !latest.dayApplied, latest.receivedAt <= now,
              now.timeIntervalSince(latest.receivedAt) <= 1800,
              let then = try? LocalDay(planningDayContaining: latest.receivedAt, in: .current),
              let today = try? LocalDay(planningDayContaining: now, in: .current),
              then == today, !Self.expiredOwnerScope(through: latest, in: bubbles.dropFirst(historyStart),
                                                       on: today, at: now) else { return nil }
        return latest
    }

    private func awaitCardIfQueued(_ id: UUID) {
        guard let next = outbox.items.first(where: { $0.chat == chats.currentID }),
              next.phase == .waiting, next.readOnlyAtEnqueue == false, next.delivery == .chat else { return }
        let token = draftHandoff.begin(id, message: next.id)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, self.draftHandoff.attempt == token else { return }
            self.releaseQueuedCorrection(id, available: false)
        }
    }

    private func releaseQueuedCorrection(_ id: UUID, available: Bool) {
        let waiting = draftHandoff.messageID
        guard draftHandoff.finish(id) else { return }
        if !available { unavailableDraftID = id }
        if !available, let first = outbox.items.first(where: { $0.chat == chats.currentID }), first.id == waiting, first.phase == .waiting {
            outbox.fail(first.id, reason: "Plan kartı hazır olmadığı için mesaj gönderilmedi. Tekrar denersen kart gelmediyse mesaj kartsız gider.", mayHaveArrived: false)
            return
        }
        sendNextQueued()
    }





    private(set) var planUsable: [UUID: (source: PlanSource, usable: Bool)] = [:]


    struct PlanSource: Equatable {
        let day: DayIntent
        let receivedAt: Date
        let ownerText: String
    }

    func planChecked(_ id: UUID, source: PlanSource, usable: Bool) {
        if planUsable[id]?.source != source || planUsable[id]?.usable != usable { planUsable[id] = (source, usable) }
    }

    func planState(_ bubble: Bubble) -> CoachReplyStatus.Plan {
        guard bubble.fromCoach, let day = bubble.day else { return .none }
        if bubble.dayApplied { return .applied }
        guard let known = planUsable[bubble.id],
              known.source == PlanSource(day: day, receivedAt: bubble.receivedAt, ownerText: bubble.ownerText) else { return .unchecked }
        return known.usable ? .proposed : .unusable
    }



    func statusHeader(_ bubble: Bubble) -> String? {
        bubble.note == nil ? CoachReplyStatus.header(planState(bubble)) : nil
    }


    func statusCaption(_ bubble: Bubble) -> String? {
        guard bubble.fromCoach, bubble.note == nil else { return nil }
        return CoachReplyStatus.caption(cardsWaiting: bubble.cards.contains { $0.isPending && !$0.items.isEmpty })
    }

    func rememberPreview(_ preview: CoachPlanPreview?, for id: UUID) {
        guard let latest = bubbles.dropFirst(historyStart).last(where: { $0.day != nil }),
              latest.id == id, !latest.dayApplied else { return }
        unavailableDraftID = preview == nil ? id : nil
        visibleDraft = preview.map { (id: id, preview: $0) }
        releaseQueuedCorrection(id, available: preview != nil)
    }




    private func writtenDraft(at now: Date, text: String?) -> [String] {
        guard let shown = bubbles.dropFirst(historyStart).last(where: { $0.fromCoach && $0.day != nil }),
              !shown.dayApplied, let plan = shown.day, plan.isWhole, shown.receivedAt <= now,
              let today = try? LocalDay(planningDayContaining: now, in: .current),
              (try? LocalDay(planningDayContaining: shown.receivedAt, in: .current)) == today,
              let target = try? plan.laterDay(saidOn: today, ownerText: shown.ownerText) ?? today else { return [] }
        if Self.names(anotherDayThan: target, text, today: today) { return [] }
        return plan.writtenLines(for: target)
            + (unavailableDraftID == shown.id ? ["Uygulama bu planı gösteremedi; saatleri şu ana göre yeniden hesapla."] : [])
    }



    private static func names(anotherDayThan target: LocalDay, _ text: String?, today: LocalDay) -> Bool {
        guard let text else { return false }
        if let named = DayIntent.namedPlanDay(text, today: today) { return named != target }
        return DayIntent.hasExplicitPlanDay(text)
            && (try? DayIntent().laterDay(saidOn: today, ownerText: text) ?? today) != target
    }

    func contextForTurn(_ input: CoachContext, task: CoachTask, text: String?, web: Bool,
                                readOnly: Bool, now: Date) -> CoachContext {
        var result = input
        result.lastPreview = nil
        result.writtenDraft = []
        guard task == .chat, !web, !readOnly, !isRehearsal else { return result }
        result.writtenDraft = writtenDraft(at: now, text: text)
        if let text, let prior = bubbles.dropFirst(historyStart).last(where: { $0.note == nil || $0.hasExclusion }),
           prior.fromCoach, prior.hasExclusion, prior.receivedAt <= now,
           now.timeIntervalSince(prior.receivedAt) <= 1800,
           let today = try? LocalDay(planningDayContaining: now, in: .current),
           (try? LocalDay(planningDayContaining: prior.receivedAt, in: .current)) == today,
           let scope = prior.refusalScope(on: today, at: now), let date = scope.forDate,
           DayIntent.acknowledges(text) || scope.addingRefusal(text, saidOn: today) != nil {
            var skipped: [String] = []
            if scope.studyMinutes == 0 { skipped.append("TUS yok (0 dk)") }
            if scope.workout == "hayir" { skipped.append("spor yok") }
            if scope.drums == "hayir" { skipped.append("bateri yok") }
            result.highlightLines.insert("Son açık kullanıcı kararı: \"\(date)\" günü \(skipped.joined(separator: ", ")). Önceki yanıtta uygulanabilir plan yoktu. Bu mesaj önceki kısıtları kaldırmıyor.", at: 0)
            return result
        }
        guard let draft = visibleDraft,
              let latest = recentCard(at: now), latest.id == draft.id else { return result }
        if let today = try? LocalDay(planningDayContaining: now, in: .current),
           let target = try? latest.day?.laterDay(saidOn: today, ownerText: latest.ownerText) ?? today,
           Self.names(anotherDayThan: target, text, today: today) { return result }
        result.lastPreview = draft.preview
        return result
    }

    private(set) var bubbles: [Bubble] = [] {
        didSet { saveChats() }
    }

    private(set) var chats = CoachChatLog()


    private(set) var chatsProblem: String?
    private var restoringChats = false
    private(set) var isSending = false


    private(set) var liveReply = ""
    private(set) var visibleStreamID: UUID?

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
        && UserDefaults.standard.integer(forKey: CoachScreenModel.rehearsalSpecKey) == CoachScreenModel.rehearsalSpec

    func markRehearsalPassed() {
        UserDefaults.standard.set(true, forKey: Self.rehearsalPassedKey)
        UserDefaults.standard.set(Self.rehearsalSpec, forKey: Self.rehearsalSpecKey)
        rehearsalPassed = true
    }


    @ObservationIgnored private static var deviceCheckRunning = false


    private func rereadDeviceCheck() {
        rehearsalPassed = UserDefaults.standard.bool(forKey: Self.rehearsalPassedKey)
            && UserDefaults.standard.integer(forKey: Self.rehearsalSpecKey) == Self.rehearsalSpec
    }








    func checkDevice(store: AIRehearsalStore?) async -> AIRehearsalStep? {
        guard !isRehearsal else { return nil }


        while Self.deviceCheckRunning {
            do { try await Task.sleep(nanoseconds: 20_000_000) } catch { return nil }
        }
        guard !Task.isCancelled else { return nil }
        rereadDeviceCheck()
        guard !rehearsalPassed else { queuedAfterDeviceCheck(); return nil }
        Self.deviceCheckRunning = true
        defer { Self.deviceCheckRunning = false }
        let steps = await AIRehearsal.run(model: coachModel, exchange: exchange, liveGate: gate, store: store)
        let failed = steps.first { $0.outcome != .passed }
        if !steps.isEmpty, failed == nil {
            markRehearsalPassed()
            queuedAfterDeviceCheck()
        }
        return failed
    }



    private func queuedAfterDeviceCheck() {
        if !isSending, outbox.items.contains(where: { $0.phase == .waiting && $0.chat == chats.currentID }) { sendNextQueued() }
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

    static let routingKey = "coach.automaticRouting"

    var automaticRouting = false {
        didSet {
            if !isRehearsal { UserDefaults.standard.set(automaticRouting, forKey: Self.routingKey) }
        }
    }
    private static func storedRouting() -> Bool {


        UserDefaults.standard.object(forKey: routingKey) as? Bool ?? false
    }
    var routesDefault: Bool { automaticRouting && coachModel == .opus && !isRehearsal }
    var defaultModelLabel: String { routesDefault ? "Otomatik" : coachModel.shortName }
    var chatModelLabel: String { chatModelOverride?.shortName ?? defaultModelLabel }


    var coachModel: CoachModel {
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



    init(transport: AITransport = PlainRetryTransport(URLSessionTransport()), faultCounts: CoachFaultCounts? = nil) {
        self.coachModel = Self.storedModel()
        do {
            let data = try Self.readOutboxBytes()
            var restored = try data.map { try JSONDecoder().decode(CoachOutbox.self, from: $0) } ?? CoachOutbox()
            guard restored.isConsistent else { throw CocoaError(.fileReadCorruptFile) }
            self.peerAttempt = restored.items.first(where: { $0.phase == .sending })?.attemptID
            restored.restored()
            let holds = Self.cancelHolds
            for row in restored.items where row.phase == .waiting && holds.contains(row.id.uuidString) {
                restored.fail(row.id, reason: Self.cancellationWarning, mayHaveArrived: false)
            }
            self.outbox = restored
            self.outboxBytes = data
        } catch {
            self.outbox = CoachOutbox()
            self.unreadableOutbox = true
            self.outboxProblem = "Kuyruk okunamadı. Eski mesajlar korunuyor. Cihazın kilidini açıp uygulamayı yeniden başlat."
        }
        self.timings = CoachTiming.recent(UserDefaults.standard.data(forKey: Self.timingKey)
            .flatMap { try? JSONDecoder().decode([CoachTiming].self, from: $0) } ?? [])
        self.transport = transport
        self.rehearsal = nil
        self.appIssueStore = AppIssueStore(defaultsKey: AppIssueStore.liveKey)
        self.faults = faultCounts ?? .live
        ownerApproved = UserDefaults.standard.bool(forKey: Self.approvalKey)
        exchange = Self.savedExchange()
        hasKey = CoachVault.apiKey() != nil
        let start = Self.openLedger(.live)
        ledgerStart = start
        ledger = start.ledger
        automaticRouting = Self.storedRouting()
        loadChats()
    }




    init(rehearsal: AIRehearsalFlowTransport) {
        self.coachModel = Self.defaultModel
        self.outbox = CoachOutbox()
        self.timings = []
        self.transport = rehearsal
        self.rehearsal = rehearsal
        self.appIssueStore = AppIssueStore(defaultsKey: nil)
        self.faults = CoachFaultCounts(key: nil)
        self.preparedPrompt = nil
        self.askBeforeSend = true
        self.autoRunSmall = Self.defaultAutoRun
        ownerApproved = true
        exchange = .cautious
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
        case .loaded(let ledger):


            if box == .live && CoachReplyStore.busy { return .open(ledger) }
            stored = .found(ledger)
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
        if !isRehearsal {
            guard !CoachReplyStore.busy, case .fresh = CoachVault.ledger() else { return false }
        }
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



    private func refreshLiveLedger(countFailure: Bool = false) -> Bool {
        guard !isRehearsal else { return true }
        guard !CoachReplyStore.busy else {
            chatNotice = "Başka bir pencerede yanıt bekleniyor. İstek bitince tekrar dene."
            return false
        }
        guard case .loaded(let saved) = CoachVault.ledger() else {
            if countFailure { faults.record(.ledger) }
            chatNotice = "Güncel bütçe kaydı okunamadı. İşlem yapılmadı."
            return false
        }
        if saved != ledger {
            let start = Self.openLedger(.live)
            ledgerStart = start
            ledger = start.ledger
            chatNotice = "Bütçe başka bir pencerede değişti. Güncel tutarı kontrol edip tekrar dene."
            return false
        }
        return true
    }

    private func commit(_ change: (inout AIBudgetLedger) throws -> Void) {

        guard !isSending, refreshLiveLedger(), var copy = ledger else { return }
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
        leavingID = nil
        startAction = nil
        draftHandoff.clear()
        outbox = CoachOutbox()
        timings = []
        pending = nil
        suggestionMessage = nil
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



    static func historyWindow(_ rows: [Bubble], startingAt start: Int, task: CoachTask, web: Bool) -> ArraySlice<Bubble> {
        let search = web && (task == .chat || task == .lesson)
        let limit = search ? CoachPrompt.webHistoryLimit
            : task == .lesson ? CoachPrompt.lessonHistoryLimit : CoachPrompt.historyLimit
        let available = rows.dropFirst(max(0, start))
        var count = 0
        for index in available.indices.reversed() where available[index].note == nil {
            count += 1
            if count > limit { return available[index...] }
        }
        return available
    }

    func send(_ task: CoachTask, text: String? = nil, context: CoachContext, image: ClaudeRequest.ImageData? = nil,
              web: Bool = false, searchFor: String? = nil, readOnly: Bool = false, importOnly: Bool = false, contextStarted: Date? = nil,
              onStart: (@MainActor () -> Void)? = nil) {
        guard !awaitingProfile, !isSending, pending == nil else { return }
        let preparingAt = contextStarted ?? Date()


        let initialSession = readOnlySession
        let privacy = CoachReadOnlySession.assessment(current: initialSession, ownerText: text ?? "")
        let countPreflight = !isRehearsal && !readOnly && !initialSession && !privacy.forbidsKeeping && !privacy.next
        guard refreshLiveLedger(countFailure: countPreflight), chatSnapshotIsCurrent() else { return }


        if !unknownEntries.isEmpty {
            showSettingsRequested = true
            return
        }
        if image != nil && !isRehearsal && (queuePath != .available || chats.currentID == nil) {
            notice("Fotoğraf gönderilmedi. Bağlantıyı ve sohbeti kontrol edip tekrar dene.")
            return
        }
        if !isRehearsal, !CoachReplyStore.hasRoom() {
            notice("Kayıtlı yanıt alanı dolu veya okunamadı. Yeni istek gönderilmedi. Kayıtlı yanıtlarını kontrol et.")
            return
        }


        if web && !isRehearsal && leavingID == nil && queuePath != .available {
            notice("Web araması başlamadı. Bağlantı gelince tekrar deneyebilirsin.")
            return
        }
        var context = context
        var learningAtPreparation: Bool?
        if !isRehearsal, let preparationProfile {
            guard let snapshot = preparationProfile() else {
                notice("Güncel notlar okunamadı. Mesaj gönderilmedi.")
                return
            }
            context.profileLines = snapshot.lines
            learningAtPreparation = snapshot.learningAllowed
        } else if !isRehearsal, let currentProfile {
            guard let lines = currentProfile() else {
                notice("Güncel notlar okunamadı. Mesaj gönderilmedi.")
                return
            }
            context.profileLines = lines
        }

        var withdrawnNow: String?
        if !isRehearsal, let learnedWithdrawn {
            guard let mark = learnedWithdrawn() else {
                notice("Güncel notlar okunamadı. Mesaj gönderilmedi.")
                return
            }
            withdrawnNow = mark
        }
        lastContext = context




        let unchecked = chats.current?.notesDigest == nil
        if !isRehearsal && chats.current == nil {
            historyStart = bubbles.count
            visibleDraft = nil
        } else if chats.checkNotes(context.profileLines + (withdrawnNow.map { $0 == Self.noWithdrawal ? [] : [$0] } ?? [])) {
            historyStart = bubbles.count
            notice(unchecked ? "Güvenlik için koç bu sohbetin önceki kısmını görmeyecek."
                             : "Notların bu sohbetten sonra değişmiş; koç önceki konuşmayı artık görmeyecek.")
        }
        let omitDraft = readOnly || readOnlySession || image != nil
            || privacy.next || privacy.forbidsKeeping
        let turnContext = contextForTurn(context, task: task, text: text, web: web, readOnly: omitDraft, now: Date())


        var history: [ClaudeRequest.Message] = []
        var note: String?


        let guarded = web || omitDraft
        for b in Self.historyWindow(bubbles, startingAt: historyStart, task: task, web: web) where b.note == nil && !(guarded && b.selfStart) {
            if b.fromCoach {
                history.append(.init(role: "assistant", content: CoachAnswer.historyText(b.text)))
                note = Self.appNote(b)
            } else {
                history.append(.init(role: "user", content: CoachPrompt.withAppNote(note, b.text)))
                note = nil
            }
        }



        if let searchFor {
            note = nil
            history = searchFor.isEmpty ? [] : [.init(role: "user", content: searchFor), .init(role: "assistant", content: "Arıyorum.")]
        }
        if let date = queuedPlanDay {

            let planNote = "Günümü planla · \(date). Bu plan gününe ait bir taslak hazırla. Yalnız day ve reply kullan. Başka tarih veya belirsizlik varsa day boş kalsın ve sor. Kayıt, komut, öğrenme ve web araması yok."
            note = [note, planNote].compactMap { $0 }.joined(separator: "\n")
        }
        let selected = CoachRouting.select(task: task, text: text, automatic: routesDefault && queuedPlanDay == nil,
                                           fallback: coachModel, override: chatModelOverride,
                                           hasDraft: turnContext.lastPreview != nil, hasImage: image != nil, web: web)


        let said: [String] = bubbles.filter { !$0.fromCoach && $0.note == nil }.map(\.text)


        let row = leavingID.flatMap { id in outbox.items.first { $0.id == id } }
        let hold: Bool = row?.isHeld == true || (CoachPrompt.ownerWords(task: task, text: text, hasImage: image != nil)
            .map { !CoachStance.read($0, after: said).allowsPlan } ?? false)
        if hold, let id = leavingID {
            outbox.hold(id)

            guard outboxSaved else { notice("Mesaj kaydedilemedi, gönderilmedi. Kuyruğu kontrol et."); return }
        }
        guard let words = CoachPrompt.ownerWords(task: task, text: text, hasImage: image != nil),
              var request = CoachPrompt.request(task: task, text: text, history: history, context: turnContext,
                                                model: selected, image: image, appNote: note, web: web, roomy: true, safetyHold: hold) else {
            if image != nil { notice("Fotoğraf gönderilemedi (çok büyük ya da okunamadı).") }
            return
        }
        guard gate.isOpen else {
            if image == nil { bubbles.append(Bubble(fromCoach: false, text: words)) }
            notice(Self.describe(.gateClosed(gate.missing)))
            return
        }
        guard let book = ledger else { notice(Self.describe(.ledgerUnavailable)); return }


        if request.web == nil, task != .lesson,
           !CoachCall.fits(request, exchange: exchange, ledger: book, now: Date()) {
            guard let compact = CoachPrompt.request(task: task, text: text, history: history, context: turnContext,
                                                    model: selected, image: image, appNote: note, web: web, safetyHold: hold) else { return }
            request = compact
        }








        if task == .chat, queuedPlanDay == nil, !isRehearsal, !readOnly, !importOnly, !initialSession, !readOnlySession, !privacy.next, !privacy.forbidsKeeping,
           !queuedSelfStart, request.web == nil, let source = lookNow() {
            request = CoachCall.offeringLook(request, from: source, exchange: exchange, ledger: book, now: Date())
        }

        guard let maxCost = CoachCall.turnCeiling(request, exchange: exchange, ledger: book, now: Date()),
              let firstNano = request.worstCaseNanoDollars else { return }


        let needsPreview = askBeforeSend
        var shown = ""
        var webLine: String?
        if needsPreview {


            let owner: Int = request.messages.lastIndex(where: { (m: ClaudeRequest.Message) -> Bool in m.role == "user" })
                ?? request.messages.endIndex
            let earlier: [String] = request.messages[..<owner].map { (m: ClaudeRequest.Message) -> String in
                (m.role == "user" ? "Sen: " : "Koç: ") + m.content
            }
            let photo = image.map { ["[Fotoğraf eklendi: \(max(1, $0.byteCount / 1024)) KB, en fazla \(CoachImage.maxEdge) piksel, JPEG]"] } ?? []
            let sent = owner < request.messages.endIndex ? request.messages[owner].content : words
            shown = ([request.sharedData] + earlier + photo + ["Sen: " + sent]).joined(separator: "\n\n")
            if request.lookTools != nil {
                webLine = "Koç gerek görürse kayıtlarına bakabilir (en çok \(CoachCall.lookRounds) kez); baktığı kayıtlar da gider. Tavan buna göre."
            }
            if let tools = request.web {
                let continues: Bool = maxCost > exchange.money(nanoDollars: firstNano)
                let tail: String = continues ? " Duraklayıp devam ederse devamı da dahil."
                    : " Bu ay kalan bütçe devamına yetmiyor; duraklarsa cevap yarıda kalır."
                webLine = tools.previewLine(exchange) + tail
            }
        }
        var item = PendingSend(request: request, ownerWords: words, dataShown: shown, maxCost: maxCost,
                               webLine: webLine)
        if let id = leavingID, let queued = outbox.items.first(where: { $0.id == id })?.enqueuedAt,
           preparingAt >= queued { item.queueSeconds = preparingAt.timeIntervalSince(queued) }
        item.requiresApproval = needsPreview
        item.safetyHold = hold
        item.hasPhoto = image != nil
        item.importOnly = importOnly && image != nil
        item.profileAtPreparation = context.profileLines
        item.learnedAtPreparation = isRehearsal ? nil : learnedSent?()
        item.withdrawnAtPreparation = withdrawnNow
        if turnContext.lastPreview != nil { item.sourceDraftID = visibleDraft?.id }

        let sameInput = initialSession == readOnlySession && text == words
        item.readOnly = readOnly || (sameInput ? privacy.next : CoachReadOnlySession.next(current: readOnlySession, ownerText: words))
        let pausedAtEnqueue = leavingID.flatMap { id in outbox.items.first { $0.id == id } }?.learningPaused == true


        item.learningPaused = request.web != nil || pausedAtEnqueue || (!isRehearsal && !(learningAtPreparation ?? chatLearningAllowed()))
        startAction = onStart.map { (item.id, $0) }
        item.preparationSeconds = max(0, Date().timeIntervalSince(preparingAt))
        pending = item
        if !needsPreview { confirmPending() }
    }


    @ObservationIgnored private var startAction: (id: UUID, run: @MainActor () -> Void)?

    var waitingForPreviewConnection: Bool {
        pending != nil && (leavingID != nil || pending?.hasPhoto == true || pending?.request.web != nil) && queuePath != .available
    }


    func cancelPreview(_ id: UUID) {
        guard pending?.id == id else { return }
        cancelPending()
    }

    func approvePreview(_ id: UUID) {
        guard pending?.id == id else { return }
        confirmPending()
    }

    func cancelPending() {
        guard pending != nil else { return }
        startAction = nil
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
        if !(onlyAdded && (pendingWeb || (pending == nil && inFlightWeb))) {
            notesGeneration += 1
            liveReply = ""
            visibleStreamID = nil
        }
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
        guard let item = pending, ledger != nil, !isSending, !waitingForPreviewConnection else { return }
        let confirmedAt = Date()
        pending = nil
        guard chatSnapshotIsCurrent() else {
            startAction = nil
            failQueued("Sohbet doğrulanamadı. Mesaj gönderilmedi.", mayHaveArrived: false)
            return
        }
        guard !item.requiresApproval || profileStatus(item) == true else {
            startAction = nil
            let reason = "Notlar değişti veya okunamadı. Mesaj gönderilmedi. Güncel notlarla tekrar dene."
            failQueued(reason, mayHaveArrived: false)
            notice(reason)
            return
        }


        guard let requestDay = try? LocalDay(planningDayContaining: Date(), in: .current),
              item.preparedDay == requestDay, queuedPlanDay.map({ $0 == requestDay.description }) ?? true,
              leavingID.map({ !outbox.hasLeftItsDay($0) }) ?? true else {
            startAction = nil
            let reason = "Gün değişti. Mesaj gönderilmedi. Güncel planla tekrar deneyebilirsin."
            failQueued(reason, mayHaveArrived: false)
            notice(reason)
            return
        }
        if let id = leavingID {
            guard let row = outbox.items.first(where: { $0.id == id }), row.phase == .sending,
                  row.chat == chats.currentID,
                  (row.previewOnly != true || outbox.approvePreview(id)), outboxSaved else {
                startAction = nil
                let reason = "Gönderim durumu kaydedilemedi. Mesaj gönderilmedi."
                failQueued(reason, mayHaveArrived: false)
                notice(reason)
                return
            }
        }
        let onTransfer = startAction.flatMap { $0.id == item.id ? $0.run : nil }
        let awaitsTransfer = item.hasPhoto || (item.request.web != nil && item.readOnly && onTransfer != nil)
        if !awaitsTransfer { onTransfer?() }
        startAction = nil
        let owner: ClaudeRequest.Message? = item.request.messages.last(where: { (m: ClaudeRequest.Message) -> Bool in
            m.role == "user"
        })
        let attempt = leavingID.flatMap { id in outbox.items.first(where: { $0.id == id })?.attemptID }

        let selfStart = queuedSelfStart
        var outgoing = Bubble(id: attempt ?? UUID(), fromCoach: false, text: selfStart ? CoachSelfStart.historyLine : (owner?.images.isEmpty == false ? "📷 " : "") + item.ownerWords)
        outgoing.selfStart = selfStart


        if let attempt { Self.liveAttempts.insert(attempt) }
        if !awaitsTransfer { bubbles.append(outgoing) }
        let superseded = leavingID.flatMap { id in outbox.items.first { $0.id == id } }?.modeSuperseded == true
        let changesMode = item.request.web == nil && !superseded
        let nextMode = changesMode ? CoachReadOnlySession.next(current: readOnlySession, ownerText: item.ownerWords) : readOnlySession


        let pendingExit = changesMode && !item.hasPhoto && readOnlySession && !nextMode
        if changesMode && !item.hasPhoto && !pendingExit { updateReadOnlySession(item.ownerWords) }
        let readOnlyTurn: Bool = nextMode || item.readOnly
        isSending = true
        inFlightWeb = item.request.web != nil
        let gate = self.gate, exchange = self.exchange, transport = self.transport, box = self.box
        let generation = notesGeneration



        let key: String? = isRehearsal ? AIRehearsal.syntheticKey : CoachVault.apiKey()
        let started = Date()
        let shownWords = outgoing.text
        var turn = CoachKeptReply.Turn(queueID: leavingID, chat: chats.currentID, ownerWords: selfStart ? CoachSelfStart.historyLine : item.ownerWords, shownWords: shownWords,
                                       day: requestDay.description, readOnly: readOnlyTurn, web: item.request.web != nil,
                                       photo: item.request.messages.contains { !$0.images.isEmpty }, startedAt: started,
                                       profileLines: item.profileAtPreparation,
                                       learningPaused: item.learningPaused || (!isRehearsal && !chatLearningAllowed()), planOnly: queuedPlanDay != nil,
                                       safetyHold: item.safetyHold, selfStart: selfStart, learnedMark: item.withdrawnAtPreparation)
        if item.importOnly { turn.importOnly = true; turn.learningPaused = true }
        let replyID = UUID(), keeps = !isRehearsal
        let live = LiveReply(isPlain: item.request.outputConfig.format == nil) { [weak self] text, _ in
            guard let self, self.isSending, generation == self.notesGeneration else { return }

            if let now = self.learnedWithdrawn, now() != item.withdrawnAtPreparation {
                self.liveReply = ""
                self.visibleStreamID = nil
                return
            }
            self.liveReply = text
            if self.firstTextAt == nil, !CoachMarkdown.liveText(self.liveReply).isEmpty {
                self.firstTextAt = Date()
                self.visibleStreamID = replyID
            }
        }
        liveReply = ""
        firstTextAt = nil



        var look: CoachLook.Source? = item.request.lookTools != nil ? lookNow() : nil
        if let now = look, item.request.lookTools != [CoachLook.tool(topics: now.topics)] { look = nil }
        let reading = look
        Task {
            defer { if let attempt { Self.liveAttempts.remove(attempt) } }
            guard let before = self.ledger else { self.isSending = false; self.failQueued("Bütçe kaydı okunamadı.", mayHaveArrived: false); return }
            var ledger = before
            let receipt = CoachReplyStore.Receipt()
            let result = await CoachCall.run(request: item.request, gate: gate, apiKey: key, ledger: &ledger,
                                             exchange: exchange, now: Date(), timeZone: .current, ceiling: item.maxCost,
                                             transport: transport,
                                             look: reading,
                                             onLook: { live.restart() },
                                             maySend: { [weak self] in




                                                 await self?.permitsTurn(reading, item, generation: generation, day: requestDay, key: key, replyID: replyID, expectedLedger: before) == true
                                             },
                                             onText: { live.add($0) },
                                             keep: { result, bills in

                if keeps { receipt.keep(CoachKeptReply(id: replyID, turn: turn, result: result, bills: bills)) }
            }, saveLedger: { CoachVault.saveLedger($0, box) })
            if keeps { CoachReplyStore.release(replyID) }


            let ledgerLost = result == .failure(.ledgerUnavailable) || result == .failure(.ledgerUnsavedAfterSend)
            self.ledger = ledgerLost ? nil : ledger
            if self.ledger == nil { self.ledgerStart = .unavailable }
            let mayHaveArrived = ledger.mayHaveBilled(since: before)
            let arrived = Date(), firstText = self.firstTextAt
            let status = self.profileStatus(item, arrived: true)
            let profileValid = generation == self.notesGeneration && status == true
            if pendingExit, case .success = result, turn.chat == self.chats.currentID {
                self.updateReadOnlySession(item.ownerWords)
            }
            if awaitsTransfer {
                let sent: Bool
                switch result {
                case .success: sent = true
                case .failure(let error): sent = mayHaveArrived || error == .ledgerUnsavedAfterSend
                }
                if sent {
                    if profileValid && turn.chat == self.chats.currentID {
                        self.bubbles.append(outgoing)
                        if item.hasPhoto, let picture = owner?.images.first {
                            self.keepSentPhoto(picture, message: outgoing.id, chat: turn.chat,
                                               keepOnDisk: !turn.readOnly && !CoachAnswer.forbidsKeeping(turn.ownerWords))
                        }


                        if changesMode && nextMode { self.updateReadOnlySession(item.ownerWords) }
                        else if changesMode, case .success = result { self.updateReadOnlySession(item.ownerWords) }
                    }
                    onTransfer?()
                }
            }
            self.isSending = false
            self.inFlightWeb = false
            let streamed = live.stop()
            self.liveReply = ""
            self.visibleStreamID = nil

            defer { self.sendNextQueued() }
            let countFaults = keeps && !turn.readOnly && !CoachAnswer.forbidsKeeping(turn.ownerWords)
            switch result {
            case .success(let call):
                if countFaults {
                    if call.truncated || call.answer.hasIncompleteWarning { self.faults.record(.partial) }
                    if !receipt.persisted { self.faults.record(.recovery) }
                }
                if status == nil, generation == self.notesGeneration, receipt.persisted {

                    self.leavingID = nil
                    self.broughtBack = false
                    if self.chatsProblem == nil {
                        self.awaitingProfile = true
                    } else {
                        if let q = turn.queueID { self.outbox.finish(q) }
                        self.notice("Yanıt alındı ancak sohbet ve notlar okunamadı. Yanıt saklandı, işlem uygulanmadı. Yeniden göndermeden önce kayıtları kontrol et.")
                    }
                } else {
                    self.deliver(call, id: replyID, turn: turn, isFresh: true, notesHeld: profileValid, sourceDraftID: item.sourceDraftID)
                }
                if keeps && !receipt.persisted {
                    self.chatNotice = "Yanıtın kurtarma kopyası kaydedilemedi. Yeniden göndermeden önce sohbeti kontrol et."
                }
                let timing = CoachTiming(at: started, model: item.request.model, answerSeconds: arrived.timeIntervalSince(started),
                                         writeSeconds: Date().timeIntervalSince(arrived), inputTokens: call.inputTokens,
                                         outputTokens: call.outputTokens, costKurus: call.cost.kurus,
                                         firstTextSeconds: firstText.map { max(0, $0.timeIntervalSince(started)) },
                                         queueSeconds: item.queueSeconds,
                                         firstChunkSeconds: live.firstChunkAt.map { max(0, $0.timeIntervalSince(started)) },
                                         incomplete: call.truncated || call.answer.hasIncompleteWarning,
                                         preparationSeconds: item.preparationSeconds + max(0, started.timeIntervalSince(confirmedAt)))
                self.timings = CoachTiming.recent(self.timings + [timing])
            case .failure(let error):
                if countFaults { self.faults.recordFailure(error) }

                let previous = turn.planningDay.flatMap { self.ownerExclusions(turn, on: $0, at: arrived) }
                if let id = self.leavingID {
                    self.failQueued(Self.describe(error), mayHaveArrived: mayHaveArrived)


                    if error == .notSent, !mayHaveArrived, !item.requiresApproval,
                       keeps, profileValid, self.hasKey, CoachVault.apiKey() == key,
                       self.queuePath != .available, self.chatIsSaved, self.outboxSaved,
                       self.chatSnapshotIsCurrent(), turn.chat == self.chats.currentID,
                       let row = self.outbox.items.first(where: { $0.id == id }),
                       let queued = row.enqueuedAt, row.delivery != nil {
                        let failed = self.outbox
                        if self.outbox.retry(id, now: queued, renew: false), !self.outboxSaved { self.outbox = failed }
                    }
                } else { self.notice(Self.describe(error)) }
                if mayHaveArrived, profileValid, turn.chat == self.chats.currentID,
                   error.leavesReadWords {

                    let hasText = !streamed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    let excluded: (DayIntent, Date)?
                    if !self.isRehearsal, !turn.web, !turn.photo, !turn.readOnly,
                       !CoachAnswer.forbidsKeeping(turn.ownerWords), let day = turn.planningDay,
                       arrived >= started, arrived.timeIntervalSince(started) <= 1800,
                       (try? LocalDay(planningDayContaining: arrived, in: .current)) == day {
                        excluded = previous
                    } else { excluded = nil }
                    guard hasText || excluded != nil else { return }
                    let message = hasText
                        ? Bubble.interruptedText(streamed)
                        : "Yanıt alınamadı. Ücret doğrulanamadı. Plan değişmedi."
                    var interrupted = Bubble(fromCoach: true, text: message, note: message)
                    interrupted.storeExclusions(excluded?.0)
                    interrupted.exclusionOrigin = excluded?.1
                    self.bubbles.append(interrupted)
                    if !self.chatIsSaved { self.saveChats() }
                }
            }
        }
    }

    @ObservationIgnored private var firstTextAt: Date?
    @ObservationIgnored private var broughtBack = false







    private func deliver(_ whole: CoachCallResult, id: UUID, turn: CoachKeptReply.Turn, isFresh: Bool, notesHeld: Bool, sourceDraftID: UUID? = nil) {


        let offered = turn.importOnly == true ? whole.importOnly() : whole
        let meaning = CoachTurn(turn.ownerWords)

        let answered = turn.planOnly != true && meaning.refusesPlan ? offered.withoutPlan() : offered

        guard chatSnapshotIsCurrent() else {
            if turn.queueID == leavingID { leavingID = nil }
            return
        }


        let decision = answered.answer.decision
        let stance = CoachStance.read(turn.ownerWords)





        let chatOnly = turn.planOnly != true && !turn.web && !turn.photo && meaning.refusesChanges
        let asksFirst = meaning.needsReview || meaning.conversationOnly || CoachPrompt.mealAdviceOnly(turn.ownerWords)
        let wordsOnly = decision?.textOnly != false || chatOnly || (!isRehearsal && turn.chat == nil) || answered.truncated || answered.answer.hasIncompleteWarning
            || !stance.allowsPlan || turn.isHeld

            || turn.selfStart == true
        let now = Date()
        var conflictingDay = false
        var scopedDay: DayIntent?
        var acknowledgedFuture = false


        let proposedDay = answered.answer.day.flatMap(Self.dayIntent)
        let malformedPlan = !wordsOnly && answered.answer.day != nil && proposedDay == nil
        if !wordsOnly, let proposedDay, let day = turn.planningDay {
            do {
                if let later = try proposedDay.laterDay(saidOn: day, ownerText: turn.ownerWords) {
                    conflictingDay = !CoachPilotState.canPlanAhead(later, today: day)
                }
            }
            catch { conflictingDay = true }
        }
        if !wordsOnly, !conflictingDay, !turn.web, !turn.photo, !answered.usedWeb, turn.chat == chats.currentID,
           let day = turn.planningDay, (try? LocalDay(planningDayContaining: now, in: .current)) == day,
           DayIntent.acknowledges(turn.ownerWords),
           let prior = priorTurn(before: turn.shownWords, throughAcknowledgements: true), prior.fromCoach, !prior.dayApplied {
            let activeScope = prior.refusalScope(on: day, at: now) ?? prior.day
            let stale = prior.receivedAt > now || now.timeIntervalSince(prior.receivedAt) > 1800
                || (try? LocalDay(planningDayContaining: prior.receivedAt, in: .current)) != day
            if stale {


                conflictingDay = prior.day != nil || prior.hasExclusion
                    || DayIntent.refusalScope(in: prior.ownerText, saidOn: day) != nil
                    || DayIntent.hasExplicitPlanDay(prior.ownerText)
            } else if Self.expiredOwnerScope(through: prior, in: bubbles.dropFirst(historyStart), on: day, at: now) {
                conflictingDay = true
            } else if let scope = activeScope ?? (prior.hasExclusion ? nil : DayIntent()) {
                let proposed = proposedDay ?? DayIntent()
                do {
                    acknowledgedFuture = try scope.laterDay(saidOn: day, ownerText: prior.ownerText) != nil
                } catch { acknowledgedFuture = true }
                conflictingDay = proposed.conflictsWithAcknowledgedDay(scope, previousWords: prior.ownerText,
                                                                      reply: turn.ownerWords, saidOn: day)
                if !conflictingDay, !turn.readOnly, !isRehearsal,
                   sourceDraftID == nil || sourceDraftID == prior.id,
                   !CoachAnswer.forbidsKeeping(turn.ownerWords) {
                    scopedDay = proposed.keepingRefusals(from: scope, previousWords: prior.ownerText,
                                                           reply: turn.ownerWords, saidOn: day)
                }
            }
        }
        if !wordsOnly, !conflictingDay, !turn.web, !turn.photo, !answered.usedWeb,
           turn.chat == chats.currentID, let day = turn.planningDay,
           unresolvedAddition(turn, on: day, at: now) {
            conflictingDay = true
        }


        if !wordsOnly, !conflictingDay, !turn.web, !turn.photo, !answered.usedWeb,
           !turn.readOnly, !isRehearsal, turn.chat == chats.currentID,
           let day = turn.planningDay, (try? LocalDay(planningDayContaining: now, in: .current)) == day,
           DayIntent.refusalScope(in: turn.ownerWords, saidOn: day) != nil,
           let (previous, _) = previousOwnerScope(turn, on: day, at: now),
           let scope = previous.addingRefusal(turn.ownerWords, saidOn: day) {
            acknowledgedFuture = scope.forDate != day.description
            do { scopedDay = try proposedDay?.applyingRefusalScope(scope, saidOn: day) }
            catch { conflictingDay = true }
        }
        if isFresh, !isRehearsal, !turn.readOnly, notesHeld, !CoachAnswer.forbidsKeeping(turn.ownerWords) {
            if malformedPlan { faults.record(.invalidPlan) }
            else if conflictingDay { faults.record(.wrongDay) }
        }
        let planOnly = turn.planOnly == true
        if planOnly, let date = turn.planningDay, let plan = scopedDay ?? proposedDay {
            do {
                if try plan.laterDay(saidOn: date, ownerText: turn.ownerWords) != nil { conflictingDay = true }
            } catch { conflictingDay = true }
        }
        let suppressActions = wordsOnly || conflictingDay || malformedPlan
        let call: CoachCallResult
        if suppressActions { call = answered.withoutActions() }
        else { call = answered.scopedReply(draftOnly: planOnly) }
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


            notice(conflictingDay ? "Planın günü uyuşmadı. Hangi gün için planlayalım?" : call.answer.isEmpty ? "Koçun cevabı boş geldi. Bir daha yazar mısın?"
                   : "Notların değişti; eski notlarla sorulan bu cevap konuşmaya eklenmedi. Harcama yine de işlendi.")
            close(); drop()
            return
        }



        let openEnd: String? = malformedPlan && isFresh && !conflictingDay && !turn.readOnly && !turn.web && !turn.photo && !call.truncated
            && (try? LocalDay(planningDayContaining: Date(), in: .current)) == turn.planningDay
            ? DayIntent.openEndQuestion(answered.answer.day.flatMap { try? JSONEncoder().encode($0) }, today: turn.planningDay) : nil
        var display: String
        var ownWords = false
        if !isRehearsal && turn.chat == nil {
            display = Self.detachedBody(answered)
        } else if let openEnd {
            display = openEnd
        } else if malformedPlan {


            display = "Koç bir plan yazdı ama okunamadı; yanıtını bu yüzden göstermiyorum. Hiçbir şey kaydedilmedi."
        } else if suppressActions && answered.answer.reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            display = "Yanıtta gösterilebilecek metin yok. Hiçbir işlem uygulanmadı."
        } else {
            display = call.answer.shownReply
            ownWords = true
        }


        let sent = offered.answer
        if ownWords, suppressActions, sent.day != nil || !sent.commands.isEmpty || !sent.unreadableCommands.isEmpty || !sent.meals.isEmpty
            || !sent.suggestions.isEmpty || !sent.remember.isEmpty {
            display += CoachReplyStatus.dropped
        } else if ownWords, !suppressActions {

            let kept = call.answer
            if (sent.day != nil && kept.day == nil) || kept.commands.count < sent.commands.count || !sent.unreadableCommands.isEmpty
                || kept.meals.count < sent.meals.count || kept.suggestions.count < sent.suggestions.count
                || kept.remember.count < sent.remember.count {
                display += CoachReplyStatus.droppedInPart
            }
        }
        var bubble = Bubble(fromCoach: true, text: display, suggestions: call.answer.suggestions)
        bubble.id = id
        bubble.selfStart = turn.selfStart == true




        if isFresh, !isRehearsal, !turn.web, !answered.usedWeb, !turn.readOnly, !answered.truncated, turn.chat == chats.currentID,
           !answered.answer.hasIncompleteWarning, stance.allowsPlan, !turn.isHeld, turn.selfStart != true {
            bubble.charts = CoachVisual.snapshot(of: display) { [chartRecords] in chartRecords?($0) }
        }
        bubble.meals = call.answer.meals
        bubble.ownerText = turn.ownerWords
        bubble.answers = turn.queueID
        let receivedDay = try? LocalDay(planningDayContaining: bubble.receivedAt, in: .current)
        let sameDay = receivedDay != nil && receivedDay == turn.planningDay
        if sameDay, call.answer.day != nil { bubble.day = scopedDay ?? proposedDay }
        if isFresh, !turn.readOnly, !turn.web, !turn.photo, !call.usedWeb, !call.truncated,
           let sourceDraftID, let today = receivedDay, let proposed = bubble.day,
           let previous = recentCard(at: bubble.receivedAt), previous.id == sourceDraftID,
           visibleDraft?.id == sourceDraftID, let prior = previous.day {
            bubble.day = proposed.keepingRefusals(from: prior, previousWords: previous.ownerText,
                                                  reply: turn.ownerWords, saidOn: today)
        }
        if sameDay, turn.chat == chats.currentID, !isRehearsal, !turn.readOnly,
           !turn.web, !turn.photo, !call.usedWeb, !CoachAnswer.forbidsKeeping(turn.ownerWords),
           let today = receivedDay {


            let keepRefusal = stance.allowsPlan && (decision == .chat || decision == .clarify)
            let textOnly = (!suppressActions || keepRefusal) && call.answer.day == nil && call.answer.commands.isEmpty
                && call.answer.unreadableCommands.isEmpty && call.answer.remember.isEmpty
                && call.answer.appIssues.isEmpty && call.answer.webSearch == nil
                && bubble.suggestions.isEmpty && bubble.meals.isEmpty
            if stance.allowsPlan, bubble.day == nil && (call.truncated || call.answer.hasIncompleteWarning || textOnly),
               turn.startedAt <= bubble.receivedAt, bubble.receivedAt.timeIntervalSince(turn.startedAt) <= 1800 {
                if let (scope, origin) = ownerExclusions(turn, on: today, at: bubble.receivedAt) {
                    bubble.storeExclusions(scope)
                    bubble.exclusionOrigin = origin
                }
            }
        }
        if isFresh, sameDay, !turn.readOnly, !turn.web, !turn.photo, !call.usedWeb, !suppressActions,
           !isRehearsal, turn.chat == chats.currentID, bubble.day != nil {
            bubble.day = Self.activityRevision(bubble, after: bubbles.dropFirst(historyStart), at: bubble.receivedAt)
            if let day = receivedDay {
                let talk = bubbles.dropFirst(historyStart)
                let since = talk.lastIndex(where: \.dayApplied).map { talk[($0 + 1)...] } ?? talk
                let said = since.filter {
                    !$0.fromCoach && $0.note == nil && (try? LocalDay(planningDayContaining: $0.receivedAt, in: .current)) == day
                }.map(\.text)
                bubble.day = bubble.day?.keepingSpokenRefusals(said, saidOn: day)
            }
        }


        let permitsToday: Bool
        if sameDay, let today = receivedDay {
            permitsToday = !planOnly && !acknowledgedFuture && bubble.permitsCurrentEntries(on: today)
        } else { permitsToday = false }



        let besideOther = !permitsToday && sameDay && !planOnly && !acknowledgedFuture
        let entries = permitsToday ? call.answer.commands : besideOther ? call.answer.commands.filter(\.standsBesideAnotherDaysPlan) : []
        let withheldEntries = !permitsToday && (entries.count < call.answer.commands.count || !besideOther && !bubble.meals.isEmpty || !bubble.suggestions.isEmpty)
        if !permitsToday {
            if !besideOther { bubble.meals = [] }
            bubble.suggestions = []
        }
        let unreadableDay = malformedPlan || (call.answer.day != nil && bubble.day == nil)




        let policy: CoachKeepPolicy = CoachKeepPolicy.decide(ownerText: turn.ownerWords, rehearsal: isRehearsal,
                                                             autoRunSmall: autoRunSmall,
                                                             rememberCount: call.answer.remember.count,
                                                             readOnly: turn.readOnly)
        if permitsToday || !entries.isEmpty, let day = turn.planningDay {

            let review = meaning.checked(CoachCommand.review(entries, unreadable: call.answer.unreadableCommands,
                                             today: day, fromWebOrPhoto: call.usedWeb || turn.photo), today: day)
            let made = CoachActionCard.cards(for: review.kept, dropped: review.dropped, doubts: review.doubts, day: day)
            bubble.cards = made.map { (card: CoachActionCard) -> CoachActionCard in stamped(card) }
        }
        if !planOnly, !call.answer.appIssues.isEmpty, policy.storesAppIssues { bubble.appIssues = call.answer.appIssues }







        let canResearch = !turn.web && !answered.usedWeb && !planOnly && turn.importOnly != true
            && turn.selfStart != true && !turn.isHeld && stance.allowsPlan
            && !answered.truncated && !answered.answer.hasIncompleteWarning
            && !conflictingDay && !malformedPlan
            && (isRehearsal || turn.chat != nil)
            && !CoachPrompt.refusesWeb(turn.ownerWords)
        let webQuery: String? = canResearch && (decision == .search || decision == .mixed) ? answered.answer.webSearch : nil

        let carriesPrivate = webQuery.map { q in
            let known = lastContext
            return CoachPrompt.searchCarriesPrivate(q, notes: (known?.profileLines ?? []) + (currentProfile?() ?? []), records: known?.rendered ?? "", said: turn.ownerWords)
        } ?? false
        if !policy.autoSendsWeb || carriesPrivate, let webQuery { bubble.webOffer = webQuery }
        let mayRunMeal = !call.answer.commands.contains { $0.kind == .addMeal || $0.kind == .addRecipeMeal }
            || CoachPrompt.reportsIntake(turn.ownerWords)

        let automatic = mayRunMeal && !asksFirst && !besideOther && webQuery == nil
        if isFresh, automatic, policy.mayAutoRun, bubble.cards.count == 1, bubble.cards[0].runsWithoutTap {

            for i in bubble.cards[0].items.indices { bubble.cards[0].items[i].selected = true }
        }
        if !isFresh { for i in bubble.cards.indices { bubble.cards[i].untickBigSteps() } }

        let overnightRequest = turn.queueID.flatMap { q in
            outbox.items.first { $0.id == q && $0.delivery == .chat && $0.readOnlyAtEnqueue == false &&
                $0.chat == turn.chat && $0.text == turn.ownerWords }
        }

        let isNew = !bubbles.contains { $0.id == id }
        if isNew { bubbles.append(bubble) }



        let saved = isRehearsal || (isNew && chatIsSaved && chatSnapshotIsCurrent()) || saveChats()

        guard saved || CoachReplyStore.load().items.contains(where: { $0.id == id }) else {
            if turn.queueID == leavingID { leavingID = nil }
            if let q = turn.queueID {
                outbox.fail(q, reason: "Cevap geldi ama bu cihaza kaydedilemedi; uygulama kapanırsa kaybolur.", mayHaveArrived: true)
            }
            return
        }
        close()


        var unsaved: [String] = [], known = 0
        let pauseNotes = planOnly || meaning.transient || turn.web || call.usedWeb || turn.learningPaused == true ||
            (!isRehearsal && (!call.answer.remember.isEmpty || policy.asksToRemember) && !chatLearningAllowed())
        if isNew || !isFresh, bubbles.contains(where: { $0.id == id }) {
            if policy.learnsNotes && !pauseNotes {
                var links: [Learned] = []
                for (n, text) in call.answer.remember.enumerated() {
                    switch learn(text, turn.ownerWords, CoachKeptReply.noteID(answer: id, index: n), turn.startedAt) {
                    case .saved(let note), .known(let note, fromThisMessage: true):


                        if !links.contains(where: { $0.noteID == note }) { links.append(Learned(noteID: note, text: text)) }
                    case .known: known += 1
                    case .notKept: break
                    case .failed: unsaved.append(text)
                    }
                }


                if !links.isEmpty, let at = bubbles.firstIndex(where: { $0.id == id }) {
                    let linked = Set(bubbles[at].learned.map(\.noteID))
                    let added = links.filter { !linked.contains($0.noteID) }
                    if !added.isEmpty { bubbles[at].learned.append(contentsOf: added) }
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
        if !suppressActions && pauseNotes && policy.asksToRemember {
            notice("Bu mesaj için sohbetten öğrenme kapalı. Kalıcı not eklemedim. Koç beni nasıl tanıyor? bölümünden kendin ekleyebilirsin.")
        } else if !suppressActions, policy.asksToRemember, shown.learned.isEmpty, unsaved.isEmpty {
            notice(known > 0 ? "Bu zaten hafızada; yeni not eklenmedi."
                   : call.answer.remember.isEmpty ? "Koç neyi hatırlayacağını yazmadı. \"Şunu unutma: …\" diye bir daha yazar mısın?"
                   : "Kalıcı not eklemedim. Geçici bir bilgi olabilir veya not daha önce silinmiş olabilir. Koç beni nasıl tanıyor? bölümünden kontrol edebilirsin.")
        }
        if conflictingDay { notice("Planın günü mesajınla uyuşmadı. Hiçbir işlem yapmadım. Hangi gün için planlayalım?") }
        else if unreadableDay && !sameDay { notice("Yanıt gelene kadar gün değişti. Eski plan bugüne taşınmadı.") }
        else if unreadableDay, openEnd != nil {}
        else if unreadableDay { notice("Plan okunamadı. Bu yanıttaki işlemler uygulanmadı. Gününü yeniden yazar mısın?") }
        if planOnly && (withheldEntries || call.answer.webSearch != nil) {
            notice("Yalnızca plan istedin. Ek kayıt veya arama yapmadım.")
        } else if withheldEntries {
            notice("Bu yanıt başka bir güne ait. Bugünün listesine iş eklemedim.")
        }
        if call.truncated && !call.answer.hasIncompleteWarning { notice("Cevap yarıda kesildi.") }
        guard isFresh else {
            if policy.autoSendsWeb, let webQuery {
                notice("Koç internette \"\(webQuery)\" aramak istemişti; uygulama kapandığı için aramadı. İstersen \"internette bak\" diye yaz.")
            }
            return
        }
        if !planOnly, isNew, saved, chatIsSaved, outboxSaved, policy.mayAutoRun, !suppressActions, sameDay,
           !turn.photo, !turn.web, !call.usedWeb, webQuery == nil, !withheldEntries,
           call.answer.commands.isEmpty, call.answer.unreadableCommands.isEmpty,
           let queued = overnightRequest?.enqueuedAt, let plan = shown.day,
           let target = plan.overnightPlanTarget(ownerText: turn.ownerWords, sent: queued,
                                                 now: shown.receivedAt, zone: .current) {
            overnightPass = OvernightPass(answer: id, target: target, issued: shown.receivedAt)
        }



        if automatic, policy.mayAutoRun, shown.cards.count == 1, let card = shown.cards.first, card.isPending, card.runsWithoutTap {
            runCard(id, card: card.id, autoRan: true)
        }



        if policy.autoSendsWeb, !carriesPrivate, let query = webQuery, let context = lastContext {


            guard isRehearsal || queuePath == .available else {
                notice("Bağlantı doğrulanamadığı için web araması başlamadı. İstersen tekrar aramamı iste.")
                return
            }
            send(.chat, text: "İnternette bak: " + query, context: context, web: true, searchFor: turn.ownerWords)
        }
    }




    private(set) var detachedReplyIDs: [UUID] = []
    @ObservationIgnored private var detachedChats: [UUID: UUID] = [:]
    struct DetachedText: Identifiable {
        let id: UUID
        let text: String
    }





    private func keepsLearning(_ turn: CoachKeptReply.Turn) -> Bool {
        guard !isRehearsal, let learnedWithdrawn else { return true }
        guard let now = learnedWithdrawn() else { return false }
        return turn.keepsLearning(now, none: Self.noWithdrawal)
    }

    func detachedText(_ id: UUID) -> DetachedText? {
        guard chatSnapshotIsCurrent() else { return nil }
        guard !isRehearsal, detachedReplyIDs.contains(id),
              let reply = CoachReplyStore.load().items.first(where: { $0.id == id }),
              reply.turn.chat.map({ chats.deletedConversations.contains($0) }) != true,
              let result = reply.result, let lines = currentProfile?(),
              !reply.turn.hasProfileSnapshot || reply.turn.retainsProfile(lines), keepsLearning(reply.turn) else {
            chatNotice = "Kayıtlı yanıt veya güncel notlar doğrulanamadı."
            return nil
        }
        let prefix = reply.turn.hasProfileSnapshot ? "" : "Eski sürümde gelen bu yanıt güncel notlarla karşılaştırılamıyor. Yalnızca metni gösteriliyor.\n\n"
        return DetachedText(id: id, text: prefix + Self.detachedBody(result))
    }

    private static func detachedBody(_ result: CoachCallResult) -> String {
        let body = result.answer.reply.trimmingCharacters(in: .whitespacesAndNewlines)
        let info = "Bu yanıttaki plan ve işlem kartları, sohbet veya notlar doğrulanamadığı için gösterilmiyor."
        let hasCards = result.answer.day != nil || !result.answer.commands.isEmpty ||
            !result.answer.meals.isEmpty || !result.answer.suggestions.isEmpty
        let text = body.isEmpty ? "Gösterilebilecek yanıt metni yok." : result.answer.shownReply
        return hasCards ? text + "\n\n" + info : text
    }

    func removeDetachedText(_ id: UUID) {
        guard !isRehearsal, detachedReplyIDs.contains(id), chatSnapshotIsCurrent() else { return }
        guard CoachReplyStore.change({ $0.remove(id) }) else {
            chatNotice = "Kayıtlı yanıt kaldırılamadı."
            return
        }
        detachedReplyIDs.removeAll { $0 == id }
        detachedChats[id] = nil
    }






    func bringBackKeptReplies() { recoverReplies(reviewed: []) }

    func keepVerifiedAmounts(_ reviewed: [ReceiptDifference]) {
        guard !reviewed.isEmpty, reviewed == receiptDifferences else { return }
        recoverReplies(reviewed: reviewed)
        if broughtBack && !awaitingProfile { sendNextQueued() }
    }

    private func recoverReplies(reviewed: [ReceiptDifference]) {
        guard chatsProblem == nil, !isRehearsal, !broughtBack, !isSending, pending == nil else { return }
        guard chatSnapshotIsCurrent() else { return }
        guard !CoachReplyStore.busy, Self.liveAttempts.isEmpty else {
            chatNotice = "Başka bir pencerede yanıt bekleniyor. İstek bitince sohbeti yeniden aç."
            return
        }
        guard let kept = checkedRecovery()?.items else { return }
        guard reconcileRecoveredBills(kept, reviewed: reviewed) else {
            chatNotice = Self.receiptWarning
            awaitingProfile = true
            return
        }
        if chatNotice == Self.recoveryWarning || chatNotice == Self.receiptWarning { chatNotice = nil }
        awaitingProfile = false
        broughtBack = true
        for reply in kept {
            guard let result = reply.result else { CoachReplyStore.change { $0.remove(reply.id) }; continue }

            let deleted = reply.turn.chat.map { chats.deletedConversations.contains($0) } ?? false
            if deleted || (reply.shown == true && !chats.hasMessage(reply.id)) {
                if let q = reply.turn.queueID { outbox.finish(q) }
                if outboxSaved { CoachReplyStore.change { $0.remove(reply.id) } }
                continue
            }
            guard reply.turn.hasProfileSnapshot, let chat = reply.turn.chat,
                  chats.conversations.contains(where: { $0.id == chat }) else {
                if let q = reply.turn.queueID { outbox.finish(q) }
                if !detachedReplyIDs.contains(reply.id) {
                    detachedReplyIDs.append(reply.id)
                    detachedChats[reply.id] = reply.turn.chat
                }
                continue
            }
            if let currentProfile {
                guard let lines = currentProfile() else {
                    awaitingProfile = true
                    broughtBack = false
                    return
                }
                guard reply.turn.retainsProfile(lines) else {
                    if let q = reply.turn.queueID { outbox.finish(q) }
                    if outboxSaved { CoachReplyStore.change { $0.remove(reply.id) } }
                    notice("Eski yanıtın notları doğrulanamadı. Yanıt uygulanmadı ve istek tekrarlanmadı.")
                    continue
                }
            }

            guard keepsLearning(reply.turn) else {
                if let q = reply.turn.queueID { outbox.finish(q) }
                if outboxSaved { CoachReplyStore.change { $0.remove(reply.id) } }
                notice("Bu yanıt, sonradan geri aldığın bir öğrenmeyle sorulmuştu. Yanıt gösterilmedi, uygulanmadı ve istek tekrarlanmadı.")
                continue
            }
            if chat != chats.currentID {
                guard chats.open(chat) else { continue }
                showCurrentChat()
            }
            if !bubbles.contains(where: { $0.id == reply.id }) {

                if let last = bubbles.last(where: { $0.note == nil }), !last.fromCoach, last.text == reply.turn.shownWords {} else {
                    var words = Bubble(fromCoach: false, text: reply.turn.shownWords)
                    words.selfStart = reply.turn.selfStart == true
                    bubbles.append(words)
                }
                notice("Uygulama kapanırken gelen cevap geri getirildi; yeniden gönderilmedi.")
            }
            deliver(result, id: reply.id, turn: reply.turn, isFresh: false, notesHeld: true)
        }

        finishAnsweredMessages()
        cleanInterruptedAttempts()
    }

    private func cleanInterruptedAttempts() {
        guard broughtBack, !isSending, !CoachReplyStore.busy, Self.liveAttempts.isEmpty else { return }
        for item in outbox.items where item.phase == .failed && item.chat == chats.currentID {
            guard let attempt = item.attemptID, bubbles.contains(where: { $0.id == attempt }),
                  !chats.hasAnswer(to: item.id), chatSnapshotIsCurrent(),
                  !hasKeptReply(for: item.id) else { continue }
            removeAttemptCopy(item)
        }
    }

    private func hasQueuedAnswer(_ item: CoachOutbox.Item) -> Bool {
        guard let chat = item.chat,
              let thread = chats.conversations.first(where: { $0.id == chat }) else { return false }
        return thread.messages.contains { $0.fromCoach && !$0.isNote && $0.answers == item.id }
    }



    private func finishAnsweredMessages() {
        for item in outbox.items where hasQueuedAnswer(item) {
            if draftHandoff.messageID == item.id { draftHandoff.clear() }
            outbox.finish(item.id)
        }
    }



    func sendWebOffer(_ bubbleID: UUID, context: CoachContext, contextStarted: Date? = nil) {
        guard !isSending, pending == nil, let b = bubbles.firstIndex(where: { $0.id == bubbleID }),
              let query = bubbles[b].webOffer else { return }
        send(.chat, text: "İnternette bak: " + query, context: context, web: true, searchFor: bubbles[b].ownerText, readOnly: true, contextStarted: contextStarted) { [weak self] in
            guard let self, let i = self.bubbles.firstIndex(where: { $0.id == bubbleID }),
                  self.bubbles[i].webOffer == query else { return }
            self.bubbles[i].webOffer = nil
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
        guard chatSnapshotIsCurrent() else { return }
        guard let b = bubbles.firstIndex(where: { $0.id == bubbleID }),
              bubbles[b].learned.indices.contains(index), !bubbles[b].learned[index].undone else { return }
        let chat = chats.currentID
        let original = bubbles[b].learned[index]
        let removed = remove(original.noteID)


        guard chat == chats.currentID, chatSnapshotIsCurrent(),
              let row = bubbles.firstIndex(where: { $0.id == bubbleID }),
              bubbles[row].learned.indices.contains(index),
              bubbles[row].learned[index] == original else { return }
        if removed {
            bubbles[row].learned[index].undone = true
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
        guard chatSnapshotIsCurrent() else { return }
        guard !isSending, !runningCards.contains(cardID), let (b, c) = cardIndex(bubbleID, cardID) else { return }
        bubbles[b].cards[c].toggle(item)
    }




    private func stamped(_ card: CoachActionCard) -> CoachActionCard {
        var card = card
        for i in card.items.indices { card.items[i].expected = runner.stamp(card.items[i].command) }
        return card
    }











    @ObservationIgnored var cardClock: () -> Date = { Date() }

    func runCard(_ bubbleID: UUID, card cardID: UUID, autoRan: Bool = false) {
        guard chatSnapshotIsCurrent() else { return }
        guard !runningCards.contains(cardID), let (b, c) = cardIndex(bubbleID, cardID), bubbles[b].cards[c].isPending else { return }
        guard runningCards.isEmpty else {
            notice("Başka bir kart yapılıyor; o bitince bu kartı yap.")
            return
        }
        let now = try? LocalDay(planningDayContaining: cardClock(), in: .current)
        guard let now, now.description == bubbles[b].cards[c].day else {
            bubbles[b].cards[c].expire()
            return
        }
        let card = bubbles[b].cards[c]


        if bubbles[b].legacy != nil, chats.conversations.contains(where: { thread in
            thread.messages.contains { message in
                (thread.id != chats.currentID || message.id != bubbleID)
                    && message.cards.contains { $0.id == cardID }
            }
        }) {
            chatNotice = "Aynı işlem birden fazla eski kartta görünüyor. İşlem yapılmadı. İlgili ekrandaki kaydı kontrol et."
            return
        }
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
        let runUndo = undo
        if let undo = runUndo {
            do {
                entryID = try undo.begin(lines.map(\.command), card: cardID)
            } catch let f as CoachUndo.Failure {
                if case .unavailable = f { chatNotice = f.text; return }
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
            defer { if let entryID { runUndo?.releaseInterrupted(entryID) } }
            var results = refused
            var chain = CoachTargetChain(targets)
            for (index, command) in lines {



                guard self.chatSnapshotIsCurrent() else {
                    results[index] = .some("Sohbet değişti veya okunamadı. İşlem yapılmadı.")
                    continue
                }
                guard (try? LocalDay(planningDayContaining: self.cardClock(), in: .current)) == now else {
                    results[index] = .some(CoachActionCard.dayChangedReason)
                    continue
                }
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
            self.finishRun(bubbleID, cardID, results: results, entryID: entryID, autoRan: autoRan, undo: runUndo)
        }
    }



    private static func stamps(_ lines: [(index: Int, command: CoachCommand)], _ runner: CoachLineRunner) -> [Int: String] {
        var out: [Int: String] = [:]
        for line in lines {
            if let s = runner.stamp(line.command) { out[line.index] = s }
        }
        return out
    }



    private func finishRun(_ bubbleID: UUID, _ cardID: UUID, results: [Int: String?], entryID: UUID?, autoRan: Bool, undo: CoachUndo?) {
        runningCards.remove(cardID)
        guard let (b, c) = cardIndex(bubbleID, cardID) else { return }
        bubbles[b].cards[c].finish(results, journalID: entryID, autoRan: autoRan)
        guard let undo, let entryID else { return }
        guard (chatIsSaved && chatSnapshotIsCurrent()) || saveChats() else {
            notice("Kartın sonucu sohbete kaydedilemedi; uygulama yeniden açılınca kart \"yapılmış olabilir\" diye işaretlenir.")
            return
        }
        do {
            let kept = try undo.finish(entryID, card: bubbles[b].cards[c])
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
        guard chatSnapshotIsCurrent() else { return }
        guard !runningCards.contains(cardID), let (b, c) = cardIndex(bubbleID, cardID) else { return }
        bubbles[b].cards[c].dismiss()
    }



    func undoCard(_ bubbleID: UUID, card cardID: UUID) {
        guard chatSnapshotIsCurrent() else { return }
        guard let (b, c) = cardIndex(bubbleID, cardID), let undo, !bubbles[b].cards[c].undone,
              let id = undo.localEntryID(for: bubbles[b].cards[c]) else { return }
        guard undo.canRestore else {
            chatNotice = CoachUndo.Failure.unavailable.text
            return
        }


        guard runningCards.isEmpty else { return }
        runningCards.insert(cardID)
        defer { runningCards.remove(cardID) }
        var result = bubbles[b].cards[c]
        let left = undo.undo(id)
        guard let (row, index) = cardIndex(bubbleID, cardID),
              bubbles[row].cards[index] == result, chatSnapshotIsCurrent() else {
            chatNotice = "Geri alma sırasında sohbet değişti. Kayıtları ilgili ekrandan kontrol et."
            return
        }
        result.undone = left == nil
        result.undoNote = left ?? "Geri alındı."
        if left != nil, !undo.has(id) { result.journalID = nil }
        bubbles[row].cards[index] = result

        if !chatIsSaved, chatSnapshotIsCurrent(), !saveChats() {
            chatNotice = "Geri alma sonucu sohbete kaydedilemedi. Yeniden açınca kart eski durumu gösterebilir. Kayıtları ilgili ekrandan kontrol et."
        }
    }


    func canUndo(_ card: CoachActionCard) -> Bool {
        undo?.localEntryID(for: card) != nil
    }


    func hasPendingPlan(_ shown: Bubble) -> Bool {
        bubbles.contains { $0.matchesPendingPlan(shown) }
    }


    func dayApplied(_ bubbleID: UUID) {
        guard let b = bubbles.firstIndex(where: { $0.id == bubbleID }) else { return }
        if visibleDraft?.id == bubbleID { visibleDraft = nil }
        bubbles[b].dayApplied = true
        releaseQueuedCorrection(bubbleID, available: true)
    }

    private func permitsCurrentEntry(_ bubble: Bubble, meal: Bool = false) -> Bool {
        guard meal ? bubble.cameToday(at: Date()) : bubble.permitsCurrentEntries(at: Date()) else {
            suggestionMessage = "Bu öneri başka bir güne ait. Bugüne eklenmedi."
            return false
        }
        return true
    }


    func acceptSuggestion(_ bubbleID: UUID, index: Int, expected: CoachSuggestion? = nil,
                          failureMessage: () -> String? = { nil }, add: (CoachSuggestion) -> Bool) {
        guard runningCards.isEmpty, chatSnapshotIsCurrent() else { return }
        guard let b = bubbles.firstIndex(where: { $0.id == bubbleID }),
              bubbles[b].suggestions.indices.contains(index), !bubbles[b].accepted.contains(index),
              permitsCurrentEntry(bubbles[b]) else { return }
        let current = bubbles[b].suggestions[index]
        if let expected, expected != current {
            suggestionMessage = "Öneri değişti. Güncel satırı kontrol et."
            return
        }

        runningCards.insert(bubbleID)
        defer { runningCards.remove(bubbleID) }
        if add(current) {
            guard let row = bubbles.firstIndex(where: { $0.id == bubbleID }),
                  bubbles[row].suggestions.indices.contains(index), bubbles[row].suggestions[index] == current else { return }
            bubbles[row].accepted.insert(index)
            suggestionMessage = nil
        } else {
            suggestionMessage = failureMessage() ?? "Öneri eklenemedi. Bugün listesini kontrol et."
        }
    }



    @discardableResult



    func acceptMeal(_ bubbleID: UUID, index: Int, edited meal: CoachMeal, expectedID: UUID? = nil,
                    expected: CoachMeal? = nil, eaten: Bool = false, add: (CoachMeal, UUID) -> Bool) -> Bool {
        guard runningCards.isEmpty, chatSnapshotIsCurrent() else { return false }
        guard let b = bubbles.firstIndex(where: { $0.id == bubbleID }),
              bubbles[b].meals.indices.contains(index), bubbles[b].mealIDs.indices.contains(index),
              !bubbles[b].mealsAdded.contains(index), permitsCurrentEntry(bubbles[b], meal: true) else { return false }
        guard eaten || !bubbles[b].mealNeedsHisWord(index) else {
            suggestionMessage = "Yediğini yazmadın; yediysen “Yedim, bugüne ekle”ye dokun."
            return false
        }


        guard CoachMeal.kcalRange.contains(meal.kcal), CoachMeal.proteinRange.contains(meal.protein) else {
            suggestionMessage = "Koçun hesabı makul aralığın dışında; kaydedilmedi. Ona yediğini daha açık yaz."
            return false
        }
        let id = bubbles[b].mealIDs[index]
        let current = bubbles[b].meals[index]
        guard expectedID == nil || expectedID == id, expected == nil || expected == current else {
            suggestionMessage = "Öğün değişti. Güncel satırı kontrol et."
            return false
        }
        runningCards.insert(bubbleID)
        defer { runningCards.remove(bubbleID) }
        if add(meal, id) {
            guard let row = bubbles.firstIndex(where: { $0.id == bubbleID }),
                  bubbles[row].mealIDs.indices.contains(index), bubbles[row].mealIDs[index] == id,
                  bubbles[row].meals.indices.contains(index), bubbles[row].meals[index] == current else { return true }
            bubbles[row].mealsAdded.insert(index)
            suggestionMessage = nil
            return true
        }
        suggestionMessage = "Öğün beslenmeye eklenemedi; tekrar dene."
        return false
    }


    func clear() {
        guard !isSending, pending == nil, runningCards.isEmpty else { return }
        if !isRehearsal, let id = chats.currentID {
            removeChat(id, startFresh: true)
            return
        }
        if let id = chats.currentID { chats.delete(id) }
        chats.newConversation(now: Date())
        showCurrentChat()
    }

    #if AYUMI_SHOTS

    func showShot() {
        bubbles = []
        outbox = CoachOutbox()
        if ShotRoute.name == "koc-bekleyen" {


            if ledger == nil { ledger = AIBudgetLedger() }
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

        let queued = outbox.items.contains { $0.chat == chats.currentID }
        if chatSpaceLow, queued || !(chats.current?.messages.isEmpty ?? false) {
            chatNotice = "Sohbet alanı doldu; yeni sohbet için önce Sohbetler'den eski bir sohbeti sil."
            return
        }
        guard chats.newConversation(now: Date(), reuseEmpty: !queued) else {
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
        cleanInterruptedAttempts()
    }

    func deleteChat(_ id: UUID) {

        guard canSwitchChats, runningCards.isEmpty || id != chats.currentID else { return }
        removeChat(id, startFresh: false)
    }

    private func removeChat(_ id: UUID, startFresh: Bool) {
        guard chatsProblem == nil, let url = Self.chatsURL,
              chats.conversations.contains(where: { $0.id == id }) else { return }
        var next = chats
        next.delete(id)
        if startFresh || next.currentID == nil { next.newConversation(now: Date(), reuseEmpty: false) }

        do { try persistChats(next, to: url) } catch {
            chatNotice = "Sohbet silinemedi. Mesajlar ve sıra korundu."
            return
        }
        chats = next
        if chatNotice == "Sohbet silinemedi. Mesajlar ve sıra korundu." { chatNotice = nil }
        showCurrentChat(alreadySaved: true)
    }


    var chatNotice: String?

    private static var chatsURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("coach-chats.json")
    }


    private static var photoStore: CoachPhotoStore? {
        guard let url = chatsURL else { return nil }
        return CoachPhotoStore(directory: url.deletingLastPathComponent().appendingPathComponent("coach-sent-photos", isDirectory: true))
    }



    private var transientPhotoID: UUID?
    private var transientPhoto: Data?

    private func keepSentPhoto(_ image: ClaudeRequest.ImageData, message: UUID, chat: UUID?, keepOnDisk: Bool) {
        guard image.mediaType == "image/jpeg", let jpeg = Data(base64Encoded: image.base64),
              !jpeg.isEmpty, jpeg.count <= CoachImage.maxBytes else { return }
        if keepOnDisk, !isRehearsal, chatIsSaved, let chat, let store = Self.photoStore {
            do {
                guard CoachDisk.allows("sohbet") else { throw CocoaError(.fileWriteUnknown) }
                try store.save(jpeg, chat: chat, message: message)
                return
            } catch {
                chatNotice = "Fotoğraf bu cihaza kaydedilemedi; yalnız açık sohbette görünecek."
            }
        } else if keepOnDisk, !isRehearsal {
            chatNotice = "Fotoğraf sohbetle birlikte kaydedilemedi; yalnız açık sohbette görünecek."
        }
        transientPhotoID = message
        transientPhoto = jpeg
    }

    func sentPhoto(_ message: UUID) -> Data? {
        guard bubbles.contains(where: { $0.id == message && !$0.fromCoach && $0.text.hasPrefix("📷 ") }) else { return nil }
        if transientPhotoID == message { return transientPhoto }
        guard !isRehearsal, let chat = chats.currentID, let store = Self.photoStore else { return nil }
        return try? store.data(chat: chat, message: message)
    }

    private func loadChats() {
        guard !isRehearsal, let url = Self.chatsURL else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                let data = try Data(contentsOf: url)
                chats = try CoachChatLog.decode(data)
                loadedChats = data
            } catch CoachChatLog.Problem.newerSchema {
                chatsProblem = "Sohbetler uygulamanın daha yeni bir sürümüyle kaydedilmiş; bu cihazdaki uygulamayı güncelle. Eski sohbetlere dokunulmadı, yeni mesajlar kaydedilmiyor."
                return
            } catch {
                chatsProblem = "Kayıtlı sohbetler okunamadı; dosyaya dokunulmadı, yeni mesajlar kaydedilmiyor."
                return
            }
        }
        if chats.current != nil, let loadedChats {
            chatBytes = loadedChats.count
            if chatSpaceLow {
                chatNotice = "Sohbet alanının çoğu doldu; Sohbetler'den eski sohbetleri silersen yeni mesajlar kaydedilmeye devam eder."
            }
            showCurrentChat(alreadySaved: true)
            return
        }
        if chats.current == nil {

            if chats.isFull, let recent = chats.byRecent.first { _ = chats.open(recent.id) }
            else { chats.newConversation(now: Date()) }
        }
        showCurrentChat()
    }


    private func showCurrentChat(alreadySaved: Bool = false) {



        let now = Date()
        let shown = visibleDraft
        let unavailable = unavailableDraftID
        let old = modesChat != nil && modesChat == chats.currentID && (shown != nil || unavailable != nil)
            ? recentCard(at: now) : nil
        overnightPass = nil
        draftHandoff.clear()
        unavailableDraftID = nil
        visibleDraft = nil
        restoringChats = true
        defer {
            restoringChats = false
            if alreadySaved {
                chatIsSaved = true
                cleanDeletedChats()
            } else { saveChats() }
        }

        if modesChat != chats.currentID {
            transientPhotoID = nil
            transientPhoto = nil
            suggestionMessage = nil
            modesChat = chats.currentID
            lessonMode = false
        }
        guard let c = chats.current else { bubbles = []; historyStart = 0; return }
        bubbles = c.messages.map { Self.bubble($0) }
        historyStart = min(c.historyStart, bubbles.count)
        if let latest = bubbles.last, latest.day != nil, !latest.dayApplied, bubbles.count > historyStart {
            let restored = Self.activityRevision(latest, after: bubbles.dropFirst(historyStart).dropLast(), at: now)
            if restored != latest.day { bubbles[bubbles.count - 1].day = restored }
        }
        if let old, let current = recentCard(at: now), current.matchesPendingPlan(old) {
            if shown?.id == current.id { visibleDraft = shown }
            if unavailable == current.id { unavailableDraftID = unavailable }
        }
    }



    private var chatBytes = 0
    var chatSpaceLow: Bool { chatBytes * 10 >= CoachChatLog.maxEncodedBytes * 8 }


    @discardableResult
    private func saveChats() -> Bool {
        chatIsSaved = writeChats()
        if chatIsSaved { cleanDeletedChats() }
        return chatIsSaved
    }

    private func cleanDeletedChats() {
        if !isRehearsal, let store = Self.photoStore {
            let dropped = Dictionary(uniqueKeysWithValues: chats.conversations.filter { !$0.droppedMessages.isEmpty }
                .map { ($0.id, Set($0.droppedMessages)) })
            do { try store.purge(deletedChats: Set(chats.deletedConversations), dropped: dropped) }
            catch { chatNotice = "Silinen sohbete ait fotoğraf kopyası cihazdan kaldırılamadı. Uygulamayı yeniden açıp kontrol et." }
        }
        if !readOnlyChats.isEmpty {
            for id in chats.deletedConversations { readOnlyChats.remove(id) }
        }
        if !detachedChats.isEmpty {
            let removed = detachedChats.compactMap { id, chat in chats.deletedConversations.contains(chat) ? id : nil }
            if !removed.isEmpty {
                let ids = Set(removed)
                if CoachReplyStore.change({ box in
                    for id in ids { box.remove(id) }
                }) {
                    detachedReplyIDs.removeAll { ids.contains($0) }
                    for id in ids { detachedChats[id] = nil }
                } else {
                    chatNotice = "Silinen sohbete ait yanıtlar cihazdan kaldırılamadı."
                }
            }
        }
        if !outbox.items.isEmpty && !chats.deletedConversations.isEmpty {
            let deleted = Set(chats.deletedConversations)
            for item in outbox.items {
                if let chat = item.chat, deleted.contains(chat) { outbox.cancel(item.id) }
            }
        }
    }

    @ObservationIgnored private var chatIsSaved = true



    @ObservationIgnored private var loadedChats: Data?

    func chatSnapshotIsCurrent() -> Bool {

        if isRehearsal || (chatsProblem != nil && chats.currentID == nil) { return true }
        guard let url = Self.chatsURL else { return false }
        do {
            if try Data(contentsOf: url) == loadedChats { return true }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            if loadedChats == nil { return true }
        } catch {
            chatNotice = "Güncel sohbet okunamadı. Cihazın kilidini açıp tekrar dene."
            return false
        }
        chatNotice = "Sohbetler başka bir pencerede değişti. Güncel pencereyi kullan veya uygulamayı yeniden aç."
        return false
    }

    private func persistChats(_ log: CoachChatLog, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard chatSnapshotIsCurrent() else { throw CoachChatLog.Problem.conflict("snapshot") }
        let data = try log.encoded()
        guard CoachDisk.allows("sohbet") else { throw CocoaError(.fileWriteUnknown) }
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
        loadedChats = data
        chatBytes = data.count
        if chatSpaceLow {
            chatNotice = "Sohbet alanının çoğu doldu; Sohbetler'den eski sohbetleri silersen yeni mesajlar kaydedilmeye devam eder."
        } else if chatNotice?.hasPrefix("Sohbet alan") == true || chatNotice?.hasPrefix("Sohbet bu cihaza") == true
                    || chatNotice?.hasPrefix("Geri alma sonucu sohbete kaydedilemedi.") == true {
            chatNotice = nil
        }
    }

    private func writeChats() -> Bool {
        guard !restoringChats, !isRehearsal, chatsProblem == nil, let url = Self.chatsURL else { return false }
        chats.setCurrentMessages(bubbles.map { Self.message($0) }, historyStart: historyStart, now: Date())
        do {
            try persistChats(chats, to: url)
            return true
        } catch CoachChatLog.Problem.conflict {
            return false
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
        guard chatSnapshotIsCurrent() else { return .busy("Güncel sohbet penceresinden eşitle.") }


        guard chatIsSaved || saveChats() else { return .busy("Sohbet kaydedilemedi. Eşitleme bekliyor.") }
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

        guard chatSnapshotIsCurrent() else { return "Güncel sohbet penceresinden eşitle." }
        guard chatIsSaved || saveChats() else { return "Sohbet kaydedilemedi. Diğer cihazın sohbetleri alınmadı." }
        do {
            let theirs = try CoachChatLog.decode(document.payload)
            var joined = preferringOther
                ? try chats.joinedChoosing(theirs) { whole in
                    guard let data = try? whole.encoded() else { return false }
                    return setAside(SyncDocument(schemaVersion: CoachChatLog.schemaVersion, payload: data))
                }
                : try chats.merged(with: theirs)
            if joined.currentID == nil { joined.newConversation(now: Date()) }
            try persistChats(joined, to: url)
            chats = joined
            finishAnsweredMessages()
            showCurrentChat(alreadySaved: true)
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
        m.charts = b.charts.isEmpty ? nil : b.charts
        m.chartConflicts = b.chartConflicts.isEmpty ? nil : b.chartConflicts
        m.selfStart = b.selfStart ? true : nil
        m.excludedStudyDate = b.excludedStudyDate
        m.excludedActivities = b.excludedActivities
        m.exclusionOrigin = b.exclusionOrigin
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
        b.selfStart = m.selfStart == true
        let kept = CoachVisual.kept(m.charts, conflicts: m.chartConflicts, text: m.text, ofCoachAnswer: m.fromCoach && !m.isNote && m.selfStart != true)
        b.charts = kept.charts
        b.chartConflicts = kept.conflicts
        b.excludedStudyDate = m.excludedStudyDate
        b.excludedActivities = m.excludedActivities
        b.exclusionOrigin = m.exclusionOrigin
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
        case .budget(.busy): return "Önceki bir isteğin cevabı gelmedi; ücret kesilmiş olabilir. Bu mesaj gönderilmedi ve yazdığın duruyor. Üstteki uyarıya dokunup o isteğin tutarını seç, sonra yeniden gönder."
        case .budget(.overBudget(let left, let need)):
            return "Bu ayın bütçesi yetmiyor (kalan \(left), bu istek için en fazla \(need) ayrılır)."
        case .budget: return "Bütçe defteri bu isteği kabul etmedi."
        case .notSent: return "İstek gönderilmedi. Bağlantıyı ve güncel notlarını kontrol et. Bu deneme ücretlendirilmedi."
        case .lost: return "Bağlantı koptu. Ücretlendirilmiş olabilir; tutar ayrılmış olarak duruyor."
        case .refused: return "Koç bu isteğe cevap vermedi. Farklı sorabilirsin."
        case .rejected(let status, let kind):
            if let limit = ProviderLimit.notice(kind) { return limit }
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



@MainActor
@Observable
final class CoachFaultCounts {
    enum Kind: String, CaseIterable {
        case connection, server, partial, invalidPlan, wrongDay, ledger, recovery

        var title: String {
            switch self {
            case .connection: return "Bağlantı kesildi"
            case .server: return "Sunucu isteği tamamlayamadı"
            case .partial: return "Yanıt eksik veya okunamadı"
            case .invalidPlan: return "Plan okunamadı"
            case .wrongDay: return "Planın günü doğrulanamadı"
            case .ledger: return "Bütçe kaydına erişilemedi"
            case .recovery: return "Kurtarma kopyası kaydedilemedi"
            }
        }
    }

    #if SWIFT_PACKAGE
    static let live = CoachFaultCounts(key: nil)
    #else
    static let live = CoachFaultCounts(key: "coach.faultCounts.v1")
    #endif
    private let key: String?
    private var counts: [String: Int] = [:]

    init(key: String?) {
        self.key = key
        guard let key, let saved = UserDefaults.standard.dictionary(forKey: key) else { return }
        for kind in Kind.allCases {
            if let value = saved[kind.rawValue] as? Int, value > 0 {
                counts[kind.rawValue] = min(value, 999_999)
            }
        }
    }

    func count(_ kind: Kind) -> Int { counts[kind.rawValue] ?? 0 }
    var recorded: [Kind] { Kind.allCases.filter { count($0) > 0 } }

    func record(_ kind: Kind) {
        let next = min(count(kind) + 1, 999_999)
        counts[kind.rawValue] = next
        if let key { UserDefaults.standard.set(counts, forKey: key) }
    }

    func recordFailure(_ error: CoachCallError) {
        switch error {
        case .lost: record(.connection)
        case .uncertain: record(.server)
        case .nothingToShow, .unreadable: record(.partial)
        case .ledgerUnavailable, .ledgerUnsavedAfterSend: record(.ledger)
        default: break
        }
    }

    func clear() {
        counts = [:]
        if let key { UserDefaults.standard.removeObject(forKey: key) }
    }
}



final class LiveReply: @unchecked Sendable {
    private let lock = NSLock()
    private var reader: CoachReplyReader?
    private var text = ""
    private var first: Date?
    private var firstChunk: Date?
    var firstChunkAt: Date? {
        lock.lock()
        defer { lock.unlock() }
        return firstChunk
    }
    private var waiting = false
    private var stopped = false
    private let show: @MainActor (String, Date) -> Void
    private let pace: @MainActor () async -> Void
    @MainActor private var showedReadableText = false

    private let isPlain: Bool



    func restart() {
        lock.lock()
        guard !stopped else { lock.unlock(); return }
        text = ""
        first = nil
        reader = isPlain ? nil : CoachReplyReader()
        lock.unlock()
        Task { @MainActor in
            self.showedReadableText = false
            self.show("", Date())
        }
    }

    init(isPlain: Bool, pace: @escaping @MainActor () async -> Void = {
        try? await Task.sleep(nanoseconds: 100_000_000)
    }, show: @escaping @MainActor (String, Date) -> Void) {
        self.isPlain = isPlain
        reader = isPlain ? nil : CoachReplyReader()
        self.pace = pace
        self.show = show
    }

    func add(_ raw: String) {
        lock.lock()
        guard !stopped else { lock.unlock(); return }
        if firstChunk == nil && !raw.isEmpty { firstChunk = Date() }
        let words = reader?.take(raw) ?? raw
        guard !words.isEmpty, !stopped else { lock.unlock(); return }
        text += words
        if first == nil { first = Date() }
        guard !waiting else { lock.unlock(); return }
        waiting = true
        lock.unlock()
        Task { @MainActor in


            if self.showedReadableText { await self.pace() }
            if let (text, first) = self.taken() {
                if !self.showedReadableText { self.showedReadableText = !CoachMarkdown.liveText(text).isEmpty }
                self.show(text, first)
            }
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



struct CoachDayBook: CoachLook.Source, Equatable {
    let state: CoachPilotState
    let today: LocalDay


    enum Books: Equatable, Sendable {

        case unreadable
        case read([CoachLook.Entry])
    }
    var books: Books? = nil

    var reviews: [CoachLook.Entry] = []
    var wrongs: [CoachLook.Entry] = []
    var studyDays: [String: [String]] = [:]



    var daysUnreadable = false


    var life: LifePilotState? = nil


    var lifeUnreadable = false



    var talks: CoachTalkLook? = nil

    var topics: [CoachLook.Topic] {
        [.gun, .hedefler, .aliskanliklar] + (books == nil ? [] : [.kitaplar, .tekrarlar, .yanlislar])
            + (life == nil && !lifeUnreadable ? [] : [.olcumler, .beslenme, .antrenmanlar, .etkinlikler, .hatirlaticilar])
            + (talks == nil ? [] : [.sohbetler])
    }
    private func asked(_ day: String) -> LocalDay? {
        let p: [Int] = day.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? try? LocalDay(year: p[0], month: p[1], day: p[2]) : nil
    }
    func lines(_ topic: CoachLook.Topic, day: String, about: String) -> [String]? {
        if case .lines(let l) = read(topic, day: day, about: about) { return l }
        return nil
    }
    func read(_ topic: CoachLook.Topic, day: String, about: String) -> CoachLook.Read {
        func named(_ rows: [(title: String, lines: [String])]) -> CoachLook.Read {
            CoachLook.read(rows.map { CoachLook.Entry(title: $0.title, lines: $0.lines) }, about: about)
        }
        if [.kitaplar, .tekrarlar, .yanlislar].contains(topic), let books {
            guard case .read(let entries) = books else { return .unreadable }
            return CoachLook.read(topic == .kitaplar ? entries : topic == .tekrarlar ? reviews : wrongs, about: about)
        }
        if daysUnreadable, [.gun, .hedefler, .aliskanliklar].contains(topic) { return .unreadable }
        if topic == .aliskanliklar { return named(state.lookHabits(today: today)) }
        if topic == .hedefler {
            let past = state.lookPastPeriods().map { CoachLook.Entry(title: $0.title, lines: $0.lines) }

            guard !past.isEmpty else { return .lines(["Kapanmış dönem yok. Açık hedefler önündeki özette."]) }
            return CoachLook.read(past, about: about)
        }
        if topic == .sohbetler, let talks { return talks.read(day: day, about: about, zone: .current) }
        if [.olcumler, .beslenme, .antrenmanlar, .etkinlikler, .hatirlaticilar].contains(topic), lifeUnreadable { return .unreadable }
        if topic == .olcumler, let life { return named(life.lookMeasurements(now: Date())) }
        if topic == .antrenmanlar, let life { return named(life.lookWorkouts()) }
        if topic == .etkinlikler, let life { return named(life.lookEvents(today: today)) }
        if topic == .hatirlaticilar, let life { return named(life.lookReminders(today: today)) }
        if topic == .beslenme, let life {

            guard let on = day.isEmpty ? today : asked(day) else { return .unreadable }
            guard on <= today, let first = try? today.adding(days: -CoachPilotState.lookBack), on >= first else { return .notAllowed }
            return .lines(life.lookMealLines(on: on, today: today))
        }
        guard topic == .gun else { return .notAllowed }
        let p: [Int] = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, let asked = try? LocalDay(year: p[0], month: p[1], day: p[2]) else { return .unreadable }

        do {
            guard var lines = try state.lookLines(on: asked, today: today) else { return .notAllowed }
            lines += life?.lookDayLines(on: asked) ?? []
            lines += studyDays[asked.description] ?? []

            if lifeUnreadable { lines.append("Yaşam kayıtları (etkinlik, spor, uyku) şu an okunamadı; yok demek değildir.") }
            if books == .unreadable { lines.append("TUS kayıtları şu an okunamadı; yok demek değildir.") }
            return lines.isEmpty ? .none : .lines(lines)
        } catch {
            return .unreadable
        }
    }
}
