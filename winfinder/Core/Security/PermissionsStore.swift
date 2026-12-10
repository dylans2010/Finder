import AppKit
import Observation
import OSLog

enum PermissionStatus: Equatable {
    case granted
    case denied
    /// macOS offers no API for this; nothing observable settles it either way.
    case unknown
    /// Win Finder has not tried yet, so macOS has not asked the user.
    case notRequested
}

/// A folder macOS guards with its own privacy prompt (Files and Folders).
struct ProtectedFolder: Identifiable, Hashable {
    let directory: FileManager.SearchPathDirectory
    let symbol: String

    var id: UInt { directory.rawValue }
    var url: URL? { FileManager.default.urls(for: directory, in: .userDomainMask).first }
    var name: String { url.map { FileManager.default.displayName(atPath: $0.path) } ?? "" }

    static let all = [
        ProtectedFolder(directory: .desktopDirectory, symbol: "menubar.dock.rectangle"),
        ProtectedFolder(directory: .documentDirectory, symbol: "doc"),
        ProtectedFolder(directory: .downloadsDirectory, symbol: "arrow.down.circle"),
    ]
}

/// Observed state of the macOS privacy permissions a file manager depends on.
///
/// macOS has no API to query these. Status is therefore derived only from real
/// access attempts: a folder is "granted" when listing it succeeds and "denied"
/// when the system refuses. Listing a protected folder for the first time makes
/// macOS show its consent prompt, so folders are probed only after the user asks
/// (`request`) and re-probed afterwards; nothing here bypasses that consent.
@Observable
final class PermissionsStore {
    private(set) var fullDiskAccess = PermissionStatus.unknown
    private(set) var folderStatus: [ProtectedFolder.ID: PermissionStatus] = [:]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var activation: Task<Void, Never>?

    /// Locations readable only with Full Disk Access. They never trigger a prompt.
    private static let fullDiskAccessProbes = [
        "Library/Safari", "Library/Mail", "Library/Messages", "Library/Application Support/com.apple.TCC",
    ]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Checks now and again each time the app becomes active, which is when the
    /// user returns from System Settings.
    func start() {
        guard activation == nil else { return }
        recheck()
        activation = Task { [weak self] in
            let activations = NotificationCenter.default
                .notifications(named: NSApplication.didBecomeActiveNotification).map { _ in () }
            for await _ in activations { self?.recheck() }
        }
    }

    func status(of folder: ProtectedFolder) -> PermissionStatus {
        folderStatus[folder.id] ?? .notRequested
    }

    func recheck() {
        fullDiskAccess = Self.probeFullDiskAccess()
        let requested = Set(defaults.array(forKey: PreferenceKey.requestedFolderPermissions) as? [Int] ?? [])
        for folder in ProtectedFolder.all where requested.contains(Int(folder.id)) || fullDiskAccess == .granted {
            folderStatus[folder.id] = Self.probe(folder)
        }
    }

    /// Tries to read the folder. The first attempt makes macOS ask the user.
    func request(_ folder: ProtectedFolder) {
        var requested = Set(defaults.array(forKey: PreferenceKey.requestedFolderPermissions) as? [Int] ?? [])
        requested.insert(Int(folder.id))
        defaults.set(requested.sorted(), forKey: PreferenceKey.requestedFolderPermissions)
        folderStatus[folder.id] = Self.probe(folder)
    }

    /// Records the outcome of a real listing made while browsing.
    func noteAccess(to path: String, failure: FolderLoadFailure?) {
        guard let folder = ProtectedFolder.all.first(where: { $0.url?.path == path }) else { return }
        switch failure {
        case nil: folderStatus[folder.id] = .granted
        case .privacyDenied: folderStatus[folder.id] = .denied
        default: break
        }
    }

    /// Full Disk Access changes apply to newly started processes.
    func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            if let error {
                Log.security.error("Relaunch failed: \(error.localizedDescription)")
                return
            }
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }

    private static func probe(_ folder: ProtectedFolder) -> PermissionStatus {
        guard let url = folder.url else { return .unknown }
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: url.path)
            return .granted
        } catch {
            return FolderLoadFailure(error: error) == .privacyDenied ? .denied : .unknown
        }
    }

    private static func probeFullDiskAccess() -> PermissionStatus {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var sawSuccess = false
        for relativePath in fullDiskAccessProbes {
            do {
                _ = try FileManager.default.contentsOfDirectory(atPath: home.appendingPathComponent(relativePath).path)
                sawSuccess = true
            } catch {
                if FolderLoadFailure(error: error) == .privacyDenied { return .denied }
            }
        }
        return sawSuccess ? .granted : .unknown
    }
}
