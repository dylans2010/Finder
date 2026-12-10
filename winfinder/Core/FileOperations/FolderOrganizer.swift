import Foundation
import UniformTypeIdentifiers

/// Plans how to sort a folder's loose files into subfolders. Planning is pure;
/// the plan is shown to the user and applied only on approval.
nonisolated enum FolderOrganizer {
    enum Scheme: String, CaseIterable, Identifiable, Sendable {
        case kind, month
        var id: String { rawValue }
    }

    struct Move: Identifiable, Equatable, Sendable {
        let source: URL
        let folderName: String
        var id: URL { source }
    }

    /// Where each file would go. Folders are left alone, and so are files already
    /// inside the subfolder they would be assigned to (they are not in `items`).
    static func plan(for items: [FileItem], scheme: Scheme) -> [Move] {
        items.filter { !$0.isDirectory }.map { item in
            Move(source: item.url, folderName: folderName(for: item, scheme: scheme))
        }
    }

    static func folderName(for item: FileItem, scheme: Scheme) -> String {
        switch scheme {
        case .month:
            let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: item.modificationDate)
            return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
        case .kind:
            return kindFolder(forExtension: item.url.pathExtension)
        }
    }

    private static let archiveExtensions: Set<String> = ["zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar"]
    private static let installerExtensions: Set<String> = ["dmg", "pkg", "mpkg", "iso"]
    private static let documentExtensions: Set<String> = [
        "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "rtf", "txt", "md", "csv",
    ]

    static func kindFolder(forExtension rawExtension: String) -> String {
        let ext = rawExtension.lowercased()
        if installerExtensions.contains(ext) { return String(localized: "Installers") }
        if archiveExtensions.contains(ext) { return String(localized: "Archives") }
        if documentExtensions.contains(ext) { return String(localized: "Documents") }
        guard let type = UTType(filenameExtension: ext) else { return String(localized: "Other") }
        if type.conforms(to: .image) { return String(localized: "Images") }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return String(localized: "Videos") }
        if type.conforms(to: .audio) { return String(localized: "Audio") }
        if type.conforms(to: .sourceCode) || type.conforms(to: .script) { return String(localized: "Code") }
        if type.conforms(to: .application) { return String(localized: "Applications") }
        if type.conforms(to: .text) { return String(localized: "Documents") }
        return String(localized: "Other")
    }

    /// Moves each file into its subfolder of `directory`, creating subfolders as
    /// needed. Existing files are never overwritten: a clash gets a numbered name.
    /// Returns a message for each file that could not be moved.
    @concurrent
    static func apply(_ moves: [Move], in directory: URL) async -> [String] {
        await applyRecording(moves, in: directory).failures
    }

    /// Like `apply`, also returning where each moved file went.
    @concurrent
    static func applyRecording(_ moves: [Move], in directory: URL) async -> (moved: [(from: URL, to: URL)], failures: [String]) {
        let fm = FileManager.default
        var moved: [(from: URL, to: URL)] = []
        var failures: [String] = []
        for move in moves {
            if Task.isCancelled { break }
            do {
                try FileOperationError.validate(fileName: move.folderName)
                let folder = directory.appendingPathComponent(move.folderName, isDirectory: true)
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
                let destination = NameCollision.availableURL(forName: move.source.lastPathComponent, in: folder)
                try fm.moveItem(at: move.source, to: destination)
                moved.append((move.source, destination))
            } catch {
                failures.append("\(move.source.path): \(error.localizedDescription)")
            }
        }
        return (moved, failures)
    }
}
