import Sparkle
import SwiftUI

enum WindowID {
    static let browser = "browser"
    static let info = "info"
    static let keyboardShortcuts = "keyboard-shortcuts"
    static let minesweeper = "minesweeper"
    static let operationHistory = "operation-history"
}

@main
struct WinFinderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup(id: WindowID.browser) {
            BrowserWindowView(services: appDelegate.services)
        }
        .defaultSize(width: 960, height: 620)
        .windowResizability(.contentMinSize)
        .commands {
            SidebarCommands()
            BrowserCommands()
            ApplicationCommands(updater: appDelegate.updaterController.updater)
        }

        WindowGroup(id: WindowID.info, for: InfoTarget.self) { $target in
            if let target { GetInfoView(target: target) }
        }
        .windowResizability(.contentSize)
        .commandsRemoved()

        Window(String(localized: "Keyboard Shortcuts"), id: WindowID.keyboardShortcuts) {
            KeyboardShortcutsView()
        }
        .windowResizability(.contentSize)
        .commandsRemoved()

        Window(String(localized: "File Operation History"), id: WindowID.operationHistory) {
            OperationHistoryView(history: appDelegate.services.operationHistory)
        }
        .defaultSize(width: 720, height: 460)
        .commandsRemoved()

        Window("Minesweeper", id: WindowID.minesweeper) {
            MinesweeperWindowView()
        }
        .windowResizability(.contentSize)
        .commandsRemoved()

        Settings {
            SettingsView()
                .environment(appDelegate.services.extensions)
                .environment(appDelegate.services.permissions)
                .environment(appDelegate.services.folderAccess)
                .environment(appDelegate.services.templates)
        }
    }
}

/// App-menu and Help-menu commands that do not depend on a browser window.
private struct ApplicationCommands: Commands {
    let updater: SPUUpdater
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(String(localized: "Check for Updates…")) { updater.checkForUpdates() }
        }
        CommandGroup(after: .appSettings) {
            Button(String(localized: "Manage Extensions…")) {
                SettingsTab.select(.extensions)
                openSettings()
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
        }
        CommandGroup(after: .help) {
            Button(String(localized: "Keyboard Shortcuts")) { openWindow(id: WindowID.keyboardShortcuts) }
                .keyboardShortcut("/", modifiers: .command)
            Divider()
            Button("things were better when times were harder") { openWindow(id: WindowID.minesweeper) }
        }
    }
}
