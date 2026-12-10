import OSLog
import AppKit
import OSLog
import CryptoKit
import Observation

/// One file or folder in the extensions directory, valid or not.
struct ExtensionEntry: Identifiable {
    let url: URL
    let displayName: String
    let icon: NSImage?
    let isFolder: Bool
    let isEnabled: Bool
    let isTrusted: Bool
    /// Nil when the manifest could not be read; `problem` then says why.
    let manifest: ExtensionManifest?
    let problem: String?
    fileprivate let fingerprint: String?

    var id: URL { url }
    var manifestURL: URL { isFolder ? url.appendingPathComponent("action.json") : url }
    var siblingIconURL: URL? { isFolder ? url.appendingPathComponent("icon.png") : nil }

    /// Stable across enable/disable, which renames the entry on disk.
    fileprivate var trustKey: String {
        let name = url.lastPathComponent
        return isEnabled ? name : String(name.dropLast(ExtensionStore.disabledSuffix.count))
    }
}

/// Discovers, edits and gates the JSON extensions in `~/.config/winfinder/actions`.
///
/// Extensions run shell commands, so discovery alone never makes one runnable: the
/// user must approve the exact manifest contents. Approval is stored as a SHA-256
/// of the manifest; any later change to the file requires approval again.
/// Extensions authored in the in-app editor are approved as they are saved.
@Observable
final class ExtensionStore {
    static let disabledSuffix = ".disabled"
    static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/winfinder/actions")
    }

    let directory: URL
    private(set) var entries: [ExtensionEntry] = []
    /// Enabled, trusted, valid extensions: the only ones offered in menus.
    private(set) var actions: [WFAction] = []

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var watcher: DirectoryWatcher?

    init(directory: URL = ExtensionStore.defaultDirectory, defaults: UserDefaults = .standard) {
        self.directory = directory
        self.defaults = defaults
    }

    /// Loads extensions and keeps them current as the directory changes.
    func start() {
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }
        catch { Log.extensions.error("Could not create extensions folder: \(error.localizedDescription)") }
        reload()
        watcher = DirectoryWatcher(path: directory.path) { [weak self] in self?.reload() }
    }

    func reload() {
        let fm = FileManager.default
        let contents: [URL]
        do {
            contents = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey],
                                                  options: [.skipsHiddenFiles])
        } catch {
            Log.extensions.error("Could not read extensions folder: \(error.localizedDescription)")
            entries = []
            actions = []
            return
        }
        let trusted = trustedFingerprints
        entries = contents
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { Self.entry(at: $0, trusted: trusted) }
        actions = entries.compactMap { entry in
            guard entry.isEnabled, entry.isTrusted, let manifest = entry.manifest else { return nil }
            return WFAction(manifest: manifest, id: entry.url, siblingIconURL: entry.siblingIconURL)
        }
    }

    private static func entry(at url: URL, trusted: [String: String]) -> ExtensionEntry? {
        let name = url.lastPathComponent
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        let isEnabled = !name.hasSuffix(disabledSuffix)
        let baseName = isEnabled ? name : String(name.dropLast(disabledSuffix.count))
        let manifestURL: URL
        if isFolder {
            manifestURL = url.appendingPathComponent("action.json")
            guard FileManager.default.fileExists(atPath: manifestURL.path) else { return nil }
        } else {
            guard baseName.hasSuffix(".json") else { return nil }
            manifestURL = url
        }

        var manifest: ExtensionManifest?
        var problem: String?
        var fingerprint: String?
        do {
            let loaded = try ExtensionManifest.load(from: manifestURL)
            guard loaded.manifest.command != nil || loaded.manifest.submenu != nil else {
                throw ExtensionStoreError.missingAction
            }
            manifest = loaded.manifest
            fingerprint = SHA256.hash(data: loaded.data).map { String(format: "%02x", $0) }.joined()
        } catch {
            problem = error.localizedDescription
            Log.extensions.error("Invalid extension manifest \(name, privacy: .public): \(error.localizedDescription)")
        }

        let iconURL = url.appendingPathComponent("icon.png")
        return ExtensionEntry(
            url: url,
            displayName: isFolder ? baseName : String(baseName.dropLast(".json".count)),
            icon: isFolder ? NSImage(contentsOf: iconURL) : nil,
            isFolder: isFolder,
            isEnabled: isEnabled,
            isTrusted: fingerprint != nil && trusted[baseName] == fingerprint,
            manifest: manifest,
            problem: problem,
            fingerprint: fingerprint
        )
    }

    // MARK: - Trust

    private var trustedFingerprints: [String: String] {
        get { defaults.dictionary(forKey: PreferenceKey.trustedExtensions) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: PreferenceKey.trustedExtensions) }
    }

    /// Approves the manifest exactly as it is on disk now.
    func trust(_ entry: ExtensionEntry) {
        guard let fingerprint = entry.fingerprint else { return }
        trustedFingerprints[entry.trustKey] = fingerprint
        Log.extensions.notice("Trusted extension \(entry.trustKey, privacy: .public)")
        reload()
    }

    func revokeTrust(_ entry: ExtensionEntry) {
        trustedFingerprints[entry.trustKey] = nil
        reload()
    }

    private func trustManifest(at manifestURL: URL, key: String) throws {
        let data = try Data(contentsOf: manifestURL)
        trustedFingerprints[key] = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Management

    func setEnabled(_ enabled: Bool, for entry: ExtensionEntry) throws {
        guard enabled != entry.isEnabled else { return }
        let name = entry.url.lastPathComponent
        let newName = enabled ? String(name.dropLast(Self.disabledSuffix.count)) : name + Self.disabledSuffix
        defer { reload() }
        try FileManager.default.moveItem(at: entry.url, to: entry.url.deletingLastPathComponent().appendingPathComponent(newName))
    }

    /// Moves the extension to the Trash, so a mistaken removal is recoverable.
    func remove(_ entry: ExtensionEntry) throws {
        defer { reload() }
        try FileManager.default.trashItem(at: entry.url, resultingItemURL: nil)
        trustedFingerprints[entry.trustKey] = nil
    }

    /// Creates a folder-style extension. It is trusted because the user wrote it here.
    func create(_ manifest: ExtensionManifest, iconURL: URL?) throws {
        let fm = FileManager.default
        defer { reload() }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let folder = availableURL(slug: Self.slug(for: manifest.name), suffix: "", in: directory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        let manifestURL = folder.appendingPathComponent("action.json")
        try manifest.encoded().write(to: manifestURL, options: .atomic)
        if let iconURL {
            try fm.copyItem(at: iconURL, to: folder.appendingPathComponent("icon.png"))
        }
        try trustManifest(at: manifestURL, key: folder.lastPathComponent)
    }

    /// Rewrites an existing extension, renaming it on disk to follow its name.
    func update(_ entry: ExtensionEntry, with manifest: ExtensionManifest, iconURL: URL?) throws {
        let fm = FileManager.default
        defer { reload() }
        try manifest.encoded().write(to: entry.manifestURL, options: .atomic)
        if let iconDestination = entry.siblingIconURL, iconURL != iconDestination {
            if fm.fileExists(atPath: iconDestination.path) { try fm.removeItem(at: iconDestination) }
            if let iconURL { try fm.copyItem(at: iconURL, to: iconDestination) }
        }

        let baseSuffix = entry.isFolder ? "" : ".json"
        let diskSuffix = baseSuffix + (entry.isEnabled ? "" : Self.disabledSuffix)
        let slug = Self.slug(for: manifest.name)
        var finalURL = entry.url
        if slug + diskSuffix != entry.url.lastPathComponent {
            finalURL = availableURL(slug: slug, suffix: diskSuffix, in: entry.url.deletingLastPathComponent())
            try fm.moveItem(at: entry.url, to: finalURL)
            trustedFingerprints[entry.trustKey] = nil
        }
        let finalName = finalURL.lastPathComponent
        let key = entry.isEnabled ? finalName : String(finalName.dropLast(Self.disabledSuffix.count))
        try trustManifest(at: entry.isFolder ? finalURL.appendingPathComponent("action.json") : finalURL, key: key)
    }

    private static func slug(for name: String) -> String {
        let slug = name.lowercased().replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return slug.isEmpty ? "action" : slug
    }

    private func availableURL(slug: String, suffix: String, in parent: URL) -> URL {
        var url = parent.appendingPathComponent(slug + suffix)
        var counter = 1
        while FileManager.default.fileExists(atPath: url.path) {
            url = parent.appendingPathComponent("\(slug)-\(counter)\(suffix)")
            counter += 1
        }
        return url
    }
}

enum ExtensionStoreError: LocalizedError {
    case missingAction

    var errorDescription: String? {
        switch self {
        case .missingAction: String(localized: "Enter a command or at least one submenu item.")
        }
    }
}
