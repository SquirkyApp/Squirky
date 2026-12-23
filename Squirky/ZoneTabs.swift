import AppKit
import SwiftUI
import ApplicationServices

extension ZoneAssignment {
    var tabKey: DeskZoneTabKey {
        DeskZoneTabKey(display: screenNumber, space: workspaceNumber, layoutID: layoutId,
                       zones: zoneNumbers, grid: gridSelection.map { [$0.minRow, $0.maxRow, $0.minCol, $0.maxCol] })
    }
}

private struct DeskTabMember: Identifiable {
    let id: UInt32
    let element: AXUIElement
    let app: String
    let bundleID: String
    var title: String
    var badge: String?
    var unavailable = false
}

private final class DeskTabDocument: NSView {
    var controls: [UInt32: (tab: DeskTabButton, close: DeskTabButton)] = [:]
}

private struct DeskTabGroup: Identifiable {
    let key: DeskZoneTabKey
    let label: String
    let area: CGRect
    var members: [DeskTabMember]
    var id: String { key.id }
}

private final class DeskTabOperation {
    private let lock = NSLock()
    private var cancelled = false
    var active: Bool { lock.lock(); defer { lock.unlock() }; return !cancelled }
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
}

/// A dock can disconnect the pointing device without delivering mouse-up.
private final class DeskTabTracking {
    private let window: NSWindow
    private var invalidated = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(in window: NSWindow) {
        self.window = window
        let workspace = NSWorkspace.shared.notificationCenter
        let changes: [(NotificationCenter, Notification.Name)] = [
            (.default, NSApplication.didChangeScreenParametersNotification),
            (workspace, NSWorkspace.screensDidSleepNotification),
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.activeSpaceDidChangeNotification)
        ]
        for (center, name) in changes {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.invalidated = true
            }
            observers.append((center, token))
        }
    }

    deinit { for (center, token) in observers { center.removeObserver(token) } }

    var current: Bool { !invalidated && window.isVisible }

    func nextEvent(while active: () -> Bool) -> NSEvent? {
        var released = false
        while current && active() {
            if let event = NSApp.nextEvent(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown],
                                           until: Date(timeIntervalSinceNow: 0.05), inMode: .eventTracking, dequeue: true) {
                if event.type == .leftMouseDown {
                    NSApp.postEvent(event, atStart: true)
                    return nil
                }
                return current && active() ? event : nil
            }
            // Allow one more queue interval for a real mouse-up in transit.
            let down = CGEventSource.buttonState(.combinedSessionState, button: .left)
            if !down && released { return nil }
            released = !down
        }
        return nil
    }
}

private final class DeskTabButton: NSButton {
    var actionBlock: (() -> Void)?
    var isZoneTab = false
    var badgeText: String?
    var isSelectedTab = false { didSet { needsDisplay = true } }
    private var tabHovered = false { didSet { needsDisplay = true } }
    private var hoverArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        guard isZoneTab else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }
    override func mouseEntered(with event: NSEvent) { tabHovered = true }
    override func mouseExited(with event: NSEvent) { tabHovered = false }
    override func draw(_ dirtyRect: NSRect) {
        guard isZoneTab else { super.draw(dirtyRect); return }
        // Rounded, inset tabs echo the shape of native macOS segmented controls.
        let tabRect = bounds.insetBy(dx: 2, dy: 1)
        let fill = isSelectedTab ? NSColor.controlBackgroundColor.withAlphaComponent(0.90) :
            NSColor.labelColor.withAlphaComponent(tabHovered ? 0.15 : 0.07)
        fill.setFill()
        let shape = NSBezierPath(roundedRect: tabRect, xRadius: 9, yRadius: 9)
        shape.fill()
        if isSelectedTab {
            NSColor.separatorColor.withAlphaComponent(0.35).setStroke()
            shape.lineWidth = 0.5
            shape.stroke()
        }
        var textX: CGFloat = 10
        if let image {
            image.draw(in: NSRect(x: 9, y: (bounds.height - 16) / 2, width: 16, height: 16))
            textX = 30
        }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: isSelectedTab ? .semibold : .regular),
            .foregroundColor: isSelectedTab ? NSColor.labelColor : NSColor.secondaryLabelColor,
            .paragraphStyle: style
        ]
        var badgeWidth: CGFloat = 0
        if let badgeText, !badgeText.isEmpty {
            let badgeFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
            let badgeAttributes: [NSAttributedString.Key: Any] = [.font: badgeFont, .foregroundColor: NSColor.white]
            let measured = (badgeText as NSString).size(withAttributes: badgeAttributes)
            badgeWidth = min(50, max(18, measured.width + 10))
            let rect = NSRect(x: bounds.width - 25 - badgeWidth, y: (bounds.height - 16) / 2, width: badgeWidth, height: 16)
            NSColor.systemRed.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
            let textRect = NSRect(x: rect.midX - min(measured.width, badgeWidth - 6) / 2, y: rect.midY - measured.height / 2, width: badgeWidth - 6, height: measured.height)
            (badgeText as NSString).draw(in: textRect, withAttributes: badgeAttributes)
            badgeWidth += 5
        }
        let textRect = NSRect(x: textX, y: (bounds.height - 16) / 2, width: max(0, bounds.width - textX - 26 - badgeWidth), height: 16)
        (title as NSString).draw(in: textRect, withAttributes: attributes)
    }
    var detachBlock: (() -> Void)?
    var moveLeftBlock: (() -> Void)?
    var moveRightBlock: (() -> Void)?
    var beginReorder: (() -> Bool)?
    var finishReorder: ((NSPoint?) -> Void)?
    var trackingChanged: ((Bool) -> Void)?
    init(title: String, action: @escaping () -> Void) {
        super.init(frame: .zero)
        self.title = title
        self.actionBlock = action
        target = self
        self.action = #selector(invoke)
        bezelStyle = .rounded
        controlSize = .small
        font = .systemFont(ofSize: 12)
        setButtonType(.momentaryPushIn)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { false }
    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        trackingChanged?(true)
        defer { trackingChanged?(false) }
        if event.modifierFlags.contains(.control), let menu = menu(for: event) {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            return
        }
        guard let beginReorder, let finishReorder, let window, let parent = superview else {
            super.mouseDown(with: event)
            return
        }
        let initial = event.locationInWindow
        let grabOffset = convert(initial, from: nil).x
        let original = frame
        var dragging = false
        var cancelled = false
        // Nonactivating panels do not own keyboard focus; Escape can arrive at
        // the foreground app instead. The monitor only cancels our gesture.
        let escapeMonitor = WindowAccess.escapeMonitor { event in
            if event.keyCode == 53 { cancelled = true }
        }
        highlight(true)
        defer {
            if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
            highlight(false)
            frame = original
            alphaValue = 1
        }
        let tracking = DeskTabTracking(in: window)
        while let next = tracking.nextEvent(while: { !cancelled && self.window === window }) {
            if next.type == .keyDown {
                if next.keyCode == 53 { cancelled = true; break }
                NSApp.sendEvent(next)
                continue
            }
            let point = next.locationInWindow
            if !dragging, hypot(point.x - initial.x, point.y - initial.y) >= 5 {
                guard beginReorder() else { return }
                dragging = true
                guard tracking.current, self.window === window else { break }
                alphaValue = 0.65
            }
            if next.type == .leftMouseUp {
                if dragging { finishReorder(parent.convert(point, from: nil)) }
                else if bounds.contains(convert(point, from: nil)) { performClick(nil) }
                return
            }
            if dragging {
                frame.origin.x = min(max(0, parent.convert(point, from: nil).x - grabOffset), max(0, parent.bounds.width - original.width))
                parent.scrollToVisible(frame.insetBy(dx: -20, dy: 0))
            }
        }
        if dragging { finishReorder(nil) }
    }
    @objc private func invoke() { actionBlock?() }
    @objc private func detachWindow() { detachBlock?() }
    @objc private func moveTabLeft() { moveLeftBlock?() }
    @objc private func moveTabRight() { moveRightBlock?() }
    override func menu(for event: NSEvent) -> NSMenu? {
        guard detachBlock != nil || moveLeftBlock != nil || moveRightBlock != nil else { return nil }
        let menu = NSMenu()
        if let _ = moveLeftBlock {
            menu.addItem(withTitle: "Move tab left", action: #selector(moveTabLeft), keyEquivalent: "").target = self
        }
        if let _ = moveRightBlock {
            menu.addItem(withTitle: "Move tab right", action: #selector(moveTabRight), keyEquivalent: "").target = self
        }
        guard detachBlock != nil else { return menu }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        let item = menu.addItem(withTitle: "Detach window from zone tabs", action: #selector(detachWindow), keyEquivalent: "")
        item.target = self
        return menu
    }
}

/// Click-through while dragging, interactive while choosing a span.
final class DeskSpanPreview: NSView {
    enum Action { case move, span }
    var action: Action = .move {
        didSet { if action != oldValue { needsDisplay = true } }
    }
    var instruction: String {
        let count = cells.filter { $0.selected }.count
        if count == 0 { return "Choose a zone  ·  Esc to cancel" }
        switch action {
        case .move: return "Release to move the stack  ·  Esc to cancel"
        case .span:
            let selection = count == 1 ? "1 zone" : "\(count) zones"
            return "Click to span \(selection)  ·  Esc to cancel"
        }
    }
    struct Cell: Equatable {
        let rect: CGRect
        let selected: Bool
        let number: Int?
    }
    var cells: [Cell] = [] {
        didSet { if cells != oldValue { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        for cell in cells where cell.rect.intersects(dirtyRect) {
            let rect = cell.rect.insetBy(dx: 4, dy: 4)
            guard rect.width > 4, rect.height > 4 else { continue }
            let path = NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12)
            let color = cell.selected ? NSColor.controlAccentColor : NSColor.white
            color.withAlphaComponent(cell.selected ? 0.23 : 0.06).setFill()
            path.fill()
            color.withAlphaComponent(cell.selected ? 1 : 0.65).setStroke()
            path.lineWidth = cell.selected ? 3 : 1
            path.stroke()
            guard let number = cell.number, min(rect.width, rect.height) > 60 else { continue }
            let label = String(number) as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 17, weight: .semibold), .foregroundColor: NSColor.white
            ]
            let size = label.size(withAttributes: attributes)
            let badge = CGRect(x: rect.midX - max(20, size.width / 2 + 10), y: rect.midY - 20,
                               width: max(40, size.width + 20), height: 40)
            NSColor.black.withAlphaComponent(0.74).setFill()
            NSBezierPath(roundedRect: badge, xRadius: 12, yRadius: 12).fill()
            if cell.selected {
                color.setStroke()
                let ring = NSBezierPath(roundedRect: badge, xRadius: 12, yRadius: 12)
                ring.lineWidth = 3
                ring.stroke()
            }
            label.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                       withAttributes: attributes)
        }

        // Draw directly on the existing overlay so the hint never intercepts a click.
        let hint = instruction as NSString
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white
        ]
        let size = hint.size(withAttributes: style)
        let bubble = CGRect(x: floor(bounds.midX - size.width / 2) - 16, y: bounds.maxY - 88,
                            width: size.width + 32, height: 36)
        NSColor.black.withAlphaComponent(0.88).setFill()
        NSBezierPath(roundedRect: bubble, xRadius: 18, yRadius: 18).fill()
        hint.draw(at: CGPoint(x: bubble.minX + 16, y: floor(bubble.midY - size.height / 2)), withAttributes: style)
    }

    static func panel(frame: CGRect) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.animationBehavior = .none
        panel.collectionBehavior = [.transient, .ignoresCycle]
        panel.contentView = DeskSpanPreview(frame: CGRect(origin: .zero, size: frame.size))
        return panel
    }
}

// Own the next click only on the source display. Keep AppKit's normal
// event loop running while the user considers the highlighted span.
final class StackZonePicker {
    private var monitors: [Any] = []
    private var timer: Timer?
    private var completion: ((CGPoint?) -> Void)?
    private var lastPoint: CGPoint?

