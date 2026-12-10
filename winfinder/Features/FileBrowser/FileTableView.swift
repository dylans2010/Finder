import AppKit
import Quartz
import SwiftUI
import UniformTypeIdentifiers

/// The file list: a native `NSTableView`, which provides row reuse for large
/// folders, type-to-select, multi-row drag and drop, sort indicators and inline
/// editing that SwiftUI's `Table` does not offer on macOS 14.
struct FileTableView: NSViewRepresentable {
    let session: BrowserSession

    func makeCoordinator() -> FileTableCoordinator { FileTableCoordinator(session: session) }

    func makeNSView(context: Context) -> NSScrollView { context.coordinator.makeScrollView() }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: FileTableCoordinator) {
        coordinator.stopObserving()
    }
}

/// `NSTableView` that forwards file-manager keys and Edit-menu actions.
final class FileTable: NSTableView, NSMenuItemValidation {
    weak var coordinator: FileTableCoordinator?

    override func keyDown(with event: NSEvent) {
        if coordinator?.handleKeyDown(event) == true { return }
        super.keyDown(with: event)
    }

    @objc func copy(_ sender: Any?) { coordinator?.copySelection() }
    @objc func cut(_ sender: Any?) { coordinator?.cutSelection() }
    @objc func paste(_ sender: Any?) { coordinator?.paste() }
    @objc func delete(_ sender: Any?) { coordinator?.trashSelection() }

    // Quick Look takes its content from the first responder. AppKit declares these
    // hooks without actor isolation but always calls them on the main thread.
    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            let panel = QLPreviewPanel.shared()
            panel?.dataSource = coordinator
            panel?.delegate = coordinator
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            let panel = QLPreviewPanel.shared()
            panel?.dataSource = nil
            panel?.delegate = nil
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(copy(_:)), #selector(cut(_:)), #selector(delete(_:)):
            return !selectedRowIndexes.isEmpty
        case #selector(paste(_:)):
            return coordinator?.canPaste ?? false
        default:
            return true
        }
    }
}

