import Foundation
import SharedKernel

















public struct SyncKey: Hashable, Comparable, Codable, Sendable {
    public let recordType: String
    public let name: String

    public init(recordType: String, name: String) {
        self.recordType = recordType
        self.name = name
    }

    public static func < (lhs: SyncKey, rhs: SyncKey) -> Bool {
        (lhs.recordType, lhs.name) < (rhs.recordType, rhs.name)
    }
}







public struct SyncEnvelope: Equatable, Sendable {
    public static let ancestryLimit = 64

    public let key: SyncKey
    public let owner: OwnerModule
    public let epoch: UInt64
    public let revision: Revision
    public let ancestry: [RevisionID]
    public let payload: Data?

    public init(key: SyncKey, owner: OwnerModule, epoch: UInt64,
                revision: Revision, ancestry: [RevisionID] = [], payload: Data?) {
        self.key = key
        self.owner = owner
        self.epoch = epoch
        self.revision = revision
        self.ancestry = Array(ancestry.prefix(SyncEnvelope.ancestryLimit))
        self.payload = payload
    }

    public var isTombstone: Bool { payload == nil }


    public func descends(from other: SyncEnvelope) -> Bool {
        ancestry.contains(other.revision.id)
    }




    static func lineage(of heads: [SyncEnvelope], keeping base: RevisionID? = nil) -> [RevisionID] {
        var seen = Set<RevisionID>()
        var out: [RevisionID] = []
        let streams: [[RevisionID]] = heads.map { [$0.revision.id] + $0.ancestry }
        let longest = streams.map(\.count).max() ?? 0
        for i in 0..<longest {
            for stream in streams where i < stream.count {
                if seen.insert(stream[i]).inserted { out.append(stream[i]) }
            }
        }
        var kept = Array(out.prefix(ancestryLimit))
        if let base, !kept.contains(base), !kept.isEmpty { kept[kept.count - 1] = base }
        return kept
    }
}

public struct SyncPush: Equatable, Sendable {
    public let envelope: SyncEnvelope

    public let expectedBase: RevisionID?
}

public enum SyncReviewReason: String, Codable, Sendable {
    case divergentEdits
    case missingAncestor
    case editVersusDelete

    case unverifiedHistory


    case missingOnServer
}

public struct SyncReview: Equatable, Sendable {
    public let key: SyncKey
    public let base: SyncEnvelope?
    public let local: SyncEnvelope

    public let remote: SyncEnvelope?
    public let reason: SyncReviewReason

    public let earlierRemotes: [SyncEnvelope]

    public init(key: SyncKey, base: SyncEnvelope?, local: SyncEnvelope, remote: SyncEnvelope?,
                reason: SyncReviewReason, earlierRemotes: [SyncEnvelope] = []) {
        self.key = key
        self.base = base
        self.local = local
        self.remote = remote
        self.reason = reason
        self.earlierRemotes = earlierRemotes
    }
}



public struct SyncReviewToken: Equatable, Sendable {
    public let local: RevisionID
    public let remote: RevisionID?
    public let epoch: UInt64
}

public enum SyncResolveError: Error, Equatable, Sendable {
    case noReview
    case changedSinceShown
    case blockedByNewerEpoch(UInt64)
}

public enum SyncEpochError: Error, Equatable, Sendable {

    case notObserved
    case olderThanObserved(UInt64)
    case missingBackup
}

public enum SyncPayloadMerge: Equatable, Sendable {
    case merged(Data)
    case review
}



public typealias SyncPayloadMerger = @Sendable (_ base: Data?, _ local: Data, _ remote: Data) -> SyncPayloadMerge


public let wholeRecordMerger: SyncPayloadMerger = { base, local, remote in
    let ancestor: CommonAncestor<Data> = base.map { .verified($0) } ?? .missing
    switch mergeField(ancestor: ancestor, local: local, remote: remote) {
    case let .resolved(value): return .merged(value)
    case .requiresReview: return .review
    }
}





public typealias SyncUnion = @Sendable (_ local: Data, _ remote: Data) -> Data?

public enum SyncEditError: Error, Equatable, Sendable {
    case blockedByNewerEpoch(UInt64)
    case reviewOpen
    case wrongOwner
    case nothingToDelete
}

