import Foundation

/// Composition root: the app-lifetime state shared by every window.
final class AppServices {
    let recents = RecentLocations()
    let volumes = VolumeMonitor()
    let extensions = ExtensionStore()
    let router = WindowRouter()

    func start() {
        volumes.start()
        extensions.start()
    }
}
