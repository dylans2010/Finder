import AppKit

/// Cut/copy state layered over a pasteboard. The pasteboard only carries URLs, so
/// "these were cut, move them on paste" is tracked here and shared by all windows.
final class FileClipboard {
    static let shared = FileClipboard()

    struct PasteRequest {
        let urls: [URL]
        let moving: Set<URL>
        fileprivate let changeCount: Int
        fileprivate let generation: UUID
    }

    private var cutURLs: Set<URL> = []
    private var cutChangeCount = -1
    private var cutPasteboardName: NSPasteboard.Name?
    private var generation = UUID()
    private var inFlightCutURLs: Set<URL> = []

    func copy(_ urls: [URL], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.writeObjects(urls.map { $0 as NSURL })
        cutURLs = []
        generation = UUID()
    }

    func cut(_ urls: [URL], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.writeObjects(urls.map { $0 as NSURL })
        generation = UUID()
        cutPasteboardName = pasteboard.name
        cutURLs = Set(urls)
        cutChangeCount = pasteboard.changeCount
    }

    func canPaste(from pasteboard: NSPasteboard) -> Bool {
        pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    static func fileURLs(on pasteboard: NSPasteboard) -> [URL] {
        pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    /// Reads the pasteboard and reserves any cut items so two windows cannot move
    /// the same files at once. Returns nil when there is nothing to paste.
    func beginPaste(from pasteboard: NSPasteboard) throws -> PasteRequest? {
        let urls = Self.fileURLs(on: pasteboard)
        guard !urls.isEmpty else { return nil }
        let changeCount = pasteboard.changeCount
        let moving = cutPasteboardName == pasteboard.name && cutChangeCount == changeCount
            ? cutURLs.intersection(urls) : []
        guard moving.isDisjoint(with: inFlightCutURLs) else { throw FileOperationError.alreadyMoving }
        inFlightCutURLs.formUnion(moving)
        return PasteRequest(urls: urls, moving: moving, changeCount: changeCount, generation: generation)
    }

    func finishPaste(_ request: PasteRequest, result: FileTransferResult, pasteboard: NSPasteboard) {
        inFlightCutURLs.subtract(request.moving)
        guard generation == request.generation, pasteboard.changeCount == request.changeCount else { return }
        cutURLs.subtract(result.movedSources)
        guard !result.movedSources.isEmpty else { return }
        // Successful moves now refer to their new paths. Failed moves retain their
        // old paths and cut status, so Paste can retry them.
        let outstanding = request.moving.subtracting(result.movedSources)
        let updated = outstanding.isEmpty
            ? request.urls.map { result.destinations[$0] ?? $0 }
            : request.urls.filter { !result.movedSources.contains($0) }
        pasteboard.clearContents()
        pasteboard.writeObjects(updated.map { $0 as NSURL })
        cutChangeCount = pasteboard.changeCount
    }

    /// Releases a reservation whose transfer never started.
    func cancelPaste(_ request: PasteRequest) {
        inFlightCutURLs.subtract(request.moving)
    }
}
