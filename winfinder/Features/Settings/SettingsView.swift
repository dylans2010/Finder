import SwiftUI
import UniformTypeIdentifiers

enum SettingsTab: String {
    case general, appearance, templates, intelligence, permissions, extensions

    /// Chooses the tab shown the next time the Settings window opens.
    static func select(_ tab: SettingsTab) {
        UserDefaults.standard.set(tab.rawValue, forKey: PreferenceKey.settingsTab)
    }
}

struct SettingsView: View {
    @AppStorage(PreferenceKey.settingsTab) private var tab = SettingsTab.general

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettingsView()
                .tabItem { Label(String(localized: "General"), systemImage: "gearshape") }
                .tag(SettingsTab.general)
            AppearanceSettingsView()
                .tabItem { Label(String(localized: "Appearance"), systemImage: "paintbrush") }
                .tag(SettingsTab.appearance)
            TemplatesSettingsView()
                .tabItem { Label(String(localized: "Templates"), systemImage: "doc.on.doc") }
                .tag(SettingsTab.templates)
            IntelligenceSettingsView()
                .tabItem { Label(String(localized: "Intelligence"), systemImage: "sparkles") }
                .tag(SettingsTab.intelligence)
            PermissionsSettingsView()
                .tabItem { Label(String(localized: "Permissions"), systemImage: "lock.shield") }
                .tag(SettingsTab.permissions)
            ExtensionsSettingsView()
                .tabItem { Label(String(localized: "Extensions"), systemImage: "puzzlepiece.extension") }
                .tag(SettingsTab.extensions)
        }
        .frame(width: 560)
    }
}

private struct GeneralSettingsView: View {
    @AppStorage(PreferenceKey.useAsDefaultFolderHandler) private var useAsDefaultHandler = false
    @AppStorage(PreferenceKey.showHiddenFiles) private var showHiddenFiles = false
    @AppStorage(PreferenceKey.terminalApplication) private var terminalPath = ""

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Show Hidden Files"), isOn: $showHiddenFiles)
            }
            Section {
                LabeledContent(String(localized: "Terminal Application")) {
                    HStack {
                        Text(BrowserSession.terminalApplicationURL.map { FileManager.default.displayName(atPath: $0.path) } ?? "—")
                            .foregroundStyle(.secondary)
                        Button(String(localized: "Choose…"), action: chooseTerminal)
                        if !terminalPath.isEmpty {
                            Button(String(localized: "Reset")) { terminalPath = "" }
                        }
                    }
                }
            } footer: {
                Text("Used by Open in Terminal.")
            }
            Section {
                Toggle("Use Win Finder as default folder handler", isOn: $useAsDefaultHandler)
                    .onChange(of: useAsDefaultHandler) { _, enabled in
                        DefaultFolderHandler.register(enabled: enabled)
                    }
            } header: {
                Text("System Integration")
            } footer: {
                Text("When enabled, Win Finder replaces Finder when other apps call \"Reveal in Finder\". Restoring sets com.apple.finder back as the handler.")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func chooseTerminal() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { terminalPath = url.path }
    }
}

private struct AppearanceSettingsView: View {
    @AppStorage(PreferenceKey.appearance) private var appearance = AppAppearance.system
    @AppStorage(PreferenceKey.defaultViewMode) private var defaultViewMode = BrowserViewMode.list
    @AppStorage(PreferenceKey.iconSize) private var iconSize = 64.0
    @AppStorage(PreferenceKey.showPathBar) private var showPathBar = true
    @AppStorage(PreferenceKey.showStatusBar) private var showStatusBar = true

    var body: some View {
        Form {
            Section {
                Picker(String(localized: "Appearance"), selection: $appearance) {
                    ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: appearance) { _, appearance in appearance.apply() }
            }
            Section {
                Picker(String(localized: "New Windows Show Items"), selection: $defaultViewMode) {
                    ForEach(BrowserViewMode.allCases) { Text($0.title).tag($0) }
                }
                Slider(value: $iconSize, in: 32...128, step: 16) {
                    Text("Icon Size")
                } minimumValueLabel: {
                    Image(systemName: "square.grid.3x3").accessibilityHidden(true)
                } maximumValueLabel: {
                    Image(systemName: "square.grid.2x2").accessibilityHidden(true)
                }
            }
            Section {
                Toggle(String(localized: "Show Path Bar"), isOn: $showPathBar)
                Toggle(String(localized: "Show Status Bar"), isOn: $showStatusBar)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct IntelligenceSettingsView: View {
    @AppStorage(PreferenceKey.intelligenceEnabled) private var isEnabled = true
    @AppStorage(PreferenceKey.largeFileThresholdMB) private var largeFileThreshold = 100

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Offer On-Device Suggestions"), isOn: $isEnabled)
                LabeledContent(String(localized: "Model")) {
                    switch FileIntelligence.systemAvailability {
                    case .available:
                        Label(String(localized: "Available"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    case .unavailable(let reason):
                        Text(reason).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                    }
                }
            } footer: {
                Text("Suggest Name, Summarize and Suggest Tags in the inspector run on this Mac using Apple Intelligence. File contents are not sent anywhere. Suggestions can be wrong; review them before applying.")
            }
            Section {
                Picker(String(localized: "Treat Files as Large From"), selection: $largeFileThreshold) {
                    Text(verbatim: "50 MB").tag(50)
                    Text(verbatim: "100 MB").tag(100)
                    Text(verbatim: "500 MB").tag(500)
                    Text(verbatim: "1 GB").tag(1024)
                }
            } header: {
                Text("Clean Folder")
            } footer: {
                Text("Clean Folder never uses the model and never removes anything by itself.")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Manages the user's own file templates (the built-in ones are always available).
private struct TemplatesSettingsView: View {
    @Environment(FileTemplateStore.self) private var templates
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                if templates.userTemplates.isEmpty {
                    Text("No templates of your own yet.").foregroundStyle(.secondary)
                }
                ForEach(templates.userTemplates) { template in
                    LabeledContent {
                        HStack {
                            Button(String(localized: "Edit")) {
                                if let url = template.sourceURL { NSWorkspace.shared.open(url) }
                            }
                            Button(String(localized: "Remove"), systemImage: "minus.circle", role: .destructive) {
                                perform { try templates.remove(template) }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help(String(localized: "Remove"))
                        }
                    } label: {
                        Label(template.fileName, systemImage: "doc")
                    }
                }
                HStack {
                    Button(String(localized: "Import…"), action: importTemplates)
                    Button(String(localized: "Show Templates Folder")) {
                        perform { NSWorkspace.shared.open(try templates.ensureDirectory()) }
                    }
                }
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            } header: {
                Text("Your Templates")
            } footer: {
                Text("Templates appear under New File from Template. A new file is a copy of the template; Edit opens the template itself in its default application. Removing a template moves it to the Trash.")
            }
            Section(String(localized: "Built-In")) {
                Text(FileTemplateStore.builtIn.map(\.name).joined(separator: ", ")).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { templates.reload() }
    }

    private func importTemplates() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls { perform { try templates.importTemplate(from: url) } }
    }

    private func perform(_ operation: () throws -> Void) {
        do {
            try operation()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
