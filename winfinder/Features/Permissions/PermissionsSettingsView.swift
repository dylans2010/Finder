import SwiftUI

/// Settings ▸ Permissions: what macOS currently lets Win Finder read, and how to change it.
struct PermissionsSettingsView: View {
    var body: some View {
        Form {
            PermissionsSections()
            AuthorizedFoldersSection()
        }
        .formStyle(.grouped)
        .frame(height: 460)
    }
}

/// Full Disk Access and the individually protected folders. Shared with onboarding.
struct PermissionsSections: View {
    @Environment(PermissionsStore.self) private var permissions

    var body: some View {
        Section {
            LabeledContent {
                PermissionStatusLabel(status: permissions.fullDiskAccess)
            } label: {
                Label(String(localized: "Full Disk Access"), systemImage: "internaldrive")
            }
            HStack {
                Button(String(localized: "Open System Settings")) { PrivacySettings.fullDiskAccess.open() }
                Button(String(localized: "Relaunch Win Finder"), action: permissions.relaunch)
            }
        } footer: {
            Text("Lets Win Finder browse every folder, including Mail, Messages, Safari data and other apps’ data. Turn it on for Win Finder in System Settings, then relaunch. It is optional: without it, macOS asks about protected folders one at a time.")
        }

        Section {
            ForEach(ProtectedFolder.all) { folder in
                let status = permissions.status(of: folder)
                LabeledContent {
                    HStack(spacing: 10) {
                        PermissionStatusLabel(status: status)
                        switch status {
                        case .notRequested, .unknown:
                            Button(String(localized: "Request Access")) { permissions.request(folder) }
                        case .denied:
                            Button(String(localized: "Open System Settings")) { PrivacySettings.filesAndFolders.open() }
                        case .granted:
                            EmptyView()
                        }
                    }
                } label: {
                    Label(folder.name, systemImage: folder.symbol)
                }
            }
        } header: {
            Text("Files and Folders")
        } footer: {
            Text("macOS asks once for each of these folders, and for removable and network volumes, the first time Win Finder opens them. If you chose Don’t Allow, change it in System Settings ▸ Privacy & Security ▸ Files and Folders.")
        }
        .controlSize(.small)
    }
}

/// Folders authorized through the open panel, remembered across launches.
private struct AuthorizedFoldersSection: View {
    @Environment(FolderAccessStore.self) private var folderAccess

    var body: some View {
        Section {
            ForEach(folderAccess.authorizedPaths, id: \.self) { path in
                LabeledContent {
                    Button(String(localized: "Remove"), systemImage: "minus.circle", role: .destructive) {
                        folderAccess.revoke(path)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help(String(localized: "Remove"))
                } label: {
                    Label((path as NSString).abbreviatingWithTildeInPath, systemImage: "folder")
                }
            }
            Button(String(localized: "Add Folder…")) {
                Task { _ = await folderAccess.requestAccess(startingAt: nil, in: NSApp.keyWindow) }
            }
        } header: {
            Text("Authorized Folders")
        } footer: {
            Text("Folders you chose with Grant Access. Win Finder asks macOS to keep them available the next time it opens.")
        }
    }
}

struct PermissionStatusLabel: View {
    let status: PermissionStatus

    var body: some View {
        switch status {
        case .granted:
            Label(String(localized: "Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .denied:
            Label(String(localized: "Not Allowed"), systemImage: "xmark.circle.fill").foregroundStyle(.red)
        case .unknown:
            Label(String(localized: "Can’t Be Determined"), systemImage: "questionmark.circle").foregroundStyle(.secondary)
        case .notRequested:
            Label(String(localized: "Not Requested"), systemImage: "circle.dashed").foregroundStyle(.secondary)
        }
    }
}
