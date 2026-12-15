import AppKit
import UniformTypeIdentifiers

enum DeskScreenshotClipboard {
    private static var copiedPasteboardName: NSPasteboard.Name?
    private static var copiedChangeCount: Int?

    static func containsCopiedScreenshot(on pasteboard: NSPasteboard = .general) -> Bool {
        copiedPasteboardName == pasteboard.name && copiedChangeCount == pasteboard.changeCount
    }

    @discardableResult
    static func copyOriginal(_ image: CGImage, to pasteboard: NSPasteboard = .general) -> Bool {
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return false }
        return copyPNG(png, to: pasteboard)
    }

    @discardableResult
    static func copyPNG(_ png: Data, to pasteboard: NSPasteboard = .general) -> Bool {
        guard let bitmap = NSBitmapImageRep(data: png) else { return false }
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        // Some native paste targets request TIFF rather than PNG.
        if let tiff = bitmap.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else { return false }
        copiedPasteboardName = pasteboard.name
        copiedChangeCount = pasteboard.changeCount
        return true
    }
}

/// Squirky editor shell around Macshot's unmodified annotation model and renderer.
/// Annotation coordinates follow Macshot/AppKit (bottom-left); comment coordinates
/// are stored from the top-left so they remain portable to review documents.
enum DeskScreenshotRenderer {
    static func image(document: DeskScreenshotDocument, includeComments: Bool = true) -> NSImage? {
        guard let pixels = document.image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels.width,
                  pixelsHigh: pixels.height, bitsPerSample: 8, samplesPerPixel: 4,
                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                  bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let bounds = NSRect(x: 0, y: 0, width: pixels.width, height: pixels.height)
        document.image.draw(in: bounds, from: .zero, operation: .copy, fraction: 1)
        document.annotations.forEach { $0.draw(in: context) }
        if includeComments {
            for (index, comment) in document.comments.enumerated() {
                drawPin(index: index + 1, point: NSPoint(x: comment.x, y: Double(pixels.height) - comment.y),
                        resolved: comment.resolved, radius: max(13, CGFloat(pixels.width) / 160))
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let result = NSImage(size: bounds.size)
        result.addRepresentation(bitmap)
        return result
    }

    static func png(document: DeskScreenshotDocument, includeComments: Bool = true) -> Data? {
        guard let image = image(document: document, includeComments: includeComments),
              let bitmap = image.representations.first as? NSBitmapImageRep else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }

    static func drawPin(index: Int, point: NSPoint, resolved: Bool, radius: CGFloat) {
        let rect = NSRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        (resolved ? NSColor.systemGreen : NSColor.systemOrange).setFill()
        NSBezierPath(ovalIn: rect).fill()
        NSColor.white.setStroke()
        let border = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
        border.lineWidth = 2
        border.stroke()
        let label = NSAttributedString(string: String(index), attributes: [
            .font: NSFont.boldSystemFont(ofSize: radius), .foregroundColor: NSColor.white
        ])
        let size = label.size()
        label.draw(at: NSPoint(x: point.x - size.width / 2, y: point.y - size.height / 2))
    }
}

/// A pin is a flattened snapshot. Keep it alive independently of the editor
/// so the original document can be saved and closed while the reference stays up.
@MainActor
private final class DeskScreenshotPins: NSObject, NSWindowDelegate {
    static let shared = DeskScreenshotPins()
    private var panels: [UUID: NSPanel] = [:]

    func show(_ image: NSImage, for id: UUID, title: String, on screen: NSScreen?) {
        let panel: NSPanel
        if let existing = panels[id] {
            panel = existing
        } else {
            let area = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
            let scale = min(1, min(area.width * 0.45 / image.size.width,
                                   area.height * 0.45 / image.size.height))
            let size = NSSize(width: max(100, image.size.width * scale),
                              height: max(60, image.size.height * scale))
            panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .utilityWindow],
                            backing: .buffered, defer: false)
            panel.identifier = NSUserInterfaceItemIdentifier("Squirky.Pin." + id.uuidString)
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            panel.isReleasedWhenClosed = false
            panel.isMovableByWindowBackground = true
            panel.contentMinSize = NSSize(width: 100, height: 60)
            panel.sharingType = .none
            let view = NSImageView()
            view.imageScaling = .scaleProportionallyUpOrDown
            view.imageAlignment = .alignCenter
            panel.contentView = view
            panel.setFrameTopLeftPoint(NSPoint(x: area.maxX - panel.frame.width - 16, y: area.maxY - 16))
            panel.delegate = self
            panels[id] = panel
        }
        panel.title = "Pinned — " + title
        (panel.contentView as? NSImageView)?.image = image
        panel.orderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel,
              let id = panels.first(where: { $0.value === panel })?.key else { return }
        panels.removeValue(forKey: id)
    }
}

