import Carbon
import SwiftUI

@MainActor
final class DeskActionBindings: ObservableObject {
    static let shared = DeskActionBindings(defaults: .standard)
    private static let key = "Squirky.ActionBindings.v1"
    private let defaults: UserDefaults
    private var hotkeys = [String: GlobalHotkey]()
    private var pauseObserver: NSObjectProtocol?
    @Published private(set) var saved: [String: String]
    @Published private(set) var unavailable = Set<String>()
    @Published private(set) var error: String?

    init(defaults: UserDefaults) {
        self.defaults = defaults
        saved = defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:]
    }

    func start() {
        guard pauseObserver == nil, !DeskSession.shared.safeMode else { return }
        pauseObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("SquirkyPauseChanged"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reload() }
        }
        reload()
    }

    func stop() {
        if let pauseObserver { NotificationCenter.default.removeObserver(pauseObserver) }
        pauseObserver = nil
        releaseKeys()
    }

    private func releaseKeys() {
        for key in hotkeys.values { key.unregister() }
        hotkeys.removeAll()
    }

    private var enabled: Bool {
        pauseObserver != nil && !DeskSession.shared.paused && !DeskSession.shared.safeMode
    }

    private func reload() {
        releaseKeys()
        unavailable.removeAll()
        error = nil
        guard enabled, !saved.isEmpty else { return }
        let known = Set(DeskTools.actions().map(\.id))
        for (id, value) in saved.sorted(by: { $0.key < $1.key }) {
            guard known.contains(id), let key = DeskCommandShortcut.canonical(value),
                  register(id, key) else {
                unavailable.insert(id)
                continue
            }
        }
        // Individual failures are identified by the corresponding row.
        error = nil
    }

    func assign(_ id: String, shortcut: String) {
        guard enabled, DeskTools.actions().contains(where: { $0.id == id }) else {
            error = "This action is currently unavailable."
            return
        }
        guard let key = DeskCommandShortcut.canonical(shortcut.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            error = "Include Control, Option or Command with a key."
            return
        }
        guard register(id, key) else { return }
        saved[id] = key
        defaults.set(saved, forKey: Self.key)
        unavailable.remove(id)
        error = nil
    }

    private func register(_ id: String, _ key: String) -> Bool {
        if hotkeys[id]?.shortcut == key, hotkeys[id]?.hotKeyRef != nil { return true }
        var reserved = [appSettings.quickSnapShortcut, appSettings.cycleWindowsForwardShortcut,
                        appSettings.cycleWindowsBackwardShortcut, DeskCommandShortcut.shared.saved,
                        "Command+Shift+X", "Control+Option+Command+P"]
        reserved += (0...9).map { "Control+Option+Command+\($0)" }
        reserved += saved.compactMap { $0.key == id ? nil : $0.value }
        guard !reserved.compactMap(DeskCommandShortcut.canonical).contains(key) else {
            error = "Squirky already uses that shortcut. Choose another combination."
            return false
        }
        GlobalHotkey.setup()
        guard GlobalHotkey.eventHandlerRef != nil else {
            error = "macOS could not start the shortcut listener."
            return false
        }
        let next = GlobalHotkey { [weak self] in
            Task { @MainActor in
                guard let self, self.enabled, self.hotkeys[id]?.shortcut == key else { return }
                DeskTools.run(id: id)
            }
            return noErr
        }
        // Retain the working key until macOS accepts its replacement.
        guard next.register(for: key, exclusive: true) == noErr else {
            error = "macOS couldn't register that shortcut. Try another combination."
            return false
        }
        hotkeys[id]?.unregister()
        hotkeys[id] = next
        return true
    }

    func remove(_ id: String) {
        hotkeys.removeValue(forKey: id)?.unregister()
        unavailable.remove(id)
        saved.removeValue(forKey: id)
        if saved.isEmpty { defaults.removeObject(forKey: Self.key) }
        else { defaults.set(saved, forKey: Self.key) }
        error = nil
    }
}

@MainActor
struct DeskActionBindingsView: View {
    @ObservedObject private var model = DeskActionBindings.shared
    @ObservedObject private var session = DeskSession.shared
    @State private var selected = ""
    @State private var draft = ""

    var body: some View {
        let choices = DeskTools.actions().sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let disabled = session.paused || session.safeMode
        VStack(alignment: .leading, spacing: 8) {
            Text("Action shortcuts").font(.headline)
            Text("Assign a global shortcut, then use the same keys in Logi Options+ or Stream Deck.")
                .font(.caption).foregroundColor(.secondary)
            Picker("Action", selection: Binding(get: { selected }, set: { id in
                selected = id
                draft = model.saved[id] ?? ""
            })) {
                Text("Choose an action").tag("")
                ForEach(choices, id: \.id) { item in Text(item.title).tag(item.id) }
            }
            .disabled(disabled)
            HStack {
                ShortcutInputView(shortcut: $draft).id(selected)
                    .disabled(disabled || selected.isEmpty)
                Button("Assign") { model.assign(selected, shortcut: draft) }
                    .disabled(disabled || selected.isEmpty || draft.isEmpty)
            }
            if disabled {
                Text("Shortcuts are inactive while paused or in safe mode.").font(.caption)
            } else if let error = model.error {
                Text(error).font(.caption).foregroundColor(.red)
            }
            ForEach(model.saved.keys.sorted(), id: \.self) { id in
                let title = choices.first(where: { $0.id == id })?.title ?? id
                HStack {
                    Text(title)
                    Spacer()
                    if model.unavailable.contains(id) { Text("Unavailable").foregroundColor(.secondary) }
                    Text(model.saved[id] ?? "").font(.system(.caption, design: .monospaced))
                    Button("Remove") {
                        model.remove(id)
                        if selected == id { draft = "" }
                    }.accessibilityLabel("Remove shortcut for \(title)")
                }
            }
        }
    }
}
