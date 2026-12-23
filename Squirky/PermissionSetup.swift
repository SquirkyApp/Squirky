import SwiftUI
import AppKit

enum CapturePermission {
    // Only call from an explicit capture or permission button. Never start a deferred capture.
    static func request(check: () -> Bool, prompt: () -> Bool, denied: () -> Void) -> Bool {
        if check() { return true }
        _ = prompt()
        if check() { return true }
        denied()
        return false
    }

    static func ensure() -> Bool {
        request(check: { CGPreflightScreenCaptureAccess() }, prompt: {
            CGRequestScreenCaptureAccess()
        }, denied: { DispatchQueue.main.async { DeskSettings.show(.privacy) } })
    }
}

struct PermissionSetup: View {
    @State private var capture = false
    @State private var windows = false
    @State private var broad = false
    @State private var requested = false
    @ObservedObject private var session = DeskSession.shared

    @State private var names = [String: String]()
    @State private var selected = Set<String>()
    @State private var granted = Set<String>()
    @State private var saved = Set<String>()
    @State private var waiting = Set<String>()
    @State private var deadline = Date.distantPast
    @State private var didRequest = false
    @State private var groupCount = 0
    @State private var systemWide = false
    @State private var confirmWide = false
    @State private var requestedWide = false
    @State private var showOthers = false
    private var suggested: Set<String> { saved.subtracting(granted) }

    @MainActor private func refresh() {
        capture = CGPreflightScreenCaptureAccess()
        windows = AXIsProcessTrusted()
        let previous = broad
        broad = WindowAccess.globalKeys
        if previous && !broad { systemWide = false; requestedWide = false }
        if broad { waiting.removeAll() }
        guard !session.safeMode else { return }
        refreshAccessibilityPermissionIfGranted()
        guard WindowAccess.scoped else { return }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        var current = [String: String]()
        for app in apps {
            guard let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier else { continue }
            current[id] = app.localizedName ?? id
        }
        let tabs = DeskZoneTabs.shared
        let history = tabs.rememberedApps
        names = current
        saved = Set(current.keys.filter { history.contains($0.lowercased()) })
        let allowed = Set(current.keys.filter { WindowAccess.allows($0) })
        selected.formIntersection(current.keys)
        selected.subtract(allowed)
        waiting.formIntersection(current.keys)
        waiting.subtract(allowed)
        granted = allowed
        groupCount = tabs.activeGroupCount
    }

    private func appRows(_ ids: Set<String>) -> some View {
        ForEach(ids.sorted { (names[$0] ?? $0) < (names[$1] ?? $1) }, id: \.self) { id in
            HStack {
                if granted.contains(id) {
                    Label(names[id] ?? id, systemImage: "checkmark.circle.fill").foregroundColor(.green)
                } else {
                    Toggle(names[id] ?? id, isOn: Binding(get: { selected.contains(id) }, set: { value in
                        if value { selected.insert(id) } else { selected.remove(id) }
                    }))
                }
                Spacer()
                if waiting.contains(id) { Text("Awaiting approval").foregroundColor(.secondary) }
                Text(id).font(.caption).foregroundColor(.secondary).lineLimit(1).truncationMode(.middle)
            }.help(id)
        }
    }

    @ViewBuilder private var chooser: some View {
        if WindowAccess.scoped && !session.safeMode {
            HStack {
                Button("Request access (\(selected.count))") {
                    let targets = selected
                    waiting = targets
                    didRequest = true
                    deadline = Date().addingTimeInterval(120)
                    WindowAccess.request(targets)
                    refresh()
                }.disabled(selected.isEmpty).buttonStyle(.borderedProminent)
                Button("Clear selection") { selected.removeAll() }.disabled(selected.isEmpty)
                if windows { Button("Find stacks") { DeskZoneTabs.shared.findExistingStacks(); deadline = Date().addingTimeInterval(10) } }
            }
            if !saved.isEmpty {
                HStack {
                    Text("Open apps from saved tabs").font(.headline)
                    Spacer()
                    Button("Select saved apps") { selected.formUnion(suggested) }.disabled(suggested.isEmpty)
                }
                appRows(saved)
            }
            DisclosureGroup("Other open apps", isExpanded: $showOthers) {
                appRows(Set(names.keys).subtracting(saved))
            }
            if didRequest && !waiting.isEmpty {
                Text("Approve only the checked apps in macOS. If no prompt appears, open Privacy & Security → System & App Protection Override → Squirky → Choose Apps.").font(.callout)
            }
            if windows {
                Text("\(granted.count) open apps allowed · \(groupCount) tab groups found").foregroundColor(.secondary)
            }
        }
    }