    func start(panel: NSPanel, valid: @escaping () -> Bool,
               preview: @escaping (CGPoint) -> Void, finish: @escaping (CGPoint?) -> Void) {
        cancel()
        completion = finish
        panel.ignoresMouseEvents = false
        // Make gaps between cells hit-testable without activating the app.
        panel.backgroundColor = NSColor.black.withAlphaComponent(0.02)
        let limit = ProcessInfo.processInfo.systemUptime + 30
        let current = { valid() && panel.isVisible && ProcessInfo.processInfo.systemUptime < limit }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown && event.keyCode != 53 { return event }
            let inside = event.window === panel
            let point = inside && current() && event.type == .leftMouseDown
                ? panel.convertPoint(toScreen: event.locationInWindow) : nil
            complete(point)
            return inside || event.type == .keyDown ? nil : event
        }) { monitors.append(local) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: WindowAccess.globalKeys ? mask : mask.subtracting(.keyDown), handler: { [weak self] event in
            if event.type != .keyDown || event.keyCode == 53 { self?.cancel() }
        }) { monitors.append(global) }
        let tick = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard current() else { cancel(); return }
            let point = NSEvent.mouseLocation
            guard point != lastPoint else { return }
            lastPoint = point
            preview(point)
        }
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
    }

    func cancel() { complete(nil) }
    private func complete(_ point: CGPoint?) {
        let finish = completion
        completion = nil
        timer?.invalidate()
        timer = nil
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
        lastPoint = nil
        finish?(point)
    }
}

private final class DeskStackDragHandle: NSView {
    var pick: (() -> Void)?
    var preview: ((CGPoint) -> Void)?
    var begin: (() -> Bool)?
    var finish: ((CGPoint?) -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    static let iconWidth: CGFloat = 32
    static let helpText = "Drag to move the stack. Click here, then click a zone to span. Escape cancels."
    private var hint: NSPanel?
    private var hoverDelay: DispatchWorkItem?

    static func hintFrame(for icon: CGRect, in work: CGRect) -> CGRect {
        let width = min(254, work.width)
        let height: CGFloat = 72
        let x = max(work.minX, min(icon.maxX - width, work.maxX - width))
        let y = icon.minY - 6 - height
        return CGRect(x: x, y: y >= work.minY ? y : icon.maxY + 6, width: width, height: height)
    }

    static func guide(size: CGSize) -> NSView {
        let view = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
        view.material = .popover
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = 12
        view.layer?.masksToBounds = true
        for (index, row) in [("Drag", "Move the stack"), ("Click", "Then click a zone to span")].enumerated() {
            let y = 42 - index * 28
            let key = NSTextField(labelWithString: row.0)
            key.font = .systemFont(ofSize: 12, weight: .semibold)
            key.alignment = .center
            key.wantsLayer = true
            key.layer?.cornerRadius = 5
            key.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
            key.frame = NSRect(x: 12, y: y, width: 48, height: 18)
            let meaning = NSTextField(labelWithString: row.1)
            meaning.font = .systemFont(ofSize: 12)
            meaning.frame = NSRect(x: 68, y: y, width: 178, height: 18)
            view.addSubview(key)
            view.addSubview(meaning)
        }
        return view
    }

    private func showGuide() {
        guard hovering, hint == nil, let window, window.isVisible, let screen = window.screen,
              NSEvent.pressedMouseButtons == 0 else { return }
        let icon = window.convertToScreen(convert(bounds, to: nil))
        guard icon.contains(NSEvent.mouseLocation) else { return }
        let frame = Self.hintFrame(for: icon, in: screen.visibleFrame)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.contentView = Self.guide(size: frame.size)
        hint = panel
        window.addChildWindow(panel, ordered: .above)
        panel.orderFrontRegardless()
    }

    private func hideGuide() {
        hoverDelay?.cancel()
        hoverDelay = nil
        if let hint {
            hint.parent?.removeChildWindow(hint)
            hint.orderOut(nil)
            self.hint = nil
        }
    }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        hideGuide()
        super.viewWillMove(toWindow: newWindow)
    }
    private var hovering = false { didSet { needsDisplay = true } }
    private var hoverArea: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }
    override func mouseEntered(with event: NSEvent) {
        hideGuide()
        hovering = true
        let delay = DispatchWorkItem { [weak self] in self?.showGuide() }
        hoverDelay = delay
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: delay)
    }
    override func mouseExited(with event: NSEvent) {
        hovering = false
        hideGuide()
    }
    override func draw(_ dirtyRect: NSRect) {
        if hovering {
            NSColor.controlAccentColor.withAlphaComponent(0.24).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 3), xRadius: 7, yRadius: 7).fill()
        }
        let arrow = "↔" as NSString
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: NSColor.labelColor
        ]
        let size = arrow.size(withAttributes: style)
        arrow.draw(at: NSPoint(x: floor(bounds.midX - size.width / 2), y: floor(bounds.midY - size.height / 2)),
                   withAttributes: style)
    }
    override func mouseDown(with event: NSEvent) {
        hideGuide()
        guard let window, begin?() == true else { return }
        var clicked = false
        let initialMouse = window.convertPoint(toScreen: event.locationInWindow)
        let tracking = DeskTabTracking(in: window)
        var destination: CGPoint?
        var dragged = false
        let cancellation = DeskTabOperation()
        let escapeMonitor = WindowAccess.escapeMonitor { event in
            if event.keyCode == 53 { cancellation.cancel() }
        }
        NSCursor.closedHand.push()
        defer {
            if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
            NSCursor.pop()
            if clicked, tracking.current, self.window === window, let pick {
                pick()
            } else {
                finish?(tracking.current && self.window === window ? destination : nil)
            }
        }
        while let next = tracking.nextEvent(while: { cancellation.active && self.window === window }) {
            if next.type == .keyDown {
                if next.keyCode == 53 { return } // Own-app Escape; global monitor handles another key owner.
                NSApp.sendEvent(next)
                continue
            }
            let point = next.window === window ? window.convertPoint(toScreen: next.locationInWindow) : NSEvent.mouseLocation
            let dx = point.x - initialMouse.x, dy = point.y - initialMouse.y
            dragged = dragged || hypot(dx, dy) >= 5
            if next.type == .leftMouseUp {
                if dragged { destination = point }
                clicked = !dragged
                return
            }
            if dragged { preview?(point) }
        }
    }
}

private final class DeskTabPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Main-thread UI/assignment ownership. All Dock and window AX reads run on the
/// serial utility queue. Tab reservations and explicit gestures resize members;
/// strips never minimize or hide other apps.
final class DeskZoneTabs: ObservableObject {
    static let shared = DeskZoneTabs()
    @Published var enabled = UserDefaults.standard.bool(forKey: "DeskZoneTabs.enabled") {
        didSet {
            reservationRequest?.cancel()
            UserDefaults.standard.set(enabled, forKey: "DeskZoneTabs.enabled")
            if !enabled { operation?.cancel(); hide(); groups = []; generation += 1 }
            refresh()
        }
    }
    @Published var badges = UserDefaults.standard.bool(forKey: "DeskZoneTabs.badges") {
        didSet { UserDefaults.standard.set(badges, forKey: "DeskZoneTabs.badges"); generation += 1; refresh() }
    }
    @Published var privateTitles = UserDefaults.standard.bool(forKey: "DeskZoneTabs.privateTitles") {
        didSet { UserDefaults.standard.set(privateTitles, forKey: "DeskZoneTabs.privateTitles"); refresh() }
    }
    private let zonePicker = StackZonePicker()
    @Published fileprivate var selectionError: String?
    @Published private(set) var status = "Zone tabs are off."
    @Published fileprivate var groups: [DeskTabGroup] = []
    private var panels: [String: DeskTabPanel] = [:]
    private var settingsWindow: NSWindow?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private let queue = DispatchQueue(label: "org.squirky.app.zone-tabs", qos: .utility)
    private let reader = DeskDockBadgeReader()
    private var busy = false
    private var displayGate = DeskTabDisplayGate()
    private var displayOperation = DeskTabOperation()
    private var pauseApplied = false
    var displayChangeInProgress: Bool { displayGate.waiting }
    func setPaused(_ paused: Bool) {
        guard paused != pauseApplied else { return }
        pauseApplied = paused
        cancelDeskSnapGesture()
        invalidateDisplayWork()
        if paused {
            status = "Squirky is paused."
        } else {
            // A monitor may have changed while the pause was active.
            displayGate.invalidate()
            recoverySchedule.reset()
            refresh()
        }
    }
    func placementStillValid() -> () -> Bool {
        let token = displayOperation
        let ready = !displayChangeInProgress
        return { ready && token.active && !deskWindowManagementPaused }
    }
    private var generation = 0
    private var selected: UInt32?
    private var operation: DeskTabOperation?
    private var selectionRequest: DeskTabOperation?
    private var selectionClicks = 0
    private var selectionStage = "idle"
    private var selectionTargetConfirmed = false
    private var trackingButtonCount = 0
    private var isSelectingWindow: Bool { selectionRequest?.active == true }
    private var rendered: [String: String] = [:]
    // Window IDs are session-only identities. Never persist them across launches.
    private var tabOrders: [DeskZoneTabKey: [UInt32]] = [:]
    private static let orderKey = "DeskZoneTabs.appOrder.v1"
    private var history = UserDefaults.standard.data(forKey: DeskZoneTabs.orderKey)
        .flatMap { try? JSONDecoder().decode(DeskTabHistory.self, from: $0) } ?? DeskTabHistory()
    private var diagnosticData: Data?
    private var inputGroupCount = 0
    private var visibleWindowCount = 0
    private var observedWindowOrder: [UInt32: Int] = [:]
    private var displayEvents: [String] = []
    private var frontmostMembers: [String: UInt32] = [:]
    private var pollSchedule = DeskTabPollSchedule()
    private var recoverySchedule = DeskZoneTabRecoverySchedule()
    private var recoveryIgnoredWindowIDs: Set<UInt32> = []
    private(set) var isDraggingStack = false
    private var movingStackIDs: Set<UInt32> = []
    private var workspaceMoveIDs: Set<UInt32> = []
    private struct Reservation {
        let element: AXUIElement
        let key: DeskZoneTabKey
        let full: CGRect
        let content: CGRect
        var releaseAttempts = 0
    }
    private var reservations: [UInt32: Reservation] = [:]
    private var reservationBusy = false
    private var reservationRequest: DeskTabOperation?
    private var reservationIDs: Set<UInt32> = []
    private var reservedGroupIDs: Set<String> = []
    private var reservationFailures = 0
    private var reservationAttempts = DeskReservationAttempts()
    private var rebaseRecoveryAfterWorkAreaChange = false

    /// A newcomer can land under an existing strip in one snap.
    func snapFrame(in full: CGRect, key: DeskZoneTabKey) -> CGRect {
        guard enabled, !deskWindowManagementPaused, !displayChangeInProgress, reservedGroupIDs.contains(key.id),
              let group = groups.first(where: { $0.key == key }),
              DeskZoneTabRules.canKeepStrip(verifiedArea: group.area, nextArea: full)
        else { return full }
        return DeskZoneTabRules.contentRect(in: full) ?? full
    }
    var isHandlingStackMove: Bool { isDraggingStack || !movingStackIDs.isEmpty || !workspaceMoveIDs.isEmpty }
    func isMovingStackWindow(_ element: AXUIElement) -> Bool {
        guard let id = getWindowID(from: element) else { return false }
        return movingStackIDs.contains(id) || reservationIDs.contains(id) || workspaceMoveIDs.contains(id)
    }
    /// A workspace and the tab strip must never issue competing AX frame writes.
    func beginWorkspaceMove(ids: Set<UInt32>) -> Bool {
        guard !displayChangeInProgress, !isHandlingStackMove,
              !reservationBusy, !isSelectingWindow, trackingButtonCount == 0, !suspended else { return false }
        generation += 1
        for id in ids { deskSnapRequests.cancel(id) }
        workspaceMoveIDs = ids
        return true
    }

