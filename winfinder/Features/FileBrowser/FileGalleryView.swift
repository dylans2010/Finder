import SwiftUI

/// The gallery view: a large preview of the selected item and its details above
/// a horizontal strip of thumbnails of the folder's items.
struct FileGalleryView: View {
    let session: BrowserSession

    private static let stripThumbnailSize: CGFloat = 56

    private var model: FileExplorerModel { session.model }

    /// The item shown large: the first selected one, in list order.
    private var current: FileItem? {
        model.displayed.first { model.selection.contains($0.url) }
    }

    var body: some View {
        let items = model.displayed
        VStack(spacing: 0) {
            Group {
                if let item = current {
                    GeometryReader { geometry in
                        HStack(spacing: 20) {
                            ItemThumbnail(item: item, size: previewSize(for: geometry.size))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .onTapGesture(count: 2) { session.open([item]) }
                            ItemDetailsSummary(item: item, alignment: .leading)
                                .frame(width: 240, alignment: .leading)
                        }
                        .padding(20)
                    }
                } else if !items.isEmpty {
                    Text("No Selection")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            .overlay {
                RightClickCatcher {} populate: { FileContextMenu.populate($0, session: session) }
            }
            Divider()
            strip(items)
        }
        .background {
            FileKeyResponder(session: session, onKey: { handle($0, in: items) },
                             previewURLs: { session.selectedItems.map(\.url) })
        }
        .task {
            if current == nil, let first = model.displayed.first { model.selection = [first.url] }
            session.focusFileList()
        }
        .onChange(of: model.displayed) { _, items in
            // Keep something on show once the folder has loaded.
            if model.selection.isEmpty, let first = items.first { model.selection = [first.url] }
        }
        .onChange(of: model.selection) { _, _ in session.reloadQuickLookIfVisible() }
        .accessibilityLabel(String(localized: "Gallery"))
    }

    private func previewSize(for size: CGSize) -> CGFloat {
        // Rounded so resizing the window does not request a new thumbnail per pixel.
        let side = min(size.width - 300, size.height - 40)
        return max(64, (side / 64).rounded(.down) * 64)
    }

    private func strip(_ items: [FileItem]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    ForEach(items) { item in
                        let isSelected = model.selection.contains(item.url)
                        ItemThumbnail(item: item, size: Self.stripThumbnailSize)
                            .frame(width: Self.stripThumbnailSize, height: Self.stripThumbnailSize)
                            .padding(4)
                            .background(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.35)) : AnyShapeStyle(.clear),
                                        in: .rect(cornerRadius: 6))
                            .contentShape(.rect)
                            .id(item.url)
                            .help(item.displayName)
                            .onTapGesture(count: 2) { session.open([item]) }
                            .onTapGesture {
                                model.selection = [item.url]
                                session.focusFileList()
                            }
                            .onDrag { NSItemProvider(object: item.url as NSURL) }
                            .overlay {
                                RightClickCatcher {
                                    if !model.selection.contains(item.url) { model.selection = [item.url] }
                                } populate: { FileContextMenu.populate($0, session: session) }
                            }
                            .accessibilityElement()
                            .accessibilityLabel(item.displayName)
                            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
            .frame(height: Self.stripThumbnailSize + 20)
            .onChange(of: current) { _, item in
                guard let item else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(item.url, anchor: .center) }
            }
            .onChange(of: model.revealRequest) { _, url in
                guard let url else { return }
                proxy.scrollTo(url, anchor: .center)
                model.clearRevealRequest()
            }
        }
    }

    private func handle(_ event: NSEvent, in items: [FileItem]) -> Bool {
        guard let key = FileKey(keyCode: event.keyCode, modifiers: event.modifierFlags) else { return false }
        switch key {
        case .left, .right:
            let index = current.flatMap { item in items.firstIndex(of: item) }
            guard let next = GridNavigation.index(moving: key == .left ? -1 : 1, from: index, count: items.count) else { return false }
            model.selection = [items[next].url]
            return true
        case .up, .down:
            return false
        case .open:
            guard !session.selectedItems.isEmpty else { return false }
            session.open(session.selectedItems)
            return true
        case .quickLook:
            guard !model.selection.isEmpty else { return false }
            session.toggleQuickLook()
            return true
        case .trash:
            guard !session.selectedItems.isEmpty else { return false }
            session.requestTrash(session.selectedItems, confirming: false)
            return true
        }
    }
}
