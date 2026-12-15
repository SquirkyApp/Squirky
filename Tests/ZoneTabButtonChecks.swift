import AppKit
// Keep the test entirely off screen while exercising AppKit's own event queue.
private final class TrackingPanel: NSPanel {
    override var isVisible: Bool { true }
}
@main struct ZoneTabButtonChecks {
    static func main() {
        _ = NSApplication.shared
        var clicks = 0
        let button = DeskTabButton(title: "Test tab", action: { clicks += 1 })
        precondition(button.acceptsFirstMouse(for: nil))
        precondition(!button.needsPanelToBecomeKey, "Tab actions must work in a non-key nonactivating panel")
        button.performClick(nil)
        precondition(clicks == 1, "Native button action dispatch must invoke the tab callback exactly once")
        button.isEnabled = false
        button.performClick(nil)
        precondition(clicks == 1, "Disabled control must not dispatch selection")
        button.isEnabled = true
        var leftMoves = 0, rightMoves = 0
        button.moveLeftBlock = { leftMoves += 1 }
        button.moveRightBlock = { rightMoves += 1 }
        let menuEvent = NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        let menu = button.menu(for: menuEvent)!
        precondition(menu.items.map(\.title) == ["Move tab left", "Move tab right"])
        for item in menu.items { NSApp.sendAction(item.action!, to: item.target, from: item) }
        precondition(leftMoves == 1 && rightMoves == 1, "Context-menu moves dispatch exactly once")

        let panel = TrackingPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 30),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let document = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 30))
        panel.contentView = document
        button.frame = NSRect(x: 0, y: 0, width: 90, height: 24)
        document.addSubview(button)
        var begins = 0, finishes: [NSPoint?] = [], tracking: [Bool] = []
        button.beginReorder = { begins += 1; return true }
        button.finishReorder = { finishes.append($0) }
        button.trackingChanged = { tracking.append($0) }
        func event(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat = 12) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0,
                               windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        NSApp.postEvent(event(.leftMouseUp, x: 220), atStart: true)
        NSApp.postEvent(event(.leftMouseDragged, x: 220), atStart: true)
        button.mouseDown(with: event(.leftMouseDown, x: 30))
        precondition(begins == 1 && finishes.count == 1 && finishes[0]?.x == 220, "Drag reports document-space drop once")
        precondition(clicks == 1, "Dragging a tab must not activate its window")
        precondition(tracking == [true, false], "Tracking suspends refresh for the entire gesture")
        precondition(button.frame.origin.x == 0 && button.alphaValue == 1, "Drag preview resets after release")
        NSApp.postEvent(event(.leftMouseUp, x: 31), atStart: true)
        button.mouseDown(with: event(.leftMouseDown, x: 30))
        precondition(clicks == 2 && begins == 1, "An ordinary click remains a selection, not a reorder")
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: panel.windowNumber, context: nil, characters: "\u{1b}",
                                      charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        NSApp.postEvent(escape, atStart: true)
        NSApp.postEvent(event(.leftMouseDragged, x: 200), atStart: true)
        button.mouseDown(with: event(.leftMouseDown, x: 30))
        precondition(begins == 2 && finishes.count == 2 && finishes[1] == nil, "Escape cancels a drag without committing a destination")
        precondition(clicks == 2 && button.frame.origin.x == 0 && button.alphaValue == 1, "Cancellation restores preview without selecting a window")
        NSApp.postEvent(event(.leftMouseUp, x: 50, y: -90), atStart: true)
        NSApp.postEvent(event(.leftMouseDragged, x: 50, y: -90), atStart: true)
        button.mouseDown(with: event(.leftMouseDown, x: 30))
        precondition(finishes.count == 3 && finishes[2]?.y == -90, "Drag outside strip preserves the drop coordinate for detachment")
        precondition(clicks == 2, "Dragging away must not select a window")
        // Send a drag with no matching release, as can happen when the device
        // disconnects. The queued event is synthetic; no global HID state is changed.
        let watchdog = Timer(timeInterval: 2, repeats: false) { _ in
            preconditionFailure("Tracking never released after the mouse was disconnected")
        }
        RunLoop.main.add(watchdog, forMode: .eventTracking)
        defer { watchdog.invalidate() }
        if !CGEventSource.buttonState(.combinedSessionState, button: .left) {
            NSApp.postEvent(event(.leftMouseDragged, x: 205), atStart: true)
            button.mouseDown(with: event(.leftMouseDown, x: 30))
            precondition(finishes.last! == nil && tracking.last == false && clicks == 2)

            let handle = DeskStackDragHandle(frame: NSRect(x: 250, y: 0, width: 28, height: 30))
            document.addSubview(handle)
            var drops: [CGPoint?] = []
            handle.begin = { true }
            handle.finish = { drops.append($0) }
            var previews: [CGPoint] = []
            handle.preview = { previews.append($0) }
            precondition(DeskStackDragHandle.iconWidth == 32)
            let work = CGRect(x: -1440, y: -180, width: 1440, height: 900)
            for icon in [CGRect(x: -1438, y: 690, width: 32, height: 30),
                         CGRect(x: -70, y: -178, width: 32, height: 30)] {
                let frame = DeskStackDragHandle.hintFrame(for: icon, in: work)
                precondition(work.contains(frame) && !frame.intersects(icon))
                let labels = DeskStackDragHandle.guide(size: frame.size).subviews.compactMap { $0 as? NSTextField }
                precondition(labels.map(\.stringValue) == ["Drag", "Move the stack", "Click", "Then click a zone to span"])
                precondition(labels.allSatisfy { $0.intrinsicContentSize.width <= $0.frame.width })
            }
            let original = panel.frame
            NSApp.postEvent(event(.leftMouseUp, x: 100), atStart: true)
            NSApp.postEvent(event(.leftMouseDragged, x: 100), atStart: true)
            handle.mouseDown(with: event(.leftMouseDown, x: 265))
            precondition(previews == [panel.convertPoint(toScreen: CGPoint(x: 100, y: 12))], "Preview \(previews) dropped \(drops) panel \(panel.windowNumber)")
            precondition(drops.count == 1 && drops[0] == previews.first && panel.frame == original)
            drops.removeAll()
            var picks = 0
            handle.pick = { picks += 1 }
            func gesture(to x: CGFloat) {
                NSApp.postEvent(event(.leftMouseUp, x: x), atStart: true)
                if x != 265 { NSApp.postEvent(event(.leftMouseDragged, x: x), atStart: true) }
                handle.mouseDown(with: event(.leftMouseDown, x: 265))
            }
            gesture(to: 265)
            gesture(to: 269)
            precondition(picks == 2 && drops.isEmpty, "Click and small jitter must only start span selection")
            gesture(to: 270)
            gesture(to: 100)
            precondition(picks == 2 && drops.count == 2 && drops[1] == previews.first, "Dragging must move and never start a span")
            drops.removeAll()
            let picker = StackZonePicker()
            func startPick(valid: Bool) {
                picker.start(panel: panel, valid: { valid }, preview: { _ in }, finish: { drops.append($0) })
            }
            startPick(valid: true)
            NSApp.sendEvent(event(.leftMouseDown, x: 105))
            precondition(drops == [panel.convertPoint(toScreen: CGPoint(x: 105, y: 12))], "Second click must commit once")
            picker.cancel()
            startPick(valid: false)
            NSApp.sendEvent(event(.leftMouseDown, x: 140))
            precondition(drops.count == 2 && drops.last! == nil, "An invalidated display cannot receive a drop")
            startPick(valid: true)
            NSApp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                isARepeat: false, keyCode: 53)!)
            precondition(drops.count == 3 && drops.last! == nil, "Escape must cancel the picker")
            drops.removeAll()
            let preview = DeskSpanPreview.panel(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
            precondition(preview.ignoresMouseEvents && preview.styleMask.contains(.nonactivatingPanel))
            let view = preview.contentView as! DeskSpanPreview
            view.cells = [.init(rect: CGRect(x: 0, y: 0, width: 150, height: 100), selected: true, number: 1),
                          .init(rect: CGRect(x: 150, y: 0, width: 150, height: 100), selected: false, number: 2)]
            precondition(view.instruction.contains("Release to move"))
            view.action = .span
            precondition(view.instruction.contains("1 zone"))
            view.cells[1] = .init(rect: view.cells[1].rect, selected: true, number: 2)
            precondition(view.instruction.contains("2 zones") && view.instruction.contains("Esc"))
            view.cells[1] = .init(rect: view.cells[1].rect, selected: false, number: 2)
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let y = bitmap.pixelsHigh / 2
            precondition(bitmap.colorAt(x: bitmap.pixelsWide / 10, y: y)!.alphaComponent >
                         bitmap.colorAt(x: bitmap.pixelsWide * 6 / 10, y: y)!.alphaComponent)
            handle.mouseDown(with: event(.leftMouseDown, x: 265))
            precondition(drops.count == 1 && drops[0] == nil, "Lost release cannot move or resize a stack")
        }

        // Reconfigure between dragging and releasing. Discard the stale drop.
        let completed = finishes.count
        button.beginReorder = {
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
            return true
        }
        NSApp.postEvent(event(.leftMouseUp, x: 200), atStart: true)
        NSApp.postEvent(event(.leftMouseDragged, x: 200), atStart: true)
        button.mouseDown(with: event(.leftMouseDown, x: 30))
        precondition(finishes.count == completed + 1 && finishes.last! == nil && clicks == 2)
        precondition(tracking.last == false)
        print("Zone tab native control checks passed: first-click/non-key acceptance, exact action dispatch, disabled control, context moves, unified move and span gestures, zone selection and cancellation, lost releases and mid-drag display reconfiguration. No on-screen windows or global input events.")
    }
}
