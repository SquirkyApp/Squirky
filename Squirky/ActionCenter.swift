import AppKit
import SwiftUI

@MainActor
final class DeskActionCenter: ObservableObject {
    static let shared = DeskActionCenter()
    private let key = "Squirky.DeskPreviewRules.v1"
    private var trigger = DeskPreviewTrigger()
    private var window: NSWindow?
    private var delayed: DispatchWorkItem?
    @Published var page = 0
    @Published private(set) var rules: [DeskPreviewRule] = []
    @Published private(set) var lastEvent = "Choose a workspace for this desk to get started."

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([DeskPreviewRule].self, from: data) {
            rules = decoded.filter { DeskWorkspacePreset(rawValue: $0.preset) != nil }
        }
    }

    func show(repair: Bool = false) {
        if repair { page = 3 }
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 550),
                                 styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                 backing: .buffered, defer: false)
            panel.title = "Squirky — Actions and Automations"
            panel.isReleasedWhenClosed = false
            panel.contentMinSize = NSSize(width: 540, height: 380)
            panel.contentView = NSHostingView(rootView: DeskActionView(store: self))
            panel.center()
            window = panel
        }
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hide() { window?.orderOut(nil) }

    func save(_ values: [DeskPreviewRule]) {
        guard let data = try? JSONEncoder().encode(values) else { return }
        cancel()
        rules = values
        UserDefaults.standard.set(data, forKey: key)
        lastEvent = "Saved locally. Changes take effect on the next desk switch."
    }

    func cancel() {
        delayed?.cancel()
        delayed = nil
        trigger.cancel()
    }

    func refreshConnection(ready: Bool) {
        let monitors = DeskMonitorConnections.shared
        let session = DeskSession.shared
        delayed?.cancel()
        trigger.observe(monitors.confirmedSetup, rules: rules, paused: session.paused || session.safeMode)
        guard ready, let rule = trigger.pending else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let live = monitors.confirmedSetup
            guard let action = self.trigger.consume(live: live, rules: self.rules,
                    paused: session.paused || session.safeMode) else { return }
            guard monitors.current == nil, NSApp.modalWindow == nil, !DeskScreenRecorder.shared.isBusy,
                  !DeskWorkspaces.shared.busy, !DeskWorkspaces.shared.choosingWindows,
                  DeskWorkspaces.shared.imported == nil else {
                self.lastEvent = "Skipped the preview for \(rule.name) while another task was active."
                return
            }
            self.lastEvent = "Opened a workspace preview for \(rule.name)."
            DeskTools.run(id: action)
        }
        delayed = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}

private struct DeskActionView: View {
    @ObservedObject var store: DeskActionCenter
    @ObservedObject private var monitors = DeskMonitorConnections.shared
    @State private var query = ""
    @State private var name = ""
    @State private var preset = DeskWorkspacePreset.aiDev
    @State private var copied = ""