public enum SyncReceiveOutcome: Equatable, Sendable {
    case unchanged
    case applied
    case merged
    case acknowledged
    case review(SyncReviewReason)

    case ignoredStale
    case ignoredStaleEpoch
    case blockedByNewerEpoch
    case rejectedWrongOwner
}

public struct SyncStatus: Equatable, Sendable {
    public let pending: Int
    public let reviews: Int
    public let blockedEpoch: UInt64?
}

public struct SyncRecordState: Equatable, Sendable {

    public var confirmed: SyncEnvelope?

    public var pending: SyncEnvelope? {
        didSet { if pending == nil { superseded = [] } }
    }




    public var superseded: [RevisionID] = []
    public static let supersededLimit = 1024

    public init(confirmed: SyncEnvelope? = nil, pending: SyncEnvelope? = nil, superseded: [RevisionID] = []) {
        self.confirmed = confirmed
        self.pending = pending
        self.superseded = pending == nil ? [] : superseded
    }


    func pendingBuilds(on id: RevisionID) -> Bool {
        guard let pending else { return false }
        return pending.ancestry.contains(id) || pending.revision.parents.contains(id) || superseded.contains(id)
    }
}

public struct SyncReplicaState: Equatable, Sendable {
    public static let schemaVersion = 1
    public var epoch: UInt64
    public var blockedEpoch: UInt64?
    public var records: [SyncKey: SyncRecordState]
    public var reviews: [SyncKey: SyncReview]

    public var archived: [SyncEnvelope]
    public var lastResetBackupID: String?

    public init(epoch: UInt64) {
        self.epoch = epoch
        self.blockedEpoch = nil
        self.records = [:]
        self.reviews = [:]
        self.archived = []
        self.lastResetBackupID = nil
    }
}

public struct SyncReplica: Sendable {
    public private(set) var state: SyncReplicaState
    private let mergers: [String: SyncPayloadMerger]

    private let keyMergers: [SyncKey: SyncPayloadMerger]
    private let unions: [SyncKey: SyncUnion]
    private let makeID: @Sendable () -> UUID

    public init(state: SyncReplicaState,
                mergers: [String: SyncPayloadMerger] = [:],
                keyMergers: [SyncKey: SyncPayloadMerger] = [:],
                unions: [SyncKey: SyncUnion] = [:],
                makeID: @escaping @Sendable () -> UUID = { UUID() }) {
        self.state = state
        self.mergers = mergers
        self.keyMergers = keyMergers
        self.unions = unions
        self.makeID = makeID
    }


    public func union(for key: SyncKey) -> SyncUnion? { unions[key] }





    public func value(_ key: SyncKey) -> Data? {
        guard let record = state.records[key] else { return nil }
        return (record.pending ?? record.confirmed)?.payload
    }

    public var status: SyncStatus {
        SyncStatus(pending: state.records.values.filter { $0.pending != nil }.count,
                   reviews: state.reviews.count,
                   blockedEpoch: state.blockedEpoch)
    }



    public var outbox: [SyncPush] {
        guard state.blockedEpoch == nil else { return [] }
        return state.records.keys.sorted().compactMap { key in
            guard state.reviews[key] == nil,
                  let record = state.records[key], let pending = record.pending else { return nil }
            return SyncPush(envelope: pending, expectedBase: record.confirmed?.revision.id)
        }
    }




    public mutating func edit(_ key: SyncKey, owner: OwnerModule, payload: Data?) throws {
        if let blocked = state.blockedEpoch { throw SyncEditError.blockedByNewerEpoch(blocked) }
        guard state.reviews[key] == nil else { throw SyncEditError.reviewOpen }
        let record = state.records[key] ?? SyncRecordState()
        let head = record.pending ?? record.confirmed
        if let head {
            try checkOwner(owner, head.owner)
            if head.payload == payload { return }
        } else if payload == nil {
            throw SyncEditError.nothingToDelete
        }
        var next = record
        if let old = record.pending {
            next.superseded = Array((record.superseded + [old.revision.id]).suffix(SyncRecordState.supersededLimit))
        }
        next.pending = newRevision(key, owner: owner, heads: head.map { [$0] } ?? [],
                                     base: record.confirmed, payload: payload)
        state.records[key] = next
    }





