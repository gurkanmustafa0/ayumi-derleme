import Foundation




public struct BackupScreenState<Preview> {
    public private(set) var pending: (data: Data, preview: Preview)?
    public private(set) var exportURL: URL?

    public init() {}



    public mutating func beginPick() { pending = nil }
    public mutating func picked(_ data: Data, _ preview: Preview) { pending = (data, preview) }

    public mutating func repreviewed(_ preview: Preview?) {
        guard let data = pending?.data, let preview else { pending = nil; return }
        pending = (data, preview)
    }
    public mutating func cancelPick() { pending = nil }



    @discardableResult
    public mutating func beginExport() -> URL? {
        defer { exportURL = nil }
        return exportURL
    }
    public mutating func exported(_ url: URL) { exportURL = url }
}
