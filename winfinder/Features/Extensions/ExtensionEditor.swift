import SwiftUI
import UniformTypeIdentifiers

// MARK: - Editable menu tree

/// One row of the submenu editor.
@Observable
final class WFMenuNode: Identifiable {
    enum NodeType: CaseIterable {
        case command, separator, submenu

        var title: String {
            switch self {
            case .command: String(localized: "Command")
            case .separator: String(localized: "Separator")
            case .submenu: String(localized: "Submenu")
            }
        }

        var symbol: String {
            switch self {
            case .command: "terminal"
            case .separator: "minus"
            case .submenu: "list.triangle"
            }
        }
    }

    let id = UUID()
    var type: NodeType
    var name = ""
    var command = ""
    var children: [WFMenuNode] = []
    var iconURL: URL?

    init(type: NodeType = .command) {
        self.type = type
    }

    init?(item: ExtensionManifest.Item) {
        if item.separator == true {
            type = .separator
            return
        }
        guard let name = item.name else { return nil }
        self.name = name
        iconURL = item.icon.map { URL(fileURLWithPath: $0) }
        if let submenu = item.submenu {
            type = .submenu
            children = submenu.compactMap { WFMenuNode(item: $0) }
        } else {
            type = .command
            command = item.command ?? ""
        }
    }

    /// Nil for rows that are not complete enough to save.
    var manifestItem: ExtensionManifest.Item? {
        switch type {
        case .separator:
            return .init(separator: true)
        case .command:
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return .init(name: name, icon: iconURL?.path, command: command)
        case .submenu:
            guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return .init(name: name, icon: iconURL?.path, submenu: children.compactMap(\.manifestItem))
        }
    }
}

private struct MenuTreeEditor: View {
    @Binding var nodes: [WFMenuNode]
    var depth = 0

    var body: some View {
        ForEach(nodes) { node in
            MenuNodeRow(node: node, depth: depth) {
                nodes.removeAll { $0.id == node.id }
            }
            if node.type == .submenu {
                MenuTreeEditor(nodes: Bindable(node).children, depth: depth + 1)
            }
        }
        .onMove { nodes.move(fromOffsets: $0, toOffset: $1) }
    }
}

private struct MenuNodeRow: View {
    @Bindable var node: WFMenuNode
    let depth: Int
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Picker(String(localized: "Action type"), selection: $node.type) {
                ForEach(WFMenuNode.NodeType.allCases, id: \.self) { type in
                    Label(type.title, systemImage: type.symbol).tag(type)
                }
            }
            .labelsHidden()
            .fixedSize()

            switch node.type {
            case .separator:
                Divider()
            case .command:
                TextField(String(localized: "Item name"), text: $node.name)
                    .frame(width: 110)
                TextField(String(localized: "Command {file}"), text: $node.command)
                    .font(.system(.body, design: .monospaced))
                iconButton
            case .submenu:
                TextField(String(localized: "Submenu name"), text: $node.name)
                iconButton
            }

            if node.type == .submenu {
                Button(String(localized: "Add child item"), systemImage: "plus.circle") {
                    node.children.append(WFMenuNode())
                }
                .help(String(localized: "Add child item"))
            }
            Button(String(localized: "Remove"), systemImage: "minus.circle", role: .destructive, action: onDelete)
                .help(String(localized: "Remove"))
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .textFieldStyle(.roundedBorder)
        .padding(.leading, CGFloat(depth) * 18)
    }

    @ViewBuilder
    private var iconButton: some View {
        if let url = node.iconURL, let image = NSImage(contentsOf: url) {
            Button { chooseIcon() } label: {
                Image(nsImage: image).resizable().scaledToFit().frame(width: 16, height: 16)
            }
            .help(String(localized: "Change icon"))
            .accessibilityLabel(String(localized: "Change icon"))
            Button(String(localized: "Remove icon"), systemImage: "xmark.circle") { node.iconURL = nil }
                .help(String(localized: "Remove icon"))
        } else {
            Button(String(localized: "Choose icon"), systemImage: "photo") { chooseIcon() }
                .help(String(localized: "Choose icon"))
        }
    }

    private func chooseIcon() {
        if let url = IconPicker.chooseIcon(allowing: [.png]) { node.iconURL = url }
    }
}

