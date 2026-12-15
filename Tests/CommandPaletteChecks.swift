import AppKit

@main struct CommandPaletteChecks {
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        var calls: [String] = []
        let palette = DeskCommandPalette.shared
        let actions = [
            DeskPaletteAction(id: "image", title: "Capture region", detail: "Select an area", keywords: ["screenshot"]) {
                calls.append("image")
            },
            DeskPaletteAction(id: "text", title: "Copy screen text", detail: "Read a selected region", keywords: ["OCR"]) {
                calls.append("text")
            }
        ]
        precondition(DeskPaletteAction.matching(actions, query: "  ").map(\.id) == ["image", "text"])
        precondition(DeskPaletteAction.matching(actions, query: "ocr REGION").map(\.id) == ["text"])
        precondition(DeskPaletteAction.matching(actions, query: "region").map(\.id) == ["image", "text"])

        func view<T: NSView>(_ type: T.Type, in root: NSView) -> T? {
            if let match = root as? T { return match }
            return root.subviews.lazy.compactMap { view(type, in: $0) }.first
        }
        func key(_ code: UInt16, to window: NSWindow) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, characters: "",
                                         charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
            window.sendEvent(event)
        }
        palette.show(actions: actions)
        guard let window = NSApp.windows.first(where: { $0.title == "Squirky Commands" }),
              let content = window.contentView,
              let search = view(NSSearchField.self, in: content),
              let table = view(NSTableView.self, in: content) else { fatalError("Missing native command controls") }
        defer { window.orderOut(nil) }
        precondition(window.firstResponder === search.currentEditor() && search.currentEditor() != nil)
        precondition(table.numberOfRows == 2 && table.selectedRow == 0)
        key(125, to: window)
        precondition(table.selectedRow == 1)
        key(36, to: window)
        precondition(!window.isVisible && calls.isEmpty, "Dismiss before launching the selected command")
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        precondition(calls == ["text"])
        palette.show(actions: actions)
        search.stringValue = "no matches"
        palette.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
        precondition(table.numberOfRows == 0)
        key(36, to: window)
        precondition(window.isVisible)
        key(53, to: window)
        precondition(!window.isVisible && calls == ["text"])
        palette.show(actions: actions)
        content.layoutSubtreeIfNeeded()
        let row = table.rect(ofRow: 0)
        let point = table.convert(NSPoint(x: row.midX, y: row.midY), to: nil)
        func mouse(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        NSApp.postEvent(mouse(.leftMouseUp), atStart: true)
        table.mouseDown(with: mouse(.leftMouseDown))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        precondition(!window.isVisible && calls == ["text", "image"], "A single row click runs its action")
        print("Passed mouse activation, command search, ranking, initial focus, arrow selection, Return, dismissal before dispatch, empty results and Escape.")
    }
}
