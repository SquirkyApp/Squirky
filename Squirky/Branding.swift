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
        let image = NSImage(size: NSSize(width: 18, height: 16), flipped: false) { _ in
            NSColor.black.setStroke()
            let outline = NSBezierPath(roundedRect: NSRect(x: 2, y: 2.5, width: 14, height: 11),
                                       xRadius: 2.5, yRadius: 2.5)
            outline.lineWidth = 2
            outline.stroke()

            let divider = NSBezierPath()
            divider.move(to: NSPoint(x: 8, y: 3))
            divider.line(to: NSPoint(x: 8, y: 13))
            divider.lineWidth = 2
            divider.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = name
        return image
    }
}
