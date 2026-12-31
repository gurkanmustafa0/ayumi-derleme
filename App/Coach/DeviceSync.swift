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
#if canImport(SyncContracts)
import SyncContracts
#endif
#if canImport(StudyDomain)
import StudyDomain
#endif
#if canImport(CoachDomain)
import CoachDomain
#endif
#if canImport(LifeDomain)
import LifeDomain
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif










enum PilotDocumentRules {
    static let supportedSchema: [OwnerModule: Int] = [
        .coach: CoachPilotState.schemaVersion,
        .study: PilotStudyWorkspace.schemaVersion,
        .life: LifePilotState.schemaVersion,
        .memoryAI: MemoryPilotState.schemaVersion
    ]

    static var validators: [OwnerModule: (_ schemaVersion: Int, _ payload: Data) throws -> Void] { [
        .coach: { _, payload in _ = try CoachPilotSession.decode(payload) },
        .study: { schema, payload in _ = try PilotStudyOwnerSession.decode(.init(schema: schema, data: payload)) },
        .life: { _, payload in _ = try LifePilotSession.decode(payload) },
        .memoryAI: { _, payload in _ = try MemoryPilotState.decode(payload) }
    ] }

    static func title(_ module: OwnerModule) -> String { title(SyncModule(module)) }

    static func title(_ module: SyncModule) -> String {
        switch module {
        case .coach: return "Bugün ve plan"
        case .life: return "Yaşam"
        case .study: return "TUS"
        case .memoryAI: return "Koçun notları"
        case .coachChat: return "Koç sohbetleri"
        }
    }



    static func check(_ module: SyncModule, _ document: SyncDocument) -> String? {
        if let owner = module.document {
            return SyncSchemaGate.check(document, supported: supportedSchema[owner], validate: validators[owner])
        }
        return SyncSchemaGate.check(document, supported: CoachChatLog.schemaVersion,
                                    validate: { _, payload in _ = try CoachChatLog.decode(payload) })
    }




    static func hasContent(_ module: SyncModule, _ document: SyncDocument) -> Bool {
        switch module {
        case .coach: return (try? CoachPilotSession.decode(document.payload))?.holdsOwnerContent ?? true
        case .life: return (try? LifePilotSession.decode(document.payload))?.holdsOwnerContent ?? true
        case .study:
            return (try? PilotStudyOwnerSession.decode(.init(schema: document.schemaVersion, data: document.payload)))?.holdsOwnerContent ?? true
        case .memoryAI: return (try? MemoryPilotState.decode(document.payload))?.holdsOwnerContent ?? true
        case .coachChat: return (try? CoachChatLog.decode(document.payload))?.holdsOwnerContent ?? true
        }
    }


    static func summary(_ module: SyncModule, _ document: SyncDocument) -> String {
        let size = document.payload.count < 1024 ? "\(document.payload.count) bayt" : "\(document.payload.count / 1024) KB"
        func line(_ parts: [String]) -> String { (parts.filter { !$0.isEmpty } + [size]).joined(separator: " · ") }
        func count(_ n: Int, _ what: String) -> String { n == 0 ? "" : "\(n) \(what)" }
        switch module {
        case .coach:
            guard let s = try? CoachPilotSession.decode(document.payload) else { return size }
            let tasks = s.days.values.reduce(0) { $0 + $1.tasks.count }
            return line([count(s.days.count, "gün"), count(tasks, "görev"), count(s.routine?.items.count ?? 0, "tekrar eden iş"),
                         count((s.goals?.longTerm.count ?? 0) + (s.goals?.past.count ?? 0), "hedef")])
        case .life:
            guard let s = try? LifePilotSession.decode(document.payload) else { return size }
            return line([count(s.meals.count, "öğün"), count(s.workouts.count, "antrenman"), count(s.recipes.count, "tarif"),
                         count(s.events.count, "takvim olayı"), count(s.sleep.count, "uyku"), count(s.measurements.count, "ölçüm")])
        case .study:
            guard let w = try? PilotStudyOwnerSession.decode(.init(schema: document.schemaVersion, data: document.payload)) else { return size }
            let records = (try? w.journal.projection().records.count) ?? 0
            return line([count(records, "çalışma kaydı"), count(w.cardStore.cards.count, "kart"),
                         count(w.journal.catalog.sources.count, "kitap")])
        case .memoryAI:
            guard let s = try? MemoryPilotState.decode(document.payload) else { return size }
            return line([count(s.facts.count, "not"), count(s.answers.count, "cevap")])
        case .coachChat:
            guard let log = try? CoachChatLog.decode(document.payload) else { return size }
            return line([count(log.conversations.count, "sohbet"), count(log.conversations.reduce(0) { $0 + $1.messages.count }, "mesaj")])
        }
    }
}



