import OSLog
import SwiftUI
import UniformTypeIdentifiers

/// Storage, caches, diagnostics and resetting preferences.
struct AdvancedSettingsView: View {
    @Environment(PermissionsStore.self) private var permissions
    @Environment(ExtensionStore.self) private var extensions
    @State private var usage: AppStorageUsage?
    @State private var thumbnailCount = 0
    @State private var cachesCleared = false
    @State private var includesTrustRecords = false
    @State private var isConfirmingReset = false
    @State private var didReset = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                if let usage {
                    if usage.entries.isEmpty {
                        Text("Win Finder has not stored any files yet.").foregroundStyle(.secondary)
                    }
                    ForEach(usage.entries) { entry in
                        LabeledContent {
                            Text(ByteCountFormatter.string(fromByteCount: entry.size, countStyle: .file))
                        } label: {
                            Label(entry.name, systemImage: entry.isDirectory ? "folder" : "doc")
                        }
                    }
                    if !usage.entries.isEmpty {
                        LabeledContent(String(localized: "Total"),
                                       value: ByteCountFormatter.string(fromByteCount: usage.totalSize, countStyle: .file))
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            } header: {
                Text("Storage")
            } footer: {
                Text("Files in Win Finder's Application Support folder (smart folders and your templates).")
            }
            Section {
                LabeledContent(String(localized: "Thumbnails in Memory"), value: thumbnailCount.formatted())
                HStack {
                    Button(String(localized: "Clear Caches"), action: clearCaches)
                    if cachesCleared {
                        Label(String(localized: "Cleared"), systemImage: "checkmark").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Caches")
            } footer: {
                Text("Removes icon-view thumbnails and file icons kept in memory. They are recreated as needed.")
            }
            Section {
                Button(String(localized: "Export Diagnostics…"), action: exportDiagnostics)
            } footer: {
                Text("Saves a text file with the app and macOS versions, permission status, settings and the number of extensions. It contains no file paths and no extension commands.")
            }
            Section {
                Toggle(String(localized: "Also Remove Extension Approvals and Folder Access Grants"), isOn: $includesTrustRecords)
                Button(String(localized: "Reset All Settings…"), role: .destructive) { isConfirmingReset = true }
                if didReset {
                    HStack {
                        Label(String(localized: "Settings were reset. Relaunch Win Finder to finish."), systemImage: "checkmark.circle")
                        Spacer()
                        Button(String(localized: "Relaunch Now")) { permissions.relaunch() }
                    }
                }
            } header: {
                Text("Reset")
            } footer: {
                Text("Returns every setting to its default. Favorites, extensions, templates and smart folders are kept.")
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .task { await refresh() }
        .alert(String(localized: "Reset all settings?"), isPresented: $isConfirmingReset) {
            Button(String(localized: "Reset"), role: .destructive, action: resetSettings)
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(includesTrustRecords
                 ? String(localized: "All settings return to their defaults. Extensions must be approved again and folders you granted access to must be granted again. This cannot be undone.")
                 : String(localized: "All settings return to their defaults. This cannot be undone."))
        }
    }

    private func refresh() async {
        thumbnailCount = ThumbnailCache.shared.count
        guard let directory = AppStorageUsage.defaultDirectory else {
            usage = AppStorageUsage()
            return
        }
        usage = await AppStorageUsage.measure(directory)
    }

    private func clearCaches() {
        ThumbnailCache.shared.removeAll()
        FileIconProvider.shared.removeAll()
        thumbnailCount = ThumbnailCache.shared.count
        cachesCleared = true
        Log.lifecycle.info("Cleared caches")
    }

    private func exportDiagnostics() {
        let report = DiagnosticsReport(
            appVersion: DiagnosticsReport.currentAppVersion,
            systemVersion: DiagnosticsReport.currentSystemVersion,
            fullDiskAccess: permissions.fullDiskAccess,
            folderPermissions: ProtectedFolder.all.map { .init(name: $0.name, status: permissions.status(of: $0)) },
            extensionCount: extensions.entries.count,
            enabledExtensionCount: extensions.entries.filter(\.isEnabled).count,
            approvedExtensionCount: extensions.entries.filter(\.isTrusted).count,
            settings: DiagnosticsReport.settingsSnapshot(.standard))
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Win Finder Diagnostics.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = report.text
        Task {
            do {
                try await DiagnosticsReport.write(text, to: url)
                errorMessage = nil
            } catch {
                Log.persistence.error("Could not export diagnostics to \(url.path, privacy: .private): \(error.localizedDescription)")
                errorMessage = error.localizedDescription
            }
        }
    }

    private func resetSettings() {
        let defaults = UserDefaults.standard
        let wasDefaultHandler = defaults.bool(forKey: PreferenceKey.useAsDefaultFolderHandler)
        let removed = SettingsReset.reset(defaults, includingTrust: includesTrustRecords)
        if wasDefaultHandler { DefaultFolderHandler.register(enabled: false) }
        AppAppearance.current.apply()
        if includesTrustRecords { extensions.reload() }
        Log.persistence.notice("Reset \(removed.count) settings")
        didReset = true
    }
}
