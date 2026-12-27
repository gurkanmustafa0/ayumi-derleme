import Foundation














public enum PilotStoreError: Error, Equatable, Sendable {



    case damaged(module: String, reason: String)

    case unsupportedSchema(module: String, found: Int, supported: Int)
    case invalidSchemaVersion(Int)
    case noPreviousGeneration(module: String)
    case invalidExport(reason: String)

    case stalePreview
    case io(String)
}

extension OwnerModule {

    public var storageName: String {
        switch self {
        case .study: return "study"
        case .coach: return "coach"
        case .life: return "life"
        case .memoryAI: return "memory-ai"
        }
    }

    public static let allStored: [OwnerModule] = [.study, .coach, .life, .memoryAI]
}


public struct PilotDocument: Codable, Equatable, Sendable {
    public static let format = "myapp.pilot.module"

    public let format: String
    public let module: String
    public let schemaVersion: Int
    public let savedAt: Date
    public let checksum: UInt32
    public let payload: Data

    func validated(expectedModule: String) throws -> PilotDocument {
        guard format == Self.format else {
            throw PilotStoreError.damaged(module: expectedModule, reason: "format")
        }
        guard module == expectedModule else {
            throw PilotStoreError.damaged(module: expectedModule, reason: "module")
        }
        guard schemaVersion >= 1 else {
            throw PilotStoreError.damaged(module: expectedModule, reason: "schemaVersion")
        }
        guard CRC32.checksum(payload) == checksum else {
            throw PilotStoreError.damaged(module: expectedModule, reason: "checksum")
        }
        return self
    }
}

public struct RestorePreview: Equatable, Sendable {
    public struct Module: Equatable, Sendable {
        public let module: OwnerModule
        public let schemaVersion: Int
        public let savedAt: Date
        public let payloadBytes: Int


        public let replacesExisting: Bool
    }

    public let exportedAt: Date
    public let modules: [Module]

    public let untouched: [OwnerModule]

    let archive: Data


    let currentFiles: [String: Data?]
}

public struct PilotFileStore: Sendable {
    public let directory: URL
    private let now: @Sendable () -> Date

    public init(directory: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        self.directory = directory
        self.now = now
    }





    public func load(_ module: OwnerModule, supportedSchema: Int) throws -> (schemaVersion: Int, payload: Data)? {
        guard let doc = try document(module) else { return nil }
        guard doc.schemaVersion <= supportedSchema else {
            throw PilotStoreError.unsupportedSchema(module: module.storageName, found: doc.schemaVersion,
                                                    supported: supportedSchema)
        }
        return (doc.schemaVersion, doc.payload)
    }

    public func load<T: Decodable>(_ type: T.Type, module: OwnerModule, supportedSchema: Int) throws -> T? {
        guard let stored = try load(module, supportedSchema: supportedSchema) else { return nil }
        do {
            return try Self.decoder().decode(T.self, from: stored.payload)
        } catch {
            throw PilotStoreError.damaged(module: module.storageName, reason: "payload")
        }
    }






    public func save(_ payload: Data, module: OwnerModule, schemaVersion: Int) throws {
        guard schemaVersion >= 1 else { throw PilotStoreError.invalidSchemaVersion(schemaVersion) }
        try ensureDirectory()
        let current = try document(module)
        if let current, current.schemaVersion > schemaVersion {

            throw PilotStoreError.unsupportedSchema(module: module.storageName, found: current.schemaVersion,
                                                    supported: schemaVersion)
        }
        let doc = PilotDocument(format: PilotDocument.format, module: module.storageName,
                                schemaVersion: schemaVersion, savedAt: Self.storedPrecision(now()),
                                checksum: CRC32.checksum(payload), payload: payload)
        if current != nil {
            try write(try Data(contentsOf: url(module)), to: previousURL(module))
        }
        try write(try Self.encoder().encode(doc), to: url(module))
        guard try document(module) == doc else {
            throw PilotStoreError.io("verification after write failed")
        }
    }

    public func save<T: Encodable>(_ value: T, module: OwnerModule, schemaVersion: Int) throws {
        try save(try Self.encoder().encode(value), module: module, schemaVersion: schemaVersion)
    }