    public mutating func revert(_ key: SyncKey, to earlier: SyncReplica) {
        state.records[key] = earlier.state.records[key]
        state.reviews[key] = earlier.state.reviews[key]
    }


    public func reviewToken(_ key: SyncKey) -> SyncReviewToken? {
        guard let review = state.reviews[key] else { return nil }
        return SyncReviewToken(local: review.local.revision.id, remote: review.remote?.revision.id,
                               epoch: state.epoch)
    }



    public mutating func resolve(_ key: SyncKey, seen: SyncReviewToken, keeping payload: Data?) throws {
        if let blocked = state.blockedEpoch { throw SyncResolveError.blockedByNewerEpoch(blocked) }
        guard let review = state.reviews[key] else { throw SyncResolveError.noReview }
        guard reviewToken(key) == seen else { throw SyncResolveError.changedSinceShown }
        var record = state.records[key] ?? SyncRecordState()

        record.confirmed = review.remote
        record.pending = newRevision(key, owner: review.local.owner,
                                     heads: [review.local] + (review.remote.map { [$0] } ?? []),
                                     base: record.confirmed, payload: payload)
        state.records[key] = record
        state.reviews[key] = nil
    }





    @discardableResult
    public mutating func accepted(_ push: SyncPush) -> SyncReceiveOutcome {
        let pushed = push.envelope
        guard pushed.epoch == state.epoch else { return .ignoredStaleEpoch }
        guard state.reviews[pushed.key] == nil, var record = state.records[pushed.key] else {
            return .ignoredStale
        }
        if let confirmed = record.confirmed {
            if confirmed.revision.id == pushed.revision.id || confirmed.descends(from: pushed) {
                return .ignoredStale
            }
            guard pushed.descends(from: confirmed) else { return .ignoredStale }
        }




        if let pending = record.pending, pending.revision.id != pushed.revision.id,
           !record.pendingBuilds(on: pushed.revision.id) {
            return .ignoredStale
        }
        record.confirmed = pushed
        if record.pending?.revision.id == pushed.revision.id { record.pending = nil }
        state.records[pushed.key] = record
        return .acknowledged
    }


    @discardableResult
    public mutating func rejected(_ push: SyncPush, serverCurrent: SyncEnvelope?) -> SyncReceiveOutcome {
        guard let serverCurrent else {
            let key = push.envelope.key
            guard push.envelope.epoch == state.epoch, state.reviews[key] == nil,
                  let record = state.records[key], let confirmed = record.confirmed else {
                return .unchanged
            }

            state.reviews[key] = SyncReview(key: key, base: confirmed,
                                            local: record.pending ?? confirmed,
                                            remote: nil, reason: .missingOnServer)
            return .review(.missingOnServer)
        }
        return receive(serverCurrent)
    }



