import Foundation

/// Turns what a user types or pastes into an absolute path.
nonisolated enum PathResolver {
    /// Accepts absolute paths, `~` paths, `file://` URLs and paths relative to `base`.
    static func resolve(_ input: String, relativeTo base: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("file://"), let url = URL(string: text), url.isFileURL {
            return url.standardizedFileURL.path
        }
        let expanded = (text as NSString).expandingTildeInPath
        let url = expanded.hasPrefix("/")
            ? URL(fileURLWithPath: expanded)
            : URL(fileURLWithPath: base).appendingPathComponent(expanded)
        return url.standardizedFileURL.path
    }

    /// Folders completing the last path component being typed.
    @concurrent
    static func suggestions(for input: String, relativeTo base: String, limit: Int = 12) async -> [String] {
        guard let resolved = resolve(input, relativeTo: base) else { return [] }
        let endsWithSlash = input.hasSuffix("/")
        let parent = endsWithSlash ? resolved : (resolved as NSString).deletingLastPathComponent
        let prefix = endsWithSlash ? "" : (resolved as NSString).lastPathComponent
        guard let names = try? DirectoryLister.subdirectoryNames(of: URL(fileURLWithPath: parent)) else { return [] }
        return names
            .filter { prefix.isEmpty || $0.range(of: prefix, options: [.caseInsensitive, .anchored]) != nil }
            .prefix(limit)
            .map { (parent as NSString).appendingPathComponent($0) }
    }

    /// Why a folder cannot be listed because of privacy protection or file
    /// permissions, or nil if it can (or fails for another reason). Runs off the
    /// caller's actor: the first read of a protected folder can wait on a system prompt.
    @concurrent
    static func accessFailure(atPath path: String) async -> FolderLoadFailure? {
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: path)
            return nil
        } catch {
            let failure = FolderLoadFailure(error: error)
            return failure == .privacyDenied || failure == .permissionDenied ? failure : nil
        }
    }
}
