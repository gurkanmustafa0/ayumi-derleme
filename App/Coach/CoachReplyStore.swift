import Foundation
#if canImport(MemoryAI)
import MemoryAI
#endif




enum CoachReplyStore {
    private static var url: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("coach-replies.json")
    }

    static func load() -> CoachReplyBox {
        guard let url, let data = try? Data(contentsOf: url), let box = try? JSONDecoder().decode(CoachReplyBox.self, from: data) else { return CoachReplyBox() }
        return box
    }


    @discardableResult
    static func change(_ body: (inout CoachReplyBox) -> Void) -> Bool {
        guard let url else { return false }
        var box = load()
        let before = box
        body(&box)
        guard box != before else { return true }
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
