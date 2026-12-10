import AppKit
import UniformTypeIdentifiers

/// Shared drag-and-drop policy: dragging moves; holding Command or Option copies.
enum FileDrop {
    static var copyModifierIsDown: Bool {
        !NSEvent.modifierFlags.intersection([.command, .option]).isEmpty
    }

    static func isCopy(_ info: NSDraggingInfo) -> Bool {
        let mask = info.draggingSourceOperationMask
        return copyModifierIsDown || !(mask.contains(.move) || mask.contains(.generic))
    }

    /// The operation to report to AppKit, restricted to what the source allows.
    static func operation(for info: NSDraggingInfo, copy: Bool) -> NSDragOperation {
        let mask = info.draggingSourceOperationMask
        if copy { return mask.contains(.copy) ? .copy : .generic }
        return mask.contains(.move) ? .move : .generic
    }

    /// Collects the file URLs carried by SwiftUI drop providers, in order.
    static func loadURLs(from providers: [NSItemProvider]) async -> [URL] {
        var urls: [URL] = []
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            let url: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
            }
            if let url, url.isFileURL { urls.append(url) }
        }
        return urls
    }
}
