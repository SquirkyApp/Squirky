import SwiftUI

struct DeskSafeMenu: View {
    var body: some View {
        VStack(spacing: 12) {
            Text("Squirky safe mode").font(.headline)
            Button("Recovery settings…") { DeskSettings.show(.support) }
            Button("Quit Squirky") { NSApp.terminate(nil) }
        }.padding()
    }
}

struct DeskMenu: View {
    @ObservedObject private var updater = appUpdater
    @ObservedObject private var session = DeskSession.shared
    @ObservedObject private var ready = deskZonesReady
    @ObservedObject private var recorder = DeskScreenRecorder.shared
    @ObservedObject private var layouts = userLayouts

    private func item(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button {
            Squirky.popover?.performClose(nil)
            DispatchQueue.main.async { action() }
        } label: {
            Label(title, systemImage: symbol).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 3).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Squirky").font(.headline)
                    Spacer()
                    Text(session.safeMode ? "Safe mode" : session.paused ? "Paused" : layouts.currentLayoutName)
                        .font(.callout).foregroundColor(.secondary).lineLimit(1)
                }
                Divider()
                if let release = updater.available {
                    item("Update available • Squirky \(release.version)", "arrow.down.circle") { DeskSettings.show(.updates) }
                }
                if !session.safeMode {
                    item("Permission setup…", "hand.raised") { DeskSettings.show(.privacy) }
                    if !session.paused && ready.isReady {
                        item("Command Palette…", "magnifyingglass") { DeskTools.run(id: "palette") }
                        item("Actions and Automations…", "bolt.circle") { DeskTools.run(id: "automations") }
                        item("Project Launcher…", "folder") { DeskTools.run(id: "projects") }
                        item("Workspaces…", "square.grid.2x2") { DeskTools.run(id: "workspaces") }
                        item("Display layouts…", "rectangle.split.2x1") { DeskTools.run(id: "layouts") }
                        item("Zone tabs and Dock badges…", "rectangle.stack") { DeskTools.run(id: "tabs") }
                        item("Screenshots…", "camera") { DeskTools.run(id: "library") }
                        item("Copy text from screen", "text.viewfinder") { DeskTools.run(id: "text") }
                    }
                    if recorder.isRecording { item("Stop recording", "stop.circle") { recorder.stop() } }
                    Divider()
                    DeskConnectionStatusView()
                    item("Audio and display controls…", "speaker.wave.2") { DeskTools.run(id: "audio") }
                    item("Monitor connection preferences…", "display") { DeskTools.run(id: "connections") }
                    Divider()
                    item(session.paused ? "Resume Squirky" : "Pause Squirky",
                         session.paused ? "play.circle" : "pause.circle") { session.togglePause() }
                }
                item("Settings…", "gearshape") { DeskSettings.show(session.safeMode ? .support : .general) }
                item("Quit Squirky", "power") { NSApp.terminate(nil) }
            }.padding(15).onAppear { if !session.safeMode { refreshAccessibilityPermissionIfGranted() } }
        }
    }
}

