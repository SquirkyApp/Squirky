import AppKit
import ScreenCaptureKit

/// Shared selection UI for screenshots and recordings. Squirky windows are excluded.
@available(macOS 14.0, *)
enum DeskCaptureTargetPicker {
    struct Target {
        let filter: SCContentFilter
        let title: String
    }

    @MainActor static func choose(includeDisplays: Bool, action: String) async throws -> Target? {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let windows = content.windows.filter {
            $0.owningApplication?.processID != ownPID && $0.windowLayer == 0 &&
            $0.frame.width > 1 && $0.frame.height > 1 && !($0.title ?? "").isEmpty
        }.sorted {
            let lhs = ($0.owningApplication?.applicationName ?? "") + ($0.title ?? "")
            let rhs = ($1.owningApplication?.applicationName ?? "") + ($1.title ?? "")
            return lhs.localizedStandardCompare(rhs) == .orderedAscending
        }
        var targets: [Target] = []
        if includeDisplays {
            let excluded = content.windows.filter { $0.owningApplication?.processID == ownPID }
            for display in content.displays {
                let screen = NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == display.displayID }
                targets.append(Target(filter: SCContentFilter(display: display, excludingWindows: excluded),
                                      title: "Display — \(screen?.localizedName ?? String(display.displayID))"))
            }
        }
        targets += windows.map {
            Target(filter: SCContentFilter(desktopIndependentWindow: $0),
                   title: "\($0.owningApplication?.applicationName ?? "App") — \($0.title ?? "Window")")
        }
        guard !targets.isEmpty else { throw DeskWindowCaptureError.noWindows }
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 440, height: 28))
        popup.addItems(withTitles: targets.map(\.title))
        let alert = NSAlert()
        alert.messageText = "\(action)"
        alert.informativeText = "Choose the display or window to capture. Protected content may appear blank."
        alert.accessoryView = popup
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn, targets.indices.contains(popup.indexOfSelectedItem) else { return nil }
        return targets[popup.indexOfSelectedItem]
    }
}

enum DeskWindowCaptureError: LocalizedError {
    case unsupported, permission, noWindows
    var errorDescription: String? {
        switch self {
        case .unsupported: return "Window capture requires macOS 14 or later."
        case .permission: return "Allow Squirky in System Settings → Privacy & Security → Screen & System Audio Recording, then relaunch if macOS requests it."
        case .noWindows: return "No available app windows were found. Open a window and try again."
        }
    }
}

enum DeskWindowCapture {
    /// A nil result means the owner cancelled; cancellation does not overwrite the clipboard.
    @MainActor static func chooseAndCapture() async throws -> (image: CGImage, title: String)? {
        guard #available(macOS 14.0, *) else { throw DeskWindowCaptureError.unsupported }
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            throw DeskWindowCaptureError.permission
        }
        guard let target = try await DeskCaptureTargetPicker.choose(includeDisplays: false, action: "Capture window") else { return nil }
        let config = SCStreamConfiguration()
        config.width = max(1, Int(target.filter.contentRect.width * CGFloat(target.filter.pointPixelScale)))
        config.height = max(1, Int(target.filter.contentRect.height * CGFloat(target.filter.pointPixelScale)))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: target.filter, configuration: config)
        return (image, target.title)
    }
}

/// A read-only floating copy leaves the other app's window level and focus alone.
/// Keep one low-frequency capture in flight, and retain no frames after close.
@available(macOS 14.0, *)
@MainActor final class DeskWindowPreview: NSObject, NSWindowDelegate {
    static let shared = DeskWindowPreview()
    private var panel: NSPanel?
    private var task: Task<Void, Never>?
    private var token = UUID()

    override init() {
        super.init()
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                      NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(stop), name: event, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(stop),
            name: Notification.Name("SquirkyPauseChanged"), object: nil)
    }

    func choose() {
        guard !UserDefaults.standard.bool(forKey: "Squirky.Paused") else { return }
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            DeskToolFeedback.show(DeskWindowCaptureError.permission.localizedDescription)
            return
        }
        stop()
        let current = token
        task = Task {
            do {
                guard let target = try await DeskCaptureTargetPicker.choose(includeDisplays: false, action: "Pin live preview"),
                      current == token, !Task.isCancelled else { return }
                let filter = target.filter
                let size = filter.contentRect.size
                guard size.width > 0, size.height > 0 else { throw DeskWindowCaptureError.noWindows }
                let scale = min(960 / size.width, 720 / size.height, CGFloat(filter.pointPixelScale))
                let config = SCStreamConfiguration()
                config.width = max(1, Int(size.width * scale))
                config.height = max(1, Int(size.height * scale))
                config.showsCursor = false
                config.ignoreShadowsSingleWindow = true
                let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 260),
                    styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
                p.title = "Squirky · Live preview"
                p.level = .floating
                p.hidesOnDeactivate = false
                p.isReleasedWhenClosed = false
                p.delegate = self
                let view = NSImageView()
                view.imageScaling = .scaleProportionallyUpOrDown
                p.contentView = view
                panel = p
                p.center()
                p.orderFrontRegardless()
                while current == token && !Task.isCancelled {
                    let frame = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    guard current == token, !Task.isCancelled else { break }
                    view.image = NSImage(cgImage: frame, size: .zero)
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                }
            } catch {
                if current == token {
                    stop()
                    DeskToolFeedback.show("Window preview ended. Check the window and screen recording access.")
                }
            }
        }
    }

    func windowWillClose(_ notification: Notification) { stop() }

    @objc func stop() {
        token = UUID()
        task?.cancel()
        task = nil
        panel?.delegate = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }
}
