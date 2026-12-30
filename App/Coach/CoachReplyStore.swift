import Foundation
#if canImport(MemoryAI)
import MemoryAI
#endif




enum CoachReplyStore {
    private static var url: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("coach-replies.json")
    }

    private static let writeLock = NSLock()



    @MainActor private static var activeTurn: UUID?
    @MainActor static var busy: Bool { activeTurn != nil }
    @MainActor static func owns(_ id: UUID) -> Bool { activeTurn == id }

    @MainActor static func claim(_ id: UUID) -> Bool {
        guard activeTurn == nil || activeTurn == id, hasRoom(for: id) else { return false }
        activeTurn = id
        return true
    }

    @MainActor static func release(_ id: UUID) {
        if activeTurn == id { activeTurn = nil }
    }

    final class Receipt: @unchecked Sendable {
        private let lock = NSLock()
        private var saved = false
        func keep(_ reply: CoachKeptReply) {
            let success = CoachReplyStore.change { $0.keep(reply) }
            lock.lock()
            saved = success
            lock.unlock()
        }
        var persisted: Bool {
            lock.lock()
            defer { lock.unlock() }
            return saved
        }
    }



    private static func canRecover(_ box: CoachReplyBox) -> Bool {
        guard box.items.count <= CoachReplyBox.limit, box.hasValidBills,
              Set(box.items.map(\.id)).count == box.items.count else { return false }
        var answered: [UUID: Set<UUID>] = [:]
        for reply in box.items where reply.turn.hasProfileSnapshot {
            guard let chat = reply.turn.chat, let queue = reply.turn.queueID else { continue }
            guard answered[chat, default: []].insert(queue).inserted else { return false }
        }
        return true
    }


    static func checkedLoad() -> CoachReplyBox? {
        guard let url else { return nil }
        do {
            let box = try JSONDecoder().decode(CoachReplyBox.self, from: Data(contentsOf: url))
            guard canRecover(box) else { return nil }
            return box
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return CoachReplyBox()
        } catch { return nil }
    }

    static func load() -> CoachReplyBox { checkedLoad() ?? CoachReplyBox() }

    static func hasRoom(for id: UUID? = nil) -> Bool {
        guard let box = checkedLoad() else { return false }
        return box.items.count < CoachReplyBox.limit || box.items.contains { $0.id == id }
    }


    @discardableResult
    static func change(_ body: (inout CoachReplyBox) -> Void) -> Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        guard let url, var box = checkedLoad() else { return false }
        let before = box
        body(&box)
        guard box != before else { return true }
        guard canRecover(box) else { return false }
        if before.items.count >= CoachReplyBox.limit {
            let priorIDs = Set(before.items.map(\.id))
            guard box.items.allSatisfy({ priorIDs.contains($0.id) }) else { return false }
        }
        guard CoachDisk.allows("cevap") else { return false }
        do {
            if box.items.isEmpty { try FileManager.default.removeItem(at: url); return true }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            var options: Data.WritingOptions = [.atomic]
            #if os(iOS)
            options.insert(.completeFileProtectionUntilFirstUserAuthentication)
            #endif
            try JSONEncoder().encode(box).write(to: url, options: options)
            var kept = url, values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? kept.setResourceValues(values)
            return true
        } catch { return false }
    }
}




enum CoachDisk {
    nonisolated(unsafe) static var allows: (String) -> Bool = { _ in true }
}