final class DeskScreenshotEditor: NSWindowController, NSWindowDelegate {
    let captureDocument: DeskScreenshotDocument
    var onClose: (() -> Void)?
    private let onSave: (DeskScreenshotDocument) throws -> Void
    private let clipboard: NSPasteboard
    private let history = UndoManager()
    private let scroll = NSScrollView()
    private let commentsStack = NSStackView()
    private let titleField = NSTextField()
    private let status = NSTextField(labelWithString: "")
    private let zoomLabel = NSTextField(labelWithString: "100%")
    private let colorWell = NSColorWell()
    private let widthPicker = NSPopUpButton()
    private var toolButtons: [NSButton] = []
    private lazy var copyTextButton = button("Copy Text", #selector(copyText))
    private var textRequest: UUID?
    private var dirty = true
    private lazy var canvas = DeskScreenshotCanvas(document: captureDocument, owner: self)
    private var tool: AnnotationTool = .arrow
    private var commentTool = false

    init(document: DeskScreenshotDocument, clipboard: NSPasteboard = .general,
         onSave: @escaping (DeskScreenshotDocument) throws -> Void) {
        self.captureDocument = document
        self.clipboard = clipboard
        self.onSave = onSave
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 790),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        super.init(window: window)
        window.title = "Squirky — Screenshot editor"
        window.minSize = NSSize(width: 960, height: 620)
        window.isReleasedWhenClosed = false
        window.delegate = self
        configureWindow(window)
        window.center()
        DispatchQueue.main.async { [weak self] in self?.fit() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The library calls this after opening an existing saved capture.
    func markSaved() { dirty = false; window?.isDocumentEdited = false }

    /// Only the unedited, successfully copied image can close without a prompt.
    func markClipboardCopy() {
        dirty = false
        window?.isDocumentEdited = false
        status.stringValue = "Clipboard only. Choose Save editable to keep this image in your library."
    }

    private func configureWindow(_ window: NSWindow) {
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 10, right: 12)
        root.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        window.contentView = container
        container.addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: container.topAnchor),
            root.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            root.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])

        titleField.stringValue = captureDocument.title
        titleField.placeholderString = "Screenshot title"
        titleField.target = self; titleField.action = #selector(rename)
        titleField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        copyTextButton.toolTip = "Read text from the entire edited image, including visible annotations."
        let titleRow = row([titleField, button("Save editable", #selector(save), key: "s"),
                            button("Copy PNG", #selector(copyPNG), key: "c"), copyTextButton, button("Pin Screenshot", #selector(pinScreenshot)),
                            button("Export PNG…", #selector(exportPNG))])
        titleRow.heightAnchor.constraint(equalToConstant: 30).isActive = true
        root.addArrangedSubview(titleRow)

        let definitions: [(String, AnnotationTool?)] = [
            ("Select", .select), ("Arrow", .arrow), ("Box", .rectangle), ("Ellipse", .ellipse),
            ("Pen", .pencil), ("Marker", .marker), ("Text", .text), ("Step", .number),
            ("Redact", .filledRectangle), ("Comment", nil)
        ]
        for (index, definition) in definitions.enumerated() {
            let item = button(definition.0, #selector(chooseTool(_:)))
            item.tag = index
            item.setButtonType(.toggle)
            item.state = definition.1 == .arrow ? .on : .off
            item.toolTip = definition.0 == "Redact" ? "Draw an opaque black rectangle. Export PNG for a flattened redacted copy." : definition.0
            toolButtons.append(item)
        }
        root.addArrangedSubview(row(toolButtons))
        colorWell.color = .systemRed
        colorWell.widthAnchor.constraint(equalToConstant: 48).isActive = true
        widthPicker.addItems(withTitles: ["2 px", "4 px", "8 px", "16 px"])
        widthPicker.selectItem(at: 1)
        let controls = row([NSTextField(labelWithString: "Color"), colorWell,
                            NSTextField(labelWithString: "Stroke"), widthPicker,
                            button("Undo", #selector(undo)), button("Redo", #selector(redo)),
                            button("Delete selected", #selector(deleteSelected)),
                            NSView(), button("−", #selector(zoomOut)), zoomLabel,
                            button("+", #selector(zoomIn)), button("Fit", #selector(fit))])
        root.addArrangedSubview(controls)

        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.03
        scroll.maxMagnification = 4
        scroll.backgroundColor = .windowBackgroundColor
        scroll.documentView = canvas
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(zoomChanged),
            name: NSView.boundsDidChangeNotification, object: scroll.contentView)

        let commentsScroll = NSScrollView()
        commentsScroll.hasVerticalScroller = true
        commentsScroll.drawsBackground = false
        commentsScroll.translatesAutoresizingMaskIntoConstraints = false
        commentsScroll.widthAnchor.constraint(equalToConstant: 270).isActive = true
        commentsStack.orientation = .vertical
        commentsStack.alignment = .leading
        commentsStack.spacing = 12
        commentsStack.translatesAutoresizingMaskIntoConstraints = false
        commentsScroll.documentView = commentsStack
        NSLayoutConstraint.activate([
            commentsStack.leadingAnchor.constraint(equalTo: commentsScroll.contentView.leadingAnchor, constant: 6),
            commentsStack.trailingAnchor.constraint(equalTo: commentsScroll.contentView.trailingAnchor, constant: -6),
            commentsStack.topAnchor.constraint(equalTo: commentsScroll.contentView.topAnchor, constant: 6)
        ])
        let workspace = row([scroll, commentsScroll])
        workspace.alignment = .top
        NSLayoutConstraint.activate([
            scroll.heightAnchor.constraint(equalTo: workspace.heightAnchor),
            commentsScroll.heightAnchor.constraint(equalTo: workspace.heightAnchor)
        ])
        root.addArrangedSubview(workspace)
        workspace.setContentHuggingPriority(.defaultLow, for: .vertical)
        workspace.heightAnchor.constraint(greaterThanOrEqualToConstant: 350).isActive = true

        status.stringValue = "Draw on the image. Use Select to move an annotation; double-click text to edit."
        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        root.addArrangedSubview(status)
        let footer = NSTextField(wrappingLabelWithString:
            "Powered by Macshot · GPL-3.0 · Editable files retain the original image and all comments. PNG exports flatten annotations and numbered pins; comment text stays in the editable capture.")
        footer.font = .systemFont(ofSize: 10)
        footer.textColor = .secondaryLabelColor
        root.addArrangedSubview(footer)
        for item in root.arrangedSubviews {
            item.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24).isActive = true
        }
        refreshComments()
    }

    private func row(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal; stack.alignment = .centerY; stack.spacing = 7
        return stack
    }

    private func button(_ title: String, _ action: Selector, key: String = "") -> NSButton {
        let result = NSButton(title: title, target: self, action: action)
        result.bezelStyle = .rounded; result.keyEquivalent = key
        return result
    }

    @objc private func rename() {
        let newTitle = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newTitle.isEmpty, newTitle != captureDocument.title else { titleField.stringValue = captureDocument.title; return }
        recordUndo(); captureDocument.title = newTitle; changed()
    }

    @objc private func chooseTool(_ sender: NSButton) {
        let tools: [AnnotationTool] = [.select, .arrow, .rectangle, .ellipse, .pencil, .marker, .text, .number, .filledRectangle]
        commentTool = sender.tag == 9
        if !commentTool { tool = tools[sender.tag] }
        for item in toolButtons { item.state = item === sender ? .on : .off }
        window?.makeFirstResponder(canvas)
    }

    @objc private func save() {
        window?.makeFirstResponder(canvas)
        rename()
        do {
            try onSave(captureDocument)
            markSaved()
            status.stringValue = "Saved editable capture. You can reopen its annotations and comments from Screenshots."
        } catch { show(error: error) }
    }

    @objc private func copyPNG() {
        cancelTextRequest()
        guard let data = DeskScreenshotRenderer.png(document: captureDocument) else {
            status.stringValue = "Could not render this capture."; return
        }
        guard DeskScreenshotClipboard.copyPNG(data, to: clipboard) else {
            status.stringValue = "Could not copy this capture. Try Copy PNG again."; return
        }
        status.stringValue = "Copied PNG at original pixel resolution. Comment text remains in the editable capture."
    }

    @objc private func copyText() {
        guard let flattened = DeskScreenshotRenderer.image(document: captureDocument),
              let pixels = (flattened.representations.first as? NSBitmapImageRep)?.cgImage else {
            status.stringValue = "Couldn’t read this image."
            return
        }
        let request = UUID()
        textRequest = request
        let clipboardChange = clipboard.changeCount
        copyTextButton.isEnabled = false
        status.stringValue = "Reading text in the edited image…"
        let recognition = Task.detached(priority: .userInitiated) { try DeskScreenText.recognize(pixels) }
        Task { @MainActor [weak self] in
            let result = await recognition.result
            guard let self, self.textRequest == request else { return }
            self.cancelTextRequest()
            guard self.window?.isVisible == true else { return }
            switch result {
            case .failure:
                self.status.stringValue = "Couldn’t read this image. Try a clearer capture."
            case .success(let text):
                switch DeskScreenText.copy(text, to: self.clipboard, expectedChange: clipboardChange) {
                case .copied: self.status.stringValue = "Text copied to the clipboard."
                case .empty: self.status.stringValue = "No readable text in this image."
                case .clipboardChanged: self.status.stringValue = "Kept your newer clipboard item."
                case .failed: self.status.stringValue = "Couldn’t copy the recognized text."
                }
            }
        }
    }

    fileprivate func cancelTextRequest() {
        guard textRequest != nil else { return }
        textRequest = nil
        copyTextButton.isEnabled = true
        status.stringValue = ""
    }

    @objc private func pinScreenshot() {
        guard let image = DeskScreenshotRenderer.image(document: captureDocument) else {
            status.stringValue = "Could not render this capture."
            return
        }
        let title = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        DeskScreenshotPins.shared.show(image, for: captureDocument.id,
                                       title: title.isEmpty ? captureDocument.title : title, on: window?.screen)
        status.stringValue = "Pinned this version. Click Pin Screenshot again to update the reference."
    }

    @objc private func exportPNG() {
        guard let data = DeskScreenshotRenderer.png(document: captureDocument) else {
            status.stringValue = "Could not render this capture."; return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = captureDocument.title.replacingOccurrences(of: "/", with: "-") + ".png"
        guard let window else { return }
        panel.beginSheetModal(for: window) { [weak self] result in
            guard result == .OK, let url = panel.url else { return }
            do { try data.write(to: url, options: .atomic); self?.status.stringValue = "Exported flattened PNG." }
            catch { self?.show(error: error) }
        }
    }

    @objc private func undo() { history.undo(); window?.makeFirstResponder(canvas) }
    @objc private func redo() { history.redo(); window?.makeFirstResponder(canvas) }
    @objc private func deleteSelected() { canvas.deleteSelection() }
    @objc private func zoomIn() { setZoom(scroll.magnification * 1.25) }
    @objc private func zoomOut() { setZoom(scroll.magnification / 1.25) }
    @objc private func zoomChanged() { zoomLabel.stringValue = "\(Int(scroll.magnification * 100))%" }
    private func setZoom(_ value: CGFloat) {
        scroll.magnification = min(scroll.maxMagnification, max(scroll.minMagnification, value))
        zoomChanged()
    }
    @objc private func fit() {
        let size = scroll.contentView.bounds.size
        setZoom(min(size.width / max(1, canvas.frame.width), size.height / max(1, canvas.frame.height), 1) * 0.96)
    }

    fileprivate var selectedTool: AnnotationTool { tool }
    fileprivate var addingComment: Bool { commentTool }
    fileprivate var strokeColor: NSColor { colorWell.color }
    fileprivate var strokeWidth: CGFloat { [2, 4, 8, 16][max(0, widthPicker.indexOfSelectedItem)] }
    fileprivate var editorUndoManager: UndoManager { history }
    fileprivate var zoom: CGFloat { scroll.magnification }

    private struct Snapshot {
        var title: String
        var annotations: [Annotation]
        var comments: [DeskScreenshotComment]
    }
    private func snapshot() -> Snapshot {
        Snapshot(title: captureDocument.title, annotations: captureDocument.annotations.map { $0.clone() }, comments: captureDocument.comments)
    }
    fileprivate func recordUndo() {
        let previous = snapshot()
        history.registerUndo(withTarget: self) { target in target.restore(previous) }
    }
    private func restore(_ value: Snapshot) {
        recordUndo()
        captureDocument.title = value.title
        captureDocument.annotations = value.annotations.map { $0.clone() }
        captureDocument.comments = value.comments
        titleField.stringValue = value.title
        canvas.clearSelection()
        refreshComments()
        changed()
    }
    fileprivate func changed() {
        cancelTextRequest()
        dirty = true
        window?.isDocumentEdited = true
        canvas.needsDisplay = true
    }

    fileprivate func editText(_ annotation: Annotation? = nil, at point: NSPoint) {
        guard let text = askText(title: annotation == nil ? "Add text" : "Edit text", existing: annotation?.text ?? ""),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        recordUndo()
        let item = annotation ?? Annotation(tool: .text, startPoint: point, endPoint: point,
            color: strokeColor, strokeWidth: strokeWidth)
        item.text = text
        item.fontSize = max(24, strokeWidth * 6)
        item.attributedText = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: item.fontSize), .foregroundColor: item.color
        ])
        let textSize = item.attributedText!.boundingRect(with: NSSize(width: min(900, max(100, canvas.bounds.width - point.x)), height: 2000),
            options: [.usesLineFragmentOrigin, .usesFontLeading]).size
        item.textDrawRect = NSRect(x: point.x, y: max(0, point.y - textSize.height - 12),
            width: min(canvas.bounds.width, max(100, textSize.width + 16)), height: max(40, textSize.height + 16))
        _ = item.reRenderTextImage()
        item.startPoint = item.textDrawRect.origin
        item.endPoint = NSPoint(x: item.textDrawRect.maxX, y: item.textDrawRect.maxY)
        if annotation == nil { captureDocument.annotations.append(item) }
        changed()
    }

    fileprivate func addComment(at point: NSPoint) {
        guard let text = askText(title: "Add pinned comment", existing: ""),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        recordUndo()
        captureDocument.comments.append(DeskScreenshotComment(x: point.x, y: canvas.bounds.height - point.y, text: text))
        refreshComments(); changed()
    }

    private func askText(title: String, existing: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "Apply"); alert.addButton(withTitle: "Cancel")
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 360, height: 130))
        text.isRichText = false; text.font = .systemFont(ofSize: 14); text.string = existing
        let scroll = NSScrollView(frame: text.frame)
        scroll.hasVerticalScroller = true; scroll.documentView = text
        alert.accessoryView = scroll
        alert.window.initialFirstResponder = text
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return text.string
    }

    private func refreshComments() {
        commentsStack.arrangedSubviews.forEach { commentsStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        let heading = NSTextField(labelWithString: "Pinned comments (\(captureDocument.comments.count))")
        heading.font = .boldSystemFont(ofSize: 13)
        commentsStack.addArrangedSubview(heading)
        if captureDocument.comments.isEmpty {
            commentsStack.addArrangedSubview(NSTextField(wrappingLabelWithString: "Choose Comment, then click a location on the image. Comments are saved with the editable capture."))
        }
        for (index, comment) in captureDocument.comments.enumerated() {
            let label = NSTextField(wrappingLabelWithString: "\(index + 1). \(comment.resolved ? "✓ " : "")\(comment.text)")
            label.font = .systemFont(ofSize: 12)
            label.textColor = comment.resolved ? .secondaryLabelColor : .labelColor
            let edit = button("Edit", #selector(editComment(_:))); edit.tag = index
            let resolve = button(comment.resolved ? "Reopen" : "Resolve", #selector(resolveComment(_:))); resolve.tag = index
            let delete = button("Delete", #selector(deleteComment(_:))); delete.tag = index
            let group = NSStackView(views: [label, row([edit, resolve, delete])])
            group.orientation = .vertical; group.alignment = .leading; group.spacing = 4
            commentsStack.addArrangedSubview(group)
            group.widthAnchor.constraint(equalTo: commentsStack.widthAnchor).isActive = true
            label.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
        }
    }
    @objc private func editComment(_ sender: NSButton) {
        guard captureDocument.comments.indices.contains(sender.tag),
              let text = askText(title: "Edit comment", existing: captureDocument.comments[sender.tag].text),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        recordUndo(); captureDocument.comments[sender.tag].text = text; refreshComments(); changed()
    }
    @objc private func resolveComment(_ sender: NSButton) {
        guard captureDocument.comments.indices.contains(sender.tag) else { return }
        recordUndo(); captureDocument.comments[sender.tag].resolved.toggle(); refreshComments(); changed()
    }
    @objc private func deleteComment(_ sender: NSButton) {
        guard captureDocument.comments.indices.contains(sender.tag) else { return }
        recordUndo(); captureDocument.comments.remove(at: sender.tag); refreshComments(); changed()
    }
    private func show(error: Error) {
        let alert = NSAlert(error: error)
        if let window { alert.beginSheetModal(for: window) { _ in } }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        approveClose()
    }
    func approveClose() -> Bool {
        rename()
        guard dirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Save this editable capture before closing?"
        alert.informativeText = "Saving keeps the original image, annotations and pinned comments."
        alert.addButton(withTitle: "Save"); alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Discard")
        let result = alert.runModal()
        if result == .alertFirstButtonReturn { save(); return !dirty }
        return result == .alertThirdButtonReturn
    }
    func windowWillClose(_ notification: Notification) {
        cancelTextRequest()
        onClose?()
    }
    deinit { NotificationCenter.default.removeObserver(self) }
}

private final class DeskScreenshotCanvas: NSView {
    let document: DeskScreenshotDocument
    unowned let owner: DeskScreenshotEditor
    private var current: Annotation?
    private var selected: Annotation?
    private var lastPoint = NSPoint.zero
    private var draggingSelection = false
    init(document: DeskScreenshotDocument, owner: DeskScreenshotEditor) {
        self.document = document; self.owner = owner
        super.init(frame: NSRect(origin: .zero, size: document.image.size))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var acceptsFirstResponder: Bool { true }
    override var undoManager: UndoManager? { owner.editorUndoManager }
    override var isFlipped: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current else { return }
        document.image.draw(in: bounds, from: .zero, operation: .copy, fraction: 1)
        document.annotations.forEach { $0.draw(in: context) }
        current?.draw(in: context)
        for (index, comment) in document.comments.enumerated() {
            DeskScreenshotRenderer.drawPin(index: index + 1,
                point: NSPoint(x: comment.x, y: Double(bounds.height) - comment.y), resolved: comment.resolved,
                radius: max(13 / owner.zoom, bounds.width / 160))
        }
        if let selected {
            NSColor.controlAccentColor.setStroke()
            let outline = NSBezierPath(rect: selected.boundingRect.insetBy(dx: -6 / owner.zoom, dy: -6 / owner.zoom))
            outline.lineWidth = 2 / owner.zoom
            outline.stroke()
        }
    }
    private func point(_ event: NSEvent) -> NSPoint {
        let p = convert(event.locationInWindow, from: nil)
        return NSPoint(x: min(bounds.width, max(0, p.x)), y: min(bounds.height, max(0, p.y)))
    }
    override func mouseDown(with event: NSEvent) {
        owner.cancelTextRequest()
        window?.makeFirstResponder(self)
        let p = point(event)
        selected = nil
        if owner.addingComment { owner.addComment(at: p); return }
        if owner.selectedTool == .select {
            selected = document.annotations.reversed().first { $0.hitTest(point: p, threshold: 8 / owner.zoom) }
            if let selected, selected.tool == .text, event.clickCount > 1 {
                owner.editText(selected, at: NSPoint(x: selected.textDrawRect.minX, y: selected.textDrawRect.maxY)); return
            }
            draggingSelection = false; lastPoint = p; needsDisplay = true; return
        }
        if owner.selectedTool == .text { owner.editText(at: p); return }
        let tool = owner.selectedTool
        let item = Annotation(tool: tool, startPoint: p, endPoint: p,
                              color: tool == .filledRectangle ? .black : owner.strokeColor, strokeWidth: owner.strokeWidth)
        if tool == .pencil || tool == .marker { item.points = [p] }
        if tool == .number {
            item.number = (document.annotations.compactMap { $0.number }.max() ?? 0) + 1
            owner.recordUndo(); document.annotations.append(item); owner.changed(); return
        }
        current = item; needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        let p = point(event)
        if let selected {
            if !draggingSelection { owner.recordUndo(); draggingSelection = true }
            selected.move(dx: p.x - lastPoint.x, dy: p.y - lastPoint.y)
            lastPoint = p; owner.changed(); return
        }
        guard let current else { return }
        current.endPoint = p
        if current.tool == .pencil || current.tool == .marker { current.points?.append(p) }
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        draggingSelection = false
        guard let current else { return }
        if current.tool != .pencil && current.tool != .marker {
            current.endPoint = point(event)
            guard hypot(current.endPoint.x - current.startPoint.x, current.endPoint.y - current.startPoint.y) > 2 else {
                self.current = nil; needsDisplay = true; return
            }
        }
        owner.recordUndo(); document.annotations.append(current); self.current = nil; owner.changed()
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 { deleteSelection(); return }
        if event.keyCode == 53 { clearSelection(); return }
        super.keyDown(with: event)
    }
    func clearSelection() { selected = nil; current = nil; needsDisplay = true }
    func deleteSelection() {
        guard let selected, let index = document.annotations.firstIndex(where: { $0 === selected }) else { return }
        owner.recordUndo(); document.annotations.remove(at: index); clearSelection(); owner.changed()
    }
}