    func endWorkspaceMove() {
        workspaceMoveIDs.removeAll()
        refresh(allowRecovery: false)
    }

    /// Capture enough information to restore the original tab order and reserved title-bar space.
    func releaseWorkspaceWindow(_ id: UInt32) -> (AXUIElement) -> Void {
        let assignment = PlacedWindows.assignment(for: id)
        let reservation = reservations.removeValue(forKey: id)
        let order = assignment.flatMap { tabOrders[$0.tabKey] }
        let previouslyIgnored = recoveryIgnoredWindowIDs.contains(id)
        if assignment != nil { PlacedWindows.unplace(windowId: id) }
        recoveryIgnoredWindowIDs.insert(id)
        return { [weak self] element in
            guard let self else { return }
            if !previouslyIgnored { recoveryIgnoredWindowIDs.remove(id) }
            guard var assignment, PlacedWindows.assignment(for: id) == nil,
                  let screen = NSScreen.screens.first(where: { screen in
                      guard let number = getScreenNumber(screen: screen) else { return false }
                      if let uuid = assignment.displayUUID {
                          return SpaceLayoutPreferences.displayUUID(for: number) == uuid
                      }
                      return number == assignment.screenNumber
                  }), let number = getScreenNumber(screen: screen),
                  SpaceLayoutPreferences.getCurrentSpaceNumber(on: screen) == assignment.workspaceNumber
            else { return }
            assignment.screenNumber = number
            guard let currentArea = area(for: assignment) else { return }
            if let reservation, reservation.full.equalTo(currentArea) {
                reservations[id] = Reservation(element: element, key: assignment.tabKey,
                                               full: currentArea, content: reservation.content)
            }
            if let order { tabOrders[assignment.tabKey] = order }
            PlacedWindows.restore(assignment, element: element)
        }
    }

    func cancelFrameReservationForUserInput() {
        reservationRequest?.cancel()
        reservationIDs = []
    }
    var visibleCaptureWindowIDs: Set<CGWindowID> {
        Set(panels.values.filter(\.isVisible).map { CGWindowID($0.windowNumber) })
    }
    func ownsStrip(at point: CGPoint) -> Bool {
        panels.values.contains { $0.isVisible && $0.frame.contains(point) }
    }
    @Published fileprivate var stateSummary = ""

