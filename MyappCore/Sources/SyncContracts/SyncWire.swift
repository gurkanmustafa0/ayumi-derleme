import Foundation
import SharedKernel



public struct SyncWireEnvelope: Codable, Equatable, Sendable {
    public let recordType: String
    public let name: String
    public let owner: String
    public let epoch: UInt64
    public let revision: UUID
    public let parents: [UUID]
    public let ancestry: [UUID]
    public let payload: Data?

    public init(_ e: SyncEnvelope) {
        recordType = e.key.recordType
        name = e.key.name
        owner = Self.code(e.owner)
        epoch = e.epoch
        revision = e.revision.id.rawValue
        parents = e.revision.parents.map(\.rawValue)
        ancestry = e.ancestry.map(\.rawValue)
        payload = e.payload
    }


    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(recordType, forKey: .recordType)
        try c.encode(name, forKey: .name)
        try c.encode(owner, forKey: .owner)
        try c.encode(epoch, forKey: .epoch)
        try c.encode(revision, forKey: .revision)
        try c.encode(parents, forKey: .parents)
        try c.encode(ancestry, forKey: .ancestry)
        try c.encode(payload, forKey: .payload)
    }

    private enum CodingKeys: String, CodingKey { case recordType, name, owner, epoch, revision, parents, ancestry, payload }


    public var envelope: SyncEnvelope? {
        guard let module = Self.module(owner),

              SyncModules.module(of: SyncKey(recordType: recordType, name: name))?.owner == module,
              let rev = try? Revision(id: RevisionID(revision), parents: parents.map(RevisionID.init)) else { return nil }
        return SyncEnvelope(key: SyncKey(recordType: recordType, name: name), owner: module, epoch: epoch,
                            revision: rev, ancestry: ancestry.map(RevisionID.init), payload: payload)
    }

    private static func code(_ m: OwnerModule) -> String {
        switch m {
        case .study: return "study"
        case .coach: return "coach"
        case .life: return "life"
        case .memoryAI: return "memoryAI"
        }
    }

    private static func module(_ s: String) -> OwnerModule? {
        switch s {
        case "study": return .study
        case "coach": return .coach
        case "life": return .life
        case "memoryAI": return .memoryAI
        default: return nil
        }
    }
}

public struct SyncWirePull: Codable, Equatable, Sendable {
    public let epoch: UInt64
    public let envelopes: [SyncWireEnvelope]



    public func decoded() throws -> [SyncEnvelope] {
        let all = envelopes.compactMap(\.envelope)
        guard all.count == envelopes.count else { throw SyncWireError.unrecognizedRecord }
        return all
    }
}

public enum SyncWireError: Error, Equatable, Sendable { case unrecognizedRecord }

public struct SyncWirePush: Codable, Equatable, Sendable {
    public let envelope: SyncWireEnvelope
    public let expectedBase: UUID?

    public init(_ push: SyncPush) {
        envelope = SyncWireEnvelope(push.envelope)
        expectedBase = push.expectedBase?.rawValue
    }



    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(envelope, forKey: .envelope)
        try c.encode(expectedBase, forKey: .expectedBase)
    }

    private enum CodingKeys: String, CodingKey { case envelope, expectedBase }
}

public struct SyncWireRefusal: Codable, Equatable, Sendable {
    public let epoch: UInt64
    public let current: SyncWireEnvelope?
}





public enum SyncProtocol {
    public static let header = "X-Myapp-Sync"
    public static let version = "2"

    public static let outdatedStatus = 426
    public static let outdatedMessage = "Bu cihazdaki uygulama eski; eşitleme için güncelle."




    public enum PushFailure: Equatable, Sendable {
        case notTaken(String)
        case stop(String)
    }

    public static func pushFailure(status: Int) -> PushFailure {
        switch status {
        case 413: return .notTaken("Bu bölüm sunucunun sınırından büyük; bu cihazda duruyor, kaybolmadı.")
        case 400: return .notTaken("Sunucu bu bölümü kabul etmedi; bu cihazda duruyor, kaybolmadı.")
        case outdatedStatus: return .stop(outdatedMessage)
        default: return .stop("Sunucu kaydı kabul etmedi (\(status)).")
        }
    }
}
