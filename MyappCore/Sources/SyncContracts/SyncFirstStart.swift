import Foundation
import SharedKernel








public struct SyncSwitches: Equatable, Sendable {


    public static let trialEnabledKey = "sync.devices.enabled"
    public static let enabledKey = "sync.devices.realEnabled"

    public static let startedKey = "sync.devices.realStarted"
    public static let chatKey = "sync.devices.chatEnabled"

    public var enabled = false
    public var started = false

    public var chat = false

    public init(enabled: Bool = false, started: Bool = false, chat: Bool = false) {
        self.enabled = enabled
        self.started = started
        self.chat = chat
    }

    public static func load(_ defaults: UserDefaults) -> SyncSwitches {
        defaults.removeObject(forKey: trialEnabledKey)
        return SyncSwitches(enabled: defaults.bool(forKey: enabledKey), started: defaults.bool(forKey: startedKey),
                            chat: defaults.bool(forKey: chatKey))
    }

    public func save(_ defaults: UserDefaults) {
        defaults.set(enabled, forKey: Self.enabledKey)
        defaults.set(started, forKey: Self.startedKey)
        defaults.set(chat, forKey: Self.chatKey)
    }



    public var mayRun: Bool { enabled && started }


    public var modules: Set<SyncModule> { Set(chat ? SyncModules.all : SyncModules.documents) }
}


public enum SyncFirstChoice: Equatable, Sendable {


    case thisDevice

    case otherDevice



    case merge
}


public struct SyncFirstLook: Equatable, Sendable {
    public enum Side: Equatable, Sendable {
        case empty

        case document(SyncDocument)




        case blank(SyncDocument)

        case unusable(String)


        public var isEmpty: Bool {
            switch self {
            case .empty, .blank: return true
            case .document, .unusable: return false
            }
        }


        public var stored: SyncDocument? {
            switch self {
            case let .document(d), let .blank(d): return d
            case .empty, .unusable: return nil
            }
        }
    }

    public let module: SyncModule
    public let here: Side
    public let server: Side

    public var same: Bool {
        if let a = here.stored, let b = server.stored { return a == b }
        return false
    }
}


public struct SyncFirstPreview: Equatable, Sendable {
    public let epoch: UInt64
    public let looks: [SyncFirstLook]


    public let blockers: [String]
    let envelopes: [SyncKey: SyncEnvelope]

    public var serverIsEmpty: Bool { looks.allSatisfy { $0.server.isEmpty } }



    public struct Replacement: Equatable, Sendable {
        public let module: SyncModule

        public let notKept: SyncDocument
        public let kept: SyncDocument
        public let notKeptIsOtherDevice: Bool
    }




    public func replacements(for choice: SyncFirstChoice, unions: Set<SyncModule> = [.coachChat]) -> [Replacement] {
        guard choice != .merge else { return [] }
        return looks.compactMap { look in
            guard !unions.contains(look.module), case let .document(mine) = look.here,
                  case let .document(theirs) = look.server, mine != theirs else { return nil }
            return choice == .thisDevice
                ? Replacement(module: look.module, notKept: theirs, kept: mine, notKeptIsOtherDevice: true)
                : Replacement(module: look.module, notKept: mine, kept: theirs, notKeptIsOtherDevice: false)
        }
    }
}

public enum SyncFirstOutcome: Sendable {

    case started(SyncReplica, SyncRunReport)
    case refused(String)
}

extension SyncRunner {