    /// Local feature diagnostics contain counts and our own panel geometry only;
    /// no app/window titles, message contents, or badge text are exported.
    private func writeDiagnostic() {
        // Only persist completed snapshots. Transient in-flight flags would
        // otherwise rewrite the diagnostics file on every background poll.
        guard !busy, !reservationBusy else { return }
        let spaceFor = SpaceLayoutPreferences.spaceSnapshot()
        let payload: [String: Any] = [
            "recentDisplayEvents": displayEvents, "waitingForDisplays": displayGate.waiting, "displayAsleep": displayGate.asleep,
            "paused": deskWindowManagementPaused,
            "reservedWindows": reservations.count, "reservationFailures": reservationFailures,
            "reservingFrames": reservationBusy,
            "selectionClicks": selectionClicks,
            "selectionStage": selectionRequest != nil && !isSelectingWindow ? "cancelled" : selectionStage,
            "selectionPending": isSelectingWindow, "selectionTargetConfirmed": selectionTargetConfirmed,
            "trackingButtons": trackingButtonCount,
            "stackDragging": isDraggingStack, "stackMovingWindows": movingStackIDs.count,
            "enabled": enabled, "trusted": AXIsProcessTrusted(), "ready": deskZonesReady.isReady,
            "assignments": PlacedWindows.assignments.count,
            "assignmentSpaces": Array(Set(PlacedWindows.assignments.values.map(\.workspaceNumber))).sorted(),
            "currentSpace": spaceFor(nil) ?? -1,
            "activationPolicy": NSApp.activationPolicy().rawValue,
            "displaySpaces": NSScreen.screens.map { ["display": getScreenNumber(screen: $0) ?? -1,
                                                        "space": spaceFor($0) ?? -1] },
            "inputGroups": inputGroupCount, "groups": groups.count,
            "recoveryAttempts": recoverySchedule.attempts, "recoveryIgnoredWindows": recoveryIgnoredWindowIDs.count,
            "visibleWindows": visibleWindowCount, "suspended": suspended,
            "editing": isEditing, "quickSnapping": isQuickSnapping,
            "fitting": isFitting, "moving": isMovingAWindow, "snapResizing": isSnapResizing,
            "status": status, "selectionError": selectionError ?? "",
            "screens": NSScreen.screens.map { ["x": $0.frame.minX, "y": $0.frame.minY, "width": $0.frame.width, "height": $0.frame.height] },
            "panels": panels.values.map { ["visible": $0.isVisible, "x": $0.frame.minX, "y": $0.frame.minY,
                                              "alpha": $0.alphaValue, "occluded": !$0.occlusionState.contains(.visible),
                                              "onActiveSpace": $0.isOnActiveSpace, "level": $0.level.rawValue,
                                              "width": $0.frame.width, "height": $0.frame.height,
                                              "viewWidth": $0.contentView?.frame.width ?? -1,
                                              "viewHeight": $0.contentView?.frame.height ?? -1] }
        ]
        let summary = "Tracked windows: \(PlacedWindows.assignments.count) · matched stacks: \(inputGroupCount) · visible stacks: \(groups.count)"
        if stateSummary != summary { stateSummary = summary }
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
              data != diagnosticData else { return }
        diagnosticData = data
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Squirky/Diagnostics", isDirectory: true)
        queue.async {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                        attributes: [.posixPermissions: 0o700])
                let url = folder.appendingPathComponent("zone-tabs.json")
                try data.write(to: url, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            } catch { /* Diagnostics must not interrupt window controls. */ }
        }
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            guard let self, !displayGate.asleep else { return }
            // Only query elapsed time. No event contents or keycodes are read.
            let inputs: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
            let age = inputs.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
            let settling = displayGate.waiting || (enabled && recoverySchedule.pending)
            if pollSchedule.due(inputAge: age, settling: settling) { refresh() }
        }
        timer?.tolerance = 0.15
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.recordDisplayEvent("sleep")
                cancelDeskSnapGesture()
                self?.displayGate.sleep()
                self?.invalidateDisplayWork()
            })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.recordDisplayEvent("wake")
                self?.displayGate.wake()
                self?.invalidateDisplayWork()
                self?.refresh()
            })
        }
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                if name == NSWorkspace.activeSpaceDidChangeNotification {
                    self?.displayGate.invalidate()
                    self?.invalidateDisplayWork()
                }
                // A different app becoming active does not invalidate these
                // stacks. Keep their controls available while refreshing focus.
                self?.generation += 1; self?.refresh()
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: .deskZoneAssignmentsChanged, object: nil, queue: .main) { [weak self] notification in
            if let id = notification.userInfo?["removedWindowID"] as? UInt32 {
                self?.recoveryIgnoredWindowIDs.insert(id)
                self?.reservationAttempts.clear(id)
            }
            if let id = notification.userInfo?["placedWindowID"] as? UInt32 {
                self?.recoveryIgnoredWindowIDs.remove(id)
                self?.reservationAttempts.clear(id)
            }
            self?.operation?.cancel(); self?.reservationRequest?.cancel()
            self?.generation += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self?.refresh() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            // Reading the screens detects a real change. Duplicate AppKit
            // notifications for an unchanged desktop should not blink its strips.
            self?.refresh()
        })
        refresh()
    }

    private func recordDisplayEvent(_ event: String) {
        displayEvents.append("\(Int(Date().timeIntervalSince1970)) \(event)")
        if displayEvents.count > 12 { displayEvents.removeFirst() }
    }

    private func invalidateDisplayWork() {
        cancelDisplayOperations()
        reservedGroupIDs.removeAll()
        rendered.removeAll()
        hide()
    }

    private func cancelDisplayOperations() {
        deskSnapRequests.cancelAll()
        displayOperation.cancel()
        displayOperation = DeskTabOperation()
        operation?.cancel()
        selectionRequest?.cancel()
        reservationRequest?.cancel()
        generation += 1
    }

    private func displaysReady() -> Bool {
        guard !displayGate.asleep else { return false }
        let screens = NSScreen.screens
        var snapshot = DeskTabDisplayGate.Snapshot()
        for screen in screens {
            guard let number = getScreenNumber(screen: screen),
                  let uuid = SpaceLayoutPreferences.displayUUID(for: number) else { break }
            snapshot[number] = .init(uuid: uuid, bounds: CGDisplayBounds(CGDirectDisplayID(number)),
                                     scale: screen.backingScaleFactor, workArea: screen.visibleFrame)
        }
        let old = displayGate.stable
        let wasWaiting = displayGate.waiting
        let wasWorkAreaOnly = displayGate.waitingForWorkArea
        guard displayGate.ready(snapshot.count == screens.count ? snapshot : [:],
                                now: ProcessInfo.processInfo.systemUptime) else {
            if displayGate.waitingForWorkArea {
                if !wasWaiting { cancelDisplayOperations() }
            } else if !wasWaiting || wasWorkAreaOnly {
                cancelDeskSnapGesture()
                invalidateDisplayWork()
            }
            return false
        }
        if wasWorkAreaOnly {
            rebaseRecoveryAfterWorkAreaChange = true
            recordDisplayEvent("work area settled screens=\(snapshot.count)")
            return true
        }
        if wasWaiting {
            // Never release a reservation using coordinates from the old desktop.
            let identities = snapshot.mapValues(\.uuid)
            for assignment in Array(PlacedWindows.assignments.values) {
                let id = assignment.windowId
                guard let number = DeskRememberedDisplay.screenNumber(uuid: assignment.displayUUID, connected: identities) else {
                    PlacedWindows.unplace(windowId: id)
                    recoveryIgnoredWindowIDs.remove(id) // System relocation can be recovered.
                    continue
                }
                if number != assignment.screenNumber {
                    PlacedWindows.rebind(windowId: id, toDisplayNumber: number)
                }
            }
            reservations = reservations.compactMapValues { record in
                guard let original = old[record.key.display],
                      let number = DeskRememberedDisplay.screenNumber(uuid: original.uuid, connected: identities),
                      snapshot[number]?.sharesCoordinates(with: original) == true else { return nil }
                let key = DeskZoneTabKey(display: number, space: record.key.space, layoutID: record.key.layoutID,
                                         zones: record.key.zones, grid: record.key.grid)
                return Reservation(element: record.element, key: key, full: record.full, content: record.content)
            }
            recordDisplayEvent("settled screens=\(snapshot.count) tracked=\(PlacedWindows.assignments.count)")
            // Remap a saved order as a unit. Two displays may exchange numbers.
            var reboundOrders: [DeskZoneTabKey: [UInt32]] = [:]
            for order in tabOrders.values {
                for id in order {
                    if let key = PlacedWindows.assignments[id]?.tabKey {
                        reboundOrders[key, default: []].append(id)
                    }
                }
            }
            tabOrders = reboundOrders
            rebaseRecoveryAfterWorkAreaChange = false
            recoverySchedule.reset()
        }
        return true
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observers.removeAll()
        displayGate.invalidate()
        invalidateDisplayWork()
    }

    func showWindow() {
        start()
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 610, height: 570),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "Squirky — Zone tabs"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: DeskZoneTabsSettings(model: self))
            window.center(); settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func hide() { panels.values.forEach { $0.orderOut(nil) } }

    private func area(for assignment: ZoneAssignment) -> CGRect? {
        guard let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue == assignment.screenNumber
        }), let layout = userLayouts.layouts[assignment.layoutName], layout.id == assignment.layoutId else { return nil }
        let current = (spaceLayoutPreferences.get(screenNumber: assignment.screenNumber, spaceNumber: assignment.workspaceNumber) ?? "Side by Side")
        guard current == assignment.layoutName else { return nil }
        if let grid = assignment.gridSelection, let config = layout.gridConfig {
            return config.getSelectionAXRect(fromRow: grid.minRow, fromCol: grid.minCol,
                                            toRow: grid.maxRow, toCol: grid.maxCol, on: screen)
        }
        let rects = assignment.tabKey.zones.compactMap { layout.sectionConfigs[$0]?.getAXRect(on: screen) }
        guard rects.count == assignment.tabKey.zones.count, let first = rects.first else { return nil }
        let union = rects.dropFirst().reduce(first) { $0.union($1) }
        // Irregular spans must not put a strip over an unrelated zone.
        let sum = rects.reduce(CGFloat(0)) { $0 + $1.width * $1.height }
        guard abs(union.width * union.height - sum) <= max(4, sum * 0.01) else { return nil }
        return union
    }

    private var suspended: Bool {
        // Existing move/fitting flags can outlive the physical gesture (for
        // example a mouse-up delivered to Squirky' own settings window).
        // Do not let a stale gesture flag suppress the strip indefinitely.
        let inputActive = NSEvent.pressedMouseButtons != 0 || isSnapKeyPressed() ||
            isModifierKeyPressed(named: appSettings.modifierKey)
        return deskWindowManagementPaused || displayChangeInProgress || isEditing || isQuickSnapping || ((isFitting || isMovingAWindow || isSnapResizing) && inputActive)
    }

    fileprivate func refresh(allowRecovery: Bool = true) {
        defer { writeDiagnostic() }
        let paused = deskWindowManagementPaused
        if paused != pauseApplied { setPaused(paused); return }
        guard !paused, timer != nil, displaysReady() else { return }
        guard !isHandlingStackMove, !isSelectingWindow, !reservationBusy, trackingButtonCount == 0 else { return }
        guard enabled else { hide(); status = "Zone tabs are off."; reconcileReservations(for: [], completion: {}); return }
        guard AXIsProcessTrusted() else { hide(); status = "Choose apps to control in Squirky Settings → Privacy."; return }
        guard !busy else { return }
        guard !suspended else {
            hide()
            status = isEditing ? "Tabs paused while editing the layout." : "Tabs paused while snapping or moving a window."
            return
        }
        let spaceFor = SpaceLayoutPreferences.spaceSnapshot()
        let activeSpaces = Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap { screen -> (Int, Int)? in
            guard let number = getScreenNumber(screen: screen), let space = spaceFor(screen) else { return nil }
            return (number, space)
        })
        if deskZonesReady.isReady && allowRecovery {
            let context = NSScreen.screens.compactMap { screen -> String? in
                guard let number = getScreenNumber(screen: screen), let space = activeSpaces[number] else { return nil }
                let name = spaceLayoutPreferences.get(screenNumber: number, spaceNumber: space) ?? "Side by Side"
                guard let layout = userLayouts.layouts[name] else { return nil }
                let geometry = layout.sectionConfigs.keys.sorted().compactMap { layout.sectionConfigs[$0]?.getAXRect(on: screen) }.map { NSStringFromRect($0) }.joined(separator: ";")
                return "\(number):\(space):\(layout.id):\(NSStringFromRect(screen.frame)):\(geometry)"
            }.sorted().joined(separator: "|")
            if rebaseRecoveryAfterWorkAreaChange {
                recoverySchedule.rebase(context: context)
                rebaseRecoveryAfterWorkAreaChange = false
            }
            recoverySchedule.update(context: context, now: ProcessInfo.processInfo.systemUptime)
            if recoverySchedule.takeAttempt(now: ProcessInfo.processInfo.systemUptime) {
                recoverExistingStacks()
                return
            }
        }
        let assignments = PlacedWindows.assignments.values.sorted { $0.assignedAt < $1.assignedAt }
        var input: [DeskTabGroup] = []
        for assignment in assignments.prefix(48) where activeSpaces[assignment.screenNumber] == assignment.workspaceNumber {
            guard let element = PlacedWindows.elements[assignment.windowId], let area = area(for: assignment), area.width >= 150 else { continue }
            let identity = assignment.appIdentity
            let member = DeskTabMember(id: assignment.windowId, element: element,
                                       app: identity?.localizedName ?? "Application",
                                       bundleID: identity?.bundleIdentifier ?? "", title: "")
            if let index = input.firstIndex(where: { $0.key == assignment.tabKey }) { input[index].members.append(member) }
            else { input.append(DeskTabGroup(key: assignment.tabKey, label: "\(assignment.layoutName) · zone \(assignment.zoneNumbers.map(String.init).joined(separator: "+"))", area: area, members: [member])) }
        }
        // A single snapped window does not need a tab strip. Snap another window
        // into exactly the same area to form a stack.
        input.removeAll { $0.members.count < 2 }
        for group in input {
            appZoneHistory.rememberTabGroup(group.members.compactMap { PlacedWindows.assignments[$0.id] })
        }
        inputGroupCount = input.count
        if status == "Zone tabs are off." { status = "Refreshing zone stacks…" }
        busy = true
        let version = generation
        let wantBadges = badges
        let readTitles = !privateTitles
        let ownedReservations = reservations
        let cachedTitles = Dictionary(uniqueKeysWithValues: groups.flatMap { $0.members.map { ($0.id, $0.title) } })
        queue.async { [self, input] in
            guard let visible = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
                // A failed WindowServer read is unknown, never an empty desktop.
                DispatchQueue.main.async { [self] in busy = false }
                return
            }
            let visibleIDs = Set(visible.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value })
            let focused = Self.boundedFocusedWindow()
            let focusedID = focused.flatMap { getWindowID(from: $0) }
            let snapshot = reader.read(bundleIDs: wantBadges ? Set(input.flatMap { $0.members.map(\.bundleID) }.filter { !$0.isEmpty }) : [])
            let windowFrames = Dictionary(uniqueKeysWithValues: visible.compactMap { item -> (UInt32, CGRect)? in
                guard let id = (item[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                      let bounds = item[kCGWindowBounds as String] as? NSDictionary,
                      let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
                return (id, frame)
            })
            let windowOrder = visible.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value }
            var output: [DeskTabGroup] = []
            let deadline = ProcessInfo.processInfo.systemUptime + 0.7
            for var group in input {
                var members: [DeskTabMember] = []
                for var member in group.members {
                    // Only windows on this Space and actually on screen join the strip.
                    guard visibleIDs.contains(member.id), let frame = windowFrames[member.id] else { continue }
                    // A stale assignment cannot attach tabs to a manually moved
                    // or resized window. Accept our old reservation while the
                    // Dock changes the work area; reconciliation migrates it.
                    let owned = ownedReservations[member.id]
                    guard DeskZoneTabRules.matchesStackArea(frame, zone: group.area) ||
                        (owned?.key == group.key && owned.map {
                            DeskZoneTabRules.canRestore(frame, reserved: $0.content) ||
                            DeskZoneTabRules.contentRect(in: group.area).map { DeskZoneTabRules.usableReservedFrame(frame, expected: $0) } == true ||
                            DeskZoneTabRules.matchesDockAdjustedReservation(frame, oldFull: $0.full, newFull: group.area)
                        } == true) else { continue }
                    // Membership is a complete WindowServer geometry pass. Slow
                    // titles/badges must not truncate later stacks or unplace them.
                    member.title = readTitles ? (cachedTitles[member.id] ?? member.app) : member.app
                    if readTitles && ProcessInfo.processInfo.systemUptime < deadline {
                        AXUIElementSetMessagingTimeout(member.element, 0.05)
                        var title: CFTypeRef?
                        if AXUIElementCopyAttributeValue(member.element, kAXTitleAttribute as CFString, &title) == .success,
                           let text = title as? String { member.title = text }
                    }
                    member.badge = snapshot.values[member.bundleID]
                    member.unavailable = wantBadges && snapshot.unavailable.contains(member.bundleID)
                    members.append(member)
                }
                group.members = members
                if members.count > 1 { output.append(group) }
            }
            let result = output
            let frontMembers = Dictionary(uniqueKeysWithValues: result.compactMap { group -> (String, UInt32)? in
                let ids = Set(group.members.map(\.id))
                guard let first = windowOrder.first(where: { ids.contains($0) }) else { return nil }
                return (group.id, first)
            })
            DispatchQueue.main.async { [self] in
                busy = false
                visibleWindowCount = visibleIDs.count
                defer { writeDiagnostic() }
                guard enabled, generation == version, !isHandlingStackMove, !isSelectingWindow, trackingButtonCount == 0, !suspended else { return }
                groups = orderedGroups(result); selected = focusedID
                frontmostMembers = frontMembers
                observedWindowOrder = Dictionary(uniqueKeysWithValues: windowOrder.enumerated().map { ($0.element, $0.offset) })
                status = result.isEmpty ? "Snap two windows into the same zone to create tabs." : "\(result.count) zone stack(s). Badges are app-wide."
                reconcileReservations(for: result) { [self] in
                    guard enabled, generation == version, !isHandlingStackMove, !isSelectingWindow, trackingButtonCount == 0, !suspended else { return }
                    // Tabs belong to visible stacks on the current Space, not
                    // to the frontmost app. Otherwise focusing an unrelated app
                    // removes the very controls needed to return to a stack.
                    render()
                }
            }
        }
    }

    var activeGroupCount: Int { groups.count }
    var rememberedApps: Set<String> { history.rememberedApps }

    // Do not reattach explicitly detached windows when permissions change.
    func windowAccessChanged() {
        guard enabled, timer != nil else { return }
        recoverySchedule.reset()
        refresh()
    }

    func findExistingStacks() {
        recoveryIgnoredWindowIDs.removeAll()
        reservationAttempts = DeskReservationAttempts()
        recoverySchedule.reset()
        refresh()
    }

    /// Recover membership from live windows, never from persisted raw window IDs.
    /// This changes no frames/focus and requires at least two exact zone matches.
    private func recoverExistingStacks() {
        var targets: [ZoneAssignment] = []
        var areas: [CGRect] = []
        for screen in NSScreen.screens {
            guard let number = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue,
                  let space = SpaceLayoutPreferences.getCurrentSpaceNumber(on: screen) else { continue }
            let layoutName = (spaceLayoutPreferences.get(screenNumber: number, spaceNumber: space) ?? "Side by Side")
            guard let layout = userLayouts.layouts[layoutName], layout.layoutType == .zone else { continue }
            let remembered = appZoneHistory.history.values
                .filter { $0.layoutId == layout.id && $0.gridSelection == nil }
                .map(\.zoneNumbers)
                .sorted { $0.lexicographicallyPrecedes($1) }
            let selections = DeskZoneTabRules.recoveryZoneSets(singleZones: Array(layout.sectionConfigs.keys), remembered: remembered)
            for zones in selections {
                let target = ZoneAssignment(windowId: 0, appIdentity: nil, screenNumber: number,
                                            workspaceNumber: space, layoutId: layout.id, layoutName: layoutName,
                                            zoneNumbers: zones, gridSelection: nil, originalFrame: nil, assignedAt: Date())
                if let rect = area(for: target) { targets.append(target); areas.append(rect) }
            }
        }
        let version = generation
        busy = true
        status = "Finding windows already snapped into zones…"
        let ignored = recoveryIgnoredWindowIDs
        queue.async { [self, targets, areas, ignored] in
            let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            var candidates: [pid_t: [UInt32: Int]] = [:]
            for window in info {
                guard (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                      let pid = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                      pid != ProcessInfo.processInfo.processIdentifier,
                      let id = (window[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                      !ignored.contains(id),
                      let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                      let frame = CGRect(dictionaryRepresentation: bounds),
                      let index = areas.firstIndex(where: { DeskZoneTabRules.matchesRecoveryArea(frame, zone: $0) }) else { continue }
                candidates[pid, default: [:]][id] = index
            }
            var found: [(UInt32, Int, AXUIElement, AppIdentity, CGRect)] = []
            let deadline = ProcessInfo.processInfo.systemUptime + 2
            for (pid, ids) in candidates {
                guard ProcessInfo.processInfo.systemUptime < deadline,
                      let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular else { continue }
                guard WindowAccess.allows(app.bundleIdentifier) else { continue }
                let root = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(root, 0.1)
                var value: CFTypeRef?
                guard AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &value) == .success,
                      let windows = value as? [AXUIElement] else { continue }
                for element in windows.prefix(48) {
                    guard ProcessInfo.processInfo.systemUptime < deadline else { break }
                    AXUIElementSetMessagingTimeout(element, 0.1)
                    guard let id = getWindowID(from: element), let index = ids[id],
                          let position = copyAXPoint(element, attribute: kAXPositionAttribute),
                          let size = copyAXSize(element, attribute: kAXSizeAttribute),
                          DeskZoneTabRules.matchesRecoveryArea(CGRect(origin: position, size: size), zone: areas[index]) else { continue }
                    var role: CFTypeRef?
                    guard AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &role) == .success,
                          role as? String == kAXStandardWindowSubrole else { continue }
                    var full: CFTypeRef?
                    AXUIElementCopyAttributeValue(element, "AXFullScreen" as CFString, &full)
                    guard (full as? NSNumber)?.boolValue != true else { continue }
                    found.append((id, index, element, AppIdentity(app: app), CGRect(origin: position, size: size)))
                }
            }
            let matches = found
            DispatchQueue.main.async { [self] in
                busy = false
                guard enabled, generation == version, !suspended else { refresh(allowRecovery: false); return }
                let grouped = Dictionary(grouping: matches, by: { $0.1 })
                for (index, members) in grouped where members.count > 1 {
                    let target = targets[index]
                    guard area(for: target) == areas[index] else { continue }
                    let allowed = members.filter { !recoveryIgnoredWindowIDs.contains($0.0) && !appSettings.isExcluded(appIdentity: $0.3) }
                    guard allowed.count > 1 else { continue }
                    for (id, _, element, _, frame) in allowed where !PlacedWindows.isPlaced(windowId: id) {
                        // This exact previously reserved shape is owned only after
                        // two live windows independently match the same zone.
                        if DeskZoneTabRules.matchesShiftedReservation(frame, zone: areas[index]) {
                            reservations[id] = Reservation(element: element, key: target.tabKey,
                                                           full: areas[index], content: frame)
                        }
                        PlacedWindows.place(windowId: id, screenNumber: target.screenNumber,
                                            workspaceNumber: target.workspaceNumber, layoutName: target.layoutName,
                                            zoneNumbers: target.zoneNumbers, gridSelection: nil, element: element)
                    }
                }
                refresh(allowRecovery: false)
            }
        }
    }

    /// Reserve only exact managed geometry. Never pull a user-moved frame back.
    private func reconcileReservations(for wanted: [DeskTabGroup], completion: @escaping () -> Void) {
        guard !reservationBusy else { return }
        let old = reservations
        let wantedIDs = Set(wanted.flatMap { $0.members.map(\.id) })
        let spaceFor = SpaceLayoutPreferences.spaceSnapshot()
        let activeSpaces = Dictionary(uniqueKeysWithValues: NSScreen.screens.compactMap { screen -> (Int, Int)? in
            guard let number = getScreenNumber(screen: screen),
                  let space = spaceFor(screen) else { return nil }
            return (number, space)
        })
        let connectedDisplays = Set(NSScreen.screens.compactMap { getScreenNumber(screen: $0) })
        let currentAreas = old.reduce(into: [UInt32: CGRect]()) { areas, entry in
            if let assignment = PlacedWindows.assignment(for: entry.key), assignment.tabKey == entry.value.key {
                areas[entry.key] = area(for: assignment)
            }
        }
        let keepInactive = enabled
        let request = DeskTabOperation()
        reservationRequest = request
        reservationBusy = true
        // Keep a known strip visible until its replacement geometry is verified.
        let wantedGroupIDs = Set(wanted.map(\.id))
        for (id, panel) in panels where panel.isVisible && !wantedGroupIDs.contains(id) { panel.orderOut(nil) }
        queue.async { [self] in
            // Passive polls must not become AX frame transactions. If every
            // member still occupies its reserved content rectangle and no
            // ownership changes, there is nothing to write or release.
            if Set(old.keys) == wantedIDs,
               let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
                let frames = Dictionary(uniqueKeysWithValues: info.compactMap { item -> (UInt32, CGRect)? in
                    guard let id = (item[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                          let bounds = item[kCGWindowBounds as String] as? NSDictionary,
                          let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
                    return (id, frame)
                })
                if wanted.allSatisfy({ group in
                    guard let content = DeskZoneTabRules.contentRect(in: group.area) else { return false }
                    return group.members.allSatisfy { member in
                        old[member.id]?.key == group.key &&
                        frames[member.id].map { DeskZoneTabRules.usableReservedFrame($0, expected: content) } == true
                    }
                }) {
                    DispatchQueue.main.async { [self] in
                        if request.active {
                            reservedGroupIDs = Set(wanted.map(\.id))
                            reservationFailures = 0
                            if selectionError?.hasPrefix("Some windows could not leave room") == true { selectionError = nil }
                        }
                        reservationBusy = false
                        reservationRequest = nil
                        completion()
                        writeDiagnostic()
                    }
                    return
                }
            }
            var next = old
            var failures = 0
            var attempted: [UInt32: (AXUIElement, CGRect, CGRect)] = [:]
            var releasing = Set<UInt32>()
            // Suppress AX notifications only for actual mutations, not passive polls.
            func write(_ id: UInt32, _ element: AXUIElement, _ frame: CGRect) -> Bool {
                guard request.active, !CGEventSource.buttonState(.combinedSessionState, button: .left) else { return false }
                let acquired = DispatchQueue.main.sync {
                    guard request.active, !deskWindowManagementPaused else { return false }
                    deskSnapRequests.cancel(id)
                    self.reservationIDs.insert(id)
                    return true
                }
                return acquired && Self.setStackFrame(frame, on: element, request: request)
            }
            for (id, record) in old where !wantedIDs.contains(id) {
                guard connectedDisplays.contains(record.key.display) else { next.removeValue(forKey: id); continue }
                guard let currentSpace = activeSpaces[record.key.display] else { continue }
                if keepInactive && record.key.space != currentSpace { continue }
                AXUIElementSetMessagingTimeout(record.element, 0.3)
                guard let current = Self.stackFrame(record.element) else { next.removeValue(forKey: id); continue }
                let target = currentAreas[id] ?? record.full
                guard !DeskZoneTabRules.canRestore(current, reserved: target),
                      DeskZoneTabRules.canRestore(current, reserved: record.content) ||
                      DeskZoneTabRules.matchesDockAdjustedReservation(current, oldFull: record.full, newFull: target)
                else { next.removeValue(forKey: id); continue }
                guard record.releaseAttempts < 2 else { failures += 1; continue }
                guard request.active, !CGEventSource.buttonState(.combinedSessionState, button: .left) else { break }
                attempted[id] = (record.element, current, target)
                releasing.insert(id)
                next[id]?.releaseAttempts += 1
                if !write(id, record.element, target) { failures += 1 }
                // Ownership is removed only after delayed frame readback.
            }
            for group in wanted where request.active {
                guard let content = DeskZoneTabRules.contentRect(in: group.area) else { failures += 1; continue }
                for member in group.members where request.active {
                    AXUIElementSetMessagingTimeout(member.element, 0.3)
                    guard let current = Self.stackFrame(member.element) else { continue }
                    if old[member.id]?.key == group.key && DeskZoneTabRules.usableReservedFrame(current, expected: content) {
                        next[member.id] = Reservation(element: member.element, key: group.key, full: group.area, content: current)
                        continue
                    }
                    if DeskZoneTabRules.matchesZone(current, zone: content, tolerance: 4) {
                        next[member.id] = Reservation(element: member.element, key: group.key, full: group.area, content: content)
                        continue
                    }
                    let previous = old[member.id]
                    let previousContent = previous?.key == group.key ? previous?.content : nil
                    let dockAdjusted = previous.flatMap { $0.key == group.key ? $0.full : nil }.map {
                        DeskZoneTabRules.matchesDockAdjustedReservation(current, oldFull: $0, newFull: group.area)
                    } == true
                    guard DeskZoneTabRules.canMigrateReservation(current: current, full: group.area,
                                                                previousContent: previousContent) || dockAdjusted else { continue }
                    guard !CGEventSource.buttonState(.combinedSessionState, button: .left) else { break }
                    let allowed = DispatchQueue.main.sync {
                        request.active && self.reservationAttempts.allow(member.id, target: content)
                    }
                    guard allowed else { failures += 1; continue }
                    attempted[member.id] = (member.element, current, content)
                    // Record before setters: even a failed setter may mutate one attribute.
                    next[member.id] = Reservation(element: member.element, key: group.key, full: group.area, content: content)
                    if !write(member.id, member.element, content) { failures += 1 }
                }
            }
            let saved = next, writes = attempted, writeFailures = failures, releases = releasing
            queue.asyncAfter(deadline: .now() + (writes.isEmpty ? 0 : 0.2)) { [self] in
                var settled = saved
                var totalFailures = writeFailures
                var rollback: [(UInt32, AXUIElement, CGRect)] = []
                for (id, change) in writes {
                    guard let actual = Self.stackFrame(change.0) else { settled.removeValue(forKey: id); continue }
                    if DeskZoneTabRules.matchesZone(actual, zone: change.2, tolerance: 4) {
                        if !wantedIDs.contains(id) { settled.removeValue(forKey: id) }
                        continue
                    }
                    totalFailures += 1
                    if releases.contains(id) {
                        // Never shrink a lone window back to its tab size. Keep
                        // a bounded retry only for geometry this release wrote.
                        if request.active, DeskZoneTabRules.canFinishRelease(actual, previous: change.1, target: change.2),
                           let record = settled[id] {
                            settled[id] = Reservation(element: record.element, key: record.key, full: record.full,
                                                      content: actual, releaseAttempts: record.releaseAttempts)
                        } else {
                            settled.removeValue(forKey: id)
                        }
                        continue
                    }
                    // A partial write is rolled back only while this request still
                    // owns the interaction. Cancellation or a new drag wins.
                    if request.active, !CGEventSource.buttonState(.combinedSessionState, button: .left) {
                        _ = write(id, change.0, change.1)
                        rollback.append((id, change.0, change.1))
                    }
                }
                let pending = settled, failed = totalFailures, rollbacks = rollback
                queue.asyncAfter(deadline: .now() + (rollback.isEmpty ? 0 : 0.2)) { [self] in
                    var final = pending
                    for (id, element, original) in rollbacks {
                        if let actual = Self.stackFrame(element), DeskZoneTabRules.matchesZone(actual, zone: original, tolerance: 4) {
                            if let record = old[id] { final[id] = record } else { final.removeValue(forKey: id) }
                        }
                        else if request.active, let actual = Self.stackFrame(element), let record = final[id] {
                            final[id] = Reservation(element: element, key: record.key,
                                                    full: old[id]?.full ?? original, content: actual)
                        }
                        // Failed rollback retains exact readback ownership and the error.
                    }
                    var verified = Set<String>()
                    if request.active {
                        for group in wanted {
                            guard let content = DeskZoneTabRules.contentRect(in: group.area),
                                  group.members.allSatisfy({ Self.stackFrame($0.element).map { DeskZoneTabRules.usableReservedFrame($0, expected: content) } == true }) else { continue }
                            verified.insert(group.id)
                        }
                    }
                    let result = final, ready = verified
                    DispatchQueue.main.async { [self] in
                        guard request.active else {
                            reservationIDs.removeAll()
                            reservationBusy = false
                            reservationRequest = nil
                            return
                        }
                        for group in wanted where ready.contains(group.id) {
                            for member in group.members { reservationAttempts.clear(member.id) }
                        }
                        reservations = result
                        reservedGroupIDs = ready
                        reservationFailures = failed
                        reservationIDs = []
                        reservationBusy = false
                        reservationRequest = nil
                        if failed > 0 { selectionError = "Some windows could not leave room for tabs. Their tab strip is hidden." }
                        else if !ready.isEmpty, selectionError?.hasPrefix("Some windows could not leave room") == true { selectionError = nil }
                        writeDiagnostic()
                        completion()
                    }
                }
            }
        }
    }

    private func render() {
        let ids = Set(groups.map(\.id))
        for key in Array(panels.keys) where !ids.contains(key) { panels.removeValue(forKey: key)?.close(); rendered.removeValue(forKey: key) }
        let top = DisplayCoordinates.current.primaryTop
        for group in groups {
            let panel: DeskTabPanel
            if let existing = panels[group.id] { panel = existing }
            else {
                panel = DeskTabPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                panel.level = .normal; panel.isFloatingPanel = false
                panel.isOpaque = false; panel.backgroundColor = .clear
                panel.hasShadow = true; panel.hidesOnDeactivate = false
                panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
                panels[group.id] = panel
            }
            guard reservedGroupIDs.contains(group.id) else { panel.orderOut(nil); continue }
            guard let frame = DeskZoneTabRules.stripRect(in: group.area, desktopTop: top) else { panel.orderOut(nil); continue }
            panel.title = "Squirky — \(group.label) tabs"
            if !NSEqualRects(panel.frame, frame.integral) { panel.setFrame(frame.integral, display: true) }
            let groupSelection = group.members.contains(where: { $0.id == selected }) ? selected : frontmostMembers[group.id]
            let fingerprint = "\(group.area)|" + group.members.map { String($0.id) }.joined(separator: ",")
            let oldScroll = panel.contentView?.subviews.compactMap { $0 as? NSScrollView }.first
            if rendered[group.id] != fingerprint {
                rendered[group.id] = fingerprint
                let strip = makeStrip(group: group, size: frame.size)
                panel.contentView = strip
                if let origin = oldScroll?.contentView.bounds.origin,
                   let scroll = strip.subviews.compactMap({ $0 as? NSScrollView }).first {
                    scroll.documentView?.scroll(origin)
                }
            } else if let document = oldScroll?.documentView as? DeskTabDocument {
                for member in group.members {
                    guard let (button, close) = document.controls[member.id] else { continue }
                    let title = privateTitles || member.title.isEmpty ? member.app : member.title
                    let active = member.id == groupSelection
                    guard button.title != title || button.badgeText != member.badge ||
                          button.isSelectedTab != active else { continue }
                    button.title = title
                    button.badgeText = member.badge
                    button.isSelectedTab = active
                    button.setAccessibilityValue(active ? "Selected" : "Not selected")
                    button.toolTip = tabHint(title, badge: member.badge)
                    close.toolTip = "Close \(title)"
                    close.setAccessibilityLabel("Close \(title) window")
                }
            }
            panel.contentView?.frame = NSRect(origin: .zero, size: frame.size)
            panel.contentView?.layoutSubtreeIfNeeded()
            // Keep each strip immediately above its stack, below unrelated
            // windows. Never promote every strip above all desktop apps.
            guard let memberID = frontmostMembers[group.id] else { panel.orderOut(nil); continue }
            let stripIndex = UInt32(exactly: panel.windowNumber).flatMap { observedWindowOrder[$0] }
            if !panel.isVisible || stripIndex.map({ $0 + 1 }) != observedWindowOrder[memberID] {
                panel.order(.above, relativeTo: Int(memberID))
            }
            panel.displayIfNeeded()
        }
    }

    private func trackButton(_ tracking: Bool) {
        trackingButtonCount = max(0, trackingButtonCount + (tracking ? 1 : -1))
        writeDiagnostic()
        if !tracking {
            // AppKit sends the action before returning from mouseDown. Wait until
            // that stack has unwound before replacing any strip controls.
            DispatchQueue.main.async { [weak self] in self?.refresh() }
        }
    }

    /// Preserve explicit user order while removing closed/detached members and
    /// appending newly snapped windows. Hidden Spaces retain their live order.
    private func orderedGroups(_ input: [DeskTabGroup], reordered: DeskZoneTabKey? = nil) -> [DeskTabGroup] {
        let previous = history
        defer {
            if previous != history, let data = try? JSONEncoder().encode(history) {
                UserDefaults.standard.set(data, forKey: Self.orderKey)
            }
        }
        let liveKeys = Set(PlacedWindows.assignments.values.map(\.tabKey))
        tabOrders = tabOrders.filter { liveKeys.contains($0.key) }
        return input.map { original in
            var group = original
            let live = PlacedWindows.assignments.values.filter { $0.tabKey == group.key }
                .sorted { $0.assignedAt < $1.assignedAt }.map(\.windowId)
            var order = DeskZoneTabRules.tabOrder(saved: tabOrders[group.key] ?? [], live: live)
            if let uuid = displayGate.stable[group.key.display]?.uuid {
                let key = group.key
                let area = DeskZoneTabKey(display: 0, space: key.space, layoutID: key.layoutID,
                                          zones: key.zones, grid: key.grid)
                var apps: [UInt32: String] = [:]
                for id in live { apps[id] = PlacedWindows.assignments[id]?.appIdentity?.stableKey }
                order = history.resolve(scope: uuid + "|" + area.id, ids: order, apps: apps,
                                        explicit: reordered == key)
            }
            tabOrders[group.key] = order
            let members = Dictionary(uniqueKeysWithValues: group.members.map { ($0.id, $0) })
            group.members = order.compactMap { members[$0] }
            return group
        }
    }

    /// Cycling shares the visible tab order, while retaining its own live AX
    /// membership filter. No stale saved ID can become a cycle target.
    func orderedWindowIDs(containing windowID: UInt32, liveIDs: [UInt32]) -> [UInt32] {
        guard enabled, let key = PlacedWindows.assignments[windowID]?.tabKey else { return liveIDs }
        return DeskZoneTabRules.tabOrder(saved: tabOrders[key] ?? [], live: liveIDs)
    }

    private func reorder(_ memberID: UInt32, to index: Int, in key: DeskZoneTabKey) {
        guard enabled, !isHandlingStackMove, !isSelectingWindow, !suspended,
              let current = groups.first(where: { $0.key == key }),
              current.members.allSatisfy({ PlacedWindows.assignments[$0.id]?.tabKey == key }),
              let order = DeskZoneTabRules.reorderedIDs(moving: memberID, to: index, order: current.members.map(\.id)) else { return }
        // Minimized members retain their slots when visible tabs are dragged.
        let visible = Set(order)
        var replacement = order.makeIterator()
        tabOrders[key] = DeskZoneTabRules.tabOrder(saved: tabOrders[key] ?? [], live:
            PlacedWindows.assignments.values.filter { $0.tabKey == key }.map(\.windowId))
            .map { visible.contains($0) ? (replacement.next() ?? $0) : $0 }
        groups = orderedGroups(groups, reordered: key)
        generation += 1
        // Never replace the originating NSButton while AppKit is tracking it.
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    private func tabHint(_ title: String, badge: String?) -> String {
        title + " — Click to switch. Drag sideways to reorder or away to detach. Control-click for more actions." + (badge == nil ? "" : " — app-wide Dock badge")
    }

    private func makeStrip(group: DeskTabGroup, size: CGSize) -> NSView {
        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .headerView
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.masksToBounds = true
        background.blendingMode = .behindWindow
        background.state = .active
        background.autoresizingMask = [.width, .height]
        let handleWidth = DeskStackDragHandle.iconWidth
        let handle = DeskStackDragHandle(frame: NSRect(x: size.width - 34 - handleWidth, y: 0,
                                                        width: handleWidth, height: size.height))
        handle.autoresizingMask = [.minXMargin]
        handle.setAccessibilityElement(true)
        handle.setAccessibilityLabel("Move or span entire stack")
        handle.setAccessibilityHelp(DeskStackDragHandle.helpText)
        handle.begin = { [weak self] in
            guard let self, enabled, !isHandlingStackMove, !suspended,
                  group.members.allSatisfy({ PlacedWindows.assignments[$0.id]?.tabKey == group.key }) else { return false }
            cancelFrameReservationForUserInput()
            operation?.cancel()
            generation += 1
            isDraggingStack = true
            return true
        }
        var overlay: NSPanel?
        var previewKey: DeskZoneTabKey?
        var picking = false
        // Render the current assignment first, even if the arrow sits over a gutter.
        let render: (ZoneAssignment?) -> Void = { target in
            guard let target,
                  let screen = NSScreen.screens.first(where: { getScreenNumber(screen: $0) == target.screenNumber }),
                  let layout = userLayouts.layouts[target.layoutName] else {
                if !picking { overlay?.orderOut(nil) }
                else if let view = overlay?.contentView as? DeskSpanPreview, previewKey != nil {
                    view.cells = view.cells.map { .init(rect: $0.rect, selected: false, number: $0.number) }
                }
                previewKey = nil
                return
            }
            guard previewKey != target.tabKey else { return }
            let work = screen.visibleFrame
            let panel = overlay ?? DeskSpanPreview.panel(frame: work)
            if panel.frame != work { panel.setFrame(work, display: false) }
            overlay = panel
            previewKey = target.tabKey
            var cells: [DeskSpanPreview.Cell] = []
            func add(_ rect: CGRect, _ selected: Bool, _ number: Int) {
                cells.append(.init(rect: rect.offsetBy(dx: -work.minX, dy: -work.minY),
                                   selected: selected, number: appSettings.showZoneNumbers ? number : nil))
            }
            if let grid = target.gridSelection, let config = layout.gridConfig {
                for row in 0..<config.rows {
                    for col in 0..<config.columns {
                        add(config.getSelectionRect(fromRow: row, fromCol: col, toRow: row, toCol: col, on: screen),
                            (grid.minRow...grid.maxRow).contains(row) && (grid.minCol...grid.maxCol).contains(col),
                            row * config.columns + col + 1)
                    }
                }
            } else {
                for (number, section) in layout.sectionConfigs {
                    add(section.getRect(on: screen), target.zoneNumbers.contains(number), number)
                }
            }
            if let view = panel.contentView as? DeskSpanPreview {
                view.action = picking ? .span : .move
                view.cells = cells
            }
            if !panel.isVisible { panel.orderFrontRegardless() }
        }
        handle.preview = { [weak self] point in
            render(self?.destination(for: group, at: point))
        }
        let finish: (CGPoint?) -> Void = { [weak self] point in
            let spanning = picking
            picking = false
            overlay?.orderOut(nil)
            overlay = nil
            previewKey = nil
            guard let self else { return }
            isDraggingStack = false
            guard let point else { refresh(); return }
            if spanning {
                guard let target = spanDestination(for: group, at: point) else { refresh(); return }
                applyStack(group, target: target)
            } else {
                moveStack(group, to: point)
            }
        }
        handle.finish = finish
        handle.pick = { [weak self, weak handle] in
            guard let self, let strip = handle?.window else { finish(nil); return }
            picking = true
            render(group.members.first.flatMap { PlacedWindows.assignments[$0.id] })
            guard let overlay else { finish(nil); return }
            let tracking = DeskTabTracking(in: strip)
            zonePicker.start(panel: overlay, valid: { [weak self] in
                guard let self, tracking.current, enabled, !suspended else { return false }
                return group.members.allSatisfy { PlacedWindows.assignments[$0.id]?.tabKey == group.key }
            }, preview: { [weak self] point in
                render(self?.spanDestination(for: group, at: point))
            }, finish: finish)
        }
        background.addSubview(handle)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: max(0, handle.frame.minX - 4), height: size.height))
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.autoresizingMask = [.width, .height]
        let document = DeskTabDocument(frame: .zero)
        var x: CGFloat = 0
        var tabCenters: [(id: UInt32, x: CGFloat)] = []
        for (index, member) in group.members.enumerated() {
            let title = privateTitles || member.title.isEmpty ? member.app : member.title
            let button = DeskTabButton(title: title) { [weak self] in self?.select(member, in: group.key) }
            button.isZoneTab = true
            button.badgeText = member.badge
            button.isSelectedTab = (group.members.contains(where: { $0.id == selected }) ? selected : frontmostMembers[group.id]) == member.id
            button.trackingChanged = { [weak self] tracking in self?.trackButton(tracking) }
            button.detachBlock = { [weak self] in self?.detach(member, in: group.key) }
            if index > 0 { button.moveLeftBlock = { [weak self] in self?.reorder(member.id, to: index - 1, in: group.key) } }
            if index + 1 < group.members.count { button.moveRightBlock = { [weak self] in self?.reorder(member.id, to: index + 1, in: group.key) } }
            button.beginReorder = { [weak self] in
                guard let self, enabled, !isHandlingStackMove, !isSelectingWindow, !suspended,
                      group.members.allSatisfy({ PlacedWindows.assignments[$0.id]?.tabKey == group.key }) else { return false }
                cancelFrameReservationForUserInput()
                operation?.cancel()
                generation += 1
                return true
            }
            button.finishReorder = { [weak self, weak document] point in
                guard let point else { return }
                if point.y < -20 || point.y > size.height + 20 {
                    guard let document else { return }
                    let inWindow = document.convert(point, to: nil)
                    guard let screenPoint = document.window?.convertPoint(toScreen: inWindow) else { return }
                    self?.detach(member, in: group.key, at: screenPoint)
                    return
                }
                let destination = tabCenters.filter { $0.id != member.id && $0.x < point.x }.count
                self?.reorder(member.id, to: destination, in: group.key)
            }
            button.toolTip = tabHint(title, badge: member.badge)
            button.setAccessibilityValue(button.isSelectedTab ? "Selected" : "Not selected")
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: member.bundleID) {
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: 16, height: 16)
                button.image = icon
                button.imagePosition = .imageLeading
            }
            button.sizeToFit()
            let width = min(240, max(110, scroll.frame.width / CGFloat(group.members.count)))
            button.frame = NSRect(x: x, y: 3, width: width, height: 24)
            button.lineBreakMode = .byTruncatingTail
            document.addSubview(button)
            let close = DeskTabButton(title: "") { [weak self] in self?.closeWindow(member, in: group.key) }
            close.bezelStyle = .inline
            close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close window")
            close.contentTintColor = .tertiaryLabelColor
            close.toolTip = "Close \(title) window"
            close.setAccessibilityLabel("Close \(title) window")
            close.trackingChanged = { [weak self] tracking in self?.trackButton(tracking) }
            close.frame = NSRect(x: x + width - 23, y: 5, width: 19, height: 20)
            document.addSubview(close)
            document.controls[member.id] = (button, close)
            tabCenters.append((member.id, button.frame.midX))
            x += width + 3
        }
        document.frame = NSRect(x: 0, y: 0, width: max(x, scroll.contentSize.width), height: size.height)
        scroll.documentView = document
        background.addSubview(scroll)
        let settings = DeskTabButton(title: "") { [weak self] in self?.showWindow() }
        settings.bezelStyle = .inline
        settings.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "Zone tabs settings")
        settings.contentTintColor = .secondaryLabelColor
        settings.trackingChanged = { [weak self] tracking in self?.trackButton(tracking) }
        settings.toolTip = "Zone tabs settings"
        settings.frame = NSRect(x: size.width - 32, y: 3, width: 28, height: 24)
        settings.autoresizingMask = [.minXMargin]
        background.addSubview(settings)
        return background
    }

    /// Drop resolves against the destination display's actual active layout.
    /// Spans retain their shape when moved within a grid; zone layouts use the
    /// rectangular zone under the pointer. Occupied destinations merge stacks.
    private func destination(for source: DeskTabGroup, at point: CGPoint) -> ZoneAssignment? {
        guard let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(point) }),
              let space = SpaceLayoutPreferences.getCurrentSpaceNumber(on: screen),
              let sourceScreen = NSScreen.screens.first(where: { getScreenNumber(screen: $0) == source.key.display }),
              SpaceLayoutPreferences.getCurrentSpaceNumber(on: sourceScreen) == source.key.space,
              let number = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue else { return nil }
        let name = (spaceLayoutPreferences.get(screenNumber: number, spaceNumber: space) ?? "Side by Side")
        guard let layout = userLayouts.layouts[name] else { return nil }
        var zones: [Int] = []
        var grid: GridSelectionSnapshot?
        if layout.layoutType == .grid, let config = layout.gridConfig, let cell = config.cellAt(point: point, on: screen) {
            let spanRows = source.key.grid.map { $0[1] - $0[0] + 1 } ?? 1
            let spanCols = source.key.grid.map { $0[3] - $0[2] + 1 } ?? 1
            guard let placement = DeskZoneTabRules.gridDrop(row: cell.row, col: cell.col, spanRows: spanRows,
                                                           spanCols: spanCols, rows: config.rows, cols: config.columns) else { return nil }
            grid = GridSelectionSnapshot(minRow: placement[0], maxRow: placement[1], minCol: placement[2], maxCol: placement[3])
            zones = [-1]
        } else {
            let axPoint = DisplayCoordinates.current.axPoint(fromAppKit: point)
            guard let zone = layout.sectionConfigs.keys.sorted().first(where: {
                layout.sectionConfigs[$0]?.getAXRect(on: screen).contains(axPoint) == true
            }) else { return nil }
            zones = [zone]
        }
        return ZoneAssignment(windowId: 0, appIdentity: nil, screenNumber: number, workspaceNumber: space,
                              layoutId: layout.id, layoutName: name, zoneNumbers: zones, gridSelection: grid,
                              originalFrame: nil, assignedAt: Date())
    }

    private func spanDestination(for source: DeskTabGroup, at point: CGPoint) -> ZoneAssignment? {
        guard let first = source.members.first, var target = PlacedWindows.assignments[first.id],
              let screen = NSScreen.screens.first(where: {
                  ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue == source.key.display
              }),
              let point = DeskZoneTabRules.resizePoint(point, screen: screen.frame, work: screen.visibleFrame),
              let layout = userLayouts.layouts[target.layoutName], area(for: target) != nil,
              SpaceLayoutPreferences.getCurrentSpaceNumber(on: screen) == source.key.space else { return nil }
        if let grid = target.gridSelection, let config = layout.gridConfig, let cell = config.cellAt(point: point, on: screen) {
            target.gridSelection = GridSelectionSnapshot(minRow: min(grid.minRow, cell.row), maxRow: max(grid.minRow, cell.row),
                                                        minCol: min(grid.minCol, cell.col), maxCol: max(grid.minCol, cell.col))
        } else {
            let rects = layout.sectionConfigs.mapValues { $0.getAXRect(on: screen) }
            let axPoint = DisplayCoordinates.current.axPoint(fromAppKit: point)
            guard let hit = rects.keys.sorted().first(where: { rects[$0]?.contains(axPoint) == true }),
                  let anchor = source.key.zones.min(by: { left, right in
                      guard let a = rects[left], let b = rects[right] else { return left < right }
                      return abs(a.minY - b.minY) > 3 ? a.minY < b.minY : a.minX < b.minX
                  }),
                  let zones = DeskZoneTabRules.spanZones(anchor: anchor, target: hit, rects: rects) else { return nil }
            target.zoneNumbers = zones
        }
        return area(for: target) == nil ? nil : target
    }

    /// The normal modifier-resize engine delegates an existing stack to the
    /// same verified transaction as stack moves and resizes before placing one member.
    func resizeStack(containing windowID: UInt32, zoneNumbers: [Int]) -> Bool {
        guard enabled, !deskWindowManagementPaused, !displayChangeInProgress, !isHandlingStackMove,
              let assignment = PlacedWindows.assignments[windowID],
              let group = groups.first(where: { $0.key == assignment.tabKey && $0.members.count > 1 }) else { return false }
        var target = assignment
        target.zoneNumbers = zoneNumbers
        target.gridSelection = nil
        applyStack(group, target: target, rollbackOverride: (windowID, DeskZoneTabRules.contentRect(in: group.area) ?? group.area))
        return true
    }

    private static func stackFrame(_ element: AXUIElement) -> CGRect? {
        guard let point = copyAXPoint(element, attribute: kAXPositionAttribute),
              let size = copyAXSize(element, attribute: kAXSizeAttribute) else { return nil }
        return CGRect(origin: point, size: size)
    }

    @discardableResult
    private static func setStackFrame(_ frame: CGRect, on element: AXUIElement, request: DeskTabOperation? = nil) -> Bool {
        var point = frame.origin, size = frame.size
        guard let position = AXValueCreate(.cgPoint, &point), let dimensions = AXValueCreate(.cgSize, &size) else { return false }
        guard request?.active != false, !deskWindowManagementPaused,
              let current = stackFrame(element) else { return false }
        if DeskZoneTabRules.matchesZone(current, zone: frame, tolerance: 1) { return true }
        guard request?.active != false else { return false }
        if abs(current.width - frame.width) <= 1 && abs(current.height - frame.height) <= 1 {
            return AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position) == .success
        }
        if abs(current.minX - frame.minX) <= 1 && abs(current.minY - frame.minY) <= 1 {
            return AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, dimensions) == .success
        }
        let moveFirst = DeskZoneTabRules.moveBeforeGrowing(from: current, to: frame)
        let first = moveFirst
            ? AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
            : AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, dimensions)
        guard first == .success else { return false }
        // Some apps acknowledge AXSize before applying it. Keep the subsequent
        // position request from coalescing away that pending resize. Off-main only.
        Thread.sleep(forTimeInterval: 0.08)
        guard request?.active != false, !deskWindowManagementPaused else { return false }
        let second = moveFirst
            ? AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, dimensions)
            : AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
        return second == .success
    }

    private func moveStack(_ group: DeskTabGroup, to point: CGPoint) {
        guard enabled, !deskWindowManagementPaused, !displayChangeInProgress, AXIsProcessTrusted(), !isHandlingStackMove,
              group.members.allSatisfy({ PlacedWindows.assignments[$0.id]?.tabKey == group.key }),
              let target = destination(for: group, at: point), area(for: target) != nil else {
            selectionError = "Drop the stack inside a zone on the current desktop."; refresh(); return
        }
        applyStack(group, target: target)
    }

    private func applyStack(_ group: DeskTabGroup, target: ZoneAssignment, rollbackOverride: (UInt32, CGRect)? = nil) {
        guard enabled, !deskWindowManagementPaused, !displayChangeInProgress, AXIsProcessTrusted(), !isHandlingStackMove,
              group.members.allSatisfy({ PlacedWindows.assignments[$0.id]?.tabKey == group.key }),
              let frame = area(for: target),
              let contentFrame = DeskZoneTabRules.contentRect(in: frame) else { refresh(); return }
        guard target.tabKey != group.key else { refresh(); return }
        reservationRequest?.cancel()
        let request = DeskTabOperation()
        let topology = displayOperation
        operation?.cancel(); operation = request
        movingStackIDs = Set(group.members.map(\.id))
        for id in movingStackIDs { deskSnapRequests.cancel(id) }
        generation += 1
        selectionError = nil
        status = "Moving \(group.members.count) windows together…"
        hide()
        queue.async { [self] in
            // Native edge resizing has already changed the active member before
            // our transaction starts; include it in rollback even if AX snapshots fail.
            var originals: [UInt32: CGRect] = [:]
            if let (id, frame) = rollbackOverride { originals[id] = frame }
            var snapshotsComplete = true
            for member in group.members {
                AXUIElementSetMessagingTimeout(member.element, 0.15)
                guard request.active, let original = Self.stackFrame(member.element) else { snapshotsComplete = false; break }
                if let (id, frame) = rollbackOverride, id == member.id { originals[member.id] = frame }
                else { originals[member.id] = original }
            }
            var wrote = snapshotsComplete && originals.count == group.members.count
            var attemptedIDs = Set(rollbackOverride.map { [$0.0] } ?? [])
            if wrote {
                for member in group.members {
                    guard request.active else { wrote = false; break }
                    attemptedIDs.insert(member.id)
                    guard Self.setStackFrame(contentFrame, on: member.element, request: request) else { wrote = false; break }
                }
            }
            let writesSucceeded = wrote
            let savedFrames = originals
            let touchedIDs = attemptedIDs
            let restore: () -> Void = { [self] in
                queue.async { [self] in
                    for member in group.members where touchedIDs.contains(member.id) {
                        if let original = savedFrames[member.id] { Self.setStackFrame(original, on: member.element, request: topology) }
                    }
                    queue.asyncAfter(deadline: .now() + 0.2) { [self] in
                        let unrestored = group.members.filter { member in
                            guard touchedIDs.contains(member.id), let original = savedFrames[member.id] else { return false }
                            return Self.stackFrame(member.element).map { DeskZoneTabRules.matchesZone($0, zone: original, tolerance: 4) } != true
                        }.map(\.id)
                        DispatchQueue.main.async { [self] in
                            guard topology.active else {
                                movingStackIDs.removeAll()
                                refresh()
                                return
                            }
                            for id in unrestored { PlacedWindows.unplace(windowId: id) }
                            selectionError = unrestored.isEmpty
                                ? "The stack move was cancelled or a window could not fit. Original positions were restored."
                                : "A window refused the move and could not be restored. Its stack assignment was detached."
                            movingStackIDs = []
                            generation += 1
                            refresh()
                        }
                    }
                }
            }
            queue.asyncAfter(deadline: .now() + 0.2) { [self] in
                let accepted = writesSucceeded && request.active && group.members.allSatisfy {
                    Self.stackFrame($0.element).map { DeskZoneTabRules.matchesZone($0, zone: contentFrame, tolerance: 4) } == true
                }
                DispatchQueue.main.async { [self] in
                    // Revalidate at the actual commit boundary. The first place
                    // notification cancels operation, so commit the verified batch
                    // together without checking request.active between members.
                    guard accepted, request.active, operation === request, enabled,
                          NSScreen.screens.first(where: { getScreenNumber(screen: $0) == group.key.display }).flatMap({ SpaceLayoutPreferences.getCurrentSpaceNumber(on: $0) }) == group.key.space,
                          NSScreen.screens.first(where: { getScreenNumber(screen: $0) == target.screenNumber }).flatMap({ SpaceLayoutPreferences.getCurrentSpaceNumber(on: $0) }) == target.workspaceNumber,
                          area(for: target) == frame,
                          group.members.allSatisfy({ PlacedWindows.assignments[$0.id]?.tabKey == group.key }) else {
                        restore(); return
                    }
                    operation = nil
                    for member in group.members {
                        PlacedWindows.place(windowId: member.id, screenNumber: target.screenNumber,
                                            workspaceNumber: target.workspaceNumber, layoutName: target.layoutName,
                                            zoneNumbers: target.zoneNumbers, gridSelection: target.gridSelection, element: member.element)
                    }
                    if let key = group.members.first.flatMap({ PlacedWindows.assignments[$0.id]?.tabKey }) {
                        let moved = group.members.map(\.id)
                        tabOrders[key] = (tabOrders[key] ?? []).filter { !moved.contains($0) } + moved
                    }
                    movingStackIDs = []
                    generation += 1
                    refresh()
                }
            }
        }
    }

    private static func boundedFocusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        guard WindowAccess.allows(app.bundleIdentifier) else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.05)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(root, kAXFocusedWindowAttribute as CFString, &value) == .success,
              let element = axElement(from: value) else { return nil }
        AXUIElementSetMessagingTimeout(element, 0.05)
        return element
    }

    fileprivate func select(_ member: DeskTabMember, in key: DeskZoneTabKey) {
        selectionClicks += 1
        selectionStage = "clicked"
        selectionTargetConfirmed = false
        guard enabled, !deskWindowManagementPaused, !displayChangeInProgress, !isHandlingStackMove, PlacedWindows.assignments[member.id]?.tabKey == key else {
            selectionStage = "rejected-stale-assignment"
            writeDiagnostic()
            return
        }
        operation?.cancel()
        let request = DeskTabOperation()
        operation = request
        selectionRequest = request
        generation += 1 // Discard focus snapshots taken before this explicit click.
        selectionStage = "resolving-window"
        selectionError = nil
        writeDiagnostic()
        queue.async {
            guard request.active else { return }
            // User-triggered focus gets a larger, bounded timeout than passive
            // polling. Electron apps can legitimately need more than 50 ms.
            AXUIElementSetMessagingTimeout(member.element, 0.3)
            var pid: pid_t = 0
            guard AXUIElementGetPid(member.element, &pid) == .success,
                  let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated, WindowAccess.allows(app.bundleIdentifier) else {
                DispatchQueue.main.async {
                    guard request.active else { return }
                    self.selectionRequest = nil
                    if self.operation === request { self.operation = nil }
                    self.selectionStage = "window-unavailable"
                    self.selectionError = "That window is no longer available."
                    self.refresh()
                }; return
            }
            DispatchQueue.main.async {
                guard request.active, self.enabled, PlacedWindows.assignments[member.id]?.tabKey == key else { request.cancel(); return }
                self.selectionStage = "requesting-focus"
                self.writeDiagnostic()
                // Activation is a request on recent macOS releases. Supply the
                // originating app and yield when we currently own activation.
                if #available(macOS 14.0, *) {
                    if NSApp.isActive { NSApp.yieldActivation(to: app) }
                    _ = app.activate(from: .current, options: [])
                } else { _ = app.activate(options: [.activateIgnoringOtherApps]) }
                self.queue.async {
                    guard request.active, WindowAccess.allows(pid: pid) else { return }
                    let root = AXUIElementCreateApplication(pid)
                    AXUIElementSetMessagingTimeout(root, 0.3)
                    AXUIElementSetMessagingTimeout(member.element, 0.3)
                    func setIfSupported(_ element: AXUIElement, _ attribute: String, _ value: CFTypeRef) {
                        guard request.active else { return }
                        var settable = DarwinBoolean(false)
                        guard AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success,
                              settable.boolValue, request.active else { return }
                        AXUIElementSetAttributeValue(element, attribute as CFString, value)
                    }
                    setIfSupported(member.element, kAXMinimizedAttribute, kCFBooleanFalse)
                    setIfSupported(root, kAXFrontmostAttribute, kCFBooleanTrue)
                    setIfSupported(member.element, kAXMainAttribute, kCFBooleanTrue)
                    setIfSupported(root, kAXFocusedWindowAttribute, member.element)
                    setIfSupported(member.element, kAXFocusedAttribute, kCFBooleanTrue)
                    guard request.active else { return }
                    let raised = AXUIElementPerformAction(member.element, kAXRaiseAction as CFString)
                    // Verify after a bounded settling interval; raising alone
                    // does not prove keyboard focus, and some apps return an
                    // unsupported raise even though the focus request succeeds.
                    self.queue.asyncAfter(deadline: .now() + 0.25) {
                        guard request.active else { return }
                        var value: CFTypeRef?
                        let error = AXUIElementCopyAttributeValue(root, kAXFocusedWindowAttribute as CFString, &value)
                        let focused = error == .success ? axElement(from: value).flatMap { getWindowID(from: $0) } : nil
                        DispatchQueue.main.async {
                            guard request.active else { return }
                            let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
                            let success = focused == member.id && frontPID == pid
                            self.selectionRequest = nil
                            if self.operation === request { self.operation = nil }
                            self.generation += 1
                            self.selectionStage = success ? "focus-confirmed" : "focus-not-confirmed"
                            self.selectionTargetConfirmed = success
                            self.selected = success ? member.id : nil
                            self.selectionError = success ? nil : "Window focus was not confirmed (raise: \(raised.rawValue), focus: \(error.rawValue)). Try again or use the app’s Window menu."
                            self.refresh()
                        }
                    }
                }
            }
        }
    }

    fileprivate func detach(_ member: DeskTabMember, in key: DeskZoneTabKey, at point: NSPoint? = nil) {
        guard !suspended, PlacedWindows.assignments[member.id]?.tabKey == key else { return }
        let owned = point == nil ? nil : reservations.removeValue(forKey: member.id)
        appZoneHistory.forgetTabGroup(for: PlacedWindows.assignment(for: member.id)?.appIdentity)
        PlacedWindows.unplace(windowId: member.id)
        if let point, let owned {
            var frame = owned.full
            frame.origin = DisplayCoordinates.current.axPoint(fromAppKit: point)
            frame.origin.x -= min(frame.width / 2, 200)
            let topology = displayOperation
            queue.async { _ = Self.setStackFrame(frame, on: member.element, request: topology) }
        }
        refresh()
    }

    private func closeWindow(_ member: DeskTabMember, in key: DeskZoneTabKey) {
        guard !suspended, PlacedWindows.assignments[member.id]?.tabKey == key else { return }
        let topology = displayOperation
        queue.async { [weak self] in
            guard topology.active else { return }
            var value: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(member.element, kAXCloseButtonAttribute as CFString, &value)
            let pressed = result == .success && topology.active ? axElement(from: value).map { AXUIElementPerformAction($0, kAXPressAction as CFString) } : nil
            if pressed != .success {
                DispatchQueue.main.async { self?.selectionError = "Could not close this window. Use the app’s own close button." }
            }
        }
    }
}

