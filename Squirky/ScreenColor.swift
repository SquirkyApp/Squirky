import AppKit

@MainActor
enum DeskScreenColor {
    private static var sampler: NSColorSampler?

    static func hex(_ color: NSColor) -> String? {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        let bytes = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map {
            Int((max(0, min(1, $0)) * 255).rounded())
        }
        return String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }

    static func copy(_ color: NSColor, to board: NSPasteboard) -> String? {
        guard let code = hex(color) else { return nil }
        board.clearContents()
        return board.setString(code, forType: .string) ? code : nil
    }

    private(set) static var history: [String] = []

    static func remember(_ code: String) {
        history = [code] + history.filter { $0 != code }.prefix(11)
    }

    static func recentColors() {
        guard !history.isEmpty else { DeskToolFeedback.show("Pick a screen color first."); return }
        let chooser = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 220, height: 26))
        chooser.addItems(withTitles: history)
        let alert = NSAlert()
        alert.messageText = "Recent screen colors"
        alert.accessoryView = chooser
        alert.addButton(withTitle: "Copy hex")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn, let code = chooser.titleOfSelectedItem else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
    }

    static func pick() {
        guard sampler == nil else { return }
        let picker = NSColorSampler()
        sampler = picker
        picker.show { color in
            DispatchQueue.main.async {
                sampler = nil
                guard let color else { return }
                guard let code = copy(color, to: .general) else {
                    DeskToolFeedback.show("Couldn’t copy the color.")
                    return
                }
                remember(code)
                DeskToolFeedback.show("Copied \(code)")
            }
        }
    }
}

@MainActor
enum DeskToolFeedback {
    private static var panel: NSPanel?

    static func show(_ text: String) {
        panel?.orderOut(nil)
        guard let screen = getFocusedScreen() else { return }
        let label = NSTextField(wrappingLabelWithString: text)
        label.alignment = .center
        label.font = .systemFont(ofSize: 14, weight: .medium)
        let width = min(420, screen.visibleFrame.width - 24, max(150, label.fittingSize.width + 32))
        let height = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width - 32, height: 200)).height ?? 24
        let rect = NSRect(x: screen.visibleFrame.midX - width / 2, y: screen.visibleFrame.maxY - height - 50,
                          width: width, height: height + 20)
        let window = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: rect.size))
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.masksToBounds = true
        label.frame = background.bounds.insetBy(dx: 16, dy: 10)
        background.addSubview(label)
        window.contentView = background
        panel = window
        window.orderFrontRegardless()
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [.announcement: text])
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard panel === window else { return }
            window.orderOut(nil)
            panel = nil
        }
    }
}
