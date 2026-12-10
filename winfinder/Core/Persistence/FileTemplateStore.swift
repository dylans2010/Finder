import Foundation
import Observation
import OSLog

/// A starting point for a new file. Contents are written as-is and never executed.
struct FileTemplate: Identifiable, Hashable {
    let name: String
    let fileName: String
    /// Nil for built-in templates, whose contents are in `builtInContents`.
    let sourceURL: URL?
    let builtInContents: String

    var id: String { sourceURL?.path ?? "builtin:" + fileName }

    func contents() throws -> Data {
        if let sourceURL { return try Data(contentsOf: sourceURL) }
        return Data(builtInContents.utf8)
    }
}

/// Built-in templates plus any files the user keeps in
/// `~/Library/Application Support/Win Finder/Templates`.
@Observable
final class FileTemplateStore {
    private(set) var userTemplates: [FileTemplate] = []

    static let builtIn: [FileTemplate] = [
        ("Plain Text", "Untitled.txt", ""),
        ("Markdown", "Untitled.md", "# Title\n"),
        ("JSON", "Untitled.json", "{\n}\n"),
        ("XML", "Untitled.xml", "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<root>\n</root>\n"),
        ("YAML", "Untitled.yaml", "---\n"),
        ("HTML", "Untitled.html", "<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n  <meta charset=\"utf-8\">\n  <title></title>\n</head>\n<body>\n</body>\n</html>\n"),
        ("CSS", "Untitled.css", ""),
        ("JavaScript", "Untitled.js", ""),
        ("TypeScript", "Untitled.ts", ""),
        ("Swift", "Untitled.swift", "import Foundation\n"),
        ("Python", "Untitled.py", ""),
        ("Shell Script", "Untitled.sh", "#!/bin/sh\n"),
        ("Property List", "Untitled.plist", "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n<dict/>\n</plist>\n"),
    ].map { FileTemplate(name: $0.0, fileName: $0.1, sourceURL: nil, builtInContents: $0.2) }

    let directory: URL?

    init(directory: URL? = FileTemplateStore.defaultDirectory) {
        self.directory = directory
    }

    static var defaultDirectory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Win Finder/Templates", isDirectory: true)
    }

    func reload() {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        else {
            userTemplates = []
            return
        }
        userTemplates = files
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { FileTemplate(name: $0.deletingPathExtension().lastPathComponent, fileName: $0.lastPathComponent,
                                sourceURL: $0, builtInContents: "") }
    }

    /// Creates the templates folder if needed and returns it, for showing to the user.
    func ensureDirectory() throws -> URL {
        guard let directory else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Copies a file into the templates folder under a free name.
    func importTemplate(from source: URL) throws {
        let directory = try ensureDirectory()
        try FileManager.default.copyItem(at: source, to: NameCollision.availableURL(forName: source.lastPathComponent, in: directory))
        reload()
    }

    /// Moves a user template to the Trash.
    func remove(_ template: FileTemplate) throws {
        guard let url = template.sourceURL else { return }
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        reload()
    }
}
