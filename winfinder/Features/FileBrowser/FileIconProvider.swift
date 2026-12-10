import AppKit
import UniformTypeIdentifiers

/// Icons for the file list: the bundled colour set for known file types, and the
/// system icon for folders, bundles and everything else.
final class FileIconProvider {
    static let shared = FileIconProvider()

    private let typeIcons: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 256
        return cache
    }()

    func icon(for item: FileItem) -> NSImage {
        if item.isDirectory {
            // Per-path: special folders, bundles and volumes have their own icons.
            return NSWorkspace.shared.icon(forFile: item.url.path)
        }
        let ext = item.url.pathExtension.lowercased()
        if let cached = typeIcons.object(forKey: ext as NSString) { return cached }
        let icon = (ext.isEmpty ? nil : NSImage(named: "viv-\(ext)"))
            ?? NSWorkspace.shared.icon(for: UTType(filenameExtension: ext) ?? .data)
        typeIcons.setObject(icon, forKey: ext as NSString)
        return icon
    }

    /// Drops cached icons; they are rebuilt as rows are shown.
    func removeAll() {
        typeIcons.removeAllObjects()
    }
}
