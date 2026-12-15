import AppKit

/// Direct view-event checks only. This window never orders onto the desktop;
/// events are passed to methods, never posted to the system event stream.
private final class SilentSelectionTestWindow: NSWindow {
    private(set) var focusRequests = 0
    override func makeKeyAndOrderFront(_ sender: Any?) { focusRequests += 1 }
}

@main struct ScreenshotSelectionChecks {
    static func main() {
        _ = NSApplication.shared
        guard let screen = NSScreen.screens.first else { fatalError("A logged-in display is required for this no-show AppKit check") }
        let context = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8,
            bytesPerRow: 1600, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 100))
        let image = context.makeImage()!
        var completed: [NSRect?] = []
        var viewSizes: [NSSize] = []
        var stages: [String] = []
        let view = DeskScreenshotSelectionView(snapshot: DeskDisplaySnapshot(screen: screen, image: image),
            inputState: { stages.append($0) }, completion: { rect, viewSize in completed.append(rect); viewSizes.append(viewSize) })
        let window = SilentSelectionTestWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        view.setFrameSize(NSSize(width: 200, height: 100))
        precondition(view.acceptsFirstMouse(for: nil), "First gesture must be accepted without activation click")
        precondition(view.acceptsFirstResponder)
        func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: mouse(.leftMouseDown, 20, 10))
        view.mouseDragged(with: mouse(.leftMouseDragged, 100, 50))
        view.mouseUp(with: mouse(.leftMouseUp, 100, 50))
        precondition(completed.count == 1 && completed[0] == NSRect(x: 20, y: 10, width: 80, height: 40))
        precondition(stages == ["selection-mouse-down", "selection-dragging", "selection-mouse-up"])
        let crop = DeskScreenshotCapture.crop(image: image, selection: completed[0]!, viewSize: viewSizes[0])!
        precondition(crop.width == 160 && crop.height == 80, "2x Retina pixels must match point-based selection")
        let lowerColor = NSBitmapImageRep(cgImage: crop).colorAt(x: 10, y: 10)!.usingColorSpace(.deviceRGB)!
        precondition(lowerColor.blueComponent > 0.9 && lowerColor.redComponent < 0.1,
                     "The lower-half drag must copy lower-half fixture pixels")
        view.mouseUp(with: mouse(.leftMouseUp, 100, 50))
        precondition(completed.count == 1, "Unanchored mouse-up must not replay previous capture")
        view.mouseDown(with: mouse(.leftMouseDown, 80, 60))
        view.mouseUp(with: mouse(.leftMouseUp, 30, 20))
        precondition(completed.count == 2 && completed[1] == NSRect(x: 30, y: 20, width: 50, height: 40))
        view.mouseDown(with: mouse(.leftMouseDown, 10, 10))
        view.mouseUp(with: mouse(.leftMouseUp, 10, 10))
        precondition(completed.count == 2, "A click must not capture a zero-size rectangle")
        // Crop must use the actual selection-view size delivered with the rect,
        // not the snapshot's original full-screen size after a content resize.
        view.setFrameSize(NSSize(width: 100, height: 50))
        view.mouseDown(with: mouse(.leftMouseDown, 10, 5))
        view.mouseUp(with: mouse(.leftMouseUp, 50, 25))
        precondition(viewSizes.last == NSSize(width: 100, height: 50))
        let resizedCrop = DeskScreenshotCapture.crop(image: image, selection: completed.last!!, viewSize: viewSizes.last!)!
        precondition(resizedCrop.width == 160 && resizedCrop.height == 80)
        view.mouseDown(with: mouse(.leftMouseDown, 10, 35))
        view.mouseUp(with: mouse(.leftMouseUp, 50, 45))
        let upperCrop = DeskScreenshotCapture.crop(image: image, selection: completed.last!!, viewSize: viewSizes.last!)!
        let upperColor = NSBitmapImageRep(cgImage: upperCrop).colorAt(x: 10, y: 10)!.usingColorSpace(.deviceRGB)!
        precondition(upperColor.redComponent > 0.9 && upperColor.blueComponent < 0.1,
                     "The resized upper-half drag must copy upper-half fixture pixels")
        let overlay = DeskScreenshotSelectionWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        let offsetDisplay = NSRect(x: -1600, y: -100, width: 1600, height: 1000)
        precondition(overlay.constrainFrameRect(screen.frame, to: screen) == screen.frame)
        precondition(overlay.constrainFrameRect(offsetDisplay, to: screen) == offsetDisplay,
                     "Full-display overlays must retain origin and menu-bar coverage")
        precondition(!overlay.isVisible && !window.isVisible && window.focusRequests == 5)
        print("Screenshot selection passed: first mouse acceptance, initial drag, reverse drag, Retina crop, actual view-size crop after resizing, upper/lower fixture pixels, full-display origin/menu-bar coverage, empty click, duplicate mouse-up. No displayed windows or posted events.")
    }
}