    var body: some View {
        VStack(spacing: 14) {
            Picker("Section", selection: $store.page) {
                Text("Actions").tag(0)
                Text("Keyboard shortcuts").tag(1)
                Text("Desk rules").tag(2)
                Text("Repair").tag(3)
            }.pickerStyle(.segmented).labelsHidden()
            if store.page == 0 {
                TextField("Search actions", text: $query).textFieldStyle(.roundedBorder)
                actionList
            } else if store.page == 1 {
                ScrollView { DeskActionBindingsView().frame(maxWidth: .infinity, alignment: .leading).padding(6) }
            } else if store.page == 2 {
                ScrollView { deskRules.padding(6) }
            } else {
                ScrollView { DeskRepairView().padding(6) }
            }
        }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var actionList: some View {
        let results = DeskPaletteAction.matching(DeskTools.actions(), query: query)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Use Copy Link for a Stream Deck Open action or assign a shortcut to a Logitech button.")
                .font(.callout).foregroundColor(.secondary)
            if results.isEmpty { Text("No matching actions") }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    ForEach(results, id: \.id) { action in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(action.title).fontWeight(.medium)
                                Text(action.detail).font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            let url = "squirky://action/" + action.id
                            if DeskActionRoute.resolve(url, presets: DeskTools.presets) != nil {
                                Button(copied == action.id ? "Copied" : "Copy Link") {
                                    NSPasteboard.general.clearContents()
                                    if NSPasteboard.general.setString(url, forType: .string) { copied = action.id }
                                }.help(url)
                            }
                            Button("Run") {
                                store.hide()
                                DispatchQueue.main.async { DeskTools.run(id: action.id) }
                            }.accessibilityLabel("Run " + action.title)
                        }
                        Divider()
                    }
                }.padding(4)
            }
        }
    }

    private var deskRules: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("When I switch to this desk", systemImage: "display.2").font(.headline)
            Text("Match the connected monitors and whether the laptop screen is active. Preview opens once on arrival. Windows only move when you click Apply.")
                .foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            if let setup = monitors.confirmedSetup {
                let existing = store.rules.first { $0.setup == setup }
                Text((monitors.displays.map(\.name) + (setup.builtIn ? ["Built-in display"] : [])).joined(separator: "  ·  "))
                HStack {
                    TextField("Desk name", text: $name).textFieldStyle(.roundedBorder)
                    Picker("Preview", selection: $preset) {
                        ForEach(DeskWorkspacePreset.allCases, id: \.self) { Text($0.title).tag($0) }
                    }.frame(width: 210)
                    Button(existing == nil ? "Add Rule" : "Update Rule") {
                        guard setup == monitors.confirmedSetup else { return }
                        let rule = DeskPreviewRule(id: existing?.id ?? UUID(), name: String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64)), setup: setup,
                                                   preset: preset.rawValue, enabled: existing?.enabled ?? true)
                        store.save(store.rules.filter { $0.setup != setup } + [rule])
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.onAppear {
                    name = existing?.name ?? ""
                    preset = existing.flatMap { DeskWorkspacePreset(rawValue: $0.preset) } ?? .aiDev
                }.id(setup.displays.joined(separator: "|") + String(setup.builtIn))
            } else { Text("Waiting for the display list to settle…") }
            Divider()
            Text("Saved desks").font(.headline)
            ForEach(store.rules) { rule in
                HStack {
                    Toggle(rule.name, isOn: Binding(get: { rule.enabled }, set: { value in
                        var updated = store.rules
                        guard let index = updated.firstIndex(where: { $0.id == rule.id }) else { return }
                        updated[index].enabled = value
                        store.save(updated)
                    }))
                    Spacer()
                    Text(DeskWorkspacePreset(rawValue: rule.preset)?.title ?? "").foregroundColor(.secondary)
                    Button("Preview") { DeskTools.run(id: "workspace-" + rule.preset) }
                    Button("Remove") { store.save(store.rules.filter { $0.id != rule.id }) }
                }
            }
            Text(store.lastEvent).font(.callout).foregroundColor(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DeskRepairView: View {
    @ObservedObject private var tabs = DeskZoneTabs.shared
    @ObservedObject private var controls = DeskMonitorControls.shared
    @ObservedObject private var monitors = DeskMonitorConnections.shared
    @ObservedObject private var session = DeskSession.shared
    @State private var devices = false
    @State private var groups = false
    @State private var notice = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Repair My Desk").font(.headline)
            DeskConnectionStatusView()
            Text(controls.keyboardEnabled ? (controls.keyboardActive ? "Keyboard controls active" : "Keyboard controls unavailable") : "Keyboard controls off")
            Text(tabs.status).foregroundColor(.secondary)
            Divider()
            Toggle("Reconnect display, audio and keyboard controls", isOn: $devices)
            Text("Checks the current devices again. Saved speaker choices may change your audio output. Wait until your call ends.")
                .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Toggle("Find existing tab groups", isOn: $groups)
                .disabled(!tabs.enabled || !AXIsProcessTrusted())
            Text("Rechecks windows in matching zones. This may regroup detached windows and resize them to fit the tab strip. Enable Zone Tabs and choose apps in Settings → Privacy first.")
                .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Run Selected Repairs") {
                    guard !session.paused, !session.safeMode, monitors.confirmedSetup != nil else { return }
                    if groups && tabs.enabled && AXIsProcessTrusted() { tabs.findExistingStacks() }
                    if devices { monitors.reconnect() }
                    groups = false
                    devices = false
                    notice = "Checks requested. Review the status above and test your speakers in Audio Controls."
                }.disabled(session.paused || session.safeMode || monitors.detectingDisplays ||
                            (!devices && !groups) || (groups && (!tabs.enabled || !AXIsProcessTrusted())))
                Button("Audio Controls…") { DeskTools.run(id: "audio") }
                Button("Zone Tabs…") { DeskTools.run(id: "tabs") }
            }
            Text(notice).font(.callout).foregroundColor(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
