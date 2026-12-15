import Carbon
import AppKit

// Exercise the production preference model, Carbon registrar and keyboard handler
// in an isolated process with a disposable preference suite.
func debugLog(_ message: String) {}
struct TestBindings {
    let quickSnapShortcut = "Control+Shift+S"
    let cycleWindowsForwardShortcut = "Command+]"
    let cycleWindowsBackwardShortcut = "Command+["
}
let appSettings = TestBindings()
@MainActor enum DeskTools {
    static var invoked = false
    static func showPalette() { invoked = true }
}

@main enum CommandShortcutChecks {
    @MainActor static func main() {
        _ = NSApplication.shared
        let domain = "SquirkyTestShortcut.\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: domain)!
        defer { prefs.removePersistentDomain(forName: domain) }
        let model = DeskCommandShortcut(defaults: prefs)
        model.start()
        precondition(model.saved.isEmpty && GlobalHotkey.hotkeys.isEmpty)
        model.apply("shift+a")
        precondition(model.error != nil && GlobalHotkey.hotkeys.isEmpty)
        model.apply("cmd+shift+x")
        precondition(model.error != nil && GlobalHotkey.hotkeys.isEmpty)

        let choices = ["Control+Option+Shift+Command+J", "Control+Option+Shift+Command+V", "Control+Option+Shift+Command+L"]
        for choice in choices where model.saved.isEmpty { model.apply(choice) }
        precondition(!model.saved.isEmpty && model.error == nil, "Test needs one available temporary combo")
        let registered = model.saved
        let original = GlobalHotkey.hotkeys.values.first!
        GlobalHotkey.suspend(true)
        precondition(original.hotKeyRef == nil && GlobalHotkey.hotkeys.isEmpty)
        GlobalHotkey.suspend(false)
        precondition(original.hotKeyRef != nil && GlobalHotkey.hotkeys.count == 1)
        let candidate = GlobalHotkey.hotkeys.values.first!
        let blocked = GlobalHotkey { noErr }
        let taken = choices.first { $0 != registered && blocked.register(for: $0, exclusive: true) == noErr }!
        model.apply(taken)
        precondition(model.error != nil && model.saved == registered && candidate.hotKeyRef != nil)
        precondition(DeskCommandShortcut(defaults: prefs).saved == registered)
        blocked.unregister()

        var keyID = candidate.eventHotkeyId!
        var event: EventRef?
        precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed),
                                 GetCurrentEventTime(), 0, &event) == noErr)
        defer { ReleaseEvent(event) }
        precondition(SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       MemoryLayout<EventHotKeyID>.size, &keyID) == noErr)
        precondition(SendEventToEventTarget(event, GetEventDispatcherTarget()) == noErr)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        precondition(DeskTools.invoked, "Registered shortcut must reach the palette action")
        model.apply("")
        precondition(model.saved.isEmpty && candidate.hotKeyRef == nil && GlobalHotkey.hotkeys.isEmpty)
        precondition(DeskCommandShortcut(defaults: prefs).saved.isEmpty)
        print("PASS: optional shortcut, validation, registration, collision retention, dispatch and unbinding")
    }
}
