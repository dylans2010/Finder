import SwiftUI
import UniformTypeIdentifiers

/// Identifies a sidebar row. Recents are distinct from places so a folder listed
/// in both sections is highlighted only once.
private enum SidebarItem: Hashable {
    case place(String)
    case recent(String)
    case smartFolder(UUID)
}

struct SidebarView: View {
    let session: BrowserSession
    @Environment(RecentLocations.self) private var recents
    @Environment(VolumeMonitor.self) private var volumes

    @AppStorage(PreferenceKey.favoritesExpanded) private var favoritesExpanded = true
    @AppStorage(PreferenceKey.locationsExpanded) private var locationsExpanded = true
    @AppStorage(PreferenceKey.devicesExpanded) private var devicesExpanded = true
    @AppStorage(PreferenceKey.recentsExpanded) private var recentsExpanded = true
    @AppStorage(PreferenceKey.smartFoldersExpanded) private var smartFoldersExpanded = true

    private var model: FileExplorerModel { session.model }

    private struct Place: Identifiable {
        let path: String
        let symbol: String
        var id: String { path }
        var name: String { FileManager.default.displayName(atPath: path) }
    }

    private static let favorites: [Place] = {
        let folders: [(FileManager.SearchPathDirectory, String)] = [
            (.desktopDirectory, "menubar.dock.rectangle"),
            (.documentDirectory, "doc"),
            (.downloadsDirectory, "arrow.down.circle"),
            (.picturesDirectory, "photo"),
        ]
        return folders.compactMap { directory, symbol in
            FileManager.default.urls(for: directory, in: .userDomainMask).first.map { Place(path: $0.path, symbol: symbol) }
        }
    }()

    private static let locations = [
        Place(path: FileManager.default.homeDirectoryForCurrentUser.path, symbol: "house"),
        Place(path: "/", symbol: "internaldrive"),
    ]

    /// Mounted volumes other than the startup disk, which is listed under Locations.
    private var devices: [Volume] { volumes.volumes.filter { $0.url.path != "/" } }

    var body: some View {
        let recentPaths = recents.existingPaths
        let devices = devices
        List(selection: selection(recentPaths: recentPaths, devices: devices)) {
            Section(String(localized: "Favorites"), isExpanded: $favoritesExpanded) {
                ForEach(Self.favorites) { place in
                    row(place.name, symbol: place.symbol, path: place.path).tag(SidebarItem.place(place.path))
                }
                // Folders the user added; missing ones (ejected volume) are hidden, not forgotten.
                ForEach(session.favorites.paths.filter(DirectoryLister.isDirectory(atPath:)), id: \.self) { path in
                    row(FileManager.default.displayName(atPath: path), symbol: "folder", path: path) {
                        Button(String(localized: "Remove from Favorites"), systemImage: "star.slash") {
                            session.favorites.remove(path)
                        }
                    }
                    .tag(SidebarItem.place(path))
                }
            }
            Section(String(localized: "Locations"), isExpanded: $locationsExpanded) {
                ForEach(Self.locations) { place in
                    row(place.name, symbol: place.symbol, path: place.path).tag(SidebarItem.place(place.path))
                }
            }
            if !session.smartFolders.folders.isEmpty {
                Section(String(localized: "Smart Folders"), isExpanded: $smartFoldersExpanded) {
                    ForEach(session.smartFolders.folders) { folder in
                        Label {
                            Text(folder.name)
                        } icon: {
                            Image(systemName: "gearshape.2").symbolRenderingMode(.monochrome).foregroundStyle(.secondary)
                        }
                        .help((folder.rootPath as NSString).abbreviatingWithTildeInPath)
                        .contextMenu {
                            Button(String(localized: "Edit Smart Folder…"), systemImage: "pencil") { session.editingSmartFolder = folder }
                            Button(String(localized: "Delete Smart Folder"), systemImage: "trash", role: .destructive) {
                                do { try session.smartFolders.remove(folder) }
                                catch { model.report(error.localizedDescription) }
                            }
                        }
                        .tag(SidebarItem.smartFolder(folder.id))
                    }
                }
            }
            if !devices.isEmpty {
                Section(String(localized: "Devices"), isExpanded: $devicesExpanded) {
                    ForEach(devices) { volume in
                        row(volume.name, symbol: volume.isRemovable ? "externaldrive" : "internaldrive", path: volume.url.path) {
                            if volume.isRemovable {
                                Button(String(localized: "Eject"), systemImage: "eject") { eject(volume) }
                            }
                        }
                        .tag(SidebarItem.place(volume.url.path))
                    }
                }
            }
            if !recentPaths.isEmpty {
                Section(String(localized: "Recents"), isExpanded: $recentsExpanded) {
                    ForEach(recentPaths, id: \.self) { path in
                        row(FileManager.default.displayName(atPath: path), symbol: "clock", path: path) {
                            Button(String(localized: "Remove from Recents"), systemImage: "minus.circle") { recents.remove(path) }
                            Button(String(localized: "Clear Recents"), systemImage: "xmark.circle") { recents.removeAll() }
                        }
                        .tag(SidebarItem.recent(path))
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .accessibilityLabel(String(localized: "Sidebar"))
    }

    /// The highlighted row follows the current folder; choosing a row navigates.
    private func selection(recentPaths: [String], devices: [Volume]) -> Binding<SidebarItem?> {
        Binding(
            get: {
                if let smartFolder = model.smartFolder { return .smartFolder(smartFolder.id) }
                let path = model.currentPath
                let places = Self.favorites.map(\.path) + session.favorites.paths + Self.locations.map(\.path) + devices.map(\.url.path)
                if places.contains(path) { return .place(path) }
                return recentPaths.contains(path) ? .recent(path) : nil
            },
            set: { item in
                switch item {
                case .place(let path), .recent(let path): model.navigate(to: path)
                case .smartFolder(let id):
                    if let folder = session.smartFolders.folders.first(where: { $0.id == id }) { model.show(folder) }
                case nil: break
                }
            }
        )
    }

    private func row(_ name: String, symbol: String, path: String,
                     @ViewBuilder extraMenu: @escaping () -> some View = { EmptyView() }) -> some View {
        let custom = session.folderCustomizations.customization(for: path)
        return SidebarRow(name: custom?.displayName ?? name, symbol: custom?.symbol ?? symbol, path: path, model: model,
                          tint: custom?.color?.color, help: custom?.details, extraMenu: extraMenu)
    }

    private func eject(_ volume: Volume) {
        do { try volumes.eject(volume) }
        catch { model.reportError(error, path: volume.url.path) }
    }
}

/// A sidebar destination that also accepts dropped files.
private struct SidebarRow<ExtraMenu: View>: View {
    let name: String
    let symbol: String
    let path: String
    let model: FileExplorerModel
    var tint: Color?
    var help: String?
    @ViewBuilder let extraMenu: () -> ExtraMenu

    var body: some View {
        Label {
            Text(name)
        } icon: {
            // Monochrome, like the rest of the system's sidebars; selection restyles it.
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
        }
            .help(help.map { path + "\n" + $0 } ?? path)
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                let copy = FileDrop.copyModifierIsDown   // read now: the load below is asynchronous
                Task {
                    let urls = await FileDrop.loadURLs(from: providers)
                    model.moveFiles(urls, to: path, copy: copy)
                }
                return true
            }
            .contextMenu {
                Button(String(localized: "Show in Finder"), systemImage: "finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
                Button(String(localized: "Copy Path"), systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(path, forType: .string)
                }
                extraMenu()
            }
    }
}