struct ChatSyncHooks {
    var read: () -> SyncLocalRead


    var join: (_ document: SyncDocument, _ preferringOther: Bool) -> String?
}


@MainActor
final class PilotDocuments: SyncLocalDocuments {
    private let store: PilotFileStore



    var didWrite: (SyncModule) -> Void = { _ in }




    var holdIncoming: (OwnerModule) -> String? = { _ in nil }
    var chat: ChatSyncHooks?

    init(store: PilotFileStore) { self.store = store }

    func read(_ module: SyncModule) -> SyncLocalRead {
        guard let owner = module.document else {
            return chat?.read() ?? .busy("Koç ekranı henüz hazır değil.")
        }
        guard let schema = PilotDocumentRules.supportedSchema[owner] else { return .unreadable("Bu bölüm tanınmıyor.") }
        if let why = holdIncoming(owner) { return .busy(why) }
        do {
            guard let stored = try store.load(owner, supportedSchema: schema) else { return .missing }
            let document = SyncDocument(schemaVersion: stored.schemaVersion, payload: stored.payload)
            if let why = outgoingProblem(module, document) { return .unreadable(why) }
            return .document(document)
        } catch PilotStoreError.unsupportedSchema {
            return .unreadable("Bu bölüm daha yeni bir sürümle yazılmış; bu cihazdaki uygulamayı güncelle.")
        } catch {
            return .unreadable("Bu bölümün dosyası okunamadı ya da bozuk; Veri ekranına bak.")
        }
    }

    func outgoingProblem(_ module: SyncModule, _ document: SyncDocument) -> String? {
        SyncSchemaGate.outgoingProblem(PilotDocumentRules.check(module, document))
    }

    func apply(_ module: SyncModule, _ document: SyncDocument) -> String? { write(module, document, chosen: false) }

    func supportedSchema(_ module: SyncModule) -> Int? {
        guard let owner = module.document else { return CoachChatLog.schemaVersion }
        return PilotDocumentRules.supportedSchema[owner]
    }

    func adopt(_ module: SyncModule, _ document: SyncDocument) -> String? { write(module, document, chosen: true) }

    private func write(_ module: SyncModule, _ document: SyncDocument, chosen: Bool) -> String? {
        if let why = PilotDocumentRules.check(module, document) { return why }
        guard let owner = module.document else {
            guard let chat else { return "Koç ekranı henüz hazır değil." }
            if let why = chat.join(document, chosen) { return why }
            didWrite(module)
            return nil
        }
        if let why = holdIncoming(owner) { return why }
        do { try store.save(document.payload, module: owner, schemaVersion: document.schemaVersion) }
        catch PilotStoreError.unsupportedSchema {
            return "Diğer cihaz daha eski bir sürüm kullanıyor. İki cihazı da güncelle ve yeniden eşitle."
        } catch {
            return "\(PilotDocumentRules.title(module)) bu cihaza yazılamadı; kayıt bozuk olabilir (Veri ekranına bak)."
        }
        didWrite(module)
        return nil
    }
}


struct ServerSyncTransport: SyncTransport {
    let server: URL
    let key: String



    var liveEpoch: UInt64? = nil

    func pull() async throws -> (epoch: UInt64, envelopes: [SyncEnvelope]) {
        let (data, status) = try await call("GET", "/app/sync", body: nil)
        if status == SyncProtocol.outdatedStatus { throw ClaudeLink.LinkError(text: SyncProtocol.outdatedMessage, status: status) }
        guard status == 200, let wire = try? JSONDecoder().decode(SyncWirePull.self, from: data) else {
            throw ClaudeLink.LinkError(text: "Sunucunun eşitleme cevabı okunamadı.", status: status)
        }

        guard let envelopes = try? wire.decoded() else {
            throw ClaudeLink.LinkError(text: "Sunucuda tanınmayan bir kayıt var; eşitleme durdu.", status: status)
        }
        return (wire.epoch, envelopes)
    }

    func push(_ push: SyncPush) async throws -> SyncPushAnswer {
        let body = try JSONEncoder().encode(SyncWirePush(push))
        let (data, status) = try await call("POST", "/app/sync/push", body: body)
        switch status {
        case 200: return .accepted
        case 409:
            guard let refusal = try? JSONDecoder().decode(SyncWireRefusal.self, from: data) else {
                throw ClaudeLink.LinkError(text: "Sunucunun cevabı okunamadı.", status: status)
            }
            return .refused(epoch: refusal.epoch, current: refusal.current?.envelope)
        default:

            switch SyncProtocol.pushFailure(status: status) {
            case let .notTaken(why): return .notTaken(why)
            case let .stop(why): throw ClaudeLink.LinkError(text: why, status: status)
            }
        }
    }




