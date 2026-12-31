import Foundation








public final class WriteGate: @unchecked Sendable {
    public struct Closed: Error, Equatable, Sendable { public init() {} }
    private let lock = NSLock()
    private var closed = false
    public init() {}

    public var isClosed: Bool { lock.lock(); defer { lock.unlock() }; return closed }

    public func open() { lock.lock(); closed = false; lock.unlock() }
    public func close() { lock.lock(); closed = true; lock.unlock() }


    public func save(_ write: () throws -> Void) throws {
        guard !isClosed else { throw Closed() }
        do { try write() } catch { close(); throw error }
    }
}
