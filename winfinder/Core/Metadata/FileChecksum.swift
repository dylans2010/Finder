import CryptoKit
import Foundation

nonisolated enum ChecksumAlgorithm: String, CaseIterable, Identifiable, Sendable {
    case sha256 = "SHA-256"
    case sha512 = "SHA-512"
    case sha1 = "SHA-1"
    case md5 = "MD5"

    var id: String { rawValue }
    /// SHA-1 and MD5 are broken for security purposes; they remain only for
    /// comparing against checksums published in those formats.
    var isLegacy: Bool { self == .sha1 || self == .md5 }
}

nonisolated enum FileChecksum {
    /// Hashes the file in 1 MB chunks, so large files are never loaded whole.
    @concurrent
    static func compute(_ algorithm: ChecksumAlgorithm, of url: URL) async throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        switch algorithm {
        case .sha256: return try digest(SHA256(), handle)
        case .sha512: return try digest(SHA512(), handle)
        case .sha1: return try digest(Insecure.SHA1(), handle)
        case .md5: return try digest(Insecure.MD5(), handle)
        }
    }

    /// Synchronous SHA-256 for callers already running in the background.
    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func digest<H: HashFunction>(_ hasher: H, _ handle: FileHandle) throws -> String {
        var hasher = hasher
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Whether a user-supplied checksum (any case, surrounding whitespace) matches.
    static func matches(_ computed: String, expected: String) -> Bool {
        computed.caseInsensitiveCompare(expected.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
    }
}
