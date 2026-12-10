import Foundation
import OSLog

/// Unified-logging categories. Paths are logged with `.private` privacy by callers.
nonisolated enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.skimmenthal.winfinder"

    static let lifecycle = Logger(subsystem: subsystem, category: "lifecycle")
    static let fileSystem = Logger(subsystem: subsystem, category: "filesystem")
    static let fileOperations = Logger(subsystem: subsystem, category: "file-operations")
    static let search = Logger(subsystem: subsystem, category: "search")
    static let extensions = Logger(subsystem: subsystem, category: "extensions")
    static let security = Logger(subsystem: subsystem, category: "security")
    static let persistence = Logger(subsystem: subsystem, category: "persistence")
}