    func readLive() async throws -> Data {
        let (data, status) = try await call("GET", "/app/sync/live", body: nil, live: true)
        guard status == 200 else { throw ClaudeLink.LinkError(text: "Sayaç bilgisi okunamadı.", status: status) }
        return data
    }




    func sendLive(_ timer: LiveTimer?, deviceID: UUID, seq: Int) async throws {
        let status: Int
        if var timer {
            struct Body: Encodable { let timer: LiveTimer }
            timer.seq = seq
            (_, status) = try await call("PUT", "/app/sync/live", body: try LiveTimer.encoder().encode(Body(timer: timer)), live: true)
        } else {
            (_, status) = try await call("DELETE", "/app/sync/live?device=" + deviceID.uuidString + "&seq=" + String(seq), body: nil, live: true)
        }
        guard status == 200 else { throw ClaudeLink.LinkError(text: "Sayaç bilgisi gönderilemedi.", status: status) }
    }




    func sendLiveAnswer(_ answer: LiveTimer.Answer) async throws {
        let (_, status) = try await call("PUT", "/app/sync/live/answer", body: try LiveTimer.encoder().encode(answer), live: true)
        guard status == 200 else { throw ClaudeLink.LinkError(text: "Yanıt gönderilemedi.", status: status) }
    }

    private func call(_ method: String, _ path: String, body: Data?, live: Bool = false) async throws -> (Data, Int) {
        guard let url = URL(string: path, relativeTo: server) else { throw ClaudeLink.LinkError(text: "Bağlantı ayarı eksik.") }
        var request = URLRequest(url: url, timeoutInterval: 45)
        request.httpMethod = method
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")

        request.setValue(SyncProtocol.version, forHTTPHeaderField: SyncProtocol.header)
        if live, let liveEpoch { request.setValue(String(liveEpoch), forHTTPHeaderField: "X-Data-Epoch") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 {
            throw ClaudeLink.LinkError(text: "Anahtar geçersiz. Kurulum sayfasından yeni bağlantı satırı alıp yeniden yapıştır.", status: 401)
        }
        return (data, status)
    }
}

@MainActor
@Observable
final class DeviceSync {


    static let enabledKey = SyncSwitches.enabledKey



    private(set) var switches: SyncSwitches
    private(set) var isRunning = false
    private(set) var lastRun: Date?
    private(set) var lastReport = SyncRunReport()
    private(set) var problem: String?


    private(set) var replicaProblem: String?


    private(set) var serverWiped: UInt64?



    private(set) var joinWaiting: UInt64?
    private(set) var archive: [SyncArchiveStore.Entry] = []

    private(set) var firstLook: SyncFirstPreview?
    private(set) var preparingFirstLook = false
    @ObservationIgnored private let archiveStore = SyncArchiveStore(folder: DeviceSync.replicaURL.deletingLastPathComponent().appendingPathComponent("sync-arsiv", isDirectory: true))
    private var replica: SyncReplica


    private var switchRun = 0

    @ObservationIgnored let documents: PilotDocuments
    @ObservationIgnored private let store: PilotFileStore

    @ObservationIgnored var credentials: () -> (server: URL, key: String, stamp: String)? = { nil }

    @ObservationIgnored var onModuleChanged: (SyncModule) -> Void = { _ in }

    @ObservationIgnored var holdBridgeUploads: (Bool) -> Void = { _ in }

    @ObservationIgnored var isHeld: () -> Bool = { false }


    @ObservationIgnored var onRealStart: () -> Void = {}

    @ObservationIgnored private var rerunQueued = false



    private(set) var roundSinceActive = false

    init(store: PilotFileStore) {
        self.store = store
        documents = PilotDocuments(store: store)
        switches = SyncSwitches.load(.standard)
        replica = Self.makeReplica(SyncReplicaState(epoch: 1))
        loadReplica()
        archive = archiveStore.list()
        documents.didWrite = { [weak self] module in self?.onModuleChanged(module) }
        if switches.started, replica.state.blockedEpoch != nil, hasSyncedRecords { serverWiped = replica.state.blockedEpoch }
    }




