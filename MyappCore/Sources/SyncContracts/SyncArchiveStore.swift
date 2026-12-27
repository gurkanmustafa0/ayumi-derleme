import Foundation
import SharedKernel




public struct SyncArchiveStore: Sendable {
    public struct Entry: Identifiable, Equatable, Sendable {
        public let id: String
        public let module: SyncModule
        public let date: Date
        public let fromOtherDevice: Bool
        public let bytes: Int
    }

    public let folder: URL
    private let makeID: @Sendable () -> String

    public init(folder: URL, makeID: @escaping @Sendable () -> String = { String(UUID().uuidString.prefix(8)).lowercased() }) {
        self.folder = folder
        self.makeID = makeID
    }




    public func save(_ document: SyncDocument, module: SyncModule, fromOtherDevice: Bool, now: Date = Date()) -> Bool {
        let data = document.encoded()
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch { return false }
        let temporary = folder.appendingPathComponent(".yazilan-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: temporary) }
        guard (try? data.write(to: temporary, options: [.atomic])) != nil,
              (try? Data(contentsOf: temporary)) == data else { return false }
        for _ in 0..<8 {
            let name = "\(Int(now.timeIntervalSince1970))-\(SyncModules.name(module))-\(fromOtherDevice ? "oteki" : "bu")-\(makeID()).json"
            let target = folder.appendingPathComponent(name)
            if fm.fileExists(atPath: target.path) { continue }
            do { try fm.moveItem(at: temporary, to: target) } catch { continue }
            return (try? Data(contentsOf: target)) == data
        }
        return false
    }

    public func list() -> [Entry] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.compactMap { name -> Entry? in
            guard name.hasSuffix(".json"), !name.hasPrefix(".") else { return nil }
            let stem = String(name.dropLast(5))
            guard let dash = stem.firstIndex(of: "-"), let seconds = TimeInterval(stem[..<dash]) else { return nil }
            let rest = String(stem[stem.index(after: dash)...])

            guard let module = SyncModules.all.sorted(by: { SyncModules.name($0).count > SyncModules.name($1).count })
                .first(where: { rest.hasPrefix(SyncModules.name($0) + "-") }) else { return nil }

            let side = String(rest.dropFirst(SyncModules.name(module).count + 1))
            let other = side == "oteki" || side.hasPrefix("oteki-")
            guard other || side == "bu" || side.hasPrefix("bu-") else { return nil }
            let size = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.size] as? Int) ?? 0
            return Entry(id: name, module: module, date: Date(timeIntervalSince1970: seconds), fromOtherDevice: other, bytes: size)
        }.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }

    public func load(_ entry: Entry) -> SyncDocument? {
        (try? Data(contentsOf: folder.appendingPathComponent(entry.id))).flatMap(SyncDocument.decode)
    }

    public func remove(_ entry: Entry) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(entry.id))
    }





    @discardableResult
    public func moveAll(into subfolder: String) -> Bool {
        let entries = list()
        guard !entries.isEmpty else { return true }
        let fm = FileManager.default
        let target = folder.appendingPathComponent(subfolder, isDirectory: true)
        do { try fm.createDirectory(at: target, withIntermediateDirectories: true) } catch { return false }
        var ok = true
        for entry in entries {
            let to = target.appendingPathComponent(entry.id)
            if fm.fileExists(atPath: to.path) { ok = false; continue }
            do { try fm.moveItem(at: folder.appendingPathComponent(entry.id), to: to) } catch { ok = false }
        }
        return ok
    }
}



public enum SyncBackups {
    public static let keep = 10




    public static let coachFolder = "koc-yedekleri"

    public static let syncFolder = "sync-yedekleri"

    public enum WriteError: Error, Equatable { case notReadBack }




    @discardableResult
    public static func write(_ data: Data, in folder: URL, now: Date = Date(),
                             options: Data.WritingOptions = [.atomic], keep: Int = SyncBackups.keep) throws -> String {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let seconds = Int(now.timeIntervalSince1970)
        var name = "yedek-\(seconds).json"
        var n = 2
        while fm.fileExists(atPath: folder.appendingPathComponent(name).path) {
            name = "yedek-\(seconds)-\(n).json"
            n += 1
        }
        let url = folder.appendingPathComponent(name)
        try data.write(to: url, options: options)
        guard (try? Data(contentsOf: url)) == data else { throw WriteError.notReadBack }
        prune(folder, keep: keep)
        return name
    }



    public static func toRemove(_ names: [String], keep: Int = SyncBackups.keep) -> [String] {
        let backups = names.compactMap { name -> (Int, Int, String)? in
            guard name.hasPrefix("yedek-"), name.hasSuffix(".json") else { return nil }
            let parts = name.dropFirst(6).dropLast(5).split(separator: "-")
            guard let first = parts.first, let seconds = Int(first) else { return nil }

            let counter = parts.count > 1 ? (Int(parts[1]) ?? 1) : 1
            return (seconds, counter, name)
        }.sorted { ($0.0, $0.1, $0.2) > ($1.0, $1.1, $1.2) }
        return backups.dropFirst(max(0, keep)).map(\.2)
    }


    public static func prune(_ folder: URL, keep: Int = SyncBackups.keep) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in toRemove(names, keep: keep) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}
