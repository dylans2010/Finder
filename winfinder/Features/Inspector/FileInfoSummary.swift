import Foundation

/// The plain-text form of the fields Get Info shows, for Copy Information.
enum FileInfoSummary {
    static func text(details: FileDetails, attributes: ExtendedAttributeInfo?, statistics: FolderStatistics?) -> String {
        var lines: [String] = [details.name]
        func add(_ label: String, _ value: String?) {
            if let value, !value.isEmpty { lines.append("\(label): \(value)") }
        }
        func date(_ value: Date?) -> String? { value?.formatted(date: .abbreviated, time: .shortened) }
        func bytes(_ value: Int64?) -> String? { value.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } }
        let yes = String(localized: "Yes"), no = String(localized: "No")

        add(String(localized: "Kind"), details.kind)
        add(String(localized: "Where"), details.url.deletingLastPathComponent().path)
        add(String(localized: "Size"), bytes(details.size))
        add(String(localized: "On Disk"), bytes(details.allocatedSize))
        add(String(localized: "Created"), date(details.created))
        add(String(localized: "Modified"), date(details.modified))
        add(String(localized: "Last Opened"), date(details.lastOpened))
        add(String(localized: "Type Identifier"), details.typeIdentifier)
        add(String(localized: "Tags"), details.tags.joined(separator: ", "))
        if details.isSymbolicLink { add(String(localized: "Link Target"), details.linkDestination) }
        if details.isAlias { add(String(localized: "Alias Target"), details.linkDestination) }
        if details.isPackage { add(String(localized: "Package"), yes) }
        add(String(localized: "Locked"), details.isLocked ? yes : no)
        add(String(localized: "Hidden"), details.isHidden ? yes : no)

        if let statistics {
            add(String(localized: "Files"), statistics.fileCount.formatted())
            add(String(localized: "Folders"), statistics.folderCount.formatted())
            add(String(localized: "Hidden Items"), statistics.hiddenCount.formatted())
            add(String(localized: "Empty Folders"), statistics.emptyFolderCount.formatted())
            add(String(localized: "Contents Size"), bytes(statistics.totalSize))
            add(String(localized: "Contents On Disk"), bytes(statistics.allocatedSize))
            add(String(localized: "Largest Files"), statistics.largestFiles
                .map { "\($0.url.lastPathComponent) (\(bytes($0.size) ?? ""))" }.joined(separator: ", "))
            add(String(localized: "File Types"), statistics.extensionCounts
                .map { "\(extensionLabel($0.pathExtension)) \($0.count)" }.joined(separator: ", "))
            add(String(localized: "Recently Modified"), statistics.recentItems
                .map(\.url.lastPathComponent).joined(separator: ", "))
        }

        if let size = details.imagePixelSize { add(String(localized: "Dimensions"), "\(Int(size.width)) × \(Int(size.height))") }
        add(String(localized: "Pages"), details.pdfPageCount?.formatted())
        for (key, value) in details.imageMetadata.sorted(by: { $0.key < $1.key }) { add(key, value) }
        for fact in details.mediaMetadata { add(fact.label, fact.value) }
        if let attributes {
            add(String(localized: "Where From"), attributes.whereFroms.joined(separator: ", "))
            if let quarantine = attributes.quarantine {
                add(String(localized: "Quarantined By"), quarantine.agent)
                add(String(localized: "Quarantined"), date(quarantine.date))
            }
            add(String(localized: "Extended Attributes"), attributes.names.joined(separator: ", "))
        }

        add(String(localized: "Owner"), details.owner)
        add(String(localized: "Group"), details.group)
        add(String(localized: "Mode"), details.permissionsDescription)
        add(String(localized: "Access Control"), details.accessControlList?.replacingOccurrences(of: "\n", with: "; "))
        return lines.joined(separator: "\n")
    }

    /// ".pdf", or "No Extension" for files without one.
    static func extensionLabel(_ pathExtension: String) -> String {
        pathExtension.isEmpty ? String(localized: "No Extension") : ".\(pathExtension)"
    }
}
