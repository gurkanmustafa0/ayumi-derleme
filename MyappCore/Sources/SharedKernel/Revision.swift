import Foundation

public struct RevisionID: Hashable, Comparable, Sendable {
    public let rawValue: UUID

    public init(_ rawValue: UUID) {
        self.rawValue = rawValue
    }

    public static func < (lhs: RevisionID, rhs: RevisionID) -> Bool {
        lhs.rawValue.uuidString < rhs.rawValue.uuidString
    }
}

public enum RevisionError: Error, Equatable, Sendable {
    case selfParent
}





public struct Revision: Hashable, Sendable {
    public let id: RevisionID
    public let parents: [RevisionID]

    public init(id: RevisionID, parents: [RevisionID] = []) throws {
        let canonical = Array(Set(parents)).sorted()
        guard !canonical.contains(id) else { throw RevisionError.selfParent }
        self.id = id
        self.parents = canonical
    }

    public var isRoot: Bool { parents.isEmpty }
    public var isMerge: Bool { parents.count > 1 }
}