private enum IconPicker {
    static func chooseIcon(allowing types: [UTType]) -> URL? {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose Icon")
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}

// MARK: - Editor sheet

/// Creates a new extension, or edits `entry`.
struct ExtensionEditor: View {
    let entry: ExtensionEntry?
    @Environment(ExtensionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var extensionsText = "*"
    @State private var contexts: Set<WFActionContext> = [.file, .folder]
    @State private var isSubmenu = false
    @State private var command = ""
    @State private var submenuNodes: [WFMenuNode] = []
    @State private var iconURL: URL?
    @State private var errorMessage: String?

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && (isSubmenu || !command.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        Form {
            Section {
                TextField(String(localized: "Name"), text: $name, prompt: Text("E.g. Open with TextEdit"))
                TextField(String(localized: "Extensions"), text: $extensionsText, prompt: Text("pdf, txt, * (all)"))
                LabeledContent(String(localized: "Context")) {
                    HStack(spacing: 12) {
                        contextToggle(String(localized: "File"), .file)
                        contextToggle(String(localized: "Folder"), .folder)
                        contextToggle(String(localized: "Background"), .background)
                    }
                }
                LabeledContent(String(localized: "Icon")) {
                    HStack(spacing: 8) {
                        if let iconURL, let image = NSImage(contentsOf: iconURL) {
                            Image(nsImage: image).resizable().scaledToFit().frame(width: 20, height: 20)
                            Text(iconURL.lastPathComponent).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Button(String(localized: "Choose…")) {
                            if let url = IconPicker.chooseIcon(allowing: [.png, .jpeg, .tiff, .bmp]) { iconURL = url }
                        }
                        if iconURL != nil { Button(String(localized: "Remove")) { iconURL = nil } }
                    }
                }
            }

            Section {
                Picker(String(localized: "Action type"), selection: $isSubmenu) {
                    Text("Command").tag(false)
                    Text("Submenu").tag(true)
                }
                .pickerStyle(.segmented)
                .onChange(of: isSubmenu) { _, isSubmenu in
                    if isSubmenu && submenuNodes.isEmpty { submenuNodes = [WFMenuNode()] }
                }
                if isSubmenu {
                    List {
                        MenuTreeEditor(nodes: $submenuNodes)
                    }
                    .frame(height: 180)
                    Button(String(localized: "Add item"), systemImage: "plus") { submenuNodes.append(WFMenuNode()) }
                } else {
                    TextField(String(localized: "Command"), text: $command, prompt: Text(verbatim: "open -a TextEdit {file}"))
                        .font(.system(.body, design: .monospaced))
                }
            } header: {
                if isSubmenu { Text("Menu items") }
            } footer: {
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .navigationTitle(entry == nil ? String(localized: "New Extension") : String(localized: "Edit Extension"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(String(localized: "Cancel")) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(entry == nil ? String(localized: "Create") : String(localized: "Save"), action: save)
                    .disabled(!canSave)
            }
        }
        .onAppear(perform: load)
    }

    private func contextToggle(_ title: String, _ context: WFActionContext) -> some View {
        Toggle(title, isOn: Binding(
            get: { contexts.contains(context) },
            set: { isOn in
                if isOn { contexts.insert(context) } else { contexts.remove(context) }
            }
        ))
    }

    private func load() {
        guard let entry, let manifest = entry.manifest else { return }
        name = manifest.name
        extensionsText = manifest.extensions.joined(separator: ", ")
        if let context = manifest.context {
            contexts = Set(context.compactMap(WFActionContext.init(rawValue:)))
        }
        if let submenu = manifest.submenu, manifest.command == nil {
            submenuNodes = submenu.compactMap { WFMenuNode(item: $0) }
            isSubmenu = true
        } else {
            command = manifest.command ?? ""
        }
        if let iconURL = entry.siblingIconURL, FileManager.default.fileExists(atPath: iconURL.path) {
            self.iconURL = iconURL
        }
    }

    private func save() {
        guard !contexts.isEmpty else {
            errorMessage = String(localized: "Select at least one context.")
            return
        }
        let extensions = extensionsText.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
        var manifest = ExtensionManifest(
            name: name.trimmingCharacters(in: .whitespaces),
            extensions: extensions.isEmpty ? ["*"] : extensions,
            context: contexts.map(\.rawValue).sorted(),
            icon: entry?.manifest?.icon
        )
        if isSubmenu {
            manifest.submenu = submenuNodes.compactMap(\.manifestItem)
        } else {
            manifest.command = command.trimmingCharacters(in: .whitespaces)
        }
        do {
            if let entry {
                try store.update(entry, with: manifest, iconURL: iconURL)
            } else {
                try store.create(manifest, iconURL: iconURL)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
