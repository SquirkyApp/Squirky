//
// Squirky, macOS system utility for managing windows on your Mac.
//
// https://visualgraphx.com
//
// Copyright (C) 2026 VisualGraphX
//
// Previously maintained by VisualGraphX.
// Licensed under GNU General Public License v3.0
// See LICENSE file.
//

private var lastFocusedScreen: NSScreen?
private let screenNumberDeviceDescriptionKey = NSDeviceDescriptionKey("NSScreenNumber")

func getFocusedScreen() -> NSScreen? {
    if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
        lastFocusedScreen = screen
        return screen
    }
    if let lastFocusedScreen, NSScreen.screens.contains(lastFocusedScreen) { return lastFocusedScreen }
    lastFocusedScreen = NSScreen.main ?? NSScreen.screens.first
    return lastFocusedScreen
}

func getScreenNumber(screen: NSScreen) -> Int? {
    (screen.deviceDescription[screenNumberDeviceDescriptionKey] as? NSNumber)?.intValue
}

func resolveScreen(screenNumber: Int) -> NSScreen? {
    NSScreen.screens.first { getScreenNumber(screen: $0) == screenNumber }
}

func centerWindowOnFocusedScreen(_ window: NSWindow) {
    guard let screen = getFocusedScreen() else {
        window.center()
        return
    }
    
    let screenFrame = screen.visibleFrame
    let windowFrame = window.frame
    
    let x = screenFrame.origin.x + (screenFrame.width - windowFrame.width) / 2
    let y = screenFrame.origin.y + (screenFrame.height - windowFrame.height) / 2
    
    window.setFrameOrigin(NSPoint(x: x, y: y))
}
