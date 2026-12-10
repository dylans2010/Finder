import Foundation

/// Moves an item to the Trash and returns where it ended up, so the move can be
/// reversed. Injected so tests can use a Trash folder inside their fixture.
nonisolated struct FileTrash: Sendable {
    let moveToTrash: @Sendable (URL) throws -> URL

    static let system = FileTrash { url in
        var resulting: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        guard let resulting else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path]) }
        return resulting as URL
    }
}
