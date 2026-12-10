import AppKit

/// How the file browser presents the current folder.
enum BrowserViewMode: String, CaseIterable, Identifiable {
    case list, icons, columns, gallery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .list: String(localized: "as List")
        case .icons: String(localized: "as Icons")
        case .columns: String(localized: "as Columns")
        case .gallery: String(localized: "as Gallery")
        }
    }

    var symbol: String {
        switch self {
        case .list: "list.bullet"
        case .icons: "square.grid.2x2"
        case .columns: "rectangle.split.3x1"
        case .gallery: "squares.below.rectangle"
        }
    }

    /// The mode new windows start in (Settings ▸ Appearance).
    static var preferred: BrowserViewMode {
        UserDefaults.standard.string(forKey: PreferenceKey.defaultViewMode).flatMap(BrowserViewMode.init(rawValue:)) ?? .list
    }
}

/// The app-wide appearance override (Settings ▸ Appearance).
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: String(localized: "Match System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }

    static var current: AppAppearance {
        UserDefaults.standard.string(forKey: PreferenceKey.appearance).flatMap(AppAppearance.init(rawValue:)) ?? .system
    }

    /// Applies the override to the whole app; `.system` removes it.
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