    @discardableResult
    public mutating func receive(_ remote: SyncEnvelope) -> SyncReceiveOutcome {
        if remote.epoch < state.epoch { return .ignoredStaleEpoch }
        if remote.epoch > state.epoch {
            state.blockedEpoch = max(state.blockedEpoch ?? 0, remote.epoch)
            return .blockedByNewerEpoch
        }
        let key = remote.key
        var record = state.records[key] ?? SyncRecordState()
        if let known = record.pending ?? record.confirmed, known.owner != remote.owner {
            return .rejectedWrongOwner
        }
        if let confirmed = record.confirmed {
            if confirmed.revision.id == remote.revision.id { return .unchanged }
            if confirmed.descends(from: remote) { return .ignoredStale }
        }

        if let review = state.reviews[key] {
            if let shown = review.remote,
               shown.revision.id == remote.revision.id || shown.descends(from: remote) {
                return .ignoredStale
            }



            let reason = review.remote == nil
                ? Self.reviewReason(base: review.base, local: review.local, remote: remote)
                : review.reason
            state.reviews[key] = SyncReview(key: key, base: review.base, local: review.local,
                                            remote: remote, reason: reason,
                                            earlierRemotes: review.earlierRemotes
                                                + (review.remote.map { [$0] } ?? []))
            return .review(reason)
        }

        if let local = record.pending {
            if local.revision.id == remote.revision.id {

                record.confirmed = remote
                record.pending = nil
                state.records[key] = record
                return .acknowledged
            }
            if remote.descends(from: local) {

                record.confirmed = remote
                record.pending = nil
                state.records[key] = record
                return .applied
            }
            if local.descends(from: remote) || record.pendingBuilds(on: remote.revision.id) {


                if let confirmed = record.confirmed, !remote.descends(from: confirmed) {
                    return .ignoredStale
                }
                record.confirmed = remote
                state.records[key] = record
                return .acknowledged
            }
        }

        if let confirmed = record.confirmed, !remote.descends(from: confirmed) {

            let local = record.pending ?? confirmed
            state.reviews[key] = SyncReview(key: key, base: confirmed, local: local,
                                            remote: remote, reason: .unverifiedHistory)
            return .review(.unverifiedHistory)
        }

        guard let local = record.pending else {
            record.confirmed = remote
            state.records[key] = record
            return .applied
        }

        let base = record.confirmed
        let reason: SyncReviewReason
        switch (local.payload, remote.payload) {
        case (nil, nil):
            record.confirmed = remote
            record.pending = nil
            state.records[key] = record
            return .merged
        case let (localData?, remoteData?):
            if let union = unions[key] {

                guard let data = union(localData, remoteData) else {
                    reason = base == nil ? .missingAncestor : .divergentEdits
                    break
                }
                record.confirmed = remote
                record.pending = data == remoteData ? nil
                    : newRevision(key, owner: local.owner, heads: [local, remote], base: remote, payload: data)
                state.records[key] = record
                return .merged
            }


            guard base != nil else {
                reason = .missingAncestor
                break
            }
            let merger = keyMergers[key] ?? mergers[key.recordType] ?? wholeRecordMerger
            switch merger(base?.payload, localData, remoteData) {
            case let .merged(data):
                record.confirmed = remote
                record.pending = data == remoteData ? nil
                    : newRevision(key, owner: local.owner, heads: [local, remote],
                                     base: remote, payload: data)
                state.records[key] = record
                return .merged
            case .review:
                reason = .divergentEdits
            }
        default:
            reason = .editVersusDelete
        }

        state.reviews[key] = SyncReview(key: key, base: base, local: local, remote: remote, reason: reason)
        return .review(reason)
    }




    @discardableResult
    public mutating func observeServerEpoch(_ epoch: UInt64) -> SyncReceiveOutcome {
        if epoch < state.epoch { return .ignoredStaleEpoch }
        if epoch == state.epoch { return .unchanged }
        state.blockedEpoch = max(state.blockedEpoch ?? 0, epoch)
        return .blockedByNewerEpoch
    }





    public mutating func adoptEpoch(_ epoch: UInt64, verifiedBackupID: String) throws {
        guard let observed = state.blockedEpoch, epoch > state.epoch else { throw SyncEpochError.notObserved }
        guard epoch >= observed else { throw SyncEpochError.olderThanObserved(observed) }
        guard !verifiedBackupID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SyncEpochError.missingBackup
        }
        var kept = state.archived
        for key in state.records.keys.sorted() {
            if let pending = state.records[key]?.pending { kept.append(pending) }
        }
        for key in state.reviews.keys.sorted() {
            guard let review = state.reviews[key] else { continue }
            kept += review.earlierRemotes + (review.remote.map { [$0] } ?? [])
            if state.records[key]?.pending == nil { kept.append(review.local) }
        }
        var next = SyncReplicaState(epoch: epoch)
        next.archived = kept
        next.lastResetBackupID = verifiedBackupID
        state = next
    }

    private static func reviewReason(base: SyncEnvelope?, local: SyncEnvelope,
                                     remote: SyncEnvelope) -> SyncReviewReason {
        if let base, !remote.descends(from: base) { return .unverifiedHistory }
        return (local.payload == nil) == (remote.payload == nil) ? .divergentEdits : .editVersusDelete
    }

    private func newRevision(_ key: SyncKey, owner: OwnerModule, heads: [SyncEnvelope],
                             base: SyncEnvelope?, payload: Data?) -> SyncEnvelope {
        SyncEnvelope(key: key, owner: owner, epoch: state.epoch,
                     revision: freshRevision(parents: heads.map(\.revision.id)),
                     ancestry: SyncEnvelope.lineage(of: heads, keeping: base?.revision.id), payload: payload)
    }


    private func freshRevision(parents: [RevisionID]) -> Revision {
        while true {
            if let revision = try? Revision(id: RevisionID(makeID()), parents: parents) { return revision }
        }
    }

    private func checkOwner(_ requester: OwnerModule, _ owner: OwnerModule) throws {
        do {
            try validateMutation(requester: requester, owner: owner,
                                 operationEpoch: state.epoch, currentEpoch: state.epoch)
        } catch {
            throw SyncEditError.wrongOwner
        }
    }
}



