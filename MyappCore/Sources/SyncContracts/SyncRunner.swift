import Foundation
import SharedKernel












public enum SyncModule: Hashable, Sendable, CaseIterable {
    case coach
    case life
    case study
    case memoryAI
    case coachChat


    public var owner: OwnerModule {
        switch self {
        case .coach: return .coach
        case .life: return .life
        case .study: return .study
        case .memoryAI, .coachChat: return .memoryAI
        }
    }


    public init(_ owner: OwnerModule) {
        switch owner {
        case .coach: self = .coach
        case .life: self = .life
        case .study: self = .study
        case .memoryAI: self = .memoryAI
        }
    }


    public var document: OwnerModule? { self == .coachChat ? nil : owner }
}

public enum SyncModules {
    public static let recordType = "module-document"


    public static let all: [SyncModule] = [.coach, .life, .study, .memoryAI, .coachChat]



    public static let documents: [SyncModule] = [.coach, .life, .study, .memoryAI]






    public static let maxEncodedBytes = 900_000



    public static let maxPayloadBytes = 674_000






    public static func fitted(schemaVersion: Int, _ make: (_ budget: Int) throws -> Data?) rethrows -> Data? {
        var budget = maxPayloadBytes
        var last: Data?
        for _ in 0..<8 {
            guard let payload = try make(budget) else { return nil }
            last = payload
            if SyncDocument(schemaVersion: schemaVersion, payload: payload).encoded().count <= maxEncodedBytes { return payload }
            budget = budget * 9 / 10
        }
        return last
    }




    public static func summaryBasis(_ state: SyncReplicaState) -> [String: String]? {
        var out: [String: String] = [:]
        for (key, record) in state.records where key.recordType == recordType {
            if let id = record.confirmed?.revision.id { out[key.name] = id.rawValue.uuidString.lowercased() }
        }
        return out.isEmpty ? nil : out
    }

    public static func key(_ module: SyncModule) -> SyncKey {
        SyncKey(recordType: recordType, name: name(module))
    }

    public static func name(_ module: SyncModule) -> String {
        switch module {
        case .study: return "study"
        case .coach: return "coach"
        case .life: return "life"
        case .memoryAI: return "memory-ai"
        case .coachChat: return "coach-chat"
        }
    }




    public static func tooLargeMessage(_ module: SyncModule) -> String {
        let limit = String(maxEncodedBytes / 1000) + " KB"
        if module == .study {
            return "TUS bölümü eşitleme için çok büyük (en çok " + limit + "); bu cihazda duruyor, kaybolmadı. "
                + "Büyük bir kart destesini silmek eşitlemeyi yeniden açar; arşivlemek yetmez, arşivdeki kartlar da dosyada kalır."
        }
        return "Bu bölüm eşitleme için çok büyük (en çok " + limit + "); bu cihazda duruyor, kaybolmadı."
    }

    public static func module(of key: SyncKey) -> SyncModule? {
        key.recordType == recordType ? all.first { name($0) == key.name } : nil
    }


















    public static func documentMerger(maxSchema: Int,
                                      _ merge: @escaping @Sendable (_ base: Data, _ local: Data, _ remote: Data) -> Data?)
        -> SyncPayloadMerger {
        { base, local, remote in
            if case let .merged(whole) = wholeRecordMerger(base, local, remote) { return .merged(whole) }
            guard let base, let b = SyncDocument.decode(base), let l = SyncDocument.decode(local),
                  let r = SyncDocument.decode(remote),
                  b.schemaVersion <= maxSchema, l.schemaVersion <= maxSchema, r.schemaVersion <= maxSchema,
                  let payload = merge(b.payload, l.payload, r.payload) else { return .review }
            return .merged(SyncDocument(schemaVersion: maxSchema, payload: payload).encoded())
        }
    }

    public static func documentUnion(maxSchema: Int,
                                     _ merge: @escaping @Sendable (_ local: Data, _ remote: Data) -> Data?) -> SyncUnion {
        { local, remote in
            guard let l = SyncDocument.decode(local), let r = SyncDocument.decode(remote),
                  l.schemaVersion <= maxSchema, r.schemaVersion <= maxSchema,
                  let payload = merge(l.payload, r.payload) else { return nil }
            return SyncDocument(schemaVersion: maxSchema, payload: payload).encoded()
        }
    }
}




public enum SyncSchemaGate {
    public static let newerMessage = "Öteki cihazdaki kayıt daha yeni sürümle yazılmış; bu cihazdaki uygulamayı da güncelle."
    public static let invalidMessage = "Öteki cihazdan gelen kayıt geçerli değil; alınmadı."


    public static func outgoingProblem(_ gateProblem: String?) -> String? {
        guard let gateProblem else { return nil }
        if gateProblem == newerMessage {
            return "Bu bölüm daha yeni bir sürümle yazılmış; bu cihazdaki uygulamayı güncelle."
        }
        if gateProblem == invalidMessage {
            return "Bu bölümün kaydı geçerli değil; bu cihazda duruyor, gönderilmedi. Veri ekranına bak."
        }
        return gateProblem
    }


