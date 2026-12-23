import AppKit

/// One optional overlay at a time. Neither utility captures pixels or writes to the clipboard.
@MainActor
final class DeskScreenUtilities {
    private static var session: DeskScreenUtilities?

    static func showRuler() { start(ruler: true) }
    static func spotlight() { start(ruler: false) }

    private static func start(ruler: Bool) {
        session?.dismiss()
        guard !UserDefaults.standard.bool(forKey: "Squirky.Paused"),
              let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) else { return }
        let tool = DeskScreenUtilities(ruler: ruler, screen: screen)
        session = tool
        tool.present()
    }

    private let ruler: Bool
    private let panel: UtilityPanel
    private let canvas: UtilityCanvas
    private var expiry: TimeInterval = 0
    private var timer: Timer?
    private var globalEscape: Any?
    private var localEscape: Any?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    private init(ruler: Bool, screen: NSScreen) {
        self.ruler = ruler
        panel = UtilityPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        canvas = UtilityCanvas(frame: CGRect(origin: .zero, size: screen.frame.size))
        canvas.scale = screen.backingScaleFactor
        canvas.ruler = ruler
        canvas.autoresizingMask = [.width, .height]
        panel.acceptsKeyboard = ruler
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        panel.ignoresMouseEvents = !ruler
        panel.contentView = canvas
        panel.setFrame(screen.frame, display: false)
        canvas.finished = { [weak self] in
            guard let self else { return }
            panel.ignoresMouseEvents = true
            panel.resignKey()
            expiry = ProcessInfo.processInfo.systemUptime + 2.5
        }
    }

    private func present() {
        expiry = ProcessInfo.processInfo.systemUptime + (ruler ? 60 : 10)
        let workspace = NSWorkspace.shared.notificationCenter
        let changes: [(NotificationCenter, Notification.Name)] = [
            (.default, Notification.Name("SquirkyPauseChanged")),
            (.default, NSApplication.didChangeScreenParametersNotification),
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.screensDidSleepNotification),
            (workspace, NSWorkspace.activeSpaceDidChangeNotification)
        ]
        for (center, name) in changes {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.dismiss() }
            }
            observers.append((center, observer))
        }
        localEscape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self else { return event }
            self.dismiss()
            return nil
        }
        // Observe only while the overlay is visible and Accessibility is already available.
        if WindowAccess.globalKeys {
            globalEscape = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if event.keyCode == 53 { self?.dismiss() }
            }
        }
        panel.orderFrontRegardless()
        if ruler {
            panel.makeKey()
            panel.makeFirstResponder(canvas)
        }
        tick()
        let pulse = Timer(timeInterval: ruler ? 0.2 : 1.0 / 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer = pulse
        RunLoop.main.add(pulse, forMode: .common)
    }

    private func tick() {
        guard Self.session === self else { return }
        guard ProcessInfo.processInfo.systemUptime < expiry,
              !UserDefaults.standard.bool(forKey: "Squirky.Paused") else { dismiss(); return }
        guard !ruler else { return }
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) else { return }
        if panel.frame != screen.frame { panel.setFrame(screen.frame, display: false) }
        canvas.follow(panel.convertPoint(fromScreen: pointer))
    }

    private func dismiss() {
        guard Self.session === self else { return }
        timer?.invalidate()
        timer = nil
        if let globalEscape { NSEvent.removeMonitor(globalEscape) }
        if let localEscape { NSEvent.removeMonitor(localEscape) }
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        panel.orderOut(nil)
        panel.close()
        Self.session = nil
    }
}

private final class UtilityPanel: NSPanel {
    var acceptsKeyboard = false
    override var canBecomeKey: Bool { acceptsKeyboard }
}

enum DeskRulerGeometry {
    static func rectangle(_ a: CGPoint, _ b: CGPoint, in bounds: CGRect) -> CGRect {
        func clamp(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(bounds.maxX, max(bounds.minX, p.x)), y: min(bounds.maxY, max(bounds.minY, p.y)))
        }
        let start = clamp(a), end = clamp(b)
        return CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                      width: abs(start.x - end.x), height: abs(start.y - end.y))
    }

    static func label(_ rect: CGRect, scale: CGFloat) -> String {
        func size(_ factor: CGFloat) -> String {
            let width = (rect.maxX * factor).rounded() - (rect.minX * factor).rounded()
            let height = (rect.maxY * factor).rounded() - (rect.minY * factor).rounded()
            return "\(Int(width)) × \(Int(height))"
        }
        return "\(size(1)) pt   ·   \(size(scale)) px"
    }
}

private final class UtilityCanvas: NSView {
    var ruler = false
    var scale: CGFloat = 1
    var finished: (() -> Void)?
    private var start: CGPoint?
    private var end = CGPoint.zero
    override var acceptsFirstResponder: Bool { ruler }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        if ruler { addCursorRect(bounds, cursor: .crosshair) }
    }
    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        end = start ?? .zero
        needsDisplay = true
    }
    override func mouseDragged(with event: NSEvent) {
        end = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        finished?()
    }
    private func hole(at point: CGPoint) -> CGRect {
        CGRect(x: point.x - 68, y: point.y - 68, width: 136, height: 136)
    }
    func follow(_ point: CGPoint) {
        guard point != end else { return }
        for p in [end, point] { setNeedsDisplay(hole(at: p).insetBy(dx: -4, dy: -4)) }
        end = point
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        let mask = NSBezierPath(rect: bounds)
        mask.windingRule = .evenOdd
        if !ruler {
            let ring = NSBezierPath(ovalIn: hole(at: end))
            mask.append(ring)
            NSColor.black.withAlphaComponent(0.56).setFill()
            mask.fill()
            NSColor.white.withAlphaComponent(0.9).setStroke()
            ring.lineWidth = 2
            ring.stroke()
            return
        }
        let rect = start.map { DeskRulerGeometry.rectangle($0, end, in: bounds) }
        if let rect { mask.appendRect(rect) }
        NSColor.black.withAlphaComponent(0.24).setFill()
        mask.fill()
        if let rect {
            let outline = NSBezierPath(rect: rect)
            NSColor.white.setStroke()
            outline.lineWidth = 2
            outline.stroke()
        }
        let message = rect.map { DeskRulerGeometry.label($0, scale: scale) } ?? "Drag to measure   ·   Esc to cancel"
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .medium), .foregroundColor: NSColor.white
        ]
        let text = message as NSString
        let size = text.size(withAttributes: style)
        let width = size.width + 24
        let x = min(max(8, (rect?.midX ?? bounds.midX) - width / 2), bounds.maxX - width - 8)
        let y = min(max(8, (rect?.maxY ?? (bounds.maxY - 100)) + 10), bounds.maxY - size.height - 24)
        let label = CGRect(x: x, y: y, width: width, height: size.height + 16)
        NSColor.black.withAlphaComponent(0.88).setFill()
        NSBezierPath(roundedRect: label, xRadius: 9, yRadius: 9).fill()
        text.draw(at: CGPoint(x: x + 12, y: y + 8), withAttributes: style)
    }
}