public enum SyncReplicaStore {
    public enum LoadError: Error, Equatable {
        case unreadable
        case unsupportedVersion(Int)

        case invalid(String)
    }


    public typealias PayloadValidator = @Sendable (Data) -> Bool

    public static func encode(_ state: SyncReplicaState) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(StoredState(state))
    }

    public static func decode(_ data: Data,
                              validators: [String: PayloadValidator] = [:]) throws -> SyncReplicaState {
        guard let stored = try? JSONDecoder().decode(StoredState.self, from: data) else {
            throw LoadError.unreadable
        }
        guard stored.schemaVersion == SyncReplicaState.schemaVersion else {
            throw LoadError.unsupportedVersion(stored.schemaVersion)
        }
        guard let state = stored.state else { throw LoadError.unreadable }
        if let problem = state.validationProblem(validators: validators) {
            throw LoadError.invalid(problem)
        }
        return state
    }
}

private struct StoredEnvelope: Codable {
    let recordType: String
    let name: String
    let owner: String
    let epoch: UInt64
    let revision: UUID
    let parents: [UUID]
    let ancestry: [UUID]
    let payload: Data?

    init(_ e: SyncEnvelope) {
        recordType = e.key.recordType
        name = e.key.name
        owner = StoredEnvelope.code(e.owner)
        epoch = e.epoch
        revision = e.revision.id.rawValue
        parents = e.revision.parents.map(\.rawValue)
        ancestry = e.ancestry.map(\.rawValue)
        payload = e.payload
    }

    var envelope: SyncEnvelope? {
        guard let module = StoredEnvelope.module(owner),
              let rev = try? Revision(id: RevisionID(revision), parents: parents.map(RevisionID.init))
        else { return nil }
        return SyncEnvelope(key: SyncKey(recordType: recordType, name: name), owner: module,
                            epoch: epoch, revision: rev, ancestry: ancestry.map(RevisionID.init),
                            payload: payload)
    }

    static func code(_ m: OwnerModule) -> String {
        switch m {
        case .study: return "study"
        case .coach: return "coach"
        case .life: return "life"
        case .memoryAI: return "memoryAI"
        }
    }

    static func module(_ s: String) -> OwnerModule? {
        switch s {
        case "study": return .study
        case "coach": return .coach
        case "life": return .life
        case "memoryAI": return .memoryAI
        default: return nil
        }
    }
}

private struct StoredRecord: Codable {
    let recordType: String
    let name: String
    let confirmed: StoredEnvelope?
    let pending: StoredEnvelope?
    let superseded: [UUID]?
}

private struct StoredReview: Codable {
    let base: StoredEnvelope?
    let local: StoredEnvelope
    let remote: StoredEnvelope?
    let reason: SyncReviewReason
    let earlierRemotes: [StoredEnvelope]
}

private struct StoredState: Codable {
    let schemaVersion: Int
    let epoch: UInt64
    let blockedEpoch: UInt64?
    let records: [StoredRecord]
    let reviews: [StoredReview]
    let archived: [StoredEnvelope]
    let lastResetBackupID: String?

    init(_ s: SyncReplicaState) {
        schemaVersion = SyncReplicaState.schemaVersion
        epoch = s.epoch
        blockedEpoch = s.blockedEpoch
        archived = s.archived.map(StoredEnvelope.init)
        lastResetBackupID = s.lastResetBackupID
        records = s.records.keys.sorted().compactMap { key in
            guard let r = s.records[key] else { return nil }
            return StoredRecord(recordType: key.recordType, name: key.name, confirmed: r.confirmed.map(StoredEnvelope.init),
                                pending: r.pending.map(StoredEnvelope.init),
                                superseded: r.superseded.isEmpty ? nil : r.superseded.map(\.rawValue))
        }
        reviews = s.reviews.keys.sorted().compactMap { key in
            guard let r = s.reviews[key] else { return nil }
            return StoredReview(base: r.base.map(StoredEnvelope.init), local: StoredEnvelope(r.local),
                                remote: r.remote.map(StoredEnvelope.init), reason: r.reason,
                                earlierRemotes: r.earlierRemotes.map(StoredEnvelope.init))
        }
    }


