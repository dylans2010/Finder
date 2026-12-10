import Foundation

/// Ordering of the file list. Folders always precede files.
nonisolated struct FileSort: Equatable, Sendable {
    enum Key: String, CaseIterable, Sendable {
        case name, dateModified, size
    }

    var key: Key = .name
    var ascending = true

    func areInIncreasingOrder(_ lhs: FileItem, _ rhs: FileItem) -> Bool {
        if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
        let primary: ComparisonResult
        switch key {
        case .name:
            primary = lhs.name.localizedStandardCompare(rhs.name)
        case .dateModified:
            primary = lhs.modificationDate.compare(rhs.modificationDate)
        case .size:
            primary = lhs.size == rhs.size ? .orderedSame
                : (lhs.size < rhs.size ? .orderedAscending : .orderedDescending)
        }
        if primary != .orderedSame {
            return primary == (ascending ? .orderedAscending : .orderedDescending)
        }
        return lhs.url.path < rhs.url.path
    }
}