    nonisolated static func makeReplica(_ state: SyncReplicaState) -> SyncReplica {
        SyncReplica(state: state, keyMergers: [
            SyncModules.key(.coach): SyncModules.documentMerger(maxSchema: CoachPilotState.schemaVersion) {
                CoachPilotState.syncMerge(base: $0, local: $1, remote: $2)
            }
        ], unions: [
            SyncModules.key(.coachChat): SyncModules.documentUnion(maxSchema: CoachChatLog.schemaVersion) { local, remote in
                SyncModules.fitted(schemaVersion: CoachChatLog.schemaVersion) { CoachChatLog.syncUnion(local, remote, maxBytes: $0) }
            }
        ])
    }




    var enabled: Bool { switches.mayRun }



    var summaryBasis: [String: String]? {
        guard enabled, waiting.isEmpty, quarantined.isEmpty else { return nil }
        return SyncModules.summaryBasis(replica.state)
    }
    var chatEnabled: Bool { switches.chat }

    func setEnabled(_ on: Bool) {
        switchRun += 1
        if on && !switches.started {


            Task { await prepareFirstStart() }
            return
        }
        switches.enabled = on
        switches.save(.standard)
        if on { Task { await run() } } else { problem = nil; firstLook = nil }
    }

    func setChatEnabled(_ on: Bool) {
        switchRun += 1
        switches.chat = on
        switches.save(.standard)


        if on { Task { await run() } }
    }





    var clockMayMove: Bool { !enabled || roundSinceActive || replicaProblem != nil || serverWiped != nil || joinWaiting != nil }


    func cameToFront() { roundSinceActive = false }




    private(set) var otherTimer: LiveTimer?

    @ObservationIgnored var currentTimer: () -> LiveTimer? = { nil }


    @ObservationIgnored private var sentTimer: LiveTimer??
    @ObservationIgnored private var liveRunning = false

    private(set) var otherAnswers: [UUID: Double] = [:]


    private static let unsentAnswerKey = "sync.liveAnswer.unsent"
    private var unsentAnswer: LiveTimer.PendingAnswer? {
        get { LiveTimer.PendingAnswer.read(UserDefaults.standard.string(forKey: Self.unsentAnswerKey)) }
        set {
            if let text = newValue?.text { UserDefaults.standard.set(text, forKey: Self.unsentAnswerKey) }
            else { UserDefaults.standard.removeObject(forKey: Self.unsentAnswerKey) }
        }
    }



    func noteContinued(session: UUID, at net: Double) {
        unsentAnswer = .keeping(unsentAnswer, .init(answer: .init(session: session, continued: net), epoch: replica.state.epoch))
        Task { await liveRound() }
    }


    private static func nextLiveSeq() -> Int {
        let key = "sync.liveSeq"
        let next = UserDefaults.standard.integer(forKey: key) + 1
        UserDefaults.standard.set(next, forKey: key)
        return next
    }


    nonisolated static var liveDeviceID: UUID {
        let key = "myapp.liveTimer.deviceID"
        if let s = UserDefaults.standard.string(forKey: key), let id = UUID(uuidString: s) { return id }
        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: key)
        return id
    }
    static var deviceName: String {
        #if canImport(UIKit)
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
        return "Cihaz"
        #endif
    }




    func liveRound() async {
        guard !liveRunning else { return }
        let me = Self.liveDeviceID
        guard switches.mayRun, replicaProblem == nil, serverWiped == nil, joinWaiting == nil, !isHeld(),
              let link = credentials() else {
            otherTimer = nil


            if case .some(.some(_)) = sentTimer, serverWiped == nil, !isHeld(), let link = credentials() {
                liveRunning = true
                defer { liveRunning = false }
                if (try? await ServerSyncTransport(server: link.server, key: link.key, liveEpoch: replica.state.epoch)
                        .sendLive(nil, deviceID: me, seq: Self.nextLiveSeq())) != nil {
                    sentTimer = .some(nil)
                }
            }
            return
        }
        liveRunning = true
        #if canImport(UIKit)

        let background = UIApplication.shared.beginBackgroundTask(withName: "live-timer", expirationHandler: nil)
        #endif
        defer {
            liveRunning = false
            #if canImport(UIKit)
            if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
            #endif
        }
        let transport = ServerSyncTransport(server: link.server, key: link.key, liveEpoch: replica.state.epoch)
        let mine = currentTimer()
        let changed: Bool = {
            guard let sent = sentTimer else { return true }
            switch (sent, mine) {
            case (nil, nil): return false
            case let (s?, m?): return !m.sameState(as: s)
            default: return true
            }
        }()
        if changed {
            do { try await transport.sendLive(mine, deviceID: me, seq: Self.nextLiveSeq()); sentTimer = .some(mine) } catch {}
        }


        if let waiting = unsentAnswer {
            if !waiting.isSendable(epoch: replica.state.epoch) {

                unsentAnswer = nil
            } else if (try? await transport.sendLiveAnswer(waiting.answer)) != nil, unsentAnswer == waiting {
                unsentAnswer = nil
            }
        }

        let data = try? await transport.readLive()
        otherTimer = data.flatMap { LiveTimer.other(from: $0, me: me, now: Date()) }
        if let data {
            let answers = LiveTimer.answers(from: data)
            if answers != otherAnswers { otherAnswers = answers }
        }
    }





