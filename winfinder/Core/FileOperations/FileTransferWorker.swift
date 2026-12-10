import OSLog
import Foundation
import OSLog
import os

nonisolated struct FileTransferResult: Sendable {
    var destinations: [URL: URL] = [:]
    var movedSources: Set<URL> = []
    var errors: [String] = []
    var processedCount = 0
    var wasCancelled = false
}

nonisolated enum FileTransferWorker {
    // Serialize transfers across windows so our own jobs don't race for names.
    private static let queue = DispatchQueue(label: "winfinder.transfers", qos: .userInitiated)

    /// Copies or moves `sources` into `destination` on the transfer queue.
    /// Cancelling the calling task stops the batch before the next item.
    static func run(_ sources: [URL], destination: URL, moving: Set<URL>,
                    progress: @escaping @Sendable (Int) -> Void) async -> FileTransferResult {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    continuation.resume(returning: perform(
                        sources, destination: destination, moving: moving,
                        isCancelled: { cancelled.withLock { $0 } }, progress: progress))
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
    }

    private static func perform(_ sources: [URL], destination: URL, moving: Set<URL>,
                                isCancelled: () -> Bool, progress: (Int) -> Void) -> FileTransferResult {
        let fm = FileManager()
        var result = FileTransferResult()
        let resolvedDestination = destination.resolvingSymlinksInPath().standardizedFileURL
        for source in sources {
            if isCancelled() {
                result.wasCancelled = true
                break
            }
            do {
                let resolvedSource = source.resolvingSymlinksInPath().standardizedFileURL
                let resource = try source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                if resource.isDirectory == true && resource.isSymbolicLink != true {
                    let prefix = resolvedSource.path == "/" ? "/" : resolvedSource.path + "/"
                    guard resolvedDestination != resolvedSource,
                          !resolvedDestination.path.hasPrefix(prefix) else {
                        throw FileOperationError.folderIntoItself
                    }
                }
                if moving.contains(source),
                   source.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL == resolvedDestination {
                    result.destinations[source] = source
                    result.movedSources.insert(source)
                } else {
                    let target = NameCollision.availableURL(forName: source.lastPathComponent, in: destination)
                    if moving.contains(source) {
                        try fm.moveItem(at: source, to: target)
                        result.movedSources.insert(source)
                    } else {
                        // Keep incomplete copies out of the visible destination.
                        let staging = destination.appendingPathComponent(".winfinder-copy-" + UUID().uuidString)
                        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
                        defer { removeStaging(staging, using: fm) }
                        let temporary = staging.appendingPathComponent("item")
                        try fm.copyItem(at: source, to: temporary)
                        try fm.moveItem(at: temporary, to: target)
                    }
                    result.destinations[source] = target
                }
            } catch {
                result.errors.append("\(source.path): \(error.localizedDescription)")
            }
            result.processedCount += 1
            progress(result.processedCount)
        }
        return result
    }

    private static func removeStaging(_ staging: URL, using fm: FileManager) {
        do { try fm.removeItem(at: staging) }
        catch { Log.fileOperations.error("Could not remove staging folder \(staging.path, privacy: .private): \(error.localizedDescription)") }
    }
}
