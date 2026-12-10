import Foundation

/// A tree of folder names, created without files and without overwriting.
nonisolated enum FolderStructure {
    struct Node: Equatable, Sendable {
        var name: String
        var children: [Node] = []

        /// This folder plus every folder below it.
        var count: Int { 1 + children.reduce(0) { $0 + $1.count } }
    }

    struct Problem: Equatable, Sendable {
        let line: Int
        let message: String
    }

    struct Outline: Equatable, Sendable {
        var nodes: [Node] = []
        var problems: [Problem] = []
        var folderCount: Int { nodes.reduce(0) { $0 + $1.count } }
    }

    struct CreationResult: Equatable, Sendable {
        var created = 0
        var reused = 0
        var failures: [String] = []
    }

    // MARK: - Outline

    /// Parses one folder name per line; each tab or two spaces of indentation is
    /// one level deeper. Blank lines are ignored. Names that are not a single
    /// path component (empty, `.`, `..`, containing `/`) are reported, as are
    /// indentation errors. Repeated siblings are merged.
    static func parse(_ text: String) -> Outline {
        var outline = Outline()
        // The path of indexes to the most recent node at each depth.
        var stack: [Int] = []
        var lines = text.components(separatedBy: .newlines)
        if lines.last?.isEmpty == true { lines.removeLast() }
        for (offset, rawLine) in lines.enumerated() {
            let lineNumber = offset + 1
            let line = rawLine.replacingOccurrences(of: "\u{FEFF}", with: "")
            let indentation = line.prefix { $0 == " " || $0 == "\t" }
            let name = line.dropFirst(indentation.count).trimmingCharacters(in: .whitespaces)
            if name.isEmpty { continue }
            let spaces = indentation.filter { $0 == " " }.count
            guard spaces % 2 == 0 else {
                outline.problems.append(Problem(line: lineNumber, message: String(localized: "Indent with a tab or two spaces per level.")))
                continue
            }
            let depth = indentation.filter { $0 == "\t" }.count + spaces / 2
            guard depth <= stack.count else {
                outline.problems.append(Problem(line: lineNumber, message: String(localized: "Indented more than one level below the folder above.")))
                continue
            }
            do {
                try FileOperationError.validate(fileName: name)
            } catch {
                outline.problems.append(Problem(line: lineNumber, message: error.localizedDescription))
                continue
            }
            stack.removeLast(stack.count - depth)
            stack.append(insert(name, at: stack, in: &outline.nodes))
        }
        return outline
    }

    /// Adds `name` under the node at `path` (or reuses a sibling with that name)
    /// and returns its index among its siblings.
    private static func insert(_ name: String, at path: [Int], in nodes: inout [Node]) -> Int {
        guard let first = path.first else {
            if let existing = nodes.firstIndex(where: { $0.name == name }) { return existing }
            nodes.append(Node(name: name))
            return nodes.count - 1
        }
        return insert(name, at: Array(path.dropFirst()), in: &nodes[first].children)
    }

    /// An indented rendering, for previews.
    static func lines(for nodes: [Node], depth: Int = 0) -> [(depth: Int, name: String)] {
        nodes.flatMap { [(depth, $0.name)] + lines(for: $0.children, depth: depth + 1) }
    }

    // MARK: - Reading a tree

    /// The visible subfolders of `folder`, recursively, without files. Packages
    /// (apps, bundles) and symbolic links are not descended into or copied.
    /// Returns nil if cancelled.
    @concurrent
    static func subfolders(of folder: URL, includingHidden: Bool = false) async -> [Node]? {
        readTree(folder, includingHidden: includingHidden)
    }

    private static func readTree(_ folder: URL, includingHidden: Bool) -> [Node]? {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys, options: includingHidden ? [] : [.skipsHiddenFiles]
        ) else { return [] }
        var nodes: [Node] = []
        for url in urls {
            if Task.isCancelled { return nil }
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isDirectory == true, values.isPackage != true, values.isSymbolicLink != true else { continue }
            guard let children = readTree(url, includingHidden: includingHidden) else { return nil }
            nodes.append(Node(name: url.lastPathComponent, children: children))
        }
        return nodes.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: - Creating

    /// Creates the tree under `base`. An existing folder of the same name is
    /// reused; an existing file of that name is reported and its branch skipped.
    @concurrent
    static func create(_ nodes: [Node], in base: URL) async -> CreationResult {
        var result = CreationResult()
        create(nodes, in: base, result: &result)
        return result
    }

    private static func create(_ nodes: [Node], in base: URL, result: inout CreationResult) {
        for node in nodes {
            if Task.isCancelled { return }
            do {
                try FileOperationError.validate(fileName: node.name)
            } catch {
                result.failures.append(error.localizedDescription)
                continue
            }
            let url = base.appendingPathComponent(node.name, isDirectory: true)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) {
                guard isDirectory.boolValue else {
                    result.failures.append(url.path + ": " + String(localized: "A file with this name already exists."))
                    continue
                }
                result.reused += 1
            } else {
                do {
                    // Without intermediates: the parent was just created or reused.
                    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
                    result.created += 1
                } catch {
                    result.failures.append(url.path + ": " + error.localizedDescription)
                    continue
                }
            }
            create(node.children, in: url, result: &result)
        }
    }
}