    func prepareFirstStart() async {
        guard !preparingFirstLook, !isRunning else { return }
        guard let link = credentials() else { problem = "Önce bu cihazı sunucuya bağla."; return }
        guard !isHeld() else {
            problem = "Sunucudaki veriler silinmişti; bağlantıyı yeniden kurunca ilk eşitlemeyi başlatabilirsin."
            return
        }
        preparingFirstLook = true
        defer { preparingFirstLook = false }
        let myRun = switchRun
        do {
            let pulled = try await ServerSyncTransport(server: link.server, key: link.key).pull()
            guard switchRun == myRun, credentials()?.stamp == link.stamp else { return }
            firstLook = SyncRunner.firstPreview(epoch: pulled.epoch, envelopes: pulled.envelopes, local: documents,
                                                modules: switches.modules, check: PilotDocumentRules.check,
                                                hasContent: PilotDocumentRules.hasContent)
            problem = nil
        } catch let error as ClaudeLink.LinkError {
            problem = error.text
        } catch {
            problem = "Sunucuya ulaşılamadı; ilk eşitleme başlamadı. Sonra tekrar dene."
        }
    }

    func cancelFirstStart() {
        switchRun += 1
        firstLook = nil
    }




    @discardableResult
    func startFirst(_ choice: SyncFirstChoice) async -> String? {
        guard let shown = firstLook, !isRunning, !preparingFirstLook else {
            return "İki taraf şu an gösterilmiyor ya da eşitleme sürüyor; başlatılmadı."
        }
        guard let link = credentials() else { problem = "Önce bu cihazı sunucuya bağla."; return problem }
        guard !isHeld() else {
            problem = "Sunucudaki veriler silinmişti; bağlantıyı yeniden kurunca ilk eşitlemeyi başlatabilirsin."
            return problem
        }
        guard backUpNow() != nil else { problem = "Bu cihazın yedeği alınamadı; eşitleme başlatılmadı."; return problem }
        isRunning = true
        let myRun = switchRun
        let fresh: SyncFirstPreview
        do {
            let pulled = try await ServerSyncTransport(server: link.server, key: link.key).pull()
            isRunning = false
            guard switchRun == myRun, credentials()?.stamp == link.stamp else {
                return "Bu arada eşitleme ya da bağlantı değişti; başlatılmadı."
            }
            fresh = SyncRunner.firstPreview(epoch: pulled.epoch, envelopes: pulled.envelopes, local: documents,
                                            modules: switches.modules, check: PilotDocumentRules.check,
                                            hasContent: PilotDocumentRules.hasContent)
        } catch {
            isRunning = false
            problem = (error as? ClaudeLink.LinkError)?.text ?? "Sunucuya ulaşılamadı; eşitleme başlatılmadı."
            return problem
        }
        guard fresh == shown else {
            firstLook = fresh
            problem = "Bu arada bir taraf değişti; güncel hâline bakıp yeniden seç."
            return problem
        }
        guard !isHeld() else {
            problem = "Sunucudaki veriler silinmişti; bağlantıyı yeniden kurunca ilk eşitlemeyi başlatabilirsin."
            return problem
        }



        if !UserDefaults.standard.bool(forKey: Self.trialArchiveKey) {
            guard archiveStore.moveAll(into: Self.trialArchiveFolder) else {
                problem = "Deneme döneminde kenara alınanlar ayrılamadı; eşitleme başlatılmadı."
                return problem
            }
            UserDefaults.standard.set(true, forKey: Self.trialArchiveKey)
            archive = archiveStore.list()
        }
        switch SyncRunner.firstStart(fresh, choice: choice, local: documents, makeReplica: Self.makeReplica,
                                     archive: { [archiveStore] module, doc, other in archiveStore.save(doc, module: module, fromOtherDevice: other) }) {
        case let .refused(why):
            archive = archiveStore.list()
            problem = why
            return why
        case let .started(next, report):
            archive = archiveStore.list()
            replicaProblem = nil


            onRealStart()
            guard keep(next) else { return replicaProblem ?? "Eşitleme durumu kaydedilemedi; başlatılmadı." }
            switchRun += 1
            switches.started = true
            switches.enabled = true
            switches.save(.standard)
            serverWiped = nil
            joinWaiting = nil
            firstLook = nil
            lastReport = report
            problem = Self.describe(report)
            await run()
            return nil
        }
    }


