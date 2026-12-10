import AppKit
import Observation
import OSLog

nonisolated enum PermissionStatus: Equatable, Sendable {
    case granted
    case denied
    /// macOS offers no API for this; nothing observable settles it either way.
    case unknown
    /// Win Finder has not tried yet, so macOS has not asked the user.
    case notRequested
}

/// A folder macOS guards with its own privacy prompt (Files and Folders).
nonisolated struct ProtectedFolder: Identifiable, Hashable, Sendable {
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
    @ObservationIgnored private var recheckTask: Task<Void, Never>?

    /// Locations readable only with Full Disk Access. They never trigger a prompt.
    private nonisolated static let fullDiskAccessProbes = [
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

    private var requestedFolderIDs: Set<Int> {
        Set(defaults.array(forKey: PreferenceKey.requestedFolderPermissions) as? [Int] ?? [])
    }

    /// Re-probes in the background. A probe can block for as long as a system
    /// consent prompt stays on screen, so it must never run on the main actor.
    func recheck() {
        let requested = requestedFolderIDs
        recheckTask?.cancel()
        recheckTask = Task { [weak self] in
            let snapshot = await Self.probeAll(requested: requested)
            guard let self, !Task.isCancelled else { return }
            self.fullDiskAccess = snapshot.fullDiskAccess
            self.folderStatus.merge(snapshot.folders) { _, new in new }
        }
    }

    /// Tries to read the folder. The first attempt makes macOS ask the user.
    func request(_ folder: ProtectedFolder) {
        defaults.set(requestedFolderIDs.union([Int(folder.id)]).sorted(), forKey: PreferenceKey.requestedFolderPermissions)
        Task { [weak self] in
            let status = await Self.probeInBackground(folder)
            self?.folderStatus[folder.id] = status
        }
    }

    private struct Snapshot: Sendable {
        var fullDiskAccess: PermissionStatus
        var folders: [ProtectedFolder.ID: PermissionStatus]
    }

    @concurrent
    private nonisolated static func probeAll(requested: Set<Int>) async -> Snapshot {
        var snapshot = Snapshot(fullDiskAccess: probeFullDiskAccess(), folders: [:])
        // With Full Disk Access nothing prompts, so every folder can be checked.
        for folder in ProtectedFolder.all where requested.contains(Int(folder.id)) || snapshot.fullDiskAccess == .granted {
            snapshot.folders[folder.id] = probe(folder)
        }
        return snapshot
    }

    @concurrent
    private nonisolated static func probeInBackground(_ folder: ProtectedFolder) async -> PermissionStatus {
        probe(folder)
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

    private nonisolated static func probe(_ folder: ProtectedFolder) -> PermissionStatus {
        guard let url = folder.url else { return .unknown }
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: url.path)
            return .granted
        } catch {
            return FolderLoadFailure(error: error) == .privacyDenied ? .denied : .unknown
        }
    }

    private nonisolated static func probeFullDiskAccess() -> PermissionStatus {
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
