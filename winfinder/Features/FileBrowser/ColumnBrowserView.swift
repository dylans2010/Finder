import SwiftUI

/// The column view: Finder-style columns from the window's folder down to the
/// selection, with a preview column when the selection is a file. Each column
/// scrolls on its own; the row of columns scrolls horizontally.
struct ColumnBrowserView: View {
    let session: BrowserSession
    @State private var state: ColumnBrowserState

    private static let columnWidth: CGFloat = 230

    init(session: BrowserSession) {
        self.session = session
        _state = State(initialValue: ColumnBrowserState(model: session.model))
    }

    private var model: FileExplorerModel { session.model }

    var body: some View {
        let folders = state.folders
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(folders.enumerated()), id: \.offset) { column, folder in
                        FileColumn(session: session, state: state, column: column, folder: folder)
                            .frame(width: Self.columnWidth)
                            .id(column)
                        Divider()
                    }
                    if let item = state.trail.previewItem {
                        ColumnPreview(item: item)
                            .frame(width: Self.columnWidth + 40)
                            .id(folders.count)
                        Divider()
                    }
                }
                .frame(maxHeight: .infinity, alignment: .leading)
            }
            .onChange(of: state.trail) { _, trail in
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo(trail.previewItem == nil ? trail.folders.count - 1 : trail.folders.count, anchor: .trailing)
                }
            }
        }
        .background {
            FileKeyResponder(session: session, onKey: handle, previewURLs: { state.focusedItems.map(\.url) })
        }
        .task {
            state.start()
            session.focusFileList()
        }
        .onDisappear { state.stop() }
        .onChange(of: model.currentPath) { _, _ in state.syncWithModelLocation() }
        .onChange(of: model.displayed) { _, _ in state.syncWithModelContents() }
        .onChange(of: model.selection) { _, _ in state.syncWithModelContents() }
        .onChange(of: model.isLoading) { _, _ in state.syncWithModelContents() }
        .onChange(of: model.sort) { _, _ in state.reloadAll() }
        .onChange(of: model.showsHiddenFiles) { _, _ in state.reloadAll() }
        .onChange(of: state.focusedItems) { _, _ in session.reloadQuickLookIfVisible() }
        .accessibilityLabel(String(localized: "Columns"))
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard let key = FileKey(keyCode: event.keyCode, modifiers: event.modifierFlags) else { return false }
        switch key {
        case .up: return state.moveSelection(by: -1)
        case .down: return state.moveSelection(by: 1)
        case .right: return state.moveIntoSelection()
        case .left: return state.moveBack()
        case .open:
            let items = state.focusedItems
            guard !items.isEmpty else { return false }
            session.open(items)
            return true
        case .quickLook:
            guard !state.focusedItems.isEmpty else { return false }
            session.toggleQuickLook()
            return true
        case .trash:
            let items = state.focusedItems
            guard !items.isEmpty else { return false }
            session.requestTrash(items, confirming: false)
            return true
        }
    }
}

/// One folder's column.
private struct FileColumn: View {
    let session: BrowserSession
    let state: ColumnBrowserState
    let column: Int
    let folder: URL

    var body: some View {
        let listing = state.listing(for: folder)
        let isFocused = column == state.focusedColumn
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(listing.items) { item in
                        ColumnRow(item: item, isSelected: state.isSelected(item, inColumn: column), isFocused: isFocused)
                            .id(item.url)
                            .onTapGesture(count: 2) { open(item) }
                            .onTapGesture {
                                state.select(item, inColumn: column)
                                session.focusFileList()
                            }
                            .onDrag { NSItemProvider(object: item.url as NSURL) }
                            .overlay {
                                RightClickCatcher {
                                    if !state.isSelected(item, inColumn: column) || column != state.focusedColumn {
                                        state.select(item, inColumn: column)
                                    }
                                } populate: { FileContextMenu.populate($0, session: session) }
                            }
                    }
                }
                .padding(.vertical, 4)
            }
            .onChange(of: state.trail.selection(inColumn: column)) { _, item in
                if let item { proxy.scrollTo(item.url) }
            }
        }
        .overlay {
            if !listing.isLoaded {
                ProgressView().controlSize(.small)
            } else if let failure = listing.failure {
                Text(failure)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
            }
        }
        .background {
            // Empty space focuses the column; a secondary click shows its folder's menu.
            Color.clear
                .contentShape(.rect)
                .onTapGesture {
                    state.focusEmpty(column: column)
                    session.focusFileList()
                }
                .overlay {
                    RightClickCatcher { state.focusEmpty(column: column) } populate: {
                        FileContextMenu.populate($0, session: session)
                    }
                }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(FileManager.default.displayName(atPath: folder.path))
    }

    private func open(_ item: FileItem) {
        if item.isDirectory { state.enter(item) } else { session.open([item]) }
    }
}

private struct ColumnRow: View {
    let item: FileItem
    let isSelected: Bool
    let isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(nsImage: FileIconProvider.shared.icon(for: item))
                .resizable()
                .frame(width: 16, height: 16)
            Text(item.displayName)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if item.isDirectory {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isSelected && isFocused ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            }
        }
        .font(.body)
        .foregroundStyle(isSelected && isFocused ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(.horizontal, 6)
        .frame(height: 22)
        .background(background, in: .rect(cornerRadius: 4))
        .padding(.horizontal, 6)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var background: AnyShapeStyle {
        guard isSelected else { return AnyShapeStyle(.clear) }
        return isFocused ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary)
    }
}

/// The last column when a file is selected: its thumbnail and details.
private struct ColumnPreview: View {
    let item: FileItem

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 12) {
                ItemThumbnail(item: item, size: 200)
                    .frame(height: 200)
                ItemDetailsSummary(item: item)
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
    }
}