    public func restorePreviousGeneration(_ module: OwnerModule, supportedSchema: Int,
                                          validate: (_ schemaVersion: Int, _ payload: Data) throws -> Void) throws {
        let prevURL = previousURL(module)
        guard FileManager.default.fileExists(atPath: prevURL.path) else {
            throw PilotStoreError.noPreviousGeneration(module: module.storageName)
        }
        let prevData = try read(prevURL)
        let doc = try decodeDocument(prevData, module: module.storageName)
        guard doc.schemaVersion <= supportedSchema else {
            throw PilotStoreError.unsupportedSchema(module: module.storageName, found: doc.schemaVersion,
                                                    supported: supportedSchema)
        }
        try refuseNewerCurrent(module, supportedSchema: supportedSchema)
        do {
            try validate(doc.schemaVersion, doc.payload)
        } catch {
            throw PilotStoreError.damaged(module: module.storageName, reason: "previous copy rejected")
        }
        if FileManager.default.fileExists(atPath: url(module).path) {
            try preserve(url(module), tag: "replaced")
        }
        try write(prevData, to: url(module))
    }
















    public static let maxBackupBytes = 64 * 1024 * 1024



    public static func readLimited(_ url: URL, maxBytes: Int = maxBackupBytes) throws -> Data {
        let handle: FileHandle
        do { handle = try FileHandle(forReadingFrom: url) } catch { throw PilotStoreError.io("cannot open file") }
        defer { try? handle.close() }
        var data = Data()
        while data.count <= maxBytes {
            let chunk: Data?
            do { chunk = try handle.read(upToCount: min(1 << 20, maxBytes + 1 - data.count)) } catch {
                throw PilotStoreError.io("cannot read file")
            }
            guard let chunk, !chunk.isEmpty else { return data }
            data.append(chunk)
        }
        throw PilotStoreError.invalidExport(reason: "file too large")
    }

    public func exportAll(supportedSchema: [OwnerModule: Int]? = nil,
                          validators: [OwnerModule: (_ schemaVersion: Int, _ payload: Data) throws -> Void]? = nil) throws -> Data {
        var docs: [PilotDocument] = []
        for module in OwnerModule.allStored {
            if let doc = try document(module) {
                if let supportedSchema {
                    let supported = supportedSchema[module] ?? 0
                    guard doc.schemaVersion <= supported else {
                        throw PilotStoreError.unsupportedSchema(module: module.storageName, found: doc.schemaVersion,
                                                                supported: supported)
                    }
                }
                try Self.checkDomain(doc, module: module, validators: validators)
                docs.append(doc)
            }
        }
        let data = try Self.encoder().encode(PilotExport(format: PilotExport.format, exportedAt: Self.storedPrecision(now()),
                                                         documents: docs))
        guard data.count <= Self.maxBackupBytes else { throw PilotStoreError.invalidExport(reason: "export too large") }
        return data
    }






    public func previewRestore(_ data: Data, supportedSchema: [OwnerModule: Int],
                               validators: [OwnerModule: (_ schemaVersion: Int, _ payload: Data) throws -> Void]? = nil) throws -> RestorePreview {
        guard data.count <= Self.maxBackupBytes else { throw PilotStoreError.invalidExport(reason: "file too large") }
        let export = try decodeExport(data)
        var modules: [RestorePreview.Module] = []
        var currentFiles: [String: Data?] = [:]
        for module in OwnerModule.allStored {
            currentFiles[module.storageName] = try currentBytes(module)
            guard let doc = export.documents.first(where: { $0.module == module.storageName }) else { continue }
            let supported = supportedSchema[module] ?? 0
            guard doc.schemaVersion <= supported else {
                throw PilotStoreError.unsupportedSchema(module: module.storageName, found: doc.schemaVersion,
                                                        supported: supported)
            }
            try refuseNewerCurrent(module, supportedSchema: supported)
            try Self.checkDomain(doc, module: module, validators: validators)
            modules.append(.init(module: module, schemaVersion: doc.schemaVersion, savedAt: doc.savedAt,
                                 payloadBytes: doc.payload.count,
                                 replacesExisting: FileManager.default.fileExists(atPath: url(module).path)))
        }
        let present = Set(modules.map(\.module))
        let untouched = OwnerModule.allStored.filter {
            !present.contains($0) && FileManager.default.fileExists(atPath: url($0).path)
        }
        return RestorePreview(exportedAt: export.exportedAt, modules: modules, untouched: untouched,
                              archive: data, currentFiles: currentFiles)
    }