    public static func check(_ document: SyncDocument, supported: Int?,
                             validate: ((_ schemaVersion: Int, _ payload: Data) throws -> Void)?) -> String? {
        guard let supported, let validate else { return "Bu bölüm tanınmıyor." }
        guard document.schemaVersion <= supported else { return newerMessage }
        do { try validate(document.schemaVersion, document.payload) } catch { return invalidMessage }
        return nil
    }
}



public struct SyncDocument: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let payload: Data

    public init(schemaVersion: Int, payload: Data) {
        self.schemaVersion = schemaVersion
        self.payload = payload
    }



    public func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)) ?? Data()
    }

    public static func decode(_ data: Data) -> SyncDocument? {
        guard let doc = try? JSONDecoder().decode(SyncDocument.self, from: data), doc.schemaVersion >= 1 else { return nil }
        return doc
    }
}

public enum SyncPushAnswer: Sendable {
    case accepted

    case refused(epoch: UInt64, current: SyncEnvelope?)


    case notTaken(String)
}

public protocol SyncTransport: Sendable {
    func pull() async throws -> (epoch: UInt64, envelopes: [SyncEnvelope])
    func push(_ push: SyncPush) async throws -> SyncPushAnswer
}


public enum SyncLocalRead: Equatable, Sendable {

    case missing
    case document(SyncDocument)


    case unreadable(String)



    case busy(String)
}


@MainActor
public protocol SyncLocalDocuments: AnyObject {

    func read(_ module: SyncModule) -> SyncLocalRead


    func outgoingProblem(_ module: SyncModule, _ document: SyncDocument) -> String?


    func apply(_ module: SyncModule, _ document: SyncDocument) -> String?



    func adopt(_ module: SyncModule, _ document: SyncDocument) -> String?


    func supportedSchema(_ module: SyncModule) -> Int?
}

public extension SyncLocalDocuments {
    func adopt(_ module: SyncModule, _ document: SyncDocument) -> String? { apply(module, document) }
}

public struct SyncRunReport: Equatable, Sendable {

    public var applied: [SyncModule] = []

    public var refused: [SyncModule: String] = [:]

    public var quarantined: [SyncModule: String] = [:]

    public var waiting: [SyncModule: String] = [:]
    public var pushed = 0
    public var pending = 0

    public var reviews: [SyncModule] = []
    public var blockedEpoch: UInt64?
}

public enum SyncRunnerError: Error, Equatable, Sendable {

    case superseded

    case couldNotSaveState
}

public enum SyncRunner {







