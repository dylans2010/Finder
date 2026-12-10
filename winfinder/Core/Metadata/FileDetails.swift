import AVFoundation
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Everything the inspector and Get Info show about one item. Every field is read
/// from the filesystem or the file itself; a value that cannot be read is nil.
nonisolated struct FileDetails: Sendable, Equatable {
    var url: URL
    var name: String
    var kind: String?
    var typeIdentifier: String?
    var isDirectory = false
    var isPackage = false
    var isHidden = false
    var isLocked = false
    var isSymbolicLink = false
    var isAlias = false
    /// Where a symbolic link or alias points.
    var linkDestination: String?
    var size: Int64?
    var allocatedSize: Int64?
    var created: Date?
    var modified: Date?
    var lastOpened: Date?
    var owner: String?
    var group: String?
    var posixPermissions: Int?
    var isReadable = false
    var isWritable = false
    var isExecutable = false
    var imagePixelSize: CGSize?
    var imageMetadata: [String: String] = [:]
    var pdfPageCount: Int?
    var tags: [String] = []
    /// Access-control entries beyond the POSIX mode, in the system's text form.
    var accessControlList: String?
    /// The start of a text file, for a quick look at its contents.
    var textPreview: String?
    /// Audio and video facts, as label/value pairs in display order.
    var mediaMetadata: [MediaFact] = []

    struct MediaFact: Sendable, Equatable {
        let label: String
        let value: String
    }

    /// e.g. "rwxr-xr-x (755)".
    var permissionsDescription: String? {
        guard let posixPermissions else { return nil }
        let symbols = ["r", "w", "x"]
        var text = ""
        for shift in stride(from: 8, through: 0, by: -1) {
            text += posixPermissions & (1 << shift) != 0 ? symbols[(8 - shift) % 3] : "-"
        }
        return "\(text) (\(String(posixPermissions & 0o777, radix: 8)))"
    }

    @concurrent
    static func load(_ url: URL) async throws -> FileDetails {
        let keys: Set<URLResourceKey> = [
            .localizedTypeDescriptionKey, .contentTypeKey, .isDirectoryKey, .isPackageKey, .isHiddenKey,
            .isUserImmutableKey, .isSymbolicLinkKey, .isAliasFileKey, .fileSizeKey, .totalFileAllocatedSizeKey,
            .creationDateKey, .contentModificationDateKey, .contentAccessDateKey,
            .isReadableKey, .isWritableKey, .isExecutableKey,
        ]
        let values = try url.resourceValues(forKeys: keys)
        var details = FileDetails(url: url, name: url.lastPathComponent)
        details.kind = values.localizedTypeDescription
        details.typeIdentifier = values.contentType?.identifier
        details.isDirectory = values.isDirectory ?? false
        details.isPackage = values.isPackage ?? false
        details.isHidden = values.isHidden ?? false
        details.isLocked = values.isUserImmutable ?? false
        details.isSymbolicLink = values.isSymbolicLink ?? false
        details.isAlias = (values.isAliasFile ?? false) && !details.isSymbolicLink
        if !details.isDirectory {
            details.size = values.fileSize.map(Int64.init)
            details.allocatedSize = values.totalFileAllocatedSize.map(Int64.init)
        }
        details.created = values.creationDate
        details.modified = values.contentModificationDate
        details.lastOpened = values.contentAccessDate
        details.isReadable = values.isReadable ?? false
        details.isWritable = values.isWritable ?? false
        details.isExecutable = values.isExecutable ?? false

        if details.isSymbolicLink {
            details.linkDestination = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)
        } else if details.isAlias {
            details.linkDestination = (try? URL(resolvingAliasFileAt: url))?.path
        }
        if let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) {
            details.owner = attributes[.ownerAccountName] as? String
            details.group = attributes[.groupOwnerAccountName] as? String
            details.posixPermissions = (attributes[.posixPermissions] as? NSNumber)?.intValue
        }

        if let type = values.contentType, !details.isDirectory {
            if type.conforms(to: .image) { details.readImageMetadata() }
            if type.conforms(to: .pdf) { details.pdfPageCount = PDFDocument(url: url)?.pageCount }
            if type.conforms(to: .audiovisualContent) { details.mediaMetadata = await mediaFacts(for: url) }
        }
        details.tags = FileTags.tags(of: url)
        details.accessControlList = accessControlList(atPath: url.path)
        if let type = values.contentType, type.conforms(to: .text), !details.isDirectory,
           let handle = try? FileHandle(forReadingFrom: url) {
            defer { try? handle.close() }
            // A bounded read: never the whole file.
            let data = (try? handle.read(upToCount: 4096)) ?? Data()
            let text = String(decoding: data, as: UTF8.self).prefix(1500)
            if !text.isEmpty { details.textPreview = String(text) }
        }
        return details
    }

    /// Duration, dimensions, frame rate, codecs and audio format, where the file has them.
    private static func mediaFacts(for url: URL) async -> [MediaFact] {
        let asset = AVURLAsset(url: url)
        var facts: [MediaFact] = []
        if let duration = try? await asset.load(.duration), duration.isNumeric, duration.seconds > 0 {
            facts.append(MediaFact(label: String(localized: "Duration"),
                                   value: Duration.seconds(duration.seconds).formatted(.time(pattern: .hourMinuteSecond))))
        }
        if let track = try? await asset.loadTracks(withMediaType: .video).first {
            if let size = try? await track.load(.naturalSize) {
                facts.append(MediaFact(label: String(localized: "Dimensions"), value: "\(Int(size.width)) × \(Int(size.height))"))
            }
            if let rate = try? await track.load(.nominalFrameRate), rate > 0 {
                facts.append(MediaFact(label: String(localized: "Frame Rate"), value: String(format: "%.2f fps", rate)))
            }
            if let codec = try? await codecName(of: track) {
                facts.append(MediaFact(label: String(localized: "Video Codec"), value: codec))
            }
        }
        if let track = try? await asset.loadTracks(withMediaType: .audio).first {
            if let codec = try? await codecName(of: track) {
                facts.append(MediaFact(label: String(localized: "Audio Codec"), value: codec))
            }
            if let description = try? await track.load(.formatDescriptions).first,
               let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee {
                facts.append(MediaFact(label: String(localized: "Sample Rate"), value: String(format: "%.0f Hz", format.mSampleRate)))
                facts.append(MediaFact(label: String(localized: "Channels"), value: String(format.mChannelsPerFrame)))
            }
        }
        return facts
    }

    private static func accessControlList(atPath path: String) -> String? {
        guard let acl = acl_get_file(path, ACL_TYPE_EXTENDED) else { return nil }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        guard let text = acl_to_text(acl, nil) else { return nil }
        defer { acl_free(text) }
        // The first line is a "!#acl 1" header; the rest are the entries.
        let entries = String(cString: text).split(separator: "\n").dropFirst().joined(separator: "\n")
        return entries.isEmpty ? nil : entries
    }

    /// The four-character codec code, e.g. "avc1" or "mp4a".
    private static func codecName(of track: AVAssetTrack) async throws -> String? {
        guard let description = try await track.load(.formatDescriptions).first else { return nil }
        let code = CMFormatDescriptionGetMediaSubType(description)
        let bytes = [24, 16, 8, 0].map { UInt8((code >> $0) & 0xFF) }
        let name = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// Reads header properties only; the image itself is not decoded.
    private mutating func readImageMetadata() {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return }
        if let width = properties[kCGImagePropertyPixelWidth] as? Double,
           let height = properties[kCGImagePropertyPixelHeight] as? Double {
            imagePixelSize = CGSize(width: width, height: height)
        }
        if let model = properties[kCGImagePropertyColorModel] as? String { imageMetadata["Color Model"] = model }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            if let make = tiff[kCGImagePropertyTIFFMake] as? String { imageMetadata["Camera Make"] = make }
            if let model = tiff[kCGImagePropertyTIFFModel] as? String { imageMetadata["Camera Model"] = model }
        }
        if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            if let taken = exif[kCGImagePropertyExifDateTimeOriginal] as? String { imageMetadata["Date Taken"] = taken }
            if let lens = exif[kCGImagePropertyExifLensModel] as? String { imageMetadata["Lens"] = lens }
        }
    }
}

/// Recursive totals for a folder, computed on demand.
nonisolated struct FolderStatistics: Sendable, Equatable {
    var fileCount = 0
    var folderCount = 0
    var hiddenCount = 0
    var totalSize: Int64 = 0
    var allocatedSize: Int64 = 0

    /// Walks the folder off the caller's actor. Returns nil if the task is cancelled.
    @concurrent
    static func compute(for folder: URL) async -> FolderStatistics? {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isHiddenKey, .fileSizeKey, .totalFileAllocatedSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }
        ) else { return FolderStatistics() }
        var statistics = FolderStatistics()
        while let url = enumerator.nextObject() as? URL {
            if Task.isCancelled { return nil }
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isHidden == true { statistics.hiddenCount += 1 }
            if values.isDirectory == true {
                statistics.folderCount += 1
            } else {
                statistics.fileCount += 1
                statistics.totalSize += Int64(values.fileSize ?? 0)
                statistics.allocatedSize += Int64(values.totalFileAllocatedSize ?? 0)
            }
        }
        return statistics
    }
}
