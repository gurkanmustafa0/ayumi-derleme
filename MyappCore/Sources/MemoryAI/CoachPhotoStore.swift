import Foundation




public struct CoachPhotoStore: Sendable {
    public static let maxStorageBytes = 48 * 1024 * 1024
    public enum Problem: Error, Equatable {
        case invalidImage, full, conflict
    }
    private let root: URL
    private let maximumBytes: Int

    public init(directory: URL, maximumBytes: Int = Self.maxStorageBytes) {
        root = directory
        self.maximumBytes = max(0, maximumBytes)
    }

    private func url(chat: UUID, message: UUID) -> URL {
        root.appendingPathComponent(chat.uuidString + "_" + message.uuidString + ".jpg")
    }

    private func valid(_ data: Data) -> Bool {
        data.count >= 4 && data.count <= CoachImage.maxBytes
            && data.starts(with: [0xff, 0xd8]) && data.suffix(2).elementsEqual([0xff, 0xd9])
    }

    private func files() throws -> [URL] {
        do {
            return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                                                               options: [.skipsHiddenFiles])
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return []
        }
    }

    private func byteCount(_ file: URL) throws -> Int? {
        let properties = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard properties.isRegularFile == true, let size = properties.fileSize, size >= 0 else { return nil }
        return size
    }



    public func save(_ jpeg: Data, chat: UUID, message: UUID) throws {
        guard valid(jpeg) else { throw Problem.invalidImage }
        let target = url(chat: chat, message: message)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        #if os(iOS)
        var directory = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        #endif
        let existing = try files()
        if existing.contains(where: { $0.lastPathComponent == target.lastPathComponent }) {
            guard try data(chat: chat, message: message) == jpeg else { throw Problem.conflict }
            return
        }
        var remaining = maximumBytes
        for file in existing {
            guard let bytes = try byteCount(file) else { continue }
            guard bytes <= remaining else { throw Problem.full }
            remaining -= bytes
        }
        guard jpeg.count <= remaining else { throw Problem.full }
        #if os(iOS)
        try jpeg.write(to: target, options: [.atomic, .completeFileProtection])
        #else
        try jpeg.write(to: target, options: .atomic)
        #endif
    }



    public func data(chat: UUID, message: UUID) throws -> Data? {
        let file = url(chat: chat, message: message)
        do {
            guard let count = try byteCount(file), count <= CoachImage.maxBytes else { return nil }
            let bytes = try Data(contentsOf: file)
            return valid(bytes) ? bytes : nil
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }




    public func purge(deletedChats: Set<UUID>, dropped: [UUID: Set<UUID>]) throws {
        guard !deletedChats.isEmpty || !dropped.isEmpty else { return }
        for file in try files() where file.pathExtension == "jpg" {
            let parts = file.deletingPathExtension().lastPathComponent.split(separator: "_")
            guard parts.count == 2, let chat = UUID(uuidString: String(parts[0])),
                  let message = UUID(uuidString: String(parts[1])) else { continue }
            if deletedChats.contains(chat) || dropped[chat]?.contains(message) == true {
                do { try FileManager.default.removeItem(at: file) }
                catch let error as CocoaError where error.code == .fileNoSuchFile { continue }
            }
        }
    }
}
