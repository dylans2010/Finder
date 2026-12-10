import AppKit
import SwiftUI

/// Finder's colors for its standard label names ("Red", "Blue", …).
enum TagColors {
    /// The color of a standard label, matched case-insensitively. Index 0 of the
    /// system lists is "None", which has no color.
    static func color(for tag: String, labels: [String], colors: [NSColor]) -> NSColor? {
        guard let index = labels.firstIndex(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }),
              index > 0, index < colors.count else { return nil }
        return colors[index]
    }

    static func color(for tag: String) -> NSColor? {
        color(for: tag, labels: NSWorkspace.shared.fileLabels, colors: NSWorkspace.shared.fileLabelColors)
    }
}

/// The item's tags as a comma-separated field, applied on Return.
struct TagEditorRow: View {
    let url: URL
    let tags: [String]
    /// Called after the tags were written, or with the error that prevented it.
    let onChange: (Error?) -> Void
    @State private var text = ""

    var body: some View {
        LabeledContent(String(localized: "Tags")) {
            VStack(alignment: .trailing, spacing: 4) {
                TextField(String(localized: "Tags"), text: $text, prompt: Text("Add tags"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .onSubmit(apply)
                if !tags.isEmpty {
                    TagChips(tags: tags)
                }
            }
        }
        .help(String(localized: "Separate tags with commas. Press Return to apply."))
        .onAppear { text = tags.joined(separator: ", ") }
        .onChange(of: tags) { _, tags in text = tags.joined(separator: ", ") }
    }

    private func apply() {
        let newTags = FileTags.parse(text)
        guard newTags != tags else { return }
        let url = url
        Task {
            do {
                try await FileFlags.setTags(newTags, on: url)
                onChange(nil)
            } catch {
                text = tags.joined(separator: ", ")
                onChange(error)
            }
        }
    }
}

/// Tag names, each with its Finder color dot when it has one.
struct TagChips: View {
    let tags: [String]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(tags, id: \.self) { tag in
                HStack(spacing: 3) {
                    if let color = TagColors.color(for: tag) {
                        Circle().fill(Color(nsColor: color)).frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                    }
                    Text(tag).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .lineLimit(1)
    }
}
