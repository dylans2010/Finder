import SwiftUI

/// Root view of a browser window: sidebar and file browser in a native split view.
struct BrowserWindowView: View {
    private let services: AppServices
    @State private var session: BrowserSession
    @SceneStorage(PreferenceKey.Scene.currentPath) private var restoredPath: String?
    @SceneStorage(PreferenceKey.Scene.sidebarVisible) private var sidebarVisible = true
    @SceneStorage(PreferenceKey.Scene.inspectorVisible) private var inspectorVisible = false
    @SceneStorage(PreferenceKey.Scene.viewMode) private var storedViewMode: String?
    @Environment(\.openWindow) private var openWindow
    @AppStorage(PreferenceKey.showHiddenFiles) private var showHiddenFiles = false
    @AppStorage(PreferenceKey.folderToolsCalculateFolderSizes) private var calculatesFolderSizes = false
    @AppStorage(PreferenceKey.didShowPermissionsOnboarding) private var didShowOnboarding = false
    @State private var isShowingOnboarding = false

    private static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    init(services: AppServices) {
        self.services = services
        _session = State(initialValue: BrowserSession(services: services))
    }

    var body: some View {
        @Bindable var model = session.model
        @Bindable var session = session
        NavigationSplitView(columnVisibility: columnVisibility) {
            SidebarView(session: session)
                .navigationSplitViewColumnWidth(min: 160, ideal: 200, max: 320)
        } detail: {
            SplitBrowserView(session: session, services: services)
                .inspector(isPresented: $session.isInspectorPresented) {
                    FileInspectorView(session: session)
                        .environment(session)
                        .inspectorColumnWidth(min: 240, ideal: 280, max: 400)
                }
        }
        .navigationTitle(model.smartFolder?.name ?? session.folderToolsTitle ?? FileManager.default.displayName(atPath: model.currentPath))
        .navigationSubtitle(session.folderToolsSubtitle)
        .toolbar { BrowserToolbar(session: session) }
        .searchable(text: $model.searchText, isPresented: $session.isSearchPresented, placement: .toolbar, prompt: Text("Search"))
        .frame(minWidth: 720, minHeight: 420)
        .focusedSceneValue(session)
        .environment(services.recents)
        .environment(services.volumes)
        .sheet(isPresented: $session.isShowingGoToFolder) {
            GoToFolderView(session: session)
                .environment(services.recents)
                .environment(services.volumes)
        }
        .sheet(isPresented: $session.isShowingCommandPalette) {
            CommandPaletteView(session: session)
        }
        .sheet(isPresented: $session.isShowingBatchRename) {
            BatchRenameView(session: session)
        }
        .sheet(isPresented: $session.isShowingCleanup) {
            FolderCleanupView(session: session)
        }
        .sheet(isPresented: $session.isShowingOrganize) {
            OrganizeFolderView(session: session)
        }
        .sheet(isPresented: $session.isShowingCompare) {
            CompareFoldersView(session: session)
        }
        .sheet(item: $session.folderToolsSheet) { sheet in
            FolderToolsSheetView(session: session, sheet: sheet)
        }
        .sheet(isPresented: $session.isShowingSyncFolder) {
            SyncFolderView(session: session)
        }
        .sheet(item: $session.transferConflictRequest) { request in
            TransferConflictView(session: session, request: request)
        }
        .sheet(item: $session.editingSmartFolder) { folder in
            SmartFolderEditor(session: session, folder: folder)
        }
        .alert(String(localized: "Rename Tab"), isPresented: $session.isShowingRenameTab) {
            RenameTabFields(session: session)
        } message: {
            Text("Leave the name empty to show the folder name again.")
        }
        .sheet(isPresented: $session.isShowingTags) {
            TagsEditorView(session: session)
        }
        .sheet(item: $session.intelligenceSheet) { sheet in
            IntelligenceSheetView(session: session, sheet: sheet)
        }
        .sheet(isPresented: $isShowingOnboarding) {
            PermissionsOnboardingView()
                .environment(services.permissions)
                .environment(services.folderAccess)
        }
        .background(WindowReader { window in
            session.window = window
            window?.tab.title = session.customTabTitle
            if let window { services.router.attach(window) }
        })
        .task {
            session.openBrowserWindow = { openWindow(id: WindowID.browser) }
            session.openInfoWindow = { openWindow(id: WindowID.info, value: $0) }
            session.openOperationHistory = { openWindow(id: WindowID.operationHistory) }
            session.isInspectorPresented = inspectorVisible
            if let mode = storedViewMode.flatMap(BrowserViewMode.init(rawValue:)) { session.viewMode = mode }
            session.model.showsHiddenFiles = showHiddenFiles
            session.calculatesFolderSizes = calculatesFolderSizes
            // Restored windows keep their folder; new ones open at the startup location.
            session.model.start(restoring: restoredPath ?? StartupLocation.resolvedPath(defaults: services.defaults))
            session.applyFolderCustomization(for: session.model.currentPath)
            services.router.register(session)
            // Once, in whichever window opens first.
            if !didShowOnboarding, !Self.isRunningTests {
                didShowOnboarding = true
                isShowingOnboarding = true
            }
        }
        .onChange(of: session.viewMode) { _, mode in storedViewMode = mode.rawValue }
        .onChange(of: session.isInspectorPresented) { _, visible in inspectorVisible = visible }
        .onChange(of: showHiddenFiles) { _, show in session.model.showsHiddenFiles = show }
        .onChange(of: calculatesFolderSizes) { _, calculate in session.calculatesFolderSizes = calculate }
        .onChange(of: model.currentPath) { _, path in session.applyFolderCustomization(for: path) }
        .onChange(of: services.folderCustomizations.isLoaded) { _, _ in session.applyFolderCustomization(for: model.currentPath) }
        // Returning from System Settings may have changed what is readable.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if session.model.loadFailure != nil { session.model.reload() }
            services.templates.reload()
        }
        .onDisappear {
            services.router.unregister(session)
            session.model.stop()
        }
        .onChange(of: model.currentPath) { _, path in restoredPath = path }
    }

    private var columnVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { sidebarVisible ? .all : .detailOnly },
            set: { sidebarVisible = $0 != .detailOnly }
        )
    }
}
