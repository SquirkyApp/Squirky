import AppKit
import SwiftUI
import ScreenCaptureKit
import UniformTypeIdentifiers

/// A focused Squirky shell around Macshot's native annotation engine.
/// Capture is deliberately separate from monitor settings and audio routing.
final class DeskScreenshots: NSObject, ObservableObject {
    static let shared = DeskScreenshots()
    @Published var message = "Capture, annotate, and keep editable screenshots on this Mac."
    @Published private(set) var capturing = false
    @Published private(set) var entries: [DeskScreenshotEntry] = []
    @Published private(set) var openEditorCount = 0
    @Published private(set) var availableScreens = NSScreen.screens
    @Published var clipboardOnly = UserDefaults.standard.bool(forKey: "Squirky.Screenshots.clipboardOnly") {
        didSet { UserDefaults.standard.set(clipboardOnly, forKey: "Squirky.Screenshots.clipboardOnly") }
    }
    @Published private(set) var retention = DeskScreenshotRetention.current
    @Published private(set) var shortcutEnabled = !UserDefaults.standard.bool(forKey: "Squirky.Screenshots.shortcutDisabled")
    @Published private(set) var hideOnPaste = !UserDefaults.standard.bool(forKey: "Squirky.Screenshots.pasteDisabled")
    private var started = false
    private let cleanupQueue = DispatchQueue(label: "Squirky.Screenshot.Retention", qos: .utility)
    private var cleanupTimer: Timer?
    private var screenObserver: NSObjectProtocol?
    private let diagnosticQueue = DispatchQueue(label: "Squirky.Screenshot.Diagnostics", qos: .utility)
    let library = DeskScreenshotLibrary()
    private var hub: NSWindow?
    private var editors: [UUID: DeskScreenshotEditor] = [:]
    private enum RegionOutput { case screenshot, text }
    private var selectionWindows: [NSWindow] = []
    private var textSourceApp: NSRunningApplication?
    private var hiddenForCapture: [NSWindow] = []
    private var generation = UUID()
    private var timeout: DispatchWorkItem?
    private lazy var pasteMonitor = DeskScreenshotPasteMonitor { [weak self] in
        guard let self, !self.capturing else { return }
        self.hub?.orderOut(nil)
        // Hide rather than close: unsaved annotations stay available to reopen.
        self.editors.values.forEach { $0.window?.orderOut(nil) }
    }
    private lazy var captureTrigger = DeskCaptureTrigger(
        interval: min(0.6, max(0.3, NSEvent.doubleClickInterval)),
        single: { [weak self] in self?.captureRegion() },
        double: { [weak self] in self?.cancelCapture(); self?.showWindow() })
    private lazy var captureHotkey = GlobalHotkey(shortcut: "cmd+shift+X") { [weak self] in
        guard let self, self.started, self.shortcutEnabled,
              !UserDefaults.standard.bool(forKey: "Squirky.Paused") else { return noErr }
        self.captureTrigger.press()
        return noErr
    }