    @discardableResult
    public func restore(_ module: OwnerModule, from data: Data, preview: RestorePreview,
                        supportedSchema: [OwnerModule: Int],
                        validate: (_ schemaVersion: Int, _ payload: Data) throws -> Void) throws -> URL? {
        guard data == preview.archive,
              try previewRestore(data, supportedSchema: supportedSchema) == preview else {
            throw PilotStoreError.stalePreview
        }
        let export = try decodeExport(data)
        guard let doc = export.documents.first(where: { $0.module == module.storageName }) else {
            throw PilotStoreError.invalidExport(reason: "no \(module.storageName) in export")
        }
        do {
            try validate(doc.schemaVersion, doc.payload)
        } catch {
            throw PilotStoreError.invalidExport(reason: "\(module.storageName) content rejected")
        }
        let current = try? document(module)


        if let current, current.schemaVersion == doc.schemaVersion, current.payload == doc.payload {
            return nil
        }
        let backup = directory.appendingPathComponent("backups", isDirectory: true)
            .appendingPathComponent("restore-\(module.storageName)-\(Self.stamp(now()))-\(UUID().uuidString.prefix(8))",
                                    isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
            for file in [url(module), previousURL(module)] where FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.copyItem(at: file, to: backup.appendingPathComponent(file.lastPathComponent))
            }
        } catch {
            throw PilotStoreError.io("backup before restore failed")
        }






        if let current, (try? validate(current.schemaVersion, current.payload)) != nil,
           FileManager.default.fileExists(atPath: url(module).path) {
            try write(try Data(contentsOf: url(module)), to: previousURL(module))
        }
        try write(try Self.encoder().encode(doc), to: url(module))
        return backup
    }



    public func previousGenerationDate(_ module: OwnerModule) -> Date? {
        guard let data = try? read(previousURL(module)),
              let doc = try? decodeDocument(data, module: module.storageName) else { return nil }
        return doc.savedAt
    }



    func url(_ module: OwnerModule) -> URL {
        directory.appendingPathComponent("\(module.storageName).json")
    }

    func previousURL(_ module: OwnerModule) -> URL {
        directory.appendingPathComponent("\(module.storageName).prev.json")
    }




    private func refuseNewerCurrent(_ module: OwnerModule, supportedSchema: Int) throws {
        guard let current = try? document(module), current.schemaVersion > supportedSchema else { return }
        throw PilotStoreError.unsupportedSchema(module: module.storageName, found: current.schemaVersion,
                                                supported: supportedSchema)
    }

    private static func checkDomain(_ doc: PilotDocument, module: OwnerModule,
                                    validators: [OwnerModule: (Int, Data) throws -> Void]?) throws {
        guard let validators else { return }
        guard let validate = validators[module] else {
            throw PilotStoreError.invalidExport(reason: "\(module.storageName) cannot be checked")
        }
        do { try validate(doc.schemaVersion, doc.payload) } catch {
            throw PilotStoreError.invalidExport(reason: "\(module.storageName) content rejected")
        }
    }

    private func document(_ module: OwnerModule) throws -> PilotDocument? {
        let file = url(module)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try decodeDocument(try read(file), module: module.storageName)
    }

    private func decodeDocument(_ data: Data, module: String) throws -> PilotDocument {
        let doc: PilotDocument
        do {
            doc = try Self.decoder().decode(PilotDocument.self, from: data)
        } catch {
            throw PilotStoreError.damaged(module: module, reason: "unreadable")
        }
        return try doc.validated(expectedModule: module)
    }

    private func decodeExport(_ data: Data) throws -> PilotExport {
        let export: PilotExport
        do {
            export = try Self.decoder().decode(PilotExport.self, from: data)
        } catch {
            throw PilotStoreError.invalidExport(reason: "unreadable")
        }
        guard export.format == PilotExport.format else { throw PilotStoreError.invalidExport(reason: "format") }
        let known = Set(OwnerModule.allStored.map(\.storageName))
        var seen = Set<String>()
        for doc in export.documents {
            guard known.contains(doc.module), seen.insert(doc.module).inserted else {
                throw PilotStoreError.invalidExport(reason: "module \(doc.module)")
            }
            do {
                _ = try doc.validated(expectedModule: doc.module)
            } catch {
                throw PilotStoreError.invalidExport(reason: "damaged \(doc.module)")
            }
        }
        return export
    }



    private func currentBytes(_ module: OwnerModule) throws -> Data? {
        guard FileManager.default.fileExists(atPath: url(module).path) else { return nil }
        return try read(url(module))
    }

    private func preserve(_ file: URL, tag: String) throws {
        let target = directory.appendingPathComponent(
            "\(file.deletingPathExtension().lastPathComponent).\(tag)-\(Self.stamp(now()))-\(UUID().uuidString.prefix(8)).json")
        do {
            try FileManager.default.copyItem(at: file, to: target)
        } catch {
            throw PilotStoreError.io("could not copy \(file.lastPathComponent) aside")
        }
    }

    private func ensureDirectory() throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw PilotStoreError.io("cannot create store directory")
        }
    }

    private func read(_ file: URL) throws -> Data {
        do { return try Data(contentsOf: file) } catch { throw PilotStoreError.io("cannot read \(file.lastPathComponent)") }
    }

    private func write(_ data: Data, to file: URL) throws {
        do { try data.write(to: file, options: .atomic) } catch {
            throw PilotStoreError.io("cannot write \(file.lastPathComponent)")
        }
    }



    static func storedPrecision(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded(.down) / 1000)
    }

    private static func stamp(_ date: Date) -> String {
        String(Int64((date.timeIntervalSince1970 * 1000).rounded(.down)))
    }

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .millisecondsSince1970
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .millisecondsSince1970
        return d
    }
}

