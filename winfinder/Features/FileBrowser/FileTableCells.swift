import AppKit

extension NSUserInterfaceItemIdentifier {
    static let nameColumn = NSUserInterfaceItemIdentifier(FileSort.Key.name.rawValue)
    static let dateColumn = NSUserInterfaceItemIdentifier(FileSort.Key.dateModified.rawValue)
    static let sizeColumn = NSUserInterfaceItemIdentifier(FileSort.Key.size.rawValue)
    static let kindColumn = NSUserInterfaceItemIdentifier(FileSort.Key.kind.rawValue)
}

/// Icon, name and (for search results) the containing folder.
final class FileNameCellView: NSTableCellView {
    private let detailField = NSTextField(labelWithString: "")
    /// Active when there is no detail text: the name fills the cell.
    private var nameOnlyConstraints: [NSLayoutConstraint] = []
    /// Active when the detail text is shown after the name.
    private var detailConstraints: [NSLayoutConstraint] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let icon = NSImageView()
        icon.imageScaling = .scaleProportionallyUpOrDown
        let name = NSTextField(labelWithString: "")
        name.lineBreakMode = .byTruncatingMiddle
        name.cell?.usesSingleLineMode = true
        name.cell?.isScrollable = true
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detailField.textColor = .tertiaryLabelColor
        detailField.font = .preferredFont(forTextStyle: .subheadline)
        detailField.lineBreakMode = .byTruncatingHead
        detailField.setContentCompressionResistancePriority(.init(100), for: .horizontal)
        detailField.setContentHuggingPriority(.init(100), for: .horizontal)

        for view in [icon, name, detailField] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        imageView = icon
        textField = name
        nameOnlyConstraints = [name.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2)]
        detailConstraints = [
            detailField.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: 8),
            detailField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
        ]
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            name.centerYAnchor.constraint(equalTo: centerYAnchor),
            name.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2),
            detailField.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(with item: FileItem, icon: NSImage) {
        imageView?.image = icon
        textField?.stringValue = item.displayName
        detailField.stringValue = item.relativePath ?? ""
        let showsDetail = item.relativePath != nil
        detailField.isHidden = !showsDetail
        // The two layouts contradict each other, so only one set is ever active.
        NSLayoutConstraint.deactivate(showsDetail ? nameOnlyConstraints : detailConstraints)
        NSLayoutConstraint.activate(showsDetail ? detailConstraints : nameOnlyConstraints)
        setAccessibilityLabel(item.displayName)
    }
}

/// A single line of secondary text (date, size).
final class FileDetailCellView: NSTableCellView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let label = NSTextField(labelWithString: "")
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