    var state: SyncReplicaState? {
        var result = SyncReplicaState(epoch: epoch)
        result.blockedEpoch = blockedEpoch
        for stored in records {
            let confirmed = stored.confirmed.map { $0.envelope }
            let pending = stored.pending.map { $0.envelope }
            if confirmed == .some(nil) || pending == .some(nil) { return nil }
            let key = SyncKey(recordType: stored.recordType, name: stored.name)

            guard result.records[key] == nil else { return nil }
            result.records[key] = SyncRecordState(confirmed: confirmed ?? nil, pending: pending ?? nil,
                                                    superseded: (stored.superseded ?? []).map(RevisionID.init))
        }
        for stored in reviews {
            guard let local = stored.local.envelope else { return nil }
            let remote = stored.remote.map { $0.envelope }
            if remote == .some(nil) { return nil }
            let earlier = stored.earlierRemotes.compactMap { $0.envelope }
            guard earlier.count == stored.earlierRemotes.count else { return nil }
            let base = stored.base.map { $0.envelope }
            if base == .some(nil) { return nil }
            guard result.reviews[local.key] == nil else { return nil }
            result.reviews[local.key] = SyncReview(key: local.key, base: base ?? nil, local: local,
                                                   remote: remote ?? nil, reason: stored.reason,
                                                   earlierRemotes: earlier)
        }
        let archive = archived.compactMap { $0.envelope }
        guard archive.count == archived.count else { return nil }
        result.archived = archive
        result.lastResetBackupID = lastResetBackupID
        return result
    }
}

extension SyncReplicaState {


    func validationProblem(validators: [String: SyncReplicaStore.PayloadValidator]) -> String? {
        if let blocked = blockedEpoch, blocked <= epoch { return "blocked epoch not newer" }
        func check(_ e: SyncEnvelope, key: SyncKey, owner: OwnerModule?, live: Bool) -> String? {
            if e.key != key { return "envelope key mismatch" }
            if let owner, e.owner != owner { return "owner mismatch" }
            if live ? e.epoch != epoch : e.epoch > epoch { return "epoch mismatch" }
            if e.ancestry.contains(e.revision.id) { return "revision is its own ancestor" }
            if !e.revision.parents.allSatisfy(e.ancestry.contains) { return "parent missing from ancestry" }
            if Set(e.ancestry).count != e.ancestry.count { return "duplicate ancestry" }
            if let data = e.payload, let valid = validators[key.recordType], !valid(data) {
                return "payload fails its schema"
            }
            return nil
        }
        var ids = Set<RevisionID>()
        for (key, record) in records {
            guard let head = record.pending ?? record.confirmed else { return "empty record" }
            for e in [record.confirmed, record.pending].compactMap({ $0 }) {
                if let p = check(e, key: key, owner: head.owner, live: true) { return p }
                if !ids.insert(e.revision.id).inserted { return "duplicate revision id" }
            }
            if let c = record.confirmed, record.pending != nil, reviews[key] == nil,
               !record.pendingBuilds(on: c.revision.id) {
                return "pending does not build on the confirmed base"
            }
        }
        for (key, review) in reviews {
            guard let record = records[key] else { return "review without record" }
            let owner = (record.pending ?? record.confirmed)?.owner
            if review.key != key { return "review key mismatch" }
            if review.local != (record.pending ?? record.confirmed) { return "review local side mismatch" }
            if review.base != record.confirmed { return "review base mismatch" }
            if (review.remote == nil) != (review.reason == .missingOnServer) { return "review server side mismatch" }
            for e in [review.base, review.remote].compactMap({ $0 }) + review.earlierRemotes {
                if let p = check(e, key: key, owner: owner, live: true) { return p }
            }
        }
        for e in archived {
            if let p = check(e, key: e.key, owner: nil, live: false) { return p }
        }
        return nil
    }
}
