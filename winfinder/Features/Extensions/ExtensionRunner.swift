import Foundation
import os

nonisolated enum ExtensionRunner {
    struct Failure: LocalizedError {
        let status: Int32
        let output: String

        var errorDescription: String? {
            let summary = String(format: String(localized: "The command exited with status %d."), status)
            return output.isEmpty ? summary : summary + "\n" + output
        }
    }

    /// Runs an extension command with `path` as its file argument.
    ///
    /// The command text is trusted shell source (the user approved it); the path is
    /// not. It is passed as the positional parameter `$1` and `{file}` placeholders
    /// are rewritten to `"$1"`, so no filename can ever be parsed as shell syntax.
    /// Throws when the command cannot start or exits with a non-zero status.
    static func run(_ command: String, path: String) async throws {
        // Accept both the documented quoted placeholders and the bare form.
        let script = command
            .replacingOccurrences(of: "'{file}'", with: "\"$1\"")
            .replacingOccurrences(of: "\"{file}\"", with: "\"$1\"")
            .replacingOccurrences(of: "{file}", with: "\"$1\"")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "winfinder-action", path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        process.standardError = errorPipe

        // Keep only the first few KB of stderr; drain the rest so the child never blocks.
        let captured = OSAllocatedUnfairLock(initialState: Data())
        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            captured.withLock { if $0.count < 4096 { $0.append(chunk.prefix(4096 - $0.count)) } }
        }
        defer { errorPipe.fileHandleForReading.readabilityHandler = nil }

        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() }
            catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
        guard status == 0 else {
            let output = String(decoding: captured.withLock { $0 }, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure(status: status, output: output)
        }
    }
}
