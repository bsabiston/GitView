import AppKit
import SwiftUI

struct FileTableView: NSViewRepresentable {
    let files: [RepositoryFile]
    let selectedFile: RepositoryFile?
    let revision: Int
    let onSelect: (RepositoryFile) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelect: onSelect)
    }

    func makeNSView(context: Context) -> FileTableScrollView {
        let scrollView = FileTableScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let tableView = NSTableView()
        tableView.headerView = nil
        tableView.rowHeight = 44
        tableView.intercellSpacing = NSSize(width: 0, height: 1)
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.style = .sourceList
        tableView.allowsMultipleSelection = false
        tableView.allowsEmptySelection = true
        tableView.dataSource = context.coordinator
        tableView.delegate = context.coordinator
        tableView.target = context.coordinator
        tableView.doubleAction = #selector(Coordinator.doubleClicked(_:))

        let column = NSTableColumn(identifier: Coordinator.columnIdentifier)
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle

        scrollView.tableView = tableView
        scrollView.documentView = tableView
        return scrollView
    }

    func updateNSView(_ scrollView: FileTableScrollView, context: Context) {
        context.coordinator.onSelect = onSelect

        if context.coordinator.revision != revision {
            context.coordinator.files = files
            context.coordinator.revision = revision
            scrollView.tableView.reloadData()
        }

        context.coordinator.select(selectedFile, in: scrollView.tableView)
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        static let columnIdentifier = NSUserInterfaceItemIdentifier("file")
        static let cellIdentifier = NSUserInterfaceItemIdentifier("fileCell")

        var files: [RepositoryFile] = []
        var revision = -1
        var onSelect: (RepositoryFile) -> Void
        private var isUpdatingSelection = false

        init(onSelect: @escaping (RepositoryFile) -> Void) {
            self.onSelect = onSelect
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            files.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row < files.count else { return nil }

            let cell = tableView.makeView(withIdentifier: Self.cellIdentifier, owner: self) as? FileTableCell
                ?? FileTableCell(identifier: Self.cellIdentifier)
            cell.configure(with: files[row])
            return cell
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isUpdatingSelection,
                  let tableView = notification.object as? NSTableView,
                  tableView.selectedRow >= 0,
                  tableView.selectedRow < files.count
            else {
                return
            }

            onSelect(files[tableView.selectedRow])
        }

        @objc func doubleClicked(_ sender: NSTableView) {
            guard sender.clickedRow >= 0, sender.clickedRow < files.count else { return }
            onSelect(files[sender.clickedRow])
        }

        func select(_ selectedFile: RepositoryFile?, in tableView: NSTableView) {
            let selectedPath = selectedFile?.path
            let currentRow = tableView.selectedRow
            if currentRow >= 0, currentRow < files.count, files[currentRow].path == selectedPath {
                return
            }

            isUpdatingSelection = true
            defer { isUpdatingSelection = false }

            guard let selectedPath,
                  let row = files.firstIndex(where: { $0.path == selectedPath })
            else {
                tableView.deselectAll(nil)
                return
            }

            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
    }
}

final class FileTableScrollView: NSScrollView {
    var tableView: NSTableView!

    override func layout() {
        super.layout()
        tableView.tableColumns.first?.width = contentView.bounds.width
    }
}

private final class FileTableCell: NSTableCellView {
    private let nameField = NSTextField(labelWithString: "")
    private let parentField = NSTextField(labelWithString: "")

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier

        nameField.font = .systemFont(ofSize: NSFont.systemFontSize)
        nameField.lineBreakMode = .byTruncatingMiddle
        nameField.translatesAutoresizingMaskIntoConstraints = false

        parentField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        parentField.textColor = .secondaryLabelColor
        parentField.lineBreakMode = .byTruncatingMiddle
        parentField.translatesAutoresizingMaskIntoConstraints = false

        let stackView = NSStackView(views: [nameField, parentField])
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 2
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stackView.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameField.widthAnchor.constraint(equalTo: stackView.widthAnchor),
            parentField.widthAnchor.constraint(equalTo: stackView.widthAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with file: RepositoryFile) {
        nameField.stringValue = file.name
        parentField.stringValue = file.parent
        parentField.isHidden = file.parent.isEmpty
    }
}
