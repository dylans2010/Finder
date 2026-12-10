import SwiftUI

/// Presents whichever Folder Tools sheet the session asked for.
struct FolderToolsSheetView: View {
    let session: BrowserSession
    let sheet: FolderToolsSheet

    var body: some View {
        switch sheet {
        case .customize(let url): FolderCustomizationView(session: session, folder: url)
        case .find(let url): FindInFolderView(session: session, folder: url)
        case .copyStructure(let url): CopyFolderStructureView(session: session, source: url)
        case .createStructure(let url): CreateFolderStructureView(session: session, base: url)
        }
    }
}

extension FolderColor {
    var color: Color {
        switch self {
        case .red: Color(nsColor: .systemRed)
        case .orange: Color(nsColor: .systemOrange)
        case .yellow: Color(nsColor: .systemYellow)
        case .green: Color(nsColor: .systemGreen)
        case .mint: Color(nsColor: .systemMint)
        case .teal: Color(nsColor: .systemTeal)
        case .cyan: Color(nsColor: .systemCyan)
        case .blue: Color(nsColor: .systemBlue)
        case .indigo: Color(nsColor: .systemIndigo)
        case .purple: Color(nsColor: .systemPurple)
        case .pink: Color(nsColor: .systemPink)
        case .brown: Color(nsColor: .systemBrown)
        case .gray: Color(nsColor: .systemGray)
        }
    }

    var title: String {
        switch self {
        case .red: String(localized: "Red")
        case .orange: String(localized: "Orange")
        case .yellow: String(localized: "Yellow")
        case .green: String(localized: "Green")
        case .mint: String(localized: "Mint")
        case .teal: String(localized: "Teal")
        case .cyan: String(localized: "Cyan")
        case .blue: String(localized: "Blue")
        case .indigo: String(localized: "Indigo")
        case .purple: String(localized: "Purple")
        case .pink: String(localized: "Pink")
        case .brown: String(localized: "Brown")
        case .gray: String(localized: "Gray")
        }
    }
}

extension FileSort.Key {
    /// Named for this section to avoid clashing with other features.
    var folderToolsTitle: String {
        switch self {
        case .name: String(localized: "Name")
        case .dateModified: String(localized: "Date Modified")
        case .size: String(localized: "Size")
        case .kind: String(localized: "Kind")
        }
    }
}
