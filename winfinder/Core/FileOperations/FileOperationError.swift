import Foundation

nonisolated enum FileOperationError: LocalizedError, Equatable {
    case folderIntoItself
    case outsideCurrentFolder
    case archiveFailed(status: Int32)
    case extractionFailed(status: Int32)
    case alreadyMoving
    case invalidName(String)
    case replaceContainsSource

    var errorDescription: String? {
        switch self {
        case .folderIntoItself:
            String(localized: "Cannot transfer a folder into itself.")
        case .outsideCurrentFolder:
            String(localized: "Cannot archive files outside the current folder.")
        case .archiveFailed(let status):
            String(localized: "Archive creation failed.") + " (zip: \(status))"
        case .extractionFailed(let status):
            String(localized: "The archive could not be extracted.") + " (ditto: \(status))"
        case .alreadyMoving:
            String(localized: "These files are already being moved.")
        case .invalidName(let name):
            String(format: String(localized: "The name “%@” can’t be used."), name)
        case .replaceContainsSource:
            String(localized: "Cannot replace an item with something inside it.")
        }
    }

    /// Whether `name` is usable as a single path component.
    static func validate(fileName name: String) throws {
        guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else {
            throw FileOperationError.invalidName(name)
        }
    }
}
