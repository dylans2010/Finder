import Foundation

/// The on-disk JSON format of an extension (`action.json` or a loose `*.json`).
nonisolated struct ExtensionManifest: Codable, Equatable, Sendable {
    var name: String
    var extensions: [String]
    var context: [String]?
    var icon: String?
    var command: String?
    var submenu: [Item]?

    struct Item: Codable, Equatable, Sendable {
        var name: String?
        var icon: String?
        var command: String?
        var submenu: [Item]?
        var separator: Bool?
    }

    /// Every shell command the extension can run, for review before trusting it.
    var allCommands: [String] {
        func commands(in items: [Item]) -> [String] {
            items.flatMap { item in [item.command].compactMap { $0 } + commands(in: item.submenu ?? []) }
        }
        return [command].compactMap { $0 } + commands(in: submenu ?? [])
    }

    static func load(from url: URL) throws -> (manifest: ExtensionManifest, data: Data) {
        let data = try Data(contentsOf: url)
        return (try JSONDecoder().decode(ExtensionManifest.self, from: data), data)
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