    var questions: [SyncModule] {
        guard switches.started else { return [] }
        return replica.state.reviews.keys.compactMap(SyncModules.module(of:)).sorted { SyncModules.name($0) < SyncModules.name($1) }
    }


    func sizes(_ module: SyncModule) -> (mine: Int, theirs: Int)? {
        guard let review = replica.state.reviews[SyncModules.key(module)],
              case let .document(mine) = documents.read(module),
              let remote = review.remote?.payload else { return nil }
        return (mine.payload.count, SyncDocument.decode(remote)?.payload.count ?? remote.count)
    }


    func notesMadeTwice(_ module: SyncModule) async -> [String] {
        guard module == .coach, let review = replica.state.reviews[SyncModules.key(module)],
              case let .document(mine) = documents.read(module),
              let remote = review.remote?.payload, let theirs = SyncDocument.decode(remote)?.payload,
              let before = review.base?.payload, let base = SyncDocument.decode(before)?.payload else { return [] }
        let own = mine.payload

        return await Task.detached { CoachPilotState.notesMadeTwice(base: base, local: own, remote: theirs) }.value
    }




    func replacementLines(_ choice: SyncFirstChoice) -> [String] {
        guard let preview = firstLook else { return [] }
        return preview.replacements(for: choice).map { r in
            let gone = r.notKeptIsOtherDevice ? "öteki cihazdaki" : "bu cihazdaki"
            let stays = r.notKeptIsOtherDevice ? "bu cihazdaki" : "öteki cihazdaki"
            return "\(PilotDocumentRules.title(r.module)): \(gone) \(PilotDocumentRules.summary(r.module, r.notKept)) kenara alınır, yerine \(stays) \(PilotDocumentRules.summary(r.module, r.kept)) gelir."
        }
    }




    func emptyWouldReplace(_ module: SyncModule, keepingOtherDevice: Bool) -> String? {
        guard let review = replica.state.reviews[SyncModules.key(module)],
              case let .document(mine) = documents.read(module),
              let remote = review.remote?.payload.flatMap(SyncDocument.decode) else { return nil }
        let (kept, notKept) = keepingOtherDevice ? (remote, mine) : (mine, remote)
        guard !PilotDocumentRules.hasContent(module, kept), PilotDocumentRules.hasContent(module, notKept) else { return nil }
        let side = keepingOtherDevice ? "Bu cihazdaki" : "Öteki cihazdaki"
        return "Seçtiğin sürüm boş. \(side) \(PilotDocumentRules.summary(module, notKept)) kenara alınır ve yerine boş sürüm gelir."
    }

    var waitingToSend: Int { replica.status.pending }
    var quarantined: [(module: SyncModule, why: String)] {
        lastReport.quarantined.sorted { SyncModules.name($0.key) < SyncModules.name($1.key) }.map { ($0.key, $0.value) }
    }
    var waiting: [(module: SyncModule, why: String)] {
        lastReport.waiting.sorted { SyncModules.name($0.key) < SyncModules.name($1.key) }.map { ($0.key, $0.value) }
    }
    private var hasSyncedRecords: Bool {
        let state = replica.state
        return !state.records.isEmpty || !state.archived.isEmpty || !state.reviews.isEmpty
    }



