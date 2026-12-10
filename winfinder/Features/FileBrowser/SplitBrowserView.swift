import AppKit
import SwiftUI

/// The window's file browser, with the split view's second pane beside it when shown.
struct SplitBrowserView: View {
    let session: BrowserSession
    let services: AppServices
    @SceneStorage(PreferenceKey.Scene.viewsSplitViewVisible) private var storedVisible = false
    @SceneStorage(PreferenceKey.Scene.viewsSplitPanePath) private var storedPanePath: String?
    @AppStorage(PreferenceKey.showHiddenFiles) private var showHiddenFiles = false

    private var split: SplitViewState { session.splitView }

    var body: some View {
        HSplitView {
            FileBrowserView(session: session)
                .frame(minWidth: 300, maxWidth: .infinity)
                .background(PaneMarker { split.primaryPaneView = $0 })
            if split.isShown, let pane = split.secondary {
                SecondaryPaneView(session: pane, isActive: split.isSecondaryActive)
                    .frame(minWidth: 280, maxWidth: .infinity)
                    .background(PaneMarker { split.secondaryPaneView = $0 })
            }
        }
        .task {
            split.primary = session
            if storedVisible { split.isShown = true }
            updatePane()
        }
        .onChange(of: split.isShown) { _, shown in
            storedVisible = shown
            updatePane()
        }
        .onChange(of: showHiddenFiles) { _, show in split.secondary?.model.showsHiddenFiles = show }
        .onChange(of: split.secondary?.model.currentPath) { _, path in
            if let path { storedPanePath = path }
        }
        .onDisappear { split.detach() }
    }

    private func updatePane() {
        if split.isShown, split.secondary == nil {
            let pane = BrowserSession(services: services)
            pane.splitView = split
            pane.viewMode = .list
            pane.model.showsHiddenFiles = showHiddenFiles
            // The window's view sets these on its own session; forward to it.
            pane.openBrowserWindow = { [weak session] in session?.openBrowserWindow?() }
            pane.openInfoWindow = { [weak session] target in session?.openInfoWindow?(target) }
            pane.model.start(restoring: storedPanePath ?? session.model.currentPath)
            split.attach(pane)
        } else if !split.isShown, split.secondary != nil {
            split.detach()
        }
    }
}

/// The second pane: back, forward and up buttons with its path, above its list.
private struct SecondaryPaneView: View {
    @Bindable var session: BrowserSession
    let isActive: Bool

    private var model: FileExplorerModel { session.model }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                headerButton(String(localized: "Back"), symbol: "chevron.left", enabled: model.canGoBack, action: model.navigateBack)
                headerButton(String(localized: "Forward"), symbol: "chevron.right", enabled: model.canGoForward, action: model.navigateForward)
                headerButton(String(localized: "Enclosing Folder"), symbol: "arrow.up", enabled: model.canGoUp, action: model.navigateUp)
                PathBar(session: session)
                    .opacity(isActive ? 1 : 0.7)
            }
            .padding(.leading, 4)
            Divider()
            FileBrowserView(session: session, allowsPathBar: false)
        }
        .background(WindowReader { session.window = $0 })
        // The sheets the pane's context menu can open.
        .sheet(isPresented: $session.isShowingBatchRename) { BatchRenameView(session: session) }
        .sheet(isPresented: $session.isShowingCleanup) { FolderCleanupView(session: session) }
        .sheet(isPresented: $session.isShowingOrganize) { OrganizeFolderView(session: session) }
        .sheet(isPresented: $session.isShowingCompare) { CompareFoldersView(session: session) }
        .sheet(isPresented: $session.isShowingTags) { TagsEditorView(session: session) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Second Pane"))
    }

    private func headerButton(_ title: String, symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 22, height: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Reports the AppKit view behind a pane, so clicks can be attributed to it.
private struct PaneMarker: NSViewRepresentable {
    let onAttach: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = MarkerView()
        onAttach(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    private final class MarkerView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// View ▸ Show Split View, with a checkmark while the second pane is shown.
struct SplitViewMenuToggle: View {
    let session: BrowserSession?

    var body: some View {
        if let command = CommandRegistry.command("view.splitView") {
            Toggle(command.title, isOn: Binding(
                get: { session?.splitView.isShown ?? false },
                set: { _ in if let session { CommandRegistry.run(command, in: session) } }
            ))
            .keyboardShortcut(command.shortcut)
            .disabled(session == nil)
        }
    }
}