    @MainActor
    public static func firstPreview(epoch: UInt64, envelopes: [SyncEnvelope], local: SyncLocalDocuments,
                                    modules: Set<SyncModule>,
                                    check: (SyncModule, SyncDocument) -> String?,
                                    hasContent: (SyncModule, SyncDocument) -> Bool = { _, _ in true }) -> SyncFirstPreview {
        var blockers: [String] = []
        var byKey: [SyncKey: SyncEnvelope] = [:]
        for e in envelopes where byKey[e.key] == nil { byKey[e.key] = e }
        let looks = SyncModules.all.filter(modules.contains).map { module -> SyncFirstLook in
            let here: SyncFirstLook.Side
            switch local.read(module) {
            case .missing: here = .empty
            case let .document(d): here = hasContent(module, d) ? .document(d) : .blank(d)
            case let .unreadable(why): here = .unusable(why)
            case let .busy(why): here = .unusable(why); blockers.append(why)
            }
            let server: SyncFirstLook.Side
            if let e = byKey[SyncModules.key(module)], let bytes = e.payload {
                if let doc = SyncDocument.decode(bytes) {
                    if let why = check(module, doc) {
                        server = .unusable(why); blockers.append(why)
                    } else {
                        server = hasContent(module, doc) ? .document(doc) : .blank(doc)
                    }
                } else {
                    let why = "Sunucudaki kayıt okunamadı."
                    server = .unusable(why); blockers.append(why)
                }
            } else {
                server = .empty
            }
            return SyncFirstLook(module: module, here: here, server: server)
        }
        return SyncFirstPreview(epoch: epoch, looks: looks, blockers: blockers, envelopes: byKey)
    }







    @MainActor
    public static func firstStart(_ preview: SyncFirstPreview, choice: SyncFirstChoice, local: SyncLocalDocuments,
                                  makeReplica: (SyncReplicaState) -> SyncReplica,
                                  archive: (_ module: SyncModule, _ notKept: SyncDocument, _ fromOtherDevice: Bool) -> Bool)
        -> SyncFirstOutcome {
        if let why = preview.blockers.first { return .refused(why) }
        let empty = makeReplica(SyncReplicaState(epoch: preview.epoch))
        var r = empty
        var report = SyncRunReport()
        var writes: [(SyncModule, SyncDocument)] = []
        var setAside: [(SyncModule, SyncDocument, Bool)] = []
        for look in preview.looks {
            let module = look.module, key = SyncModules.key(module)
            let envelope = preview.envelopes[key]
            if case .unusable = look.here { continue }
            if case .unusable = look.server { continue }
            switch (look.here.stored, look.server.stored) {
            case (nil, nil):
                if let envelope { r.receive(envelope) }
            case let (nil, theirs?):
                if let envelope { r.receive(envelope) }
                writes.append((module, theirs))
            case let (mine?, nil):
                if let envelope { r.receive(envelope) }
                try? r.edit(key, owner: module.owner, payload: mine.encoded())
            case let (mine?, theirs?):
                guard let envelope else { continue }
                if mine.encoded() == envelope.payload { r.receive(envelope); continue }
                if let union = r.union(for: key) {

                    r.receive(envelope)
                    guard let joined = union(mine.encoded(), envelope.payload ?? Data()),
                          let doc = SyncDocument.decode(joined) else {
                        r.revert(key, to: empty)
                        try? r.edit(key, owner: module.owner, payload: mine.encoded())
                        continue
                    }
                    if joined != envelope.payload { try? r.edit(key, owner: module.owner, payload: joined) }
                    if doc != mine { writes.append((module, doc)) }
                    continue
                }


                let keepMine: Bool?
                switch (look.here.isEmpty, look.server.isEmpty) {
                case (true, false): keepMine = false
                case (false, true), (true, true): keepMine = true
                case (false, false):
                    switch choice {
                    case .thisDevice: keepMine = true
                    case .otherDevice: keepMine = false
                    case .merge: keepMine = nil
                    }
                }
                switch keepMine {
                case true?:
                    setAside.append((module, theirs, true))
                    r.receive(envelope)
                    try? r.edit(key, owner: module.owner, payload: mine.encoded())
                case false?:
                    setAside.append((module, mine, false))
                    r.receive(envelope)
                    writes.append((module, theirs))
                case nil:


                    try? r.edit(key, owner: module.owner, payload: mine.encoded())
                }
            }
        }
        for (module, document, other) in setAside where !archive(module, document, other) {
            return .refused("\(other ? "Öteki cihazın" : "Bu cihazın") sürümü kenara alınamadı; eşitleme başlatılmadı.")
        }
        for (module, document) in writes {
            if let why = local.adopt(module, document) {

                report.refused[module] = why
                r.revert(SyncModules.key(module), to: empty)
                if case let .document(mine) = local.read(module) {
                    try? r.edit(SyncModules.key(module), owner: module.owner, payload: mine.encoded())
                }
            } else {
                report.applied.append(module)
            }
        }
        report.pending = r.status.pending
        return .started(r, report)
    }
}
