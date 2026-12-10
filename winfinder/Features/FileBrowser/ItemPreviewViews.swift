import OSLog
import SwiftUI

/// A Quick Look thumbnail of one item at a large size, with its icon until (or
/// unless) a thumbnail is available.
struct ItemThumbnail: View {
    let item: FileItem
    let size: CGFloat
    @State private var thumbnail: NSImage?

    var body: some View {
        Image(nsImage: thumbnail ?? ThumbnailCache.shared.cached(for: item, size: size) ?? FileIconProvider.shared.icon(for: item))
            .resizable()
            .scaledToFit()
            .frame(maxWidth: size, maxHeight: size)
            .task(id: ItemThumbnailKey(item: item, size: size)) {
                thumbnail = nil
                guard !item.isDirectory else { return }
                thumbnail = await ThumbnailCache.shared.thumbnail(for: item, size: size)
            }
            .accessibilityHidden(true)
    }
}

private struct ItemThumbnailKey: Hashable {
    let item: FileItem
    let size: CGFloat
}

/// Name, kind, size, modification date and (for images) pixel dimensions, read
/// off the main actor.
struct ItemDetailsSummary: View {
    let item: FileItem
    var alignment: HorizontalAlignment = .center
    @State private var details: FileDetails?

    var body: some View {
        VStack(alignment: alignment, spacing: 6) {
            Text(item.displayName)
                .font(.headline)
                .lineLimit(3)
                .multilineTextAlignment(alignment == .center ? .center : .leading)
                .textSelection(.enabled)
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 3) {
                row(String(localized: "Kind"), current?.kind ?? (item.isDirectory ? String(localized: "Folder") : nil))
                if !item.isDirectory {
                    row(String(localized: "Size"), ByteCountFormatter.string(fromByteCount: current?.size ?? item.size, countStyle: .file))
                }
                row(String(localized: "Modified"), (current?.modified ?? item.modificationDate).formatted(date: .abbreviated, time: .shortened))
                if let pixels = current?.imagePixelSize {
                    row(String(localized: "Dimensions"), "\(Int(pixels.width)) × \(Int(pixels.height))")
                }
            }
            .font(.callout)
        }
        .task(id: item) {
            do { details = try await FileDetails.load(item.url) }
            catch {
                details = nil
                Log.fileSystem.error("Could not read details of \(item.url.path, privacy: .private): \(error.localizedDescription)")
            }
        }
    }

    /// Details loaded for a previous item are not shown for this one.
    private var current: FileDetails? {
        details?.url == item.url ? details : nil
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String?) -> some View {
        if let value {
            GridRow {
                Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                Text(value).textSelection(.enabled)
            }
        }
    }
}
