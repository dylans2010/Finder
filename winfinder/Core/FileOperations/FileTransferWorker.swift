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
    /// Existing items moved to the Trash to make room, by the source that replaced them.
    var replaced: [URL: TrashedItem] = [:]
    /// Sources left out because their conflict policy was Skip.
    var skipped: [URL] = []
}

nonisolated struct TrashedItem: Sendable, Equatable {
    let original: URL
    let trashedAt: URL
}

nonisolated enum FileTransferWorker {
    // Serialize transfers across windows so our own jobs don't race for names.
    private static let queue = DispatchQueue(label: "winfinder.transfers", qos: .userInitiated)

    /// Copies or moves `sources` into `destination` on the transfer queue.
    /// Cancelling the calling task stops the batch before the next item.
    /// A source without a policy whose name is taken keeps both (numbered name).
    static func run(_ sources: [URL], destination: URL, moving: Set<URL>,
                    policies: [URL: ConflictPolicy] = [:], trash: FileTrash = .system,
                    progress: @escaping @Sendable (Int) -> Void) async -> FileTransferResult {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    continuation.resume(returning: perform(
                        sources, destination: destination, moving: moving, policies: policies, trash: trash,
                        isCancelled: { cancelled.withLock { $0 } }, progress: progress))
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
    }

    private static func perform(_ sources: [URL], destination: URL, moving: Set<URL>,
                                policies: [URL: ConflictPolicy], trash: FileTrash,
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
                    let existing = destination.appendingPathComponent(source.lastPathComponent)
                    let policy = OperationReversal.itemExists(existing) ? policies[source] ?? .keepBoth : .keepBoth
                    if policy == .skip {
                        result.skipped.append(source)
                        result.processedCount += 1
                        progress(result.processedCount)
                        continue
                    }
                    if policy == .replace {
                        // Trashing a folder that holds the source would take the source with it.
                        let existingPath = existing.resolvingSymlinksInPath().standardizedFileURL.path
                        guard existingPath != resolvedSource.path, !resolvedSource.path.hasPrefix(existingPath + "/") else {
                            throw FileOperationError.replaceContainsSource
                        }
                    }
                    let target = policy == .replace
                        ? existing : NameCollision.availableURL(forName: source.lastPathComponent, in: destination)
                    if moving.contains(source) {
                        if policy == .replace { result.replaced[source] = try replace(existing, using: trash) }
                        do { try fm.moveItem(at: source, to: target) }
                        catch { restore(result.replaced[source], using: fm); result.replaced[source] = nil; throw error }
                        result.movedSources.insert(source)
                    } else {
                        // Keep incomplete copies out of the visible destination.
                        let staging = destination.appendingPathComponent(".winfinder-copy-" + UUID().uuidString)
                        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
                        defer { removeStaging(staging, using: fm) }
                        let temporary = staging.appendingPathComponent("item")
                        try fm.copyItem(at: source, to: temporary)
                        // Only once the copy is complete does the existing item make way.
                        if policy == .replace { result.replaced[source] = try replace(existing, using: trash) }
                        do { try fm.moveItem(at: temporary, to: target) }
                        catch { restore(result.replaced[source], using: fm); result.replaced[source] = nil; throw error }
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

    private static func replace(_ existing: URL, using trash: FileTrash) throws -> TrashedItem {
        TrashedItem(original: existing, trashedAt: try trash.moveToTrash(existing))
    }

    /// Puts a replaced item back after the transfer that replaced it failed.
    private static func restore(_ replaced: TrashedItem?, using fm: FileManager) {
        guard let replaced else { return }
        do { try fm.moveItem(at: replaced.trashedAt, to: replaced.original) }
        catch { Log.fileOperations.error("Could not restore \(replaced.original.path, privacy: .private) from the Trash: \(error.localizedDescription)") }
    }

    private static func removeStaging(_ staging: URL, using fm: FileManager) {
        do { try fm.removeItem(at: staging) }
        catch { Log.fileOperations.error("Could not remove staging folder \(staging.path, privacy: .private): \(error.localizedDescription)") }
    }
}
