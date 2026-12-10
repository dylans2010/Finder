import Foundation

/// `UserDefaults` that lives only in memory, so tests never write preference
/// files or touch the user's settings.
final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    // Guarded by `lock`; UserDefaults is documented as thread-safe, so the subclass must be too.
    private var storage: [String: Any] = [:]
    private let lock = NSLock()

    init() {
        // A nil suite cannot fail; the store itself is never used.
        super.init(suiteName: nil)!
    }

    override func object(forKey defaultName: String) -> Any? {
        lock.withLock { storage[defaultName] }
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        lock.withLock { storage[defaultName] = value }
    }

    override func removeObject(forKey defaultName: String) {
        lock.withLock { storage[defaultName] = nil }
    }
}

/// Returns isolated defaults. The name is kept so call sites can still "remove
/// the domain" in a `defer`; for in-memory defaults that is a no-op.
func makeDefaults() -> (UserDefaults, String) {
    (MemoryDefaults(), "winfinder.tests.memory")
}

func makeFixture() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}
