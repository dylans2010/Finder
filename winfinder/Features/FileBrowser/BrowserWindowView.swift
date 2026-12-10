import SwiftUI

/// Root view of a browser window: sidebar and file browser in a native split view.
struct BrowserWindowView: View {
    private let services: AppServices
    @State private var session: BrowserSession
    @SceneStorage(PreferenceKey.Scene.currentPath) private var restoredPath: String?
    @SceneStorage(PreferenceKey.Scene.sidebarVisible) private var sidebarVisible = true
    @AppStorage(PreferenceKey.showHiddenFiles) private var showHiddenFiles = false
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
            FileBrowserView(session: session)
        }
        .navigationTitle(FileManager.default.displayName(atPath: model.currentPath))
        .toolbar { BrowserToolbar(session: session) }
        .searchable(text: $model.searchText, isPresented: $session.isSearchPresented, placement: .toolbar, prompt: Text("Search"))
        .frame(minWidth: 720, minHeight: 420)
        .focusedSceneValue(session)
        .environment(services.recents)
        .environment(services.volumes)
        .sheet(isPresented: $isShowingOnboarding) {
            PermissionsOnboardingView()
                .environment(services.permissions)
                .environment(services.folderAccess)
        }
        .background(WindowReader { session.window = $0 })
        .task {
            session.model.showsHiddenFiles = showHiddenFiles
            session.model.start(restoring: restoredPath)
            services.router.register(session)
            // Once, in whichever window opens first.
            if !didShowOnboarding, !Self.isRunningTests {
                didShowOnboarding = true
                isShowingOnboarding = true
            }
        }
        .onChange(of: showHiddenFiles) { _, show in session.model.showsHiddenFiles = show }
        // Returning from System Settings may have changed what is readable.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if session.model.loadFailure != nil { session.model.reload() }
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