    private func settings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane),
           NSWorkspace.shared.open(url) { return }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy") {
            NSWorkspace.shared.open(url)
        }
    }

    private func status(_ title: String, _ active: Bool) -> some View {
        Label(title, systemImage: active ? "checkmark.circle.fill" : "circle")
            .foregroundColor(active ? .green : .secondary).font(.callout)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Enable only the features you use. macOS asks you to approve each permission.")
            GroupBox {
                VStack(alignment: .leading, spacing: 9) {
                    status(capture ? "Screen access allowed" : "Screen access off", capture)
                    Text("Allows Squirky to see content across displays for screenshots, text recognition and recording. Window control is separate.")
                    HStack {
                        if !capture && !session.safeMode {
                            Button("Request screen access") {
                                requested = true
                                deadline = Date().addingTimeInterval(120)
                                _ = CGRequestScreenCaptureAccess()
                                refresh()
                            }.buttonStyle(.borderedProminent)
                        }
                        Button("Screen Recording settings…") { settings("Privacy_ScreenCapture") }
                    }
                    if !capture {
                        Text(requested ? "If no prompt appears, enable Squirky in Screen & System Audio Recording. Quit and reopen Squirky if macOS asks, then retry capture." :
                            "If you already declined, open Screen Recording settings and enable Squirky. Relaunch if prompted.")
                            .font(.callout).foregroundColor(.secondary)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
            } label: { Label("Screenshots and OCR", systemImage: "camera") }
            GroupBox {
                VStack(alignment: .leading, spacing: 9) {
                    status(broad ? "System-wide access enabled" : windows ? "Selected apps only" : "Window access off", windows)
                    if broad {
                        Text("To restrict access again, change Squirky’s permissions in macOS Privacy & Security.")
                        if !session.safeMode {
                            Text("\(groupCount) tab groups found")
                            Button("Find stacks") { DeskZoneTabs.shared.findExistingStacks(); deadline = Date().addingTimeInterval(10) }
                        }
                    } else if WindowAccess.scoped && !session.safeMode {
                        Picker("Request access for", selection: $systemWide) {
                            Text("Selected apps").tag(false)
                            Text("System-wide").tag(true)
                        }.pickerStyle(.segmented)
                        if systemWide {
                            Text("Manage windows across current and future apps. This permission also allows Squirky to read app data, control other apps and capture keystrokes.")
                            Button("Request system-wide access…") { confirmWide = true }
                                .alert("Request control of your Mac?", isPresented: $confirmWide) {
                                    Button("Cancel", role: .cancel) {}
                                    Button("Continue to macOS") {
                                        guard systemWide && !session.safeMode else { return }
                                        requestedWide = true
                                        deadline = Date().addingTimeInterval(120)
                                        WindowAccess.requestSystemWideAfterConfirmation()
                                        refresh()
                                    }
                                } message: {
                                    Text("macOS may show “Choose Apps” even for this request. “Choose Apps” limits access to specific apps. “Override System Protections” allows full control of your Mac, including background apps and keyboard input. Cancel to leave access unchanged.")
                                }
                            if requestedWide {
                                Text("System-wide access is off. Review Squirky in Privacy & Security → System & App Protection Override, or keep using Selected apps.").font(.callout)
                            }
                        } else {
                            Text("Squirky can read and interact with the apps you approve for snapping, tabs and workspaces.")
                            chooser
                        }
                    } else if !WindowAccess.scoped {
                        Text("This Mac requires broad Accessibility access to manage windows. You can skip this feature.")
                    }
                    Button("Privacy settings…") { settings(WindowAccess.scoped ? "Privacy" : "Privacy_Accessibility") }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
            } label: { Label("Window management", systemImage: "macwindow") }
            Text("Audio controls and update checks work without either permission.").foregroundColor(.secondary)
            Button("Check again") { refresh() }
        }.onAppear { refresh(); showOthers = saved.isEmpty }
         .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { now in
             if now < deadline { refresh() }
         }
         .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
         .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
             if (note.object as? NSWindow)?.title == "Squirky Settings" { refresh() }
         }
    }
}
