import SwiftUI

/// Menu-bar commands for the frontmost browser window. `@FocusedValue` resolves to
/// that window's session, so commands are disabled when no browser window is active
/// and can never act on a background window.
struct BrowserCommands: Commands {
    @FocusedValue(BrowserSession.self) private var session
    @AppStorage(PreferenceKey.showHiddenFiles) private var showHiddenFiles = false

    private static let f2 = KeyEquivalent(Character(UnicodeScalar(NSF2FunctionKey)!))

    var body: some Commands {
        let model = session?.model
        let selectedItems = session?.selectedItems ?? []

        CommandGroup(after: .newItem) {
            Button(String(localized: "New Folder")) { session?.requestNewItem(folder: true) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button(String(localized: "New File")) { session?.requestNewItem(folder: false) }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            Divider()
            Button(String(localized: "Open")) { session?.open(selectedItems) }
                .keyboardShortcut("o")
                .disabled(selectedItems.isEmpty)
            Button(String(localized: "Rename")) { session?.requestRename() }
                .keyboardShortcut(Self.f2, modifiers: [])
                .disabled(selectedItems.count != 1)
            Button(String(localized: "Compress to ZIP")) { model?.compress(selectedItems) }
                .disabled(selectedItems.isEmpty || model?.isCompressing == true)
            Button(String(localized: "Move to Trash")) { session?.requestTrash(selectedItems, confirming: false) }
                .keyboardShortcut(.delete)
                .disabled(selectedItems.isEmpty)
        }

        CommandGroup(after: .textEditing) {
            Button(String(localized: "Find")) { session?.focusSearch() }
                .keyboardShortcut("f")
        }

        CommandGroup(after: .toolbar) {
            Button(String(localized: "Back")) { model?.navigateBack() }
                .keyboardShortcut(.leftArrow, modifiers: .option)
                .disabled(model?.canGoBack != true)
            Button(String(localized: "Forward")) { model?.navigateForward() }
                .keyboardShortcut(.rightArrow, modifiers: .option)
                .disabled(model?.canGoForward != true)
            Button(String(localized: "Enclosing Folder")) { model?.navigateUp() }
                .keyboardShortcut(.upArrow)
                .disabled(model?.canGoUp != true)
            Button(String(localized: "Edit Path")) { session?.isEditingPath = true }
                .keyboardShortcut("l")
            Button(String(localized: "Refresh")) { model?.reload() }
                .keyboardShortcut("r")
            Toggle(String(localized: "Show Hidden Files"), isOn: $showHiddenFiles)
                .keyboardShortcut(".", modifiers: [.command, .shift])
            Divider()
        }
    }
}
