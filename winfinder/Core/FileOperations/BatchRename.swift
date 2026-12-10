import Foundation

/// Computes new names for several items at once. Pure: nothing is renamed here.
nonisolated enum BatchRename {
    enum LetterCase: String, CaseIterable, Sendable {
        case lower, upper, title
    }

    enum Rule: Equatable, Sendable {
        /// Replace every occurrence of `find` in the name (not the extension).
        case replace(find: String, with: String)
        /// "Base 1", "Base 2", … with zero padding.
        case sequence(base: String, start: Int, digits: Int)
        case changeCase(LetterCase)
    }

    struct Change: Identifiable, Equatable, Sendable {
        let url: URL
        let newName: String
        /// Why this change cannot be applied, if it cannot.
        var problem: String?
        var id: URL { url }
        var isUnchanged: Bool { newName == url.lastPathComponent }
    }

    /// The planned changes, in the order given. Extensions are always preserved.
    /// A change is flagged when its name is invalid, collides with another planned
    /// name, or collides with an existing item that is not itself being renamed.
    static func plan(for urls: [URL], rule: Rule) -> [Change] {
        var changes = urls.enumerated().map { index, url -> Change in
            let ext = url.pathExtension
            let stem = url.deletingPathExtension().lastPathComponent
            let newStem: String
            switch rule {
            case .replace(let find, let replacement):
                newStem = find.isEmpty ? stem : stem.replacingOccurrences(of: find, with: replacement)
            case .sequence(let base, let start, let digits):
                let number = String(format: "%0\(max(1, min(digits, 9)))d", start + index)
                newStem = base.isEmpty ? number : "\(base) \(number)"
            case .changeCase(let letterCase):
                switch letterCase {
                case .lower: newStem = stem.lowercased()
                case .upper: newStem = stem.uppercased()
                case .title: newStem = stem.capitalized
                }
            }
            return Change(url: url, newName: ext.isEmpty ? newStem : "\(newStem).\(ext)")
        }

        let renamedSources = Set(urls.map(\.standardizedFileURL))
        var seen: [String: Int] = [:]
        // Case-insensitive, as the default macOS filesystems are.
        for change in changes { seen[change.newName.lowercased(), default: 0] += 1 }
        for index in changes.indices {
            let change = changes[index]
            if (try? FileOperationError.validate(fileName: change.newName)) == nil {
                changes[index].problem = String(localized: "Not a valid name")
            } else if seen[change.newName.lowercased(), default: 0] > 1 {
                changes[index].problem = String(localized: "Same name as another item in this batch")
            } else if !change.isUnchanged {
                let destination = change.url.deletingLastPathComponent().appendingPathComponent(change.newName)
                if FileManager.default.fileExists(atPath: destination.path),
                   !renamedSources.contains(destination.standardizedFileURL) {
                    changes[index].problem = String(localized: "An item with this name already exists")
                }
            }
        }
        return changes
    }

    /// Applies a plan that has no problems. Items move through temporary names
    /// first, so a batch that swaps or shifts names cannot overwrite itself.
    /// Returns the failures; on failure, items already processed keep their new names.
    static func apply(_ changes: [Change]) -> [String] {
        applyRecording(changes).failures
    }

    /// Like `apply`, also returning the changes that took effect.
    static func applyRecording(_ changes: [Change]) -> (renamed: [Change], failures: [String]) {
        let pending = changes.filter { !$0.isUnchanged }
        guard pending.allSatisfy({ $0.problem == nil }) else {
            return ([], [String(localized: "Resolve the name conflicts before renaming.")])
        }
        var renamed: [Change] = []
        let fm = FileManager.default
        var failures: [String] = []
        var staged: [(temporary: URL, change: Change)] = []
        for change in pending {
            let temporary = change.url.deletingLastPathComponent()
                .appendingPathComponent(".winfinder-rename-" + UUID().uuidString)
            do {
                try fm.moveItem(at: change.url, to: temporary)
                staged.append((temporary, change))
            } catch {
                failures.append("\(change.url.path): \(error.localizedDescription)")
            }
        }
        for (temporary, change) in staged {
            let destination = change.url.deletingLastPathComponent().appendingPathComponent(change.newName)
            do {
                try fm.moveItem(at: temporary, to: destination)
                renamed.append(change)
            } catch {
                failures.append("\(change.url.path): \(error.localizedDescription)")
                // Put it back under its original name rather than leave a hidden temp file.
                do { try fm.moveItem(at: temporary, to: change.url) }
                catch { failures.append("\(temporary.path): \(error.localizedDescription)") }
            }
        }
        return (renamed, failures)
    }
}
