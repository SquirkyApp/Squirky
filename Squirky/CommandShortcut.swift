import Carbon
import SwiftUI

@MainActor
final class DeskCommandShortcut: ObservableObject {
    static let shared = DeskCommandShortcut(defaults: .standard)
    private static let preference = "Squirky.CommandPalette.Shortcut"
    private let defaults: UserDefaults
    private var hotkey: GlobalHotkey?
    @Published private(set) var saved: String
    @Published private(set) var error: String?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        saved = defaults.string(forKey: Self.preference) ?? ""
    }

    func start() {
        if !saved.isEmpty { apply(saved) }
    }

    func apply(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            hotkey?.unregister()
            hotkey = nil
            saved = ""
            error = nil
            defaults.removeObject(forKey: Self.preference)
            return
        }

        guard let shortcut = Self.canonical(text) else {
            error = "Use a modifier and a key, for example Control+Option+P."
            return
        }
        if shortcut == saved && hotkey != nil {
            error = nil
            return
        }
        var reserved = [appSettings.quickSnapShortcut, appSettings.cycleWindowsForwardShortcut,
                        appSettings.cycleWindowsBackwardShortcut, "Command+Shift+X", "Control+Option+Command+P"]
        reserved += (0...9).map { "Control+Option+Command+\($0)" }
        if reserved.compactMap(Self.canonical).contains(shortcut) {
            error = "Squirky already uses that shortcut."
            return
        }

        GlobalHotkey.setup()
        guard GlobalHotkey.eventHandlerRef != nil else {
            error = "macOS could not start the shortcut listener."
            return
        }
        let candidate = GlobalHotkey {
            Task { @MainActor in DeskTools.showPalette() }
            return noErr
        }
        // Secure the new combination before giving up the currently working one.
        let status = candidate.register(for: shortcut, exclusive: true)
        guard status == noErr else {
            error = "macOS could not register this shortcut. Try another combination."
            return
        }
        hotkey?.unregister()
        hotkey = candidate
        saved = shortcut
        defaults.set(shortcut, forKey: Self.preference)
        error = nil
    }

    static func canonical(_ input: String) -> String? {
        let parts = input.components(separatedBy: "+").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard let last = parts.last else { return nil }
        let modifiers = ["cmd": "Command", "command": "Command", "ctrl": "Control", "control": "Control",
                         "alt": "Option", "option": "Option", "shift": "Shift"]
        let typed = parts.dropLast().compactMap { modifiers[$0] }
        guard typed.count == parts.count - 1, Set(typed).count == typed.count,
              typed.contains(where: { $0 != "Shift" }) else { return nil }
        let parsed = GlobalHotkey.parseShortcut(last)
        guard parsed.keyCode != nil, let key = parsed.key else { return nil }
        let ordered = ["Control", "Option", "Shift", "Command"].filter { typed.contains($0) }
        return (ordered + [key.count == 1 ? key.uppercased() : key.capitalized]).joined(separator: "+")
    }
}

struct DeskCommandShortcutView: View {
    @ObservedObject private var model = DeskCommandShortcut.shared
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Command Palette shortcut")
            HStack {
                TextField("e.g. Control+Option+P", text: $draft)
                    .accessibilityLabel("Command Palette shortcut")
                    .onSubmit { save() }
                Button("Set") { save() }
                if !model.saved.isEmpty {
                    Button("Clear") { model.apply(""); draft = "" }
                }
            }
            if let error = model.error { Text(error).font(.caption).foregroundColor(.secondary) }
        }
        .onAppear { draft = model.saved }
    }

    private func save() {
        model.apply(draft)
        if model.error == nil { draft = model.saved }
    }
}