    private override init() {
        super.init()
        scheduleCleanup()
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.availableScreens = NSScreen.screens
                // A region selector holds a frozen image and an NSScreen. The
                // capture watchdog is already cancelled once selectors open, so
                // losing that display otherwise leaves capture blocked forever.
                let interrupted = self.capturing
                if interrupted {
                    self.cancelCapture()
                    self.message = "Display connection changed. Capture cancelled; try again on the connected display."
                    self.showWindow()
                }
                self.writeDiagnostic(stage: interrupted ? "display-change-cancelled" : "display-change")
            }
    }

    func chooseRetention(_ policy: DeskScreenshotRetention) {
        guard policy != retention else { return }
        if policy != .forever && (retention == .forever || policy.rawValue < retention.rawValue) {
            let alert = NSAlert()
            alert.messageText = "Move older captures to Trash?"
            alert.informativeText = "This applies to existing editable captures and all their revisions. Closed captures last saved more than \(policy.label) ago will move to Trash now and during daily cleanup. Exported files and recordings stay where they are."
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Apply retention")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        retention = policy
        UserDefaults.standard.set(policy.rawValue, forKey: DeskScreenshotRetention.preference)
        scheduleCleanup()
    }

    private func scheduleCleanup() {
        cleanupTimer?.invalidate()
        guard retention != .forever else { return }
        cleanupTimer = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in
            self?.cleanLibrary()
        }
        cleanLibrary()
    }

    private func cleanLibrary() {
        let policy = retention
        cleanupQueue.async { [weak self, library] in
            let result = Result { try library.prune(policy, shouldContinue: { DeskScreenshotRetention.current == policy }) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.retention == policy else { return }
                switch result {
                case .success(0): return
                case .success(let count): self.message = "Moved \(count) expired capture(s) to Trash."
                case .failure: self.message = "Cleanup stopped. Check the screenshot library and Trash permissions."
                }
                if self.hub != nil { self.refreshEntries() }
            }
        }
    }

    deinit {
        cleanupTimer?.invalidate()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    /// Capture state only: never pixels, app/window titles, or clipboard content.
    private func writeDiagnostic(stage: String, error: Error? = nil) {
        var payload: [String: Any] = [
            "stage": stage, "capturing": capturing,
            "screenRecordingAllowed": CGPreflightScreenCaptureAccess(),
            "displayCount": NSScreen.screens.count,
            "builtinDisplayCount": NSScreen.screens.filter {
                let id = ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
                return CGDisplayIsBuiltin(id) != 0
            }.count
        ]
        if let error { let value = error as NSError; payload["errorDomain"] = value.domain; payload["errorCode"] = value.code }
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) else { return }
        diagnosticQueue.async {
            let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Squirky/Diagnostics")
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                let url = directory.appendingPathComponent("screenshots.json")
                try data.write(to: url, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            } catch { /* Diagnostics must never interrupt capture. */ }
        }
    }

    @MainActor func setShortcutEnabled(_ enabled: Bool) {
        shortcutEnabled = enabled
        UserDefaults.standard.set(!enabled, forKey: "Squirky.Screenshots.shortcutDisabled")
        updateInput()
    }

    @MainActor func setHideOnPaste(_ enabled: Bool) {
        hideOnPaste = enabled
        UserDefaults.standard.set(!enabled, forKey: "Squirky.Screenshots.pasteDisabled")
        updateInput()
    }

    @MainActor func registerShortcut() {
        started = true
        updateInput()
    }

    @MainActor private func updateInput() {
        let active = started && !UserDefaults.standard.bool(forKey: "Squirky.Paused")
        if active && shortcutEnabled {
            if captureHotkey.hotKeyRef == nil {
                let success = captureHotkey.register() == noErr
                writeDiagnostic(stage: success ? "shortcut-registered" : "shortcut-unavailable")
                if !success { message = "Command–Shift–X is unavailable. Check for a conflicting shortcut, then turn the capture shortcut back on." }
            }
        } else {
            captureHotkey.unregister()
            captureTrigger.cancel()
        }
        if active && hideOnPaste && WindowAccess.globalKeys { pasteMonitor.start() }
        else { pasteMonitor.stop() }
    }

    @MainActor func stop() {
        started = false
        updateInput()
        cancelCapture()
    }

    func showWindow() {
        popover?.performClose(nil)
        refreshEntries()
        if hub == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 650),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "Squirky — Screenshots"
            window.contentView = NSHostingView(rootView: DeskScreenshotHub(model: self))
            window.minSize = NSSize(width: 620, height: 540)
            window.isReleasedWhenClosed = false
            window.center()
            hub = window
        }
        hub?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func refreshEntries() {
        do { entries = try library.entries() }
        catch { message = "Could not read screenshot library: \(error.localizedDescription)" }
    }

    func open(_ id: UUID) {
        if let editor = editors[id] {
            editor.showWindow(nil); editor.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        library.setOpen(id, true)
        do { edit(try library.load(id: id), saved: true) }
        catch { library.setOpen(id, false); report("Could not reopen screenshot", error) }
    }

    private func edit(_ document: DeskScreenshotDocument, saved: Bool = false, clipboardCopy: Bool = false) {
        library.setOpen(document.id, true)
        let editor = DeskScreenshotEditor(document: document) { [weak self] document in
            guard let self else { return }
            try self.library.save(document)
            self.refreshEntries()
            self.message = "Saved editable screenshot: \(document.title)"
        }
        editors[document.id] = editor
        openEditorCount = editors.count
        editor.onClose = { [weak self] in
            guard let self else { return }
            self.library.setOpen(document.id, false)
            self.editors.removeValue(forKey: document.id)
            self.openEditorCount = self.editors.count
        }
        if saved { editor.markSaved() }
        if clipboardCopy { editor.markClipboardCopy() }
        editor.showWindow(nil)
        editor.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func reopenEditors() {
        for editor in editors.values {
            editor.showWindow(nil)
            editor.window?.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func importImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic]
        panel.allowsMultipleSelection = false
        panel.message = "Open an image to annotate. The original stays unchanged."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importImage(at: url)
    }

    func importImage(at url: URL, copyToClipboard: Bool = false) {
        guard url.isFileURL else { return }
        do {
            let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
            guard bytes.count <= SavedCaptureValidation.maximumImageBytes,
                  let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = props[kCGImagePropertyPixelWidth] as? NSNumber,
                  let height = props[kCGImagePropertyPixelHeight] as? NSNumber,
                  width.doubleValue > 0, height.doubleValue > 0,
                  width.doubleValue * height.doubleValue <= Double(SavedCaptureValidation.maximumImagePixels),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
            else { throw ScreenshotCaptureError.invalidImage }
            if copyToClipboard { _ = DeskScreenshotClipboard.copyOriginal(image) }
            edit(DeskScreenshotDocument(title: url.deletingPathExtension().lastPathComponent,
                                       image: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))))
        } catch { report("Could not open image", error) }
    }

    func captureRegion() { beginCapture(displayID: nil) }
    func copyScreenText() { beginCapture(displayID: nil, regionOutput: .text) }
    @MainActor func captureWindow() {
        guard !capturing else { return }
        capturing = true
        writeDiagnostic(stage: "window-requested")
        let request = UUID()
        generation = request
        message = "Choose a window…"
        Task { @MainActor in
            do {
                let result = try await DeskWindowCapture.chooseAndCapture()
                guard self.generation == request else { return }
                if let result { self.finishCapture(image: result.image, title: result.title) }
                else { self.cancelCapture(); self.message = "Window capture cancelled." }
            } catch {
                guard self.generation == request else { return }
                self.cancelCapture()
                self.report("Window capture failed", error)
            }
        }
    }

    func showBrowserCapture() {
        let alert = NSAlert()
        alert.messageText = "Capture a full browser page"
        alert.informativeText = "Use the Squirky Full Page extension in Chrome, Edge, or Brave. Click its toolbar button on the page you want; it scrolls the page and opens the full image here, ready to paste and annotate. Browser setup is required once. Safari is not supported yet."
        alert.addButton(withTitle: "Open browser setup")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            let folder = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/Squirky/BrowserCapture")
            if FileManager.default.fileExists(atPath: folder.path) {
                NSWorkspace.shared.open(folder)
            } else {
                message = "Browser companion is not installed. Install the Squirky browser-capture package first."
            }
        }
    }
    func captureDisplay(_ screen: NSScreen) {
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return }
        beginCapture(displayID: id)
    }

    private func beginCapture(displayID: CGDirectDisplayID?, regionOutput: RegionOutput = .screenshot) {
        guard !capturing else { return }
        guard CapturePermission.ensure() else {
            message = "Allow Squirky in System Settings → Privacy & Security → Screen & System Audio Recording, then try again. macOS may request a relaunch."
            writeDiagnostic(stage: "permission-required")
            return
        }
        if regionOutput == .text, let app = NSWorkspace.shared.frontmostApplication,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            textSourceApp = app
        }
        popover?.performClose(nil)
        hiddenForCapture = ([hub].compactMap { $0 } + editors.values.compactMap { $0.window }).filter { $0.isVisible }
        hiddenForCapture.forEach { $0.orderOut(nil) }
        capturing = true
        writeDiagnostic(stage: displayID == nil ? "region-requested" : "display-requested")
        message = "Preparing capture…"
        let request = UUID()
        generation = request
        let watchdog = DispatchWorkItem { [weak self] in
            guard let self, self.generation == request, self.capturing else { return }
            self.cancelCapture()
            self.message = "Capture timed out. Check Screen Recording permission and try again."
            self.writeDiagnostic(stage: "timed-out")
            self.showWindow()
        }
        timeout = watchdog
        DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: watchdog)
        // Let our menu and editor windows leave the compositor before taking a snapshot.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self, self.generation == request else { return }
            Task { @MainActor in
                do {
                    let snapshots = try await DeskScreenshotCapture.capture(displayID: displayID,
                        including: DeskZoneTabs.shared.visibleCaptureWindowIDs)
                    guard self.generation == request else { return }
                    self.timeout?.cancel(); self.timeout = nil
                    if displayID != nil, let snapshot = snapshots.first {
                        self.finishCapture(image: snapshot.image, title: snapshot.screen.localizedName)
                    } else {
                        self.presentSelection(snapshots, output: regionOutput)
                    }
                } catch {
                    guard self.generation == request else { return }
                    self.cancelCapture()
                    self.report("Capture failed", error)
                    self.showWindow()
                }
            }
        }
    }

    private func presentSelection(_ snapshots: [DeskDisplaySnapshot], output: RegionOutput) {
        guard !snapshots.isEmpty else { cancelCapture(); return }
        let request = generation
        writeDiagnostic(stage: output == .text ? "selecting-text" : "selecting-region")
        for snapshot in snapshots {
            let window = DeskScreenshotSelectionWindow(contentRect: snapshot.screen.frame,
                styleMask: [.borderless], backing: .buffered, defer: false)
            window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isReleasedWhenClosed = false
            window.ignoresMouseEvents = false
            window.isMovable = false
            let view = DeskScreenshotSelectionView(snapshot: snapshot, prompt: output == .text ? "Drag to copy text" : "Drag to capture", inputState: { [weak self] stage in
                self?.writeDiagnostic(stage: stage)
            }) { [weak self] rect, viewSize in
                guard let self, self.generation == request, !self.selectionWindows.isEmpty else { return }
                guard let rect else {
                    self.cancelCapture()
                    if output == .screenshot { self.showWindow() }
                    return
                }
                guard let crop = DeskScreenshotCapture.crop(image: snapshot.image, selection: rect,
                                                            viewSize: viewSize) else { return }
                switch output {
                case .screenshot: self.finishCapture(image: crop, title: "\(snapshot.screen.localizedName) region")
                case .text: self.recognizeScreenText(crop, request: request)
                }
            }
            view.autoresizingMask = [.width, .height]
            window.contentView = view
            window.setFrame(snapshot.screen.frame, display: false)
            selectionWindows.append(window)
            window.orderFrontRegardless()
        }
        // Accessory-app activation before creating a key-capable window may be
        // ignored. Establish the windows first, then focus the pointer's display.
        NSApp.activate(ignoringOtherApps: true)
        let target = selectionWindows.first { $0.frame.contains(NSEvent.mouseLocation) } ?? selectionWindows.first
        target?.makeKeyAndOrderFront(nil)
        if let view = target?.contentView { target?.makeFirstResponder(view) }
    }

    private func recognizeScreenText(_ image: CGImage, request: UUID) {
        dismissSelection()
        message = "Reading selected text…"
        writeDiagnostic(stage: "recognizing-text")
        let clipboardChange = NSPasteboard.general.changeCount
        let recognition = Task.detached(priority: .userInitiated) { try DeskScreenText.recognize(image) }
        Task { @MainActor in
            let result = await recognition.result
            guard self.generation == request, self.capturing else { return }
            self.cancelCapture()
            switch result {
            case .success(let text):
                switch DeskScreenText.copy(text, to: .general, expectedChange: clipboardChange) {
                case .copied: self.message = "Text copied to clipboard."
                case .empty: self.message = "No readable text in this selection."
                case .clipboardChanged: self.message = "A newer copy is already on the clipboard."
                case .failed: self.message = "Couldn’t copy the selected text."
                }
            case .failure(let error):
                self.writeDiagnostic(stage: "text-recognition-failed", error: error)
                self.message = "Couldn’t read this selection. Try a smaller area with clearer text."
            }
            DeskToolFeedback.show(self.message)
        }
    }

    private func finishCapture(image: CGImage, title: String) {
        // Copy before disk I/O and opening the editor. Editing never changes the
        // clipboard again until the owner explicitly chooses Copy PNG.
        let copied = DeskScreenshotClipboard.copyOriginal(image)
        cancelCapture()
        writeDiagnostic(stage: copied ? "copied" : "clipboard-copy-failed")
        message = copied ? "Screenshot copied. Paste now, or annotate and choose Copy PNG for the edited image."
                         : "Could not copy screenshot. Use Copy PNG in the editor to try again."
        let document = DeskScreenshotDocument(title: "\(title) — \(DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .short))",
            image: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)))
        do {
            let saved = try library.saveNewCapture(document, clipboardOnly: clipboardOnly)
            if saved { refreshEntries() }
            edit(document, saved: saved, clipboardCopy: !saved && copied)
        }
        catch { report("Could not save capture; editor remains available", error); edit(document) }
    }

    private func dismissSelection() {
        let sourceApp = textSourceApp
        textSourceApp = nil
        let shouldReturnFocus = NSApp.isActive && selectionWindows.contains(where: { $0.isKeyWindow })
        selectionWindows.forEach { $0.orderOut(nil) }
        selectionWindows.removeAll()
        if shouldReturnFocus, let sourceApp, !sourceApp.isTerminated {
            if #available(macOS 14.0, *) {
                NSApp.yieldActivation(to: sourceApp)
                _ = sourceApp.activate(from: .current, options: [])
            } else {
                _ = sourceApp.activate(options: [.activateIgnoringOtherApps])
            }
        }
    }

    func cancelCapture() {
        generation = UUID()
        timeout?.cancel(); timeout = nil
        dismissSelection()
        hiddenForCapture.forEach { $0.orderFront(nil) }
        hiddenForCapture.removeAll()
        capturing = false
    }

    func approveTermination() -> Bool {
        captureTrigger.cancel()
        cancelCapture()
        return Array(editors.values).allSatisfy { $0.approveClose() }
    }

    private func report(_ title: String, _ error: Error) {
        message = "\(title): \(error.localizedDescription)"
        writeDiagnostic(stage: "failed", error: error)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}

