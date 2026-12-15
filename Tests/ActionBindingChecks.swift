import Carbon
import SwiftUI

func debugLog(_ message: String) {}
struct TestSettings {
    let quickSnapShortcut = "Control+Shift+S"
    let cycleWindowsForwardShortcut = "Command+]"
    let cycleWindowsBackwardShortcut = "Command+["
}
let appSettings = TestSettings()

struct ShortcutInputView: View {
    @Binding var shortcut: String
    var body: some View { Text(shortcut) }
}
@MainActor final class DeskSession: ObservableObject {
    static let shared = DeskSession()
    @Published var paused = false
    @Published var safeMode = false
}
@MainActor enum DeskTools {
    static var calls: [String] = []
    static func showPalette() {}
    static func actions() -> [(id: String, title: String)] { [("one", "First"), ("two", "Second")] }
    static func run(id: String) { calls.append(id) }
}

@main enum ActionBindingChecks {
    @MainActor static func main() {
        _ = NSApplication.shared
        let domain = "SquirkyTestActions.\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: domain)!
        defer { prefs.removePersistentDomain(forName: domain) }
        let model = DeskActionBindings(defaults: prefs)
        model.start()
        defer { model.stop() }
        precondition(model.saved.isEmpty && GlobalHotkey.hotkeys.isEmpty)
        for input in ["", "ctrl+ctrl+d", "Shift+A", "cmd+shift+x", "Ctrl+Shift+S", "cmd+[",
                      "ctrl+cmd+alt+p", "cmd+alt+ctrl+9"] {
            model.assign("one", shortcut: input)
            precondition(model.error != nil && model.saved.isEmpty)
        }
        let choices = ["J", "V", "L", "K", "G", "B"].map { "Control+Option+Shift+Command+" + $0 }
        model.assign("unknown", shortcut: choices[0])
        precondition(model.saved.isEmpty && model.error != nil)
        for id in ["one", "two"] {
            for input in choices where model.saved[id] == nil { model.assign(id, shortcut: input) }
            precondition(model.saved[id] != nil && model.error == nil)
        }
        let before = model.saved
        let first = before["one"]!
        model.assign("two", shortcut: "cmd+ctrl+shift+alt+" + String(first.suffix(1)))
        precondition(model.error != nil && model.saved == before && GlobalHotkey.hotkeys.count == 2)
        let blocker = GlobalHotkey { noErr }
        let taken = choices.first { !before.values.contains($0) && blocker.register(for: $0, exclusive: true) == noErr }!
        model.assign("one", shortcut: taken)
        precondition(model.error != nil && model.saved == before)
        blocker.unregister()
        let key = GlobalHotkey.hotkeys.values.first { $0.shortcut == first }!
        func drain() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        _ = key.action()
        drain()
        precondition(DeskTools.calls == ["one"])
        DeskSession.shared.paused = true
        GlobalHotkey.suspend(true)
        NotificationCenter.default.post(name: Notification.Name("SquirkyPauseChanged"), object: nil)
        _ = key.action()
        drain()
        precondition(DeskTools.calls == ["one"] && GlobalHotkey.hotkeys.isEmpty)
        model.remove("two")
        DeskSession.shared.paused = false
        GlobalHotkey.suspend(false)
        NotificationCenter.default.post(name: Notification.Name("SquirkyPauseChanged"), object: nil)
        drain()
        precondition(GlobalHotkey.hotkeys.count == 1)
        model.stop()
        let reopened = DeskActionBindings(defaults: prefs)
        DeskSession.shared.safeMode = true
        reopened.start()
        precondition(reopened.saved == ["one": first] && GlobalHotkey.hotkeys.isEmpty)
        DeskSession.shared.safeMode = false
        precondition(blocker.register(for: first, exclusive: true) == noErr)
        reopened.start()
        precondition(reopened.unavailable == ["one"] && reopened.saved["one"] == first)
        blocker.unregister()
        reopened.assign("one", shortcut: first)
        precondition(reopened.unavailable.isEmpty && GlobalHotkey.hotkeys.count == 1)
        reopened.remove("one")
        reopened.stop()
        precondition(GlobalHotkey.hotkeys.isEmpty && DeskActionBindings(defaults: prefs).saved.isEmpty)
        print("PASS: action bindings, reserved keys, duplicate aliases, failed replacement, dispatch, pause, recovery and persistence")
    }
}
