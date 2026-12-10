import Quartz
import SwiftUI

/// A live Quick Look preview of one file. `QLPreviewView` loads and streams the
/// content itself, so large files are never read into memory here.
struct QuickLookPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .compact) ?? QLPreviewView()
        view.autostarts = false
        view.shouldCloseWithWindow = false
        view.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        if (view.previewItem as? NSURL) as URL? != url {
            view.previewItem = url as NSURL
        }
    }

    static func dismantleNSView(_ view: QLPreviewView, coordinator: ()) {
        view.close()
    }
}

/// The Preview section: a Quick Look preview that can be turned off, with the
/// text excerpt as the fallback.
struct PreviewSection: View {
    let url: URL
    let textPreview: String?
    @AppStorage(PreferenceKey.inspectionShowsQuickLook) private var showsQuickLook = true

    var body: some View {
        CollapsibleSection(.preview) {
            Toggle(String(localized: "Quick Look"), isOn: $showsQuickLook)
            if showsQuickLook {
                QuickLookPreview(url: url)
                    .frame(height: 220)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(Text("Preview of \(url.lastPathComponent)"))
            } else if let textPreview {
                Text(textPreview)
                    .font(.caption.monospaced())
                    .lineLimit(12)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
