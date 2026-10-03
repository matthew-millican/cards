import Foundation

/// An API key held in memory only. For previews and tests; nothing is saved.
public final class InMemoryKeyStore: APIKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var key: String?

    public init(key: String? = nil) {
        self.key = key
    }

    public func load() throws -> String? { lock.withLock { key } }
    public func save(_ key: String) throws { lock.withLock { self.key = key } }
    public func delete() throws { lock.withLock { key = nil } }
}
