import Foundation

/// The chain of selections in the column view. Column 0 lists `root`; each
/// selected folder adds a column listing it. Only the last selection can be a
/// file, which is then shown in the preview column.
nonisolated struct ColumnTrail: Equatable, Sendable {
    private(set) var root: URL
    /// The item selected in each column, left to right.
    private(set) var selections: [FileItem] = []

    init(root: URL) {
        self.root = root.standardizedFileURL
    }

    /// The folder each column lists, left to right.
    var folders: [URL] {
        [root] + selections.filter(\.isDirectory).map(\.url.standardizedFileURL)
    }

    /// The selected file at the end of the trail, if it ends in a file.
    var previewItem: FileItem? {
        guard let last = selections.last, !last.isDirectory else { return nil }
        return last
    }

    func selection(inColumn column: Int) -> FileItem? {
        selections.indices.contains(column) ? selections[column] : nil
    }

    /// The column listing the folder at `path`, if it is on the trail.
    func column(listing path: String) -> Int? {
        let wanted = URL(fileURLWithPath: path).standardizedFileURL.path
        return folders.firstIndex { $0.path == wanted }
    }

    /// Selects `item` in `column`, removing every column to its right.
    mutating func select(_ item: FileItem, inColumn column: Int) {
        guard column >= 0, column <= selections.count, column < folders.count else { return }
        selections = Array(selections.prefix(column)) + [item]
    }

    /// Clears the selection in `column` and everything after it.
    mutating func clearSelection(fromColumn column: Int) {
        guard column >= 0, column < selections.count else { return }
        selections = Array(selections.prefix(column))
    }

    mutating func reset(to root: URL) {
        self.root = root.standardizedFileURL
        selections = []
    }

    /// Applies a fresh listing of `column`'s folder: a selection that disappeared
    /// ends the trail there, and one that is still listed takes its new metadata.
    mutating func update(column: Int, listing: [FileItem]) {
        guard let selected = selection(inColumn: column) else { return }
        let path = selected.url.standardizedFileURL.path
        if let fresh = listing.first(where: { $0.url.standardizedFileURL.path == path }) {
            if fresh.isDirectory != selected.isDirectory {
                selections = Array(selections.prefix(column)) + [fresh]
            } else {
                selections[column] = fresh
            }
        } else {
            clearSelection(fromColumn: column)
        }
    }
}
