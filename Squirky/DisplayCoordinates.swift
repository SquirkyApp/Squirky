import AppKit

/// AppKit orders the primary screen first. Its upper-left corner is the origin
/// of Quartz window bounds and Accessibility positions, even with a screen above it.
struct DisplayCoordinates {
    let primaryTop: CGFloat

    init(screenFrames: [CGRect]) {
        primaryTop = screenFrames.first?.maxY ?? 0
    }

    static var current: DisplayCoordinates {
        DisplayCoordinates(screenFrames: NSScreen.screens.map(\.frame))
    }

    func axPoint(fromAppKit point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: primaryTop - point.y)
    }

    func axRect(fromAppKit rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }
}