@MainActor
enum DeskSettings {
    enum Page: String, CaseIterable, Identifiable {
        case general = "General", zones = "Window Management", tabs = "Zone Tabs", spaces = "Workspaces"
        case displays = "Displays", audio = "Audio", capture = "Screenshots", keys = "Shortcuts"
        case deck = "Stream Deck", privacy = "Privacy", support = "Recovery", updates = "Updates"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .zones: return "rectangle.split.2x1"
            case .tabs: return "rectangle.stack"
            case .spaces: return "square.grid.2x2"
            case .displays: return "display"
            case .audio: return "speaker.wave.2"
            case .capture: return "camera"
            case .keys: return "keyboard"
            case .deck: return "square.grid.3x3"
            case .privacy: return "hand.raised"
            case .support: return "lifepreserver"
            case .updates: return "shippingbox"
            }
        }
    }
    private static var window: NSWindow?
    static func show(_ page: Page) {
        popover?.performClose(nil)
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 650),
                styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Squirky Settings"
            w.isOpaque = true
            w.backgroundColor = .windowBackgroundColor
            w.minSize = NSSize(width: 820, height: 480)
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        window?.contentViewController = makeStableHostingViewController(rootView: DeskSettingsView(page: page))
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct DeskSettingsView: View {
    @State var page: DeskSettings.Page
    @ObservedObject private var updater = appUpdater
    @ObservedObject private var session = DeskSession.shared
    var body: some View {
        HStack(spacing: 0) {
            List {
                ForEach(DeskSettings.Page.allCases) { p in
                    if !session.safeMode || [.support, .updates, .privacy].contains(p) {
                        Button { page = p } label: {
                            Label(p.rawValue, systemImage: p.icon)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(6)
                                .background(page == p ? Color.accentColor.opacity(0.2) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }.listStyle(.sidebar).frame(width: 194)
            Divider()
            if page == .zones {
                TrayPopupView(layouts: userLayouts)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Label(page.rawValue, systemImage: page.icon).font(.title2.bold())
                        Divider()
                        detail
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(28)
                }
            }
        }.frame(minWidth: 820, minHeight: 440)
            .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
    }
    @ViewBuilder private var detail: some View {
        switch page {
        case .general:
            Text("Set up your Mac").font(.headline)
            Text("Choose a layout for each display. Hold your snap key while dragging an app into a zone. Snap another window into the same zone to group them when Zone Tabs is enabled.")
            if !WindowAccess.globalKeys {
                Button("Choose apps to control…") { showAccessibilityPermissionPopover() }
            }
            Button("Choose display layouts…") { DeskDisplayLayoutsWindow.shared.show() }
            Button("Preview a workspace…") { DeskWorkspaces.shared.show() }
            Button("Open tutorial…") { showOnboarding() }
            Button("Set up zone tabs…") { DeskZoneTabs.shared.showWindow() }
            Divider()
            Text("Optional tools").font(.headline)
            Text("Screen capture asks for access when you use it. Audio works with Mac speakers directly. Only install the audio driver for external outputs that need software volume.")
            Button("Review privacy and clipboard options…") { page = .privacy }
            Divider()
            Button(session.paused ? "Resume Squirky" : "Pause Squirky") { session.togglePause() }
            Text("Pause suspends automatic window movement, tab strips, shortcuts and device automation. Active recordings continue.").foregroundColor(.secondary)
        case .zones: EmptyView()
        case .tabs:
            Text("Drag tabs to reorder. Drag away to detach. Closing a tab closes the app window.")
            Button("Manage tabs and Dock badges…") { DeskZoneTabs.shared.showWindow() }
        case .spaces:
            Text("Preview a starter or your own arrangement before moving windows.")
            ForEach(DeskWorkspacePreset.allCases, id: \.rawValue) { preset in
                Button(preset.title) { DeskWorkspaces.shared.show(preset) }
            }
        case .displays, .audio:
            DeskConnectionStatusView()
            Button("Open audio and brightness controls…") { DeskMonitorControls.shared.showWindow() }
            Button("Review connected monitors…") { DeskMonitorConnections.shared.showPreferences() }
        case .capture:
            Text("Configure capture shortcuts, local storage and retention in Screenshots.")
            Button("Screenshots and recording…") { DeskScreenshots.shared.showWindow() }
            Button("Browser extension setup…") { DeskScreenshots.shared.showBrowserCapture() }
        case .keys:
            DeskCommandShortcutView().disabled(session.paused)
            Text("Quick Snapper   " + appSettings.quickSnapShortcut)
            Text("Cycle windows   " + appSettings.cycleWindowsForwardShortcut + "   /   " + appSettings.cycleWindowsBackwardShortcut)
            Text("Capture shortcut when enabled   ⇧⌘X")
            Text(session.shortcutReady ? "Pause or resume   ⌃⌥⌘P" : "Pause shortcut unavailable. Use the menu bar.")
            Button("Edit window shortcuts…") { page = .zones }
        case .deck:
            Text("Use System → Website on a Stream Deck key. Copy the action URL and paste it into the URL field.")
            ForEach(["palette", "next-ai", "screenshots", "audio", "tabs"] + DeskWorkspacePreset.allCases.map { "workspace/" + $0.rawValue }, id: \.self) { path in
                HStack {
                    Text("squirky://" + path).font(.system(.body, design: .monospaced))
                    Spacer()
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("squirky://" + path, forType: .string)
                    }
                }
            }
        case .privacy:
            PermissionSetup()
            if !session.safeMode { Button("Clipboard and session history…") { DeskClipboardTools.shared.show() } }
        case .support:
            if session.safeMode {
                Text("Safe mode is active. Window, audio and capture automation did not start. Quit and reopen normally to retry.")
            } else {
                Text("To start without automation, quit Squirky and run this in Terminal.")
                Text("open -a Squirky --args --safe-mode").textSelection(.enabled)
            }
            Button("Export diagnostic report…") { session.exportReport() }
            Text("Reports contain permission status, versions and counts. You choose where to save the file. Nothing is uploaded.").foregroundColor(.secondary)
            Button("Save window settings checkpoint…") { session.settingsCheckpoint(restore: false) }
            Button("Restore window settings…") { session.settingsCheckpoint(restore: true) }
        case .updates:
            Text("Squirky \(appVersion) (\(appBuild))")
            Toggle("Automatically check for updates", isOn: $updater.automatic)
            Text("Squirky checks the public download on GitHub Pages daily. You choose when to download and install.").foregroundColor(.secondary)
            if let release = updater.available {
                Text("Squirky \(release.version) (\(release.build)) is available.").font(.headline)
                Link("Download for Mac", destination: release.download)
                Text("Quit Squirky, open the disk image and drag the update into Applications.")
            } else if updater.lastCheck != nil && updater.error == nil && !updater.isChecking {
                Text("No newer version available.")
            }
            if let error = updater.error { Text(error).foregroundColor(.orange) }
            if let date = updater.lastCheck {
                Text("Last successful check \(date.formatted())").foregroundColor(.secondary)
            }
            Button(updater.isChecking ? "Checking…" : "Check Now") { updater.checkForUpdates() }
                .disabled(updater.isChecking)
        }
    }
}
