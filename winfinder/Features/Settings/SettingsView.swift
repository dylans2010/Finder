import SwiftUI

enum SettingsTab: String {
    case general, permissions, extensions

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

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Show Hidden Files"), isOn: $showHiddenFiles)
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
}