    @MainActor
    public static func run(replica start: SyncReplica, transport: SyncTransport, local: SyncLocalDocuments,
                           modules: Set<SyncModule> = Set(SyncModules.all),
                           isCurrent: () -> Bool = { true },
                           checkpoint: (SyncReplica) -> Bool) async throws -> (SyncReplica, SyncRunReport) {
        var r = start
        var report = SyncRunReport()
        let active = SyncModules.all.filter(modules.contains)


        var held = Set(SyncModules.all).subtracting(modules)



        var registered: [SyncModule: Data] = [:]

        enum Look { case missing, ok(Data), held }
        func look(_ module: SyncModule) -> Look {
            if held.contains(module) { return .held }
            switch local.read(module) {
            case .missing: return .missing
            case let .unreadable(why):
                report.quarantined[module] = why; held.insert(module); return .held
            case let .busy(why):
                report.waiting[module] = why; held.insert(module); return .held
            case let .document(doc):
                let bytes = doc.encoded()
                if bytes.count > SyncModules.maxEncodedBytes {
                    report.quarantined[module] = SyncModules.tooLargeMessage(module)
                    held.insert(module); return .held
                }
                return .ok(bytes)
            }
        }




        func holdInvalidPending(_ module: SyncModule, envelope: SyncEnvelope?) {
            guard !held.contains(module), let envelope, let bytes = envelope.payload else { return }
            let why: String?
            if let document = SyncDocument.decode(bytes) {
                why = local.outgoingProblem(module, document)
            } else {
                why = "Eşitleme bekleyen kayıt okunamadı; bu cihazda duruyor, gönderilmedi. Veri ekranına bak."
            }
            if let why {
                report.quarantined[module] = why + " Bekleyen eşitleme kopyası korundu. Veri yedeği alıp eşitleme durumunu incele; sıfırlamadan önce kurtarmayı doğrula."
                held.insert(module)
            }
        }

        func apply(_ module: SyncModule, before: SyncReplica) {
            let key = SyncModules.key(module)
            guard !held.contains(module), r.state.reviews[key] == nil, r.state.blockedEpoch == nil else { return }
            let now: Data?
            switch look(module) {
            case .held: return
            case .missing: now = nil
            case let .ok(bytes): now = bytes
            }
            guard now == registered[module], let bytes = r.value(key), bytes != now else { return }
            guard let document = SyncDocument.decode(bytes) else {
                report.refused[module] = "Öteki cihazdan gelen kayıt okunamadı."
                r.revert(key, to: before)
                return
            }
            if let why = local.apply(module, document) {



                report.refused[module] = why
                r.revert(key, to: before)
            } else {
                if case let .ok(written) = look(module) { registered[module] = written } else { registered[module] = nil }
                if !report.applied.contains(module) { report.applied.append(module) }
            }
        }

        func fail(_ ok: Bool) throws { if !ok { throw SyncRunnerError.couldNotSaveState } }

        let pulled = try await transport.pull()
        guard isCurrent() else { throw SyncRunnerError.superseded }
        r.observeServerEpoch(pulled.epoch)
        for module in active {
            holdInvalidPending(module, envelope: r.state.records[SyncModules.key(module)]?.pending)
        }




        func registerLocalEdits(firstMeeting incoming: [SyncKey: SyncEnvelope] = [:]) {
            for module in active {
                let key = SyncModules.key(module)
                switch look(module) {
                case .held: continue
                case .missing: registered[module] = nil
                case let .ok(bytes):
                    if registered[module] == bytes { continue }
                    registered[module] = bytes



                    if r.state.records[key] == nil, let remote = incoming[key], remote.payload == bytes { continue }
                    try? r.edit(key, owner: module.owner, payload: bytes)
                }
            }
        }



        do {
            let incoming = Dictionary(pulled.envelopes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            registerLocalEdits(firstMeeting: incoming)
            let before = r
            for envelope in pulled.envelopes {
                if let module = SyncModules.module(of: envelope.key), held.contains(module) { continue }
                r.receive(envelope)
            }
            for module in active { apply(module, before: before) }
        }
        try fail(checkpoint(r))

        for push in r.outbox {
            if let module = SyncModules.module(of: push.envelope.key) {


                holdInvalidPending(module, envelope: push.envelope)
                if held.contains(module) { continue }
            }
            let answer = try await transport.push(push)
            guard isCurrent() else { throw SyncRunnerError.superseded }



            registerLocalEdits()
            let before = r
            switch answer {
            case .accepted:
                r.accepted(push)
                report.pushed += 1
            case let .refused(epoch, current):
                if epoch != r.state.epoch { r.observeServerEpoch(epoch) } else { r.rejected(push, serverCurrent: current) }
            case let .notTaken(why):

                if let module = SyncModules.module(of: push.envelope.key) { report.quarantined[module] = why }
            }
            for module in active { apply(module, before: before) }
            try fail(checkpoint(r))
        }

        let status = r.status
        report.pending = status.pending
        report.blockedEpoch = status.blockedEpoch
        report.reviews = r.state.reviews.keys.compactMap(SyncModules.module(of:)).sorted { SyncModules.name($0) < SyncModules.name($1) }
        return (r, report)
    }







    public static let newerRemoteMessage = "Öteki cihazdaki kayıt daha yeni bir uygulama sürümüyle yazılmış; önce bu cihazdaki uygulamayı güncelle, sonra seç. Hiçbir şey değişmedi."

    @MainActor
    public static func resolve(_ replica: inout SyncReplica, module: SyncModule, keepingOtherDevice: Bool,
                               local: SyncLocalDocuments, seen: SyncReviewToken? = nil,
                               archive: (_ notKept: SyncDocument, _ fromOtherDevice: Bool) -> Bool = { _, _ in true }) -> String? {
        let key = SyncModules.key(module)
        guard let review = replica.state.reviews[key], let token = replica.reviewToken(key) else {
            return "Bu konuda bekleyen bir soru yok."
        }

        if let seen, seen != token { return "Soru değişmiş; ekranı yenileyip tekrar seç." }
        guard case let .document(mine) = local.read(module) else { return "Bu cihazdaki kayıt okunamadı; seçim yapılmadı." }
        var next = replica
        do {
            if keepingOtherDevice {
                guard let bytes = review.remote?.payload, let document = SyncDocument.decode(bytes) else {
                    return "Öteki cihazın kaydı okunamadı."
                }
                guard archive(mine, false) else { return "Bu cihazdaki sürüm yedeğe alınamadı; seçim yapılmadı." }
                try next.resolve(key, seen: token, keeping: bytes)
                if let why = local.adopt(module, document) { return why }
            } else {


                if let bytes = review.remote?.payload {
                    guard let theirs = SyncDocument.decode(bytes) else { return "Öteki cihazın kaydı okunamadı; seçim yapılmadı." }



                    guard let supported = local.supportedSchema(module), theirs.schemaVersion <= supported else {
                        return newerRemoteMessage
                    }
                    guard archive(theirs, true) else { return "Öteki cihazın sürümü yedeğe alınamadı; seçim yapılmadı." }
                }
                try next.resolve(key, seen: token, keeping: mine.encoded())
            }
        } catch {
            return "Soru değişmiş; ekranı yenileyip tekrar seç."
        }
        replica = next
        return nil
    }
}
