import Foundation
import Security
#if canImport(MemoryAI)
import MemoryAI
#endif




enum CoachVault {
    private static let service = "local.myapp.coach"
    private static let keyAccount = "api-key"
    private static let ledgerAccount = "budget-ledger"

    static func apiKey() -> String? {
        read(keyAccount).flatMap { String(data: $0, encoding: .utf8) }
    }


    @discardableResult
    static func saveKey(_ raw: String) -> Bool {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.hasPrefix("sk-ant-"), key.count >= 20, !key.contains(where: \.isWhitespace) else { return false }
        return write(Data(key.utf8), account: keyAccount)
    }

    static func removeKey() { delete(keyAccount) }

    enum LedgerLoad {

        case fresh
        case loaded(AIBudgetLedger)

        case unavailable
    }



    enum Box { case live, rehearsal }

    private static func ledgerAccount(_ box: Box) -> String {
        box == .live ? ledgerAccount : "rehearsal-flow-ledger"
    }

    static func ledger(_ box: Box = .live) -> LedgerLoad {
        switch shelf(box).load() {
        case .fresh: return .fresh
        case .unavailable: return .unavailable
        case .loaded(let ledger): return .loaded(ledger)
        }
    }


    static func ledgerIsPartial() -> Bool { shelf(.live).isPartial }

    private static func shelf(_ box: Box) -> AILedgerShelf {
        AILedgerShelf(main: ledgerAccount(box), read: { account in
            switch readStatus(account) {
            case .missing: return .missing
            case .failed: return .failed
            case .found(let data): return .found(data)
            }
        }, write: { write($0, account: $1) }, remove: { delete($0) })
    }


    static func saveLedger(_ ledger: AIBudgetLedger, _ box: Box = .live) -> Bool {
        CoachDisk.allows("bütçe") && shelf(box).save(ledger)
    }


    static func resetRehearsalLedger() -> Bool {
        delete(ledgerAccount(.rehearsal) + "-2")
        let status = SecItemDelete(base(ledgerAccount(.rehearsal)) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }



    private static let rehearsalAccount = "rehearsal-ledger"

    struct RehearsalStore: AIRehearsalStore {
        func save(_ ledger: AIBudgetLedger) -> Bool {
            guard let data = try? JSONEncoder().encode(ledger) else { return false }
            return CoachVault.write(data, account: CoachVault.rehearsalAccount)
        }
        func load() -> AIRehearsalRead {
            switch CoachVault.readStatus(CoachVault.rehearsalAccount) {
            case .missing: return .missing
            case .failed: return .failed
            case .found(let data):
                guard let ledger = try? JSONDecoder().decode(AIBudgetLedger.self, from: data) else { return .failed }
                return .found(ledger)
            }
        }
        func remove() -> Bool {
            let status = SecItemDelete(CoachVault.base(CoachVault.rehearsalAccount) as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
    }

    private static func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account,
         kSecAttrSynchronizable as String: kCFBooleanFalse as Any]
    }

    private enum ReadStatus { case found(Data), missing, failed }

    private static func readStatus(_ account: String) -> ReadStatus {
        #if AYUMI_SHOTS
        if let file = ShotCoach.vaultFile(account) { return (try? Data(contentsOf: file)).map { .found($0) } ?? .missing }
        #endif
        var query = base(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess, let data = result as? Data else { return .failed }
        return .found(data)
    }

    private static func read(_ account: String) -> Data? {
        if case .found(let data) = readStatus(account) { return data }
        return nil
    }

    @discardableResult
    private static func write(_ data: Data, account: String) -> Bool {
        #if AYUMI_SHOTS
        if let file = ShotCoach.vaultFile(account) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            return (try? data.write(to: file, options: .atomic)) != nil
        }
        #endif
        let query = base(account)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    private static func delete(_ account: String) {
        SecItemDelete(base(account) as CFDictionary)
    }
}
