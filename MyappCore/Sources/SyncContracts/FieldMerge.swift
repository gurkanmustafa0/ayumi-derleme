import SharedKernel



public enum CommonAncestor<Value: Equatable & Sendable>: Equatable, Sendable {
    case verified(Value)
    case missing
}

public enum MergeConflictReason: Equatable, Sendable {
    case missingAncestor
    case divergentEdits
}

public enum FieldMergeResult<Value: Equatable & Sendable>: Equatable, Sendable {
    case resolved(Value)
    case requiresReview(local: Value, remote: Value, reason: MergeConflictReason)
}




public func mergeField<Value: Equatable & Sendable>(
    ancestor: CommonAncestor<Value>, local: Value, remote: Value
) -> FieldMergeResult<Value> {
    guard case let .verified(base) = ancestor else {
        return .requiresReview(local: local, remote: remote, reason: .missingAncestor)
    }
    if local == remote { return .resolved(local) }
    if local == base { return .resolved(remote) }
    if remote == base { return .resolved(local) }
    return .requiresReview(local: local, remote: remote, reason: .divergentEdits)
}

public enum MutationRejection: Error, Equatable, Sendable {
    case wrongOwner
    case staleEpoch
    case unknownFutureEpoch
}



public func validateMutation(
    requester: OwnerModule, owner: OwnerModule,
    operationEpoch: UInt64, currentEpoch: UInt64
) throws {
    guard requester == owner else { throw MutationRejection.wrongOwner }
    guard operationEpoch >= currentEpoch else { throw MutationRejection.staleEpoch }
    guard operationEpoch == currentEpoch else { throw MutationRejection.unknownFutureEpoch }
}