struct PilotExport: Codable {
    static let format = "myapp.pilot.export"
    let format: String
    let exportedAt: Date
    let documents: [PilotDocument]
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }



    private static let tables: [UInt32] = {
        var t = [UInt32](repeating: 0, count: 8 * 256)
        for i in 0..<256 { t[i] = table[i] }
        for k in 1..<8 {
            for i in 0..<256 {
                let previous = t[(k - 1) * 256 + i]
                t[k * 256 + i] = table[Int(previous & 0xFF)] ^ (previous >> 8)
            }
        }
        return t
    }()


    static func checksumBytewise(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFF_FFFF
    }




    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        tables.withUnsafeBufferPointer { t in
            data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                var i = 0
                let count = bytes.count
                while i + 8 <= count {
                    var a = UInt32(bytes[i])
                    a |= UInt32(bytes[i + 1]) << 8
                    a |= UInt32(bytes[i + 2]) << 16
                    a |= UInt32(bytes[i + 3]) << 24
                    a ^= crc
                    var b = UInt32(bytes[i + 4])
                    b |= UInt32(bytes[i + 5]) << 8
                    b |= UInt32(bytes[i + 6]) << 16
                    b |= UInt32(bytes[i + 7]) << 24
                    var next = t[7 * 256 + Int(a & 0xFF)]
                    next ^= t[6 * 256 + Int((a >> 8) & 0xFF)]
                    next ^= t[5 * 256 + Int((a >> 16) & 0xFF)]
                    next ^= t[4 * 256 + Int(a >> 24)]
                    next ^= t[3 * 256 + Int(b & 0xFF)]
                    next ^= t[2 * 256 + Int((b >> 8) & 0xFF)]
                    next ^= t[256 + Int((b >> 16) & 0xFF)]
                    next ^= t[Int(b >> 24)]
                    crc = next
                    i += 8
                }
                while i < count {
                    crc = t[Int((crc ^ UInt32(bytes[i])) & 0xFF)] ^ (crc >> 8)
                    i += 1
                }
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}
