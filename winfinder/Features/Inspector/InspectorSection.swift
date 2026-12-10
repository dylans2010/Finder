import SwiftUI

/// The collapsible sections of the inspector and Get Info. Expansion is remembered per section.
nonisolated enum InspectorSection: String, CaseIterable, Sendable {
    case general, contents, moreInfo, preview, permissions, checksum, intelligence

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .contents: String(localized: "Contents")
        case .moreInfo: String(localized: "More Info")
        case .preview: String(localized: "Preview")
        case .permissions: String(localized: "Permissions")
        case .checksum: String(localized: "Checksum")
        case .intelligence: String(localized: "Intelligence")
        }
    }

    var isExpandedByDefault: Bool { self == .general || self == .permissions }

    var preferenceKey: String { PreferenceKey.inspectionSectionExpandedPrefix + rawValue }

    func isExpanded(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: preferenceKey) as? Bool ?? isExpandedByDefault
    }

    func setExpanded(_ expanded: Bool, in defaults: UserDefaults) {
        defaults.set(expanded, forKey: preferenceKey)
    }
}

/// A form section that collapses, remembering its state in UserDefaults.
struct CollapsibleSection<Content: View>: View {
    private let section: InspectorSection
    private let content: Content
    @AppStorage private var isExpanded: Bool

    init(_ section: InspectorSection, @ViewBuilder content: () -> Content) {
        self.section = section
        self.content = content()
        _isExpanded = AppStorage(wrappedValue: section.isExpandedByDefault, section.preferenceKey)
    }

    var body: some View {
        Section(isExpanded: $isExpanded) {
            content
        } header: {
            Text(section.title)
        }
    }
}
