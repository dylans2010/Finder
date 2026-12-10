import SwiftUI
import UniformTypeIdentifiers

/// Lets the user pick an application bundle; nil when cancelled.
@MainActor
func chooseApplication(title: String) -> URL? {
    let panel = NSOpenPanel()
    panel.message = title
    panel.allowedContentTypes = [.application]
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    panel.allowsMultipleSelection = false
    return panel.runModal() == .OK ? panel.url : nil
}

/// Startup location, folder opening and Trash confirmation, shown in General.
struct GeneralBrowsingSections: View {
    @AppStorage(PreferenceKey.settingsStartupLocation) private var startupLocation = StartupLocation.home
    @AppStorage(PreferenceKey.settingsStartupCustomPath) private var customPath = ""
    @AppStorage(PreferenceKey.settingsOpenFoldersIn) private var openFoldersIn = FolderOpenBehavior.sameWindow
    @AppStorage(PreferenceKey.settingsConfirmTrash) private var confirmTrash = false

    var body: some View {
        Section {
            Picker(String(localized: "New Windows Open"), selection: $startupLocation) {
                ForEach(StartupLocation.allCases) { Text($0.title).tag($0) }
            }
            .onChange(of: startupLocation) { _, location in
                if location == .custom, customPath.isEmpty { chooseCustomFolder() }
            }
            if startupLocation == .custom {
                LabeledContent(String(localized: "Folder")) {
                    HStack {
                        Text(customPath.isEmpty ? "—" : FileManager.default.displayName(atPath: customPath))
                            .foregroundStyle(.secondary)
                            .help(customPath)
                        Button(String(localized: "Choose…"), action: chooseCustomFolder)
                    }
                }
            }
            Picker(String(localized: "Open Folders In"), selection: $openFoldersIn) {
                ForEach(FolderOpenBehavior.allCases) { Text($0.title).tag($0) }
            }
        } header: {
            Text("Windows")
        } footer: {
            Text("Windows restored when Win Finder reopens keep their folder. If the startup folder is unavailable, new windows open at your home folder. Open Folders In applies to double-clicking or pressing Return on a single folder.")
        }
        Section {
            Toggle(String(localized: "Confirm Before Moving to Trash"), isOn: $confirmTrash)
        } header: {
            Text("Trash")
        } footer: {
            Text("Applies to the Delete key and Move to Trash. Deleting permanently always asks for confirmation.")
        }
    }

    private func chooseCustomFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if !customPath.isEmpty { panel.directoryURL = URL(fileURLWithPath: customPath) }
        if panel.runModal() == .OK, let url = panel.url {
            customPath = url.path
        } else if customPath.isEmpty {
            startupLocation = .home
        }
    }
}

struct TabsSettingsView: View {
    @AppStorage(PreferenceKey.settingsNewTabLocation) private var newTabLocation = NewTabLocation.currentFolder
    @AppStorage(PreferenceKey.settingsNewTabsInBackground) private var inBackground = false
    @AppStorage(PreferenceKey.settingsConfirmClosingTabs) private var confirmClosing = false

    var body: some View {
        Form {
            Section {
                Picker(String(localized: "New Tabs Open At"), selection: $newTabLocation) {
                    ForEach(NewTabLocation.allCases) { Text($0.title).tag($0) }
                }
                Toggle(String(localized: "Open New Tabs in the Background"), isOn: $inBackground)
            } footer: {
                Text("Open New Tabs in the Background applies to Open in New Tab; the tab you are in stays selected.")
            }
            Section {
                Toggle(String(localized: "Confirm Before Closing Several Tabs"), isOn: $confirmClosing)
            } footer: {
                Text("Asks before Close Other Tabs or Close Tabs to the Right closes more than one tab.")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct SearchSettingsView: View {
    @AppStorage(PreferenceKey.settingsSearchIncludesHidden) private var includesHidden = false
    @AppStorage(PreferenceKey.settingsSearchResultLimit) private var resultLimit = FileSearch.resultLimit
    @AppStorage(PreferenceKey.settingsSearchPackageContents) private var packageContents = PreferenceDefaults.searchPackageContents

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Include Hidden Files"), isOn: $includesHidden)
                Toggle(String(localized: "Search Inside Packages"), isOn: $packageContents)
                Picker(String(localized: "Show at Most"), selection: $resultLimit) {
                    ForEach(SearchPreferences.resultLimits, id: \.self) { limit in
                        Text(String(format: String(localized: "%lld Results"), limit)).tag(limit)
                    }
                }
            } footer: {
                Text("Applies to searches of the current folder and its subfolders. Hidden files are always searched while Show Hidden Files is on. Packages are items such as apps and bundles that appear as single files.")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct DeveloperSettingsView: View {
    @AppStorage(PreferenceKey.terminalApplication) private var terminalPath = ""
    @AppStorage(PreferenceKey.settingsPreferredEditor) private var editorPath = ""
    @AppStorage(PreferenceKey.settingsShowAdvancedMetadata) private var showsAdvancedMetadata = PreferenceDefaults.showAdvancedMetadata

    var body: some View {
        Form {
            Section {
                LabeledContent(String(localized: "Terminal Application")) {
                    HStack {
                        Text(BrowserSession.terminalApplicationURL.map { FileManager.default.displayName(atPath: $0.path) } ?? "—")
                            .foregroundStyle(.secondary)
                        Button(String(localized: "Choose…")) {
                            if let url = chooseApplication(title: String(localized: "Choose a terminal application")) {
                                terminalPath = url.path
                            }
                        }
                        if !terminalPath.isEmpty {
                            Button(String(localized: "Reset")) { terminalPath = "" }
                        }
                    }
                }
                LabeledContent(String(localized: "Preferred Editor")) {
                    HStack {
                        Text(editorName ?? String(localized: "None")).foregroundStyle(.secondary)
                        Button(String(localized: "Choose…")) {
                            if let url = chooseApplication(title: String(localized: "Choose an editor")) {
                                editorPath = url.path
                            }
                        }
                        if !editorPath.isEmpty {
                            Button(String(localized: "Clear")) { editorPath = "" }
                        }
                    }
                }
            } footer: {
                Text("The terminal is used by Open in Terminal. Open in Editor opens the selected items in the preferred editor and is available once one is chosen.")
            }
            Section {
                Toggle(String(localized: "Show Advanced Metadata"), isOn: $showsAdvancedMetadata)
            } footer: {
                Text("Shows the type identifier, permission mode and access control list in the inspector and Get Info.")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var editorName: String? {
        guard !editorPath.isEmpty, FileManager.default.fileExists(atPath: editorPath) else { return nil }
        return FileManager.default.displayName(atPath: editorPath)
    }
}
