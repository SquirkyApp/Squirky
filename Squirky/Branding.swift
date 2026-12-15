//
// Squirky, macOS system utility for managing windows on your Mac.
//
// Copyright (C) 2026 VisualGraphX.
// Previously maintained by VisualGraphX under GNU General Public License v3.0.
// See LICENSE file.
//

import AppKit

enum AppBrand {
    static let name = "Squirky"
    static let maintainer = "Squirky contributors"
    static let bundleIdentifier = "org.squirky.app"
    static let notificationNamespace = "org.squirky.app"
    static let updatesMessage = "Squirky is a source preview. Build updates from the project repository."

    static func menuBarIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()
            let head = NSBezierPath()
            head.move(to: CGPoint(x: 3, y: 8))
            head.curve(to: CGPoint(x: 10, y: 0.5), controlPoint1: CGPoint(x: 3, y: 6),
                       controlPoint2: CGPoint(x: 8, y: 0.5))
            head.curve(to: CGPoint(x: 17, y: 8), controlPoint1: CGPoint(x: 12, y: 0.5),
                       controlPoint2: CGPoint(x: 17, y: 6))
            head.curve(to: CGPoint(x: 3, y: 8), controlPoint1: CGPoint(x: 17, y: 15),
                       controlPoint2: CGPoint(x: 3, y: 15))
            head.fill()
            for side: CGFloat in [-1, 1] {
                func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    CGPoint(x: 10 + side * x, y: y)
                }
                let arms = NSBezierPath()
                arms.lineWidth = 2
                arms.lineCapStyle = .round
                arms.move(to: point(4.5, 10))
                arms.curve(to: point(9, 12), controlPoint1: point(5, 13), controlPoint2: point(8, 15))
                arms.move(to: point(1.5, 11))
                arms.curve(to: point(4, 16.5), controlPoint1: point(1.5, 14), controlPoint2: point(2, 16))
                arms.stroke()
            }
            // Transparent eyes work with both light and dark system tint.
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            NSBezierPath(ovalIn: CGRect(x: 6, y: 6, width: 2.5, height: 3.5)).fill()
            let wink = NSBezierPath()
            wink.lineWidth = 1.6
            wink.lineCapStyle = .round
            wink.move(to: CGPoint(x: 11, y: 8.5))
            wink.curve(to: CGPoint(x: 14, y: 8.5), controlPoint1: CGPoint(x: 11.5, y: 6.5),
                       controlPoint2: CGPoint(x: 13.5, y: 6.5))
            wink.stroke()
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = name
        return image
    }
}