final class FileTableCoordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate, NSTextFieldDelegate,
                                  QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private let session: BrowserSession
    private var model: FileExplorerModel { session.model }
    private weak var tableView: FileTable?

    private var rows: [FileItem] = []
    private var rowIndex: [URL: Int] = [:]
    /// True while table state is being set from the model, to ignore the echo.
    private var isApplyingModelState = false
    private var isObserving = false
    private var editingURL: URL?
    private var kindDescriptions: [String: String] = [:]
    private let folderSizes = FolderSizeLoader()

    init(session: BrowserSession) {
        self.session = session
    }

    // MARK: - Setup

    func makeScrollView() -> NSScrollView {
        let table = FileTable()
        table.coordinator = self
        table.dataSource = self
        table.delegate = self
        table.style = .inset
        table.usesAlternatingRowBackgroundColors = false
        table.gridStyleMask = []
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.allowsTypeSelect = true
        table.allowsColumnReordering = false
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.target = self
        table.doubleAction = #selector(openClickedRow)
        table.setAccessibilityLabel(String(localized: "Files"))

        table.addTableColumn(column(.nameColumn, title: String(localized: "Name"), width: 320, minWidth: 160))
        table.addTableColumn(column(.dateColumn, title: String(localized: "Date Modified"), width: 160, minWidth: 110))
        let size = column(.sizeColumn, title: String(localized: "Size"), width: 90, minWidth: 60)
        size.headerCell.alignment = .right
        table.addTableColumn(size)
        let kind = column(.kindColumn, title: String(localized: "Kind"), width: 140, minWidth: 80)
        kind.isHidden = true   // optional; shown from the header's context menu
        table.addTableColumn(kind)
        let headerMenu = NSMenu()
        headerMenu.delegate = self
        table.headerView?.menu = headerMenu
        table.autosaveName = PreferenceKey.fileTableAutosave
        table.autosaveTableColumns = true

        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask([.copy, .move, .generic], forLocal: true)
        table.setDraggingSourceOperationMask([.copy, .move, .generic], forLocal: false)

        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu

        let scrollView = NSScrollView()
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        tableView = table
        session.fileListView = table
        folderSizes.onSize = { [weak self] url in self?.reloadSizeCell(for: url) }

        isObserving = true
        applyModelState()
        observeModel()
        return scrollView
    }

    private func column(_ identifier: NSUserInterfaceItemIdentifier, title: String,
                        width: CGFloat, minWidth: CGFloat) -> NSTableColumn {
        let column = NSTableColumn(identifier: identifier)
        column.title = title
        column.width = width
        column.minWidth = minWidth
        column.sortDescriptorPrototype = NSSortDescriptor(key: identifier.rawValue, ascending: true)
        return column
    }

    func stopObserving() {
        isObserving = false
        folderSizes.cancel()
    }

    // MARK: - Model → table

    private func observeModel() {
        withObservationTracking {
            _ = model.displayed
            _ = model.selection
            _ = model.sort
            _ = model.revealRequest
            _ = session.renameRequest
            _ = session.calculatesFolderSizes
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isObserving else { return }
                self.applyModelState()
                self.observeModel()
            }
        }
    }

    private func applyModelState() {
        // A reload would end an inline rename; catch up when editing finishes.
        guard let tableView, editingURL == nil else { return }
        isApplyingModelState = true
        defer { isApplyingModelState = false }

        let displayed = model.displayed
        if displayed != rows {
            rows = displayed
            rowIndex = Dictionary(rows.enumerated().map { ($1.url, $0) }, uniquingKeysWith: { first, _ in first })
            tableView.reloadData()
        }
        if folderSizes.update(rows: rows, enabled: session.calculatesFolderSizes) {
            reloadSizeCells(IndexSet(integersIn: 0..<rows.count))
        }

        let selectedRows = IndexSet(model.selection.compactMap { rowIndex[$0] })
        if tableView.selectedRowIndexes != selectedRows {
            tableView.selectRowIndexes(selectedRows, byExtendingSelection: false)
        }

        let sort = model.sort
        let current = tableView.sortDescriptors.first
        if current?.key != sort.key.rawValue || current?.ascending != sort.ascending {
            tableView.sortDescriptors = [NSSortDescriptor(key: sort.key.rawValue, ascending: sort.ascending)]
        }

        if let url = model.revealRequest {
            if let row = rowIndex[url] { tableView.scrollRowToVisible(row) }
            model.clearRevealRequest()
        }

        if let url = session.renameRequest {
            session.renameRequest = nil
            beginRename(of: url)
        }
    }

    // MARK: - Data source

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier, rows.indices.contains(row) else { return nil }
        let item = rows[row]
        if identifier == .nameColumn {
            let cell = reusableCell(identifier, in: tableView) { FileNameCellView() }
            cell.configure(with: item, icon: FileIconProvider.shared.icon(for: item))
            cell.textField?.delegate = self
            return cell
        }
        let cell = reusableCell(identifier, in: tableView) { FileDetailCellView() }
        cell.textField?.alignment = .natural
        cell.textField?.font = .systemFont(ofSize: NSFont.systemFontSize)
        if identifier == .dateColumn {
            cell.textField?.stringValue = item.modificationDate.formatted(date: .numeric, time: .shortened)
        } else if identifier == .kindColumn {
            cell.textField?.stringValue = kindDescription(for: item)
        } else {
            cell.textField?.alignment = .right
            cell.textField?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            cell.textField?.stringValue = item.isDirectory
                ? folderSizes.text(for: item) : ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)
        }
        return cell
    }

    private func reloadSizeCell(for url: URL) {
        if let row = rowIndex[url] { reloadSizeCells([row]) }
    }

    private func reloadSizeCells(_ rows: IndexSet) {
        guard let tableView, !rows.isEmpty else { return }
        let column = tableView.column(withIdentifier: .sizeColumn)
        guard column >= 0 else { return }
        tableView.reloadData(forRowIndexes: rows, columnIndexes: [column])
    }

    private func reusableCell<Cell: NSTableCellView>(_ identifier: NSUserInterfaceItemIdentifier, in tableView: NSTableView,
                                                     make: () -> Cell) -> Cell {
        if let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? Cell { return cell }
        let cell = make()
        cell.identifier = identifier
        return cell
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard !isApplyingModelState, let descriptor = tableView.sortDescriptors.first,
              let key = descriptor.key.flatMap(FileSort.Key.init(rawValue:)) else { return }
        model.sort = FileSort(key: key, ascending: descriptor.ascending)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isApplyingModelState, let tableView else { return }
        model.selection = Set(tableView.selectedRowIndexes.filter(rows.indices.contains).map { rows[$0].url })
        if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible {
            panel.reloadData()
        }
    }

    // MARK: - Quick Look

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { selectedItems.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        let items = selectedItems
        return items.indices.contains(index) ? items[index].url as NSURL : nil
    }

    /// Arrow keys in the preview move the selection in the list behind it.
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown, let tableView, [125, 126].contains(event.keyCode) else { return false }
        tableView.keyDown(with: event)
        return true
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        rows.indices.contains(row) ? rows[row].displayName : nil
    }

    // MARK: - Keyboard and Edit menu

    private var selectedItems: [FileItem] {
        guard let tableView else { return [] }
        return tableView.selectedRowIndexes.filter(rows.indices.contains).map { rows[$0] }
    }

    var canPaste: Bool { model.canPaste() }

    func copySelection() { model.copy(selectedItems) }
    func cutSelection() { model.cut(selectedItems) }
    func paste() { model.paste() }
    func trashSelection() { session.requestTrash(selectedItems, confirming: session.confirmsTrash) }

    /// Windows Explorer conventions: Delete trashes, Shift-Delete deletes
    /// permanently (after confirmation), F2 renames, Return opens.
    func handleKeyDown(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        // Option-arrows are the Windows Explorer history keys, whatever is selected.
        switch (event.keyCode, modifiers) {
        case (123, .option): model.navigateBack(); return true
        case (124, .option): model.navigateForward(); return true
        default: break
        }
        let items = selectedItems
        guard !items.isEmpty else { return false }
        switch (event.keyCode, modifiers) {
        case (51, []), (117, []):
            trashSelection()
        case (51, .shift), (117, .shift):
            session.requestPermanentDelete(items)
        case (36, []), (76, []):
            session.open(items)
        case (49, []):
            session.toggleQuickLook()
        default:
            return false
        }
        return true
    }

    @objc private func openClickedRow() {
        guard let row = tableView?.clickedRow, rows.indices.contains(row) else { return }
        session.open([rows[row]])
    }

    // MARK: - Inline rename

    private func beginRename(of url: URL) {
        guard let tableView, let row = rowIndex[url] else { return }
        let column = tableView.column(withIdentifier: .nameColumn)
        tableView.scrollRowToVisible(row)
        guard column >= 0,
              let cell = tableView.view(atColumn: column, row: row, makeIfNecessary: true) as? NSTableCellView,
              let field = cell.textField else { return }
        editingURL = url
        field.isEditable = true
        guard tableView.window?.makeFirstResponder(field) == true else {
            endRename(in: field, commit: false)
            return
        }
        // Like Finder, preselect the name without its extension.
        let name = field.stringValue as NSString
        let stem = rows[row].isDirectory ? name : name.deletingPathExtension as NSString
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: stem.length)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        endRename(in: field, commit: true)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.cancelOperation(_:)),
              let field = control as? NSTextField else { return false }
        field.abortEditing()
        endRename(in: field, commit: false)
        return true
    }

    private func endRename(in field: NSTextField, commit: Bool) {
        guard let url = editingURL else { return }
        editingURL = nil
        field.isEditable = false
        field.isSelectable = false   // back to a plain label, so clicks select the row
        let typedName = field.stringValue
        if let row = rowIndex[url] { field.stringValue = rows[row].displayName }
        if commit { session.commitRename(of: url, to: typedName) }
        // Return keyboard focus to the list, then apply anything deferred while editing.
        DispatchQueue.main.async { [weak self] in
            guard let self, let tableView = self.tableView else { return }
            if tableView.window?.firstResponder === tableView.window { tableView.window?.makeFirstResponder(tableView) }
            self.applyModelState()
        }
    }

    // MARK: - Context menu

    /// "PDF document", "Folder"…, cached per extension.
    private func kindDescription(for item: FileItem) -> String {
        if item.isDirectory { return String(localized: "Folder") }
        let ext = item.url.pathExtension.lowercased()
        if let cached = kindDescriptions[ext] { return cached }
        let description = UTType(filenameExtension: ext)?.localizedDescription ?? String(localized: "Document")
        kindDescriptions[ext] = description
        return description
    }

    /// The header menu shows or hides the optional columns; the table persists the choice.
    private func populateHeaderMenu(_ menu: NSMenu, for tableView: NSTableView) {
        menu.removeAllItems()
        for column in tableView.tableColumns where column.identifier != .nameColumn {
            let item = NSMenuItem.action(column.title) { [weak tableView] in
                column.isHidden.toggle()
                tableView?.sizeToFit()
            }
            item.state = column.isHidden ? .off : .on
            menu.addItem(item)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let tableView else { return }
        if menu === tableView.headerView?.menu {
            populateHeaderMenu(menu, for: tableView)
            return
        }
        let clicked = tableView.clickedRow
        if rows.indices.contains(clicked) {
            // Right-clicking outside the selection selects the clicked row, as in Finder.
            if !tableView.selectedRowIndexes.contains(clicked) {
                tableView.selectRowIndexes([clicked], byExtendingSelection: false)
            }
        } else {
            tableView.deselectAll(nil)
        }
        FileContextMenu.populate(menu, session: session)
    }

    // MARK: - Drag and drop

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        rows.indices.contains(row) ? rows[row].url as NSURL : nil
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        let urls = FileClipboard.fileURLs(on: info.draggingPasteboard)
        guard !urls.isEmpty else { return [] }
        let destination = dropDestination(row: row, operation: dropOperation, dragged: urls)
        if destination == model.currentURL {
            tableView.setDropRow(-1, dropOperation: .on)
        }
        let copies = FileDrop.isCopy(info)
        // Moving items into the folder they are already in does nothing.
        if !copies, urls.allSatisfy({ $0.deletingLastPathComponent().standardizedFileURL == destination.standardizedFileURL }) {
            return []
        }
        return FileDrop.operation(for: info, copy: copies)
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        let urls = FileClipboard.fileURLs(on: info.draggingPasteboard)
        guard !urls.isEmpty else { return false }
        let destination = dropDestination(row: row, operation: dropOperation, dragged: urls)
        model.moveFiles(urls, to: destination.path, copy: FileDrop.isCopy(info))
        return true
    }

    /// A folder row accepts the drop itself; anywhere else targets the current folder.
    private func dropDestination(row: Int, operation: NSTableView.DropOperation, dragged: [URL]) -> URL {
        if operation == .on, rows.indices.contains(row), rows[row].isDirectory, !dragged.contains(rows[row].url) {
            return rows[row].url
        }
        return model.currentURL
    }
}
