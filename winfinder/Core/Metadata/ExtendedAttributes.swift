import CoreServices
import Darwin
import Foundation

/// Read-only access to an item's extended attributes. Symbolic links are read
/// themselves, not their targets.
nonisolated enum ExtendedAttributes {
    static let quarantineName = "com.apple.quarantine"
    static let whereFromsName = "com.apple.metadata:kMDItemWhereFroms"

    /// The attribute names, sorted.
    static func names(of url: URL) throws -> [String] {
        try url.withUnsafeFileSystemRepresentation { path in
            guard let path else { throw CocoaError(.fileReadInvalidFileName) }
            let length = listxattr(path, nil, 0, XATTR_NOFOLLOW)
            guard length >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            guard length > 0 else { return [] }
            var buffer = [CChar](repeating: 0, count: length)
            let read = listxattr(path, &buffer, length, XATTR_NOFOLLOW)
            guard read >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            // The list is a sequence of NUL-terminated names.
            return buffer.prefix(read)
                .split(separator: 0)
                .map { String(decoding: $0.map { UInt8(bitPattern: $0) }, as: UTF8.self) }
                .sorted()
        }
    }

    /// The raw value of one attribute, or nil if it is absent or unreadable.
    static func value(_ name: String, of url: URL) -> Data? {
        url.withUnsafeFileSystemRepresentation { path -> Data? in
            guard let path else { return nil }
            let length = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
            guard length >= 0 else { return nil }
            var data = Data(count: length)
            let read = data.withUnsafeMutableBytes { getxattr(path, name, $0.baseAddress, length, 0, XATTR_NOFOLLOW) }
            guard read >= 0 else { return nil }
            return data.prefix(read)
        }
    }

    /// The download sources recorded for the item: the attribute written by the
    /// downloading app first, then Spotlight's copy of it.
    static func whereFroms(of url: URL) -> [String] {
        if let data = value(whereFromsName, of: url),
           let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String],
           !list.isEmpty {
            return list
        }
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
              let list = MDItemCopyAttribute(item, kMDItemWhereFroms) as? [String] else { return [] }
        return list
    }
}

/// The decoded `com.apple.quarantine` attribute: "flags;hex-time;agent;event-id".
nonisolated struct QuarantineInfo: Sendable, Equatable {
    var flags: UInt32
    var date: Date?
    var agent: String?
    var eventID: String?

    /// Gatekeeper has approved the item once it has been opened (flag 0x40).
    var isUserApproved: Bool { flags & 0x40 != 0 }

    init?(_ text: String) {
        let fields = text.trimmingCharacters(in: CharacterSet(charactersIn: "\0").union(.whitespacesAndNewlines))
            .split(separator: ";", omittingEmptySubsequences: false)
            .map(String.init)
        guard let first = fields.first, let flags = UInt32(first, radix: 16) else { return nil }
        self.flags = flags
        date = fields.count > 1 ? UInt64(fields[1], radix: 16).map { Date(timeIntervalSince1970: TimeInterval($0)) } : nil
        agent = fields.count > 2 && !fields[2].isEmpty ? fields[2] : nil
        eventID = fields.count > 3 && !fields[3].isEmpty ? fields[3] : nil
    }
}

/// Everything the inspector shows about an item's extended attributes.
nonisolated struct ExtendedAttributeInfo: Sendable, Equatable {
    var names: [String] = []
    var quarantine: QuarantineInfo?
    var whereFroms: [String] = []

    var isEmpty: Bool { names.isEmpty && quarantine == nil && whereFroms.isEmpty }

    @concurrent
    static func load(_ url: URL) async -> ExtendedAttributeInfo {
        var info = ExtendedAttributeInfo()
        info.names = (try? ExtendedAttributes.names(of: url)) ?? []
        if info.names.contains(ExtendedAttributes.quarantineName),
           let data = ExtendedAttributes.value(ExtendedAttributes.quarantineName, of: url) {
            info.quarantine = QuarantineInfo(String(decoding: data, as: UTF8.self))
        }
        info.whereFroms = ExtendedAttributes.whereFroms(of: url)
        return info
    }
}