private struct DeskZoneTabsSettings: View {
    @ObservedObject var model: DeskZoneTabs
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Zone tabs").font(.title2)
            Toggle("Enable tabs for windows in the same zone", isOn: $model.enabled)
            Toggle("Mirror app Dock badges", isOn: $model.badges).disabled(!model.enabled)
            Toggle("Hide window titles (show app names only)", isOn: $model.privateTitles)
            Text("Drag ↔ to move the whole stack. To span zones, click ↔, then click the last zone. The highlight shows every included zone. Escape cancels.").font(.callout)
            Text("Snap two or more windows into exactly the same zone. Click a tab to switch, drag left or right to reorder, drag away to detach, or click × to close its window. Control-click a tab to move it left/right or detach its window. Dropping into an occupied zone merges the stacks.")
            Text("Tabs reserve the top 30 points of the zone and follow the stack’s window order. Drag a window out normally or use Detach to remove it from its stack.").font(.callout).foregroundColor(.secondary)
            Text("Dock badges belong to the whole app, even when it has multiple windows. Some apps expose no badge or cannot be read. Squirky does not read your messages or mark them as read.").font(.callout).foregroundColor(.secondary)
            Divider()
            Text(model.status).font(.callout)
            Text(model.stateSummary).font(.caption).foregroundColor(.secondary)
            if let error = model.selectionError { Text(error).font(.callout).foregroundColor(.orange) }
            List(model.groups) { group in
                VStack(alignment: .leading) {
                    Text(group.label).font(.headline)
                    ForEach(group.members) { member in
                        HStack {
                            Text(model.privateTitles ? member.app : member.title).lineLimit(1)
                            Spacer()
                            Button("Switch") { model.select(member, in: group.key) }
                            Button("Detach") { model.detach(member, in: group.key) }
                        }
                    }
                }
            }
            HStack {
                Button("Refresh") { model.refresh() }
                Button("Find existing stacks") { model.findExistingStacks() }
                Spacer()
                Text("Accessibility is required. Badge polling stops when tabs are off.").font(.caption).foregroundColor(.secondary)
            }
        }.padding(20).frame(minWidth: 560, minHeight: 550)
    }
}

extension Notification.Name {
    static let deskZoneAssignmentsChanged = Notification.Name("Squirky.zoneAssignmentsChanged")
}
