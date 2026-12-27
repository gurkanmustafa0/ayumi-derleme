import Foundation







public enum AILedgerStart: Equatable, Sendable {
    public enum Stored: Equatable, Sendable {
        case missing
        case unreadable
        case found(AIBudgetLedger)
    }


    case open(AIBudgetLedger)

    case needsOwnerStart

    case lost
    case unavailable

    public static func decide(_ stored: Stored, createdBeforeOnThisDevice: Bool) -> AILedgerStart {
        switch stored {
        case .unreadable:
            return .unavailable
        case .missing:
            return createdBeforeOnThisDevice ? .lost : .needsOwnerStart
        case .found(var ledger):
            ledger.recoverAfterRestart()
            return .open(ledger)
        }
    }










    public func ownerMayStartFresh(isRehearsal: Bool, prepaidCeilingConfirmed: Bool = false) -> Bool {
        switch self {
        case .needsOwnerStart: return isRehearsal || prepaidCeilingConfirmed
        case .lost: return isRehearsal
        case .open, .unavailable: return false
        }
    }

    public var ledger: AIBudgetLedger? {
        if case let .open(ledger) = self { return ledger }
        return nil
    }
}
