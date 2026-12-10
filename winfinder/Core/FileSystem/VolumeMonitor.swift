import AppKit
import Observation

struct Volume: Identifiable, Hashable {
    let url: URL
    let name: String
    let isRemovable: Bool
    var id: URL { url }
}

/// The mounted, user-visible volumes, kept current through workspace notifications.
@Observable
final class VolumeMonitor {
    private(set) var volumes: [Volume] = []
    @ObservationIgnored private var observation: Task<Void, Never>?

    func start() {
        guard observation == nil else { return }
        refresh()
        observation = Task { [weak self] in
            let center = NSWorkspace.shared.notificationCenter
            await withTaskGroup(of: Void.self) { group in
                for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                             NSWorkspace.didRenameVolumeNotification] {
                    group.addTask {
                        for await _ in center.notifications(named: name).map({ _ in () }) {
                            await self?.refresh()
                        }
                    }
                }
            }
        }
    }

    func refresh() {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsRemovableKey, .volumeIsEjectableKey]
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        volumes = urls.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return Volume(
                url: url,
                name: values?.volumeName ?? url.lastPathComponent,
                isRemovable: values?.volumeIsRemovable == true || values?.volumeIsEjectable == true
            )
        }
    }

    func eject(_ volume: Volume) throws {
        try NSWorkspace.shared.unmountAndEjectDevice(at: volume.url)
    }
}
