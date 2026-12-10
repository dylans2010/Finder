import SwiftUI

/// The intelligence sheets a browser window can show, one at a time.
enum IntelligenceSheet: String, Identifiable {
    case naturalLanguageSearch, suggestNames, describeFolder, history
    var id: String { rawValue }
}

extension BrowserSession {
    var intelligenceHistory: IntelligenceHistory { .shared }
}

struct IntelligenceSheetView: View {
    let session: BrowserSession
    let sheet: IntelligenceSheet

    var body: some View {
        switch sheet {
        case .naturalLanguageSearch: NaturalLanguageSearchView(session: session)
        case .suggestNames: SuggestNamesView(session: session)
        case .describeFolder: FolderReportView(session: session)
        case .history: IntelligenceHistoryView(history: session.intelligenceHistory)
        }
    }
}

/// Shown in place of a model feature when the model cannot run.
struct IntelligenceUnavailableLabel: View {
    let reason: String

    var body: some View {
        Label(reason, systemImage: "info.circle")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
