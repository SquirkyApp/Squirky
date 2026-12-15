import AppKit

/// Observe the paste shortcut without intercepting or changing the destination app's event.
final class DeskScreenshotPasteMonitor {
    private var monitor: Any?
    private let onPaste: () -> Void

    init(onPaste: @escaping () -> Void) { self.onPaste = onPaste }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard Self.shouldHide(event: event,
                                  destinationPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                                  ownPID: ProcessInfo.processInfo.processIdentifier,
                                  ownsClipboard: DeskScreenshotClipboard.containsCopiedScreenshot()) else { return }
            self?.onPaste()
        }
    }

    static func shouldHide(event: NSEvent, destinationPID: pid_t?, ownPID: pid_t,
                           ownsClipboard: Bool) -> Bool {
        let shortcutModifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        return ownsClipboard && destinationPID != nil && destinationPID != ownPID &&
            event.type == .keyDown && !event.isARepeat && shortcutModifiers == .command &&
            event.charactersIgnoringModifiers?.lowercased() == "v"
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    deinit { stop() }
}
