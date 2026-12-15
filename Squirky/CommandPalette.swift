import AppKit

struct DeskPaletteAction {
    let id: String
    let title: String
    let detail: String
    let keywords: [String]
    let perform: () -> Void

    static func matching(_ actions: [Self], query: String) -> [Self] {
        func normalized(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
        }
        let phrase = normalized(query).trimmingCharacters(in: .whitespacesAndNewlines)
        let terms = phrase.split(whereSeparator: { $0.isWhitespace })
        guard !terms.isEmpty else { return actions }

        return actions.enumerated().compactMap { index, action -> (action: Self, score: Int, index: Int)? in
            let title = normalized(action.title)
            let synonyms = normalized(action.keywords.joined(separator: " "))
            let detail = normalized(action.detail)
            var score = title == phrase ? 100 : title.hasPrefix(phrase) ? 50 : 0
            for term in terms {
                if title.contains(term) { score += 8 }
                else if synonyms.contains(term) { score += 4 }
                else if detail.contains(term) { score += 1 }
                else { return nil }
            }
            return (action, score, index)
        }.sorted { lhs, rhs in
            lhs.score == rhs.score ? lhs.index < rhs.index : lhs.score > rhs.score
        }.map(\.action)
    }
}

private final class DeskCommandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var handleKey: ((UInt16) -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
           (firstResponder as? NSTextView)?.hasMarkedText() != true,
           [36, 76, 53, 125, 126].contains(event.keyCode), let handleKey {
            // Holding Return must never dispatch the same command a second time.
            if !event.isARepeat || event.keyCode == 125 || event.keyCode == 126 {
                handleKey(event.keyCode)
            }
            return
        }
        super.sendEvent(event)
    }
}

final class DeskCommandPalette: NSObject, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    static let shared = DeskCommandPalette()

    private let search = NSSearchField()
    private let table = NSTableView()
    private let emptyLabel = NSTextField(labelWithString: "No matching commands")
    private var actions: [DeskPaletteAction] = []
    private var results: [DeskPaletteAction] = []
    private lazy var panel = makePanel()

    func show(actions: [DeskPaletteAction]) {
        self.actions = actions
        search.stringValue = ""
        let panel = self.panel
        reload()
        let screens = NSScreen.screens
        if let screen = screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            let size = NSSize(width: min(540, visible.width), height: min(370, visible.height))
            let frame = NSRect(x: visible.midX - size.width / 2,
                               y: visible.minY + (visible.height - size.height) * 0.65,
                               width: size.width, height: size.height)
            panel.setFrame(frame.integral, display: false)
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(search)
        search.selectText(nil)
    }

    private func makePanel() -> DeskCommandPanel {
        let panel = DeskCommandPanel(contentRect: NSRect(x: 0, y: 0, width: 540, height: 370),
                                     styleMask: [.titled, .closable, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
        panel.title = "Squirky Commands"
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.level = .floating
        panel.delegate = self
        panel.handleKey = { [weak self] key in
            guard let self else { return }
            switch key {
            case 36, 76: self.run(row: self.table.selectedRow)
            case 53: self.dismiss()
            case 125: self.moveSelection(1)
            case 126: self.moveSelection(-1)
            default: break
            }
        }

        let content = NSView()
        panel.contentView = content
        search.placeholderString = "Search commands"
        search.setAccessibilityLabel("Search commands")
        search.controlSize = .large
        search.font = .systemFont(ofSize: 16)
        search.delegate = self

        let column = NSTableColumn(identifier: .init("command"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.style = .inset
        table.rowHeight = 45
        table.allowsMultipleSelection = false
        table.allowsTypeSelect = false
        table.setAccessibilityLabel("Matching commands")
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clickedRow)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table
        scroll.drawsBackground = false
        emptyLabel.textColor = .secondaryLabelColor

        for view in [search as NSView, scroll, emptyLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            search.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            search.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            search.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 8),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -6),
            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor)
        ])
        panel.initialFirstResponder = search
        return panel
    }

    func controlTextDidChange(_ notification: Notification) { reload() }

    private func reload() {
        results = DeskPaletteAction.matching(actions, query: search.stringValue)
        table.reloadData()
        emptyLabel.isHidden = !results.isEmpty
        if !results.isEmpty { select(row: 0) }
    }

    private func select(row: Int) {
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    private func moveSelection(_ delta: Int) {
        guard !results.isEmpty else { return }
        select(row: min(max(0, table.selectedRow + delta), results.count - 1))
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard results.indices.contains(row) else { return nil }
        let action = results[row]
        let item = NSTableCellView()
        let title = NSTextField(labelWithString: action.title)
        title.font = .systemFont(ofSize: 13, weight: .medium)
        let detail = NSTextField(labelWithString: action.detail)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        for label in [title, detail] {
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false
            item.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: item.leadingAnchor, constant: 6),
                label.trailingAnchor.constraint(equalTo: item.trailingAnchor, constant: -6)
            ])
        }
        item.textField = title
        title.bottomAnchor.constraint(equalTo: item.centerYAnchor).isActive = true
        detail.topAnchor.constraint(equalTo: item.centerYAnchor, constant: 1).isActive = true
        item.setAccessibilityLabel(action.title)
        item.setAccessibilityHelp(action.detail)
        return item
    }

    @objc private func clickedRow() { run(row: table.clickedRow) }

    private func run(row: Int) {
        guard panel.isVisible, results.indices.contains(row) else { return }
        let action = results[row]
        dismiss()
        DispatchQueue.main.async { action.perform() }
    }

    private func dismiss() { panel.orderOut(nil) }

    func windowDidResignKey(_ notification: Notification) {
        // Delay until AppKit has finished transferring key status.
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.panel.isKeyWindow else { return }
            self.dismiss()
        }
    }
}