struct DeskDisplaySnapshot { let screen: NSScreen; let image: CGImage }
enum ScreenshotCaptureError: LocalizedError {
    case unavailable, invalidImage
    var errorDescription: String? {
        switch self {
        case .unavailable: return "No display image was available. Check the connected display and Screen Recording permission."
        case .invalidImage: return "This image is unreadable or exceeds the supported image size."
        }
    }
}

enum DeskScreenshotCapture {
    @MainActor static func capture(displayID: CGDirectDisplayID?, including tabIDs: Set<CGWindowID>) async throws -> [DeskDisplaySnapshot] {
        let screens = NSScreen.screens.filter {
            displayID == nil || $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == displayID
        }
        var result: [DeskDisplaySnapshot] = []
        if #available(macOS 14.0, *) {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            // Include visible zone tabs while excluding capture UI and editors.
            let ownWindows = content.windows.filter {
                $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier && !tabIDs.contains($0.windowID)
            }
            for screen in screens {
                guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                      let display = content.displays.first(where: { $0.displayID == id }) else { continue }
                let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
                let config = SCStreamConfiguration()
                config.width = Int(screen.frame.width * screen.backingScaleFactor)
                config.height = Int(screen.frame.height * screen.backingScaleFactor)
                config.showsCursor = false
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                result.append(DeskDisplaySnapshot(screen: screen, image: image))
            }
        } else {
            let mainHeight = NSScreen.screens.first?.frame.height ?? 0
            for screen in screens {
                let rect = CGRect(x: screen.frame.minX, y: mainHeight - screen.frame.maxY,
                                  width: screen.frame.width, height: screen.frame.height)
                if let image = CGWindowListCreateImage(rect, .optionOnScreenOnly, kCGNullWindowID, .bestResolution) {
                    result.append(DeskDisplaySnapshot(screen: screen, image: image))
                }
            }
        }
        guard !result.isEmpty else { throw ScreenshotCaptureError.unavailable }
        return result
    }

    /// Converts a display-local AppKit rectangle into original pixel coordinates.
    static func crop(image: CGImage, selection: NSRect, viewSize: NSSize) -> CGImage? {
        guard viewSize.width > 0, viewSize.height > 0 else { return nil }
        let rect = selection.standardized.intersection(NSRect(origin: .zero, size: viewSize))
        guard rect.width >= 2, rect.height >= 2 else { return nil }
        let sx = CGFloat(image.width) / viewSize.width, sy = CGFloat(image.height) / viewSize.height
        let pixels = CGRect(x: rect.minX * sx, y: (viewSize.height - rect.maxY) * sy,
                            width: rect.width * sx, height: rect.height * sy).integral
        return image.cropping(to: pixels)
    }
}

private final class DeskScreenshotSelectionWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    // A screenshot is mapped to the entire display, including the menu-bar area.
    // Moving the overlay into visibleFrame would offset that mapping.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class DeskScreenshotSelectionView: NSView {
    let snapshot: DeskDisplaySnapshot
    let completion: (NSRect?, NSSize) -> Void
    let inputState: (String) -> Void
    let prompt: String
    private var reportedDrag = false
    private var anchor: NSPoint?
    private var selection = NSRect.zero
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    init(snapshot: DeskDisplaySnapshot, prompt: String = "Drag to capture", inputState: @escaping (String) -> Void = { _ in }, completion: @escaping (NSRect?, NSSize) -> Void) {
        self.snapshot = snapshot; self.prompt = prompt; self.inputState = inputState; self.completion = completion
        super.init(frame: NSRect(origin: .zero, size: snapshot.screen.frame.size))
    }
    required init?(coder: NSCoder) { nil }
    override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func draw(_ dirtyRect: NSRect) {
        NSImage(cgImage: snapshot.image, size: bounds.size).draw(in: bounds)
        NSColor.black.withAlphaComponent(0.4).setFill()
        let shade = NSBezierPath(rect: bounds)
        if selection.width > 0 { shade.appendRect(selection); shade.windingRule = .evenOdd }
        shade.fill()
        NSColor.white.setStroke(); let border = NSBezierPath(rect: selection); border.lineWidth = 1.5; border.stroke()
        let text = "\(prompt) • Esc to cancel • \(snapshot.screen.localizedName)"
        (text as NSString).draw(at: NSPoint(x: 24, y: bounds.height - 50), withAttributes: [
            .font: NSFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: NSColor.white])
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        anchor = convert(event.locationInWindow, from: nil)
        selection = .zero
        needsDisplay = true
        reportedDrag = false
        inputState("selection-mouse-down")
    }
    override func mouseDragged(with event: NSEvent) {
        guard let anchor else { return }
        if !reportedDrag { reportedDrag = true; inputState("selection-dragging") }
        let point = convert(event.locationInWindow, from: nil)
        selection = NSRect(x: min(point.x, anchor.x), y: min(point.y, anchor.y),
                           width: abs(point.x - anchor.x), height: abs(point.y - anchor.y)).intersection(bounds)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        guard anchor != nil else { return }
        mouseDragged(with: event)
        anchor = nil
        inputState("selection-mouse-up")
        if selection.width >= 2, selection.height >= 2 { completion(selection, bounds.size) }
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { anchor = nil; completion(nil, bounds.size) }
    }
}

