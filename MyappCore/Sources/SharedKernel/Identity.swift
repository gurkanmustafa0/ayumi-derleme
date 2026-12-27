import Foundation

public struct RecordID: Hashable, Sendable {
    public let rawValue: UUID

    public init(_ rawValue: UUID) {
        self.rawValue = rawValue
    }
}

public struct OperationID: Hashable, Sendable {
    public let rawValue: UUID

    public init(_ rawValue: UUID) {
        self.rawValue = rawValue
    }
}


public enum OwnerModule: Hashable, Sendable {
    case study
    case coach
    case life
    case memoryAI
}
