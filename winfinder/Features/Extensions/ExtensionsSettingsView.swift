import SwiftUI

/// The Extensions tab of Settings: enable, review and trust, edit and remove extensions.
struct ExtensionsSettingsView: View {
    @Environment(ExtensionStore.self) private var store
    @State private var isCreating = false
    @State private var editTarget: ExtensionEntry?
    @State private var reviewTarget: ExtensionEntry?
    @State private var deleteTarget: ExtensionEntry?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            if store.entries.isEmpty {
                ContentUnavailableView(String(localized: "No extensions"), systemImage: "puzzlepiece.extension",
                                       description: Text("Add JSON files to\n~/.config/winfinder/actions/"))
            } else {
                List(store.entries) { entry in
                    row(for: entry)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
            Divider()
            HStack {
                Button(String(localized: "New Extension"), systemImage: "plus") { isCreating = true }
                Spacer()
                Button(String(localized: "Open Folder"), systemImage: "folder") { NSWorkspace.shared.open(store.directory) }
            }
            .padding(12)
        }
        .frame(height: 380)
        .sheet(isPresented: $isCreating) { ExtensionEditor(entry: nil) }
        .sheet(item: $editTarget) { ExtensionEditor(entry: $0) }
        .sheet(item: $reviewTarget) { ExtensionReviewSheet(entry: $0) }
        .confirmationDialog(
            String(format: String(localized: "Delete \"%@\"?"), deleteTarget?.displayName ?? ""),
            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
            titleVisibility: .visible, presenting: deleteTarget
        ) { entry in
            Button(String(localized: "Move to Trash"), role: .destructive) {
                perform { try store.remove(entry) }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        }
        .alert(String(localized: "Operation failed"), isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func row(for entry: ExtensionEntry) -> some View {
        HStack(spacing: 10) {
            Group {
                if let icon = entry.icon {
                    Image(nsImage: icon).resizable().scaledToFit()
                } else {
                    Image(systemName: "puzzlepiece.extension").foregroundStyle(.secondary)
                }
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.displayName)
                status(for: entry)
                    .font(.caption)
            }
            Spacer()
            if entry.manifest != nil, !entry.isTrusted {
                Button(String(localized: "Review…")) { reviewTarget = entry }
            }
            Toggle(String(localized: "Enabled"), isOn: Binding(
                get: { entry.isEnabled },
                set: { enabled in perform { try store.setEnabled(enabled, for: entry) } }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
            Menu {
                Button(String(localized: "Edit"), systemImage: "pencil") { editTarget = entry }
                    .disabled(entry.manifest == nil)
                if entry.isTrusted {
                    Button(String(localized: "Revoke Trust"), systemImage: "hand.raised") { store.revokeTrust(entry) }
                }
                Divider()
                Button(String(localized: "Delete"), systemImage: "trash", role: .destructive) { deleteTarget = entry }
            } label: {
                Label(String(localized: "More"), systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func status(for entry: ExtensionEntry) -> some View {
        if let problem = entry.problem {
            Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
        } else if !entry.isTrusted {
            Label(String(localized: "Needs approval before it can run"), systemImage: "hand.raised")
                .foregroundStyle(.orange)
        } else {
            Text(entry.isFolder ? String(localized: "Folder") : String(localized: "JSON File"))
                .foregroundStyle(.secondary)
        }
    }

    private func perform(_ operation: () throws -> Void) {
        do { try operation() }
        catch { errorMessage = error.localizedDescription }
    }
}

/// Shows exactly which shell commands an extension would run before it is trusted.
private struct ExtensionReviewSheet: View {
    let entry: ExtensionEntry
    @Environment(ExtensionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: String(localized: "Trust “%@”?"), entry.displayName))
                .font(.headline)
            Text("This extension runs the shell commands below with your user permissions. Trust it only if you know where it came from and what the commands do. If the file changes later, Win Finder will ask again.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text((entry.manifest?.allCommands ?? []).joined(separator: "\n"))
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(height: 160)
            .background(.quaternary, in: .rect(cornerRadius: 6))
            HStack {
                Spacer()
                Button(String(localized: "Cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Trust")) {
                    store.trust(entry)
                    dismiss()
                }
                .primaryActionButtonStyle()
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}
