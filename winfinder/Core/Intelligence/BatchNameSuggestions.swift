import Foundation

/// Plans and applies renames to model-suggested names for several files. The
/// conflict rules are those of `BatchRename`, and applying goes through
/// `BatchRename.apply`, so a batch can never overwrite an item.
nonisolated enum BatchNameSuggestions {
    static let selectionLimit = 2...20

    /// One proposal per file: the suggested name (nil if the model gave none)
    /// and whether the user wants it applied.
    struct Proposal: Identifiable, Equatable, Sendable {
        let url: URL
        var suggestion: String?
        var failure: String?
        var isIncluded = true
        var id: URL { url }
    }

    /// The renames to perform. Excluded or failed proposals keep their names,
    /// and still count when checking for collisions.
    static func plan(_ proposals: [Proposal]) -> [BatchRename.Change] {
        var changes = proposals.map { proposal in
            let name = proposal.isIncluded ? (proposal.suggestion ?? proposal.url.lastPathComponent) : proposal.url.lastPathComponent
            return BatchRename.Change(url: proposal.url, newName: name)
        }
        let renamedSources = Set(changes.filter { !$0.isUnchanged }.map(\.url.standardizedFileURL))
        var seen: [String: Int] = [:]
        // Case-insensitive, as the default macOS filesystems are.
        for change in changes {
            let key = change.url.deletingLastPathComponent().standardizedFileURL.path + "/" + change.newName.lowercased()
            seen[key, default: 0] += 1
        }
        for index in changes.indices where !changes[index].isUnchanged {
            let change = changes[index]
            let key = change.url.deletingLastPathComponent().standardizedFileURL.path + "/" + change.newName.lowercased()
            if (try? FileOperationError.validate(fileName: change.newName)) == nil {
                changes[index].problem = String(localized: "Not a valid name")
            } else if seen[key, default: 0] > 1 {
                changes[index].problem = String(localized: "Same name as another item in this batch")
            } else {
                let destination = change.url.deletingLastPathComponent().appendingPathComponent(change.newName)
                if FileManager.default.fileExists(atPath: destination.path),
                   !renamedSources.contains(destination.standardizedFileURL),
                   destination.path.lowercased() != change.url.path.lowercased() {
                    changes[index].problem = String(localized: "An item with this name already exists")
                }
            }
        }
        return changes
    }

    /// Applies a conflict-free plan off the caller's actor. Returns the failures
    /// and the changes that took effect.
    @concurrent
    static func apply(_ changes: [BatchRename.Change]) async -> (failures: [String], applied: [BatchRename.Change]) {
        let fm = FileManager.default
        func fileNumber(_ url: URL) -> Int? {
            (try? fm.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? Int
        }
        // A change took effect when the item now under the new name is the one that was renamed.
        let before = changes.map { $0.isUnchanged ? nil : fileNumber($0.url) }
        let failures = BatchRename.apply(changes)
        let applied = zip(changes, before).compactMap { change, number -> BatchRename.Change? in
            guard let number else { return nil }
            let destination = change.url.deletingLastPathComponent().appendingPathComponent(change.newName)
            return fileNumber(destination) == number ? change : nil
        }
        return (failures, applied)
    }
}
