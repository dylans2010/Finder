import OSLog
import Foundation
import OSLog
import os

nonisolated enum ArchiveBuilder {
    /// Zips `relativePaths` (relative to `directory`) into `output`.
    ///
    /// The archive is built in a private staging folder and moved into place only
    /// when complete, so a failure or cancellation never leaves a partial ZIP and an
    /// existing file at `output` is never overwritten. Symlinks are stored as links.
    static func createZip(of relativePaths: [String], in directory: URL, at output: URL) async throws {
        let fm = FileManager.default
        let staging = directory.appendingPathComponent(".winfinder-zip-" + UUID().uuidString)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer {
            do { try fm.removeItem(at: staging) }
            catch { Log.fileOperations.error("Could not remove staging folder \(staging.path, privacy: .private): \(error.localizedDescription)") }
        }
        let temporaryArchive = staging.appendingPathComponent("archive.zip")

        let process = Process()
        process.currentDirectoryURL = directory
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        // "--" ends option parsing; paths are "./"-prefixed, so names are always literal.
        process.arguments = ["-q", "-r", "-y", temporaryArchive.path, "--"] + relativePaths
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        let status = try await terminationStatus(of: process)
        try Task.checkCancellation()
        guard status == 0 else { throw FileOperationError.archiveFailed(status: status) }
        try fm.moveItem(at: temporaryArchive, to: output)
    }

    /// Runs `process` and suspends until it exits. Cancelling the task terminates it.
    private static func terminationStatus(of process: Process) async throws -> Int32 {
        // Process is not Sendable; the lock makes the cross-thread terminate() explicit.
        let running = OSAllocatedUnfairLock<Process?>(uncheckedState: nil)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Int32, Error>) in
                process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
                do {
                    try process.run()
                    running.withLockUnchecked { $0 = process }
                    if Task.isCancelled { process.terminate() }
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            running.withLockUnchecked { $0?.terminate() }
        }
    }
}