    nonisolated static var replicaURL: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("device-sync-state.json")
    }

    private static let validators: [String: SyncReplicaStore.PayloadValidator] = [
        SyncModules.recordType: { SyncDocument.decode($0) != nil }
    ]

    private static let everSyncedKey = "sync.devices.everSynced"

    private static let trialArchiveKey = "sync.devices.trialArchivesMoved"
    static let trialArchiveFolder = "deneme-donemi"

    private func loadReplica() {
        let url = Self.replicaURL
        let exists = FileManager.default.fileExists(atPath: url.path)
        guard exists else {


            if UserDefaults.standard.bool(forKey: Self.everSyncedKey), switches.started {
                replicaProblem = "Eşitleme kaydı bulunamadı. Eşitleme kapalı; \"Eşitleme kaydını sıfırla\" ile yeniden başlatabilirsin (önce yedek alınır, veriler silinmez)."
            }
            return
        }

        guard let data = try? Data(contentsOf: url) else {
            replicaProblem = "Eşitleme kaydı şu an okunamıyor. Eşitleme kapalı; uygulamayı yeniden açıp tekrar dene ya da \"Eşitleme kaydını sıfırla\"."
            return
        }
        do {
            replica = Self.makeReplica(try SyncReplicaStore.decode(data, validators: Self.validators))
        } catch {

            if switches.started {
                replicaProblem = "Eşitleme kaydı okunamadı. Eşitleme kapalı; \"Eşitleme kaydını sıfırla\" ile yeniden başlatabilirsin (önce yedek alınır, veriler silinmez)."
            }
        }
    }


    @discardableResult
    private func keep(_ next: SyncReplica) -> Bool {
        replica = next
        guard let data = try? SyncReplicaStore.encode(next.state),
              (try? data.write(to: Self.replicaURL, options: [.atomic])) != nil else {
            replicaProblem = "Eşitleme durumu bu cihaza yazılamadı; eşitleme durdu. Yer açıp \"Eşitleme kaydını sıfırla\"ya bas."
            return false
        }
        UserDefaults.standard.set(true, forKey: Self.everSyncedKey)
        return true
    }




    @discardableResult
    func resetState() -> Bool {
        guard backUpNow() != nil else {
            problem = "Yedek alınamadığı için sıfırlanmadı."
            return false
        }


        if FileManager.default.fileExists(atPath: Self.replicaURL.path) {
            do { try FileManager.default.removeItem(at: Self.replicaURL) } catch {
                problem = "Eşitleme kaydı silinemedi; sıfırlanmadı."
                return false
            }
        }
        switchRun += 1
        UserDefaults.standard.removeObject(forKey: Self.everSyncedKey)
        switches.started = false
        switches.enabled = false
        switches.save(.standard)
        replica = Self.makeReplica(SyncReplicaState(epoch: 1))
        replicaProblem = nil
        serverWiped = nil
        joinWaiting = nil
        firstLook = nil
        problem = nil
        lastReport = SyncRunReport()
        return true
    }



    func run() async {
        guard !isRunning else {


            rerunQueued = true
            return
        }
        guard switches.mayRun, replicaProblem == nil, serverWiped == nil, joinWaiting == nil,
              let link = credentials() else { roundSinceActive = true; return }
        guard !isHeld() else {
            roundSinceActive = true
            problem = "Sunucudaki veriler silinmişti; karar verilene kadar bir şey gönderilmiyor. Bağlantıyı yeniden kurarsan açılır."
            return
        }
        isRunning = true
        rerunQueued = false
        #if canImport(UIKit)

        let background = UIApplication.shared.beginBackgroundTask(withName: "sync", expirationHandler: nil)
        #endif
        defer {
            isRunning = false
            roundSinceActive = true
            #if canImport(UIKit)
            if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
            #endif
            if rerunQueued {
                rerunQueued = false
                Task { await run() }
            }
        }
        let stamp = link.stamp
        let myRun = switchRun
        let transport = ServerSyncTransport(server: link.server, key: link.key)

        let current: () -> Bool = { [weak self] in
            guard let self else { return false }
            return self.switches.mayRun && self.switchRun == myRun && self.credentials()?.stamp == stamp
        }
        do {
            let (next, report) = try await SyncRunner.run(replica: replica, transport: transport, local: documents,
                                                          modules: switches.modules, isCurrent: current,
                                                          checkpoint: { [weak self] in self?.keep($0) ?? false })
            guard keep(next) else { return }
            if let blocked = report.blockedEpoch {
                if hasSyncedRecords {



                    serverWiped = blocked
                    holdBridgeUploads(true)
                    lastReport = report
                    problem = "Sunucudaki veriler silinmiş. Bu cihazdakileri yeniden yüklemek ya da eşitlemeyi kapatmak için aşağıdan seç."
                    return
                }



                joinWaiting = blocked
                lastReport = report
                problem = "Bu sunucu daha önce silinmiş. Bu cihazdaki verileri sunucuya katmak ister misin? Seçene kadar bir şey gönderilmiyor."
                return
            }
            lastReport = report
            lastRun = Date()
            problem = Self.describe(report)
        } catch SyncRunnerError.superseded {

        } catch SyncRunnerError.couldNotSaveState {

        } catch let error as ClaudeLink.LinkError {
            problem = error.text
        } catch {
            problem = "Sunucuya ulaşılamadı; sonra tekrar denenecek."
        }
    }

    private static func describe(_ report: SyncRunReport) -> String? {
        if let (module, why) = report.refused.sorted(by: { SyncModules.name($0.key) < SyncModules.name($1.key) }).first {
            return "\(PilotDocumentRules.title(module)): \(why)"
        }
        return nil
    }




    func shown(_ module: SyncModule) -> SyncReviewToken? { replica.reviewToken(SyncModules.key(module)) }





    func cardStamp(resolve module: SyncModule) -> String? {
        guard questions.contains(module), let token = shown(module), let server = credentials()?.stamp,
              let review = replica.state.reviews[SyncModules.key(module)],
              case let .document(mine) = documents.read(module) else { return nil }
        let remote: SyncDocument? = review.remote?.payload.flatMap(SyncDocument.decode)
        let theirs: String = remote.map { PilotDocumentRules.summary(module, $0) } ?? "yok"
        let remoteRevision: String = token.remote.map { String(describing: $0) } ?? "-"
        var parts: [String] = [String(describing: module), String(describing: token.local), remoteRevision]
        parts += [String(token.epoch), server, PilotDocumentRules.summary(module, mine), theirs]
        return "resolve|" + CoachActionCard.fingerprint(parts.joined(separator: "|"))
    }



    func cardStampFirstStart() -> String? {
        guard let look = firstLook, let server = credentials()?.stamp else { return nil }
        var parts: [String] = [String(look.epoch), server]
        parts += look.blockers
        for choice in [SyncFirstChoice.thisDevice, .otherDevice, .merge] { parts += replacementLines(choice) }
        return "first|" + CoachActionCard.fingerprint(parts.joined(separator: "|"))
    }

    func resolve(_ module: SyncModule, keepingOtherDevice: Bool, seen: SyncReviewToken?) {
        guard !isRunning else { problem = "Eşitleme sürüyor; bitince tekrar seç."; return }
        var next = replica
        if let why = SyncRunner.resolve(&next, module: module, keepingOtherDevice: keepingOtherDevice, local: documents, seen: seen,
                                        archive: { [archiveStore] doc, other in archiveStore.save(doc, module: module, fromOtherDevice: other) }) {
            problem = why
            return
        }
        archive = archiveStore.list()
        guard keep(next) else { return }
        problem = nil
        Task { await run() }
    }


    func restore(_ entry: SyncArchiveStore.Entry) {
        guard !isRunning else { problem = "Eşitleme sürüyor; bitince tekrar dene."; return }
        guard let document = archiveStore.load(entry) else { problem = "Kenardaki sürüm okunamadı."; return }
        if let why = documents.adopt(entry.module, document) { problem = why } else { problem = nil }
    }



    func setAsideChats(_ whole: SyncDocument) -> Bool {
        let ok = archiveStore.save(whole, module: .coachChat, fromOtherDevice: false)
        archive = archiveStore.list()
        return ok
    }

    func discard(_ entry: SyncArchiveStore.Entry) {
        archiveStore.remove(entry)
        archive = archiveStore.list()
    }


    func restartFromThisDevice() {
        guard let blocked = serverWiped, !isRunning else { return }
        guard let backup = backUpNow() else { problem = "Bu cihazın yedeği alınamadı; yeniden yüklenmedi."; return }
        var restart = replica
        do { try restart.adoptEpoch(blocked, verifiedBackupID: backup) } catch {
            problem = "Sunucunun yeni durumu alınamadı; sonra tekrar dene."
            return
        }
        guard keep(restart) else { return }
        serverWiped = nil
        holdBridgeUploads(false)
        problem = nil
        Task { await run() }
    }


    func joinServer() {
        guard let blocked = joinWaiting, !isRunning else { return }
        guard let backup = backUpNow() else { problem = "Bu cihazın yedeği alınamadı; katılmadı."; return }
        var join = replica
        do { try join.adoptEpoch(blocked, verifiedBackupID: backup) } catch {
            problem = "Sunucunun yeni durumu alınamadı; sonra tekrar dene."
            return
        }
        guard keep(join) else { return }
        joinWaiting = nil
        problem = nil
        Task { await run() }
    }




    func startOverWithChoice() {
        guard !isRunning else { return }
        let lift = serverWiped != nil || joinWaiting != nil
        guard resetState() else { return }

        if lift { holdBridgeUploads(false) }
        setEnabled(true)
    }


    func leaveAfterWipe() {
        setEnabled(false)
        serverWiped = nil
        joinWaiting = nil

    }





    private func backUpNow() -> String? {
        do {
            let data = try store.exportAll(supportedSchema: PilotDocumentRules.supportedSchema,
                                           validators: PilotDocumentRules.validators)
            _ = try store.previewRestore(data, supportedSchema: PilotDocumentRules.supportedSchema,
                                         validators: PilotDocumentRules.validators)
            let folder = Self.replicaURL.deletingLastPathComponent()
                .appendingPathComponent(SyncBackups.syncFolder, isDirectory: true)
            return try SyncBackups.write(data, in: folder)
        } catch {
            return nil
        }
    }
}