private struct DeskScreenshotHub: View {
    @ObservedObject var model: DeskScreenshots
    @ObservedObject private var recorder = DeskScreenRecorder.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Screenshots").font(.largeTitle.bold())
            HStack {
                Button(model.shortcutEnabled ? "Capture region  ⌘⇧X" : "Capture region") { model.captureRegion() }
                Button("Copy screen text…") { model.copyScreenText() }
                Menu("Capture display") {
                    ForEach(model.availableScreens, id: \.self) { screen in
                        Button(screen.localizedName) { model.captureDisplay(screen) }
                    }
                }
                Button("Open image…") { model.importImage() }
            }.disabled(model.capturing)
            HStack {
                Button("Capture window…") { model.captureWindow() }.disabled(model.capturing || recorder.isBusy)
                Button("Full browser page…") { model.showBrowserCapture() }.disabled(model.capturing)
                if recorder.isRecording {
                    Button("Stop recording") { recorder.stop() }.tint(.red)
                } else {
                    Button("Record…") { recorder.start() }.disabled(model.capturing || recorder.isBusy)
                }
            }
            HStack(spacing: 20) {
                Toggle("Capture shortcut ⌘⇧X", isOn: Binding(get: { model.shortcutEnabled }, set: model.setShortcutEnabled))
                    .help("Press once to capture a region or twice for this chooser. Works with mapped mouse and camera buttons.")
                if WindowAccess.globalKeys {
                    Toggle("Hide editors after paste", isOn: Binding(get: { model.hideOnPaste }, set: model.setHideOnPaste))
                        .help("Observe Command–V in other apps when the clipboard holds a Squirky screenshot.")
                }
            }
            Text(recorder.status).font(.callout).foregroundColor(recorder.isRecording ? .red : .secondary)
            if let url = recorder.lastRecordingURL {
                Button("Show recording in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            Text(model.message).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Toggle("Clipboard only", isOn: $model.clipboardOnly)
                Spacer()
                Picker("Keep editable captures", selection: Binding(get: { model.retention }, set: model.chooseRetention)) {
                    ForEach(DeskScreenshotRetention.allCases, id: \.self) { policy in
                        Text(policy.label).tag(policy)
                    }
                }.fixedSize()
            }
            Text(model.clipboardOnly
                 ? "Region, window and display captures stay out of the library until you choose Save editable."
                 : "Region, window and display captures are copied and saved to the editable library.")
                .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Editable captures").font(.headline)
                Spacer()
                Button("Reopen editors") { model.reopenEditors() }.disabled(model.openEditorCount == 0)
                Button("Refresh") { model.refreshEntries() }
            }
            if model.entries.isEmpty { Text("Your saved captures will appear here.").foregroundColor(.secondary) }
            List(model.entries) { entry in
                Button { model.open(entry.id) } label: {
                    HStack { Image(systemName: "photo"); Text(entry.title).lineLimit(1); Spacer(); Text(entry.updatedAt, style: .date).foregroundColor(.secondary) }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.vertical, 5)
            }
            Text("Annotation engine: Macshot · GPL-3.0 · Screenshots and comments stay on this Mac.")
                .font(.caption).foregroundColor(.secondary)
        }.padding(24).frame(minWidth: 480, minHeight: 340)
    }
}
