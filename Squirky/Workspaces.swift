import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class DeskWorkspaces: NSObject, ObservableObject {
    static let shared = DeskWorkspaces()

    @Published private(set) var preset: DeskWorkspacePreset = .aiDev
    @Published private(set) var displays: [DeskWorkspaceDisplay] = []
    @Published private(set) var windows: [DeskWorkspaceWindow] = []
    @Published private(set) var plan: DeskWorkspacePlan?
    @Published private(set) var hasAccessibility = false
    @Published private(set) var imported: DeskTeamTemplate?
    @Published private(set) var hasSavedLayout = false
    @Published private(set) var busy = false
    @Published private(set) var topologyPending = false
    @Published private(set) var canUndo = false
    @Published private(set) var status = ""
    @Published var choosingWindows = false
    @Published var selectedIDs = Set<UInt32>()

    let meeting = DeskMeetingMode()
    private let backend = DeskWorkspaceWindows()
    private var window: NSWindow?
    private var sleeping = false
    private var pendingRefresh: DispatchWorkItem?
    private var queuedPreset: DeskWorkspacePreset?

    override private init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(displayChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(pauseChanged),
            name: Notification.Name("SquirkyPauseChanged"), object: nil)
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(displayChanged),
                           name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(willSleep),
                           name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(didWake),
                           name: NSWorkspace.didWakeNotification, object: nil)
    }

    func show(_ requested: DeskWorkspacePreset? = nil) {
        popover?.performClose(nil)
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 750, height: 630),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            panel.title = "Squirky — Workspaces"
            panel.isReleasedWhenClosed = false
            panel.contentMinSize = NSSize(width: 640, height: 480)
            panel.contentView = NSHostingView(rootView: DeskWorkspacesView(store: self, meeting: meeting))
            panel.center()
            window = panel
            NotificationCenter.default.addObserver(self, selector: #selector(windowFocused),
                name: NSWindow.didBecomeKeyNotification, object: panel)
        }
        if busy {
            if let requested { queuedPreset = requested }
        } else {
            choose(requested ?? preset)
        }
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func choose(_ newValue: DeskWorkspacePreset) {
        guard !busy else { return }
        choosingWindows = false
        imported = nil
        preset = newValue
        status = ""
        refresh()
    }

    private var storageKey: String { "Squirky.workspace.layout.\(preset.rawValue)" }

    func refresh() {
        guard !busy, !topologyPending else { return }
        if preset == .meetings { meeting.refresh() }
        hasAccessibility = AXIsProcessTrusted()
        canUndo = backend.canUndo && hasAccessibility
        displays = backend.displays()
        windows = hasAccessibility ? backend.windows() : []
        let data = UserDefaults.standard.data(forKey: storageKey)
        hasSavedLayout = data != nil
        if let imported {
            plan = imported.preview(displays: displays, windows: windows)
            return
        }
        do {
            let saved = try data.map { try JSONDecoder().decode(DeskSavedWorkspace.self, from: $0) }
            plan = DeskWorkspacePlanner.plan(preset, saved: saved, displays: displays, windows: windows)
        } catch {
            plan = nil
            status = "The saved layout could not be read. Save a new arrangement to replace it."
        }
    }

    func importTemplate() {
        guard let window, !busy, !topologyPending else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.prompt = "Preview"
        panel.message = "Choose a team template. You can review every window before moving it."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self, let url = panel.url, !self.busy, !self.topologyPending else { return }
            do {
                let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard info.isRegularFile == true, let size = info.fileSize,
                      size <= DeskTeamTemplate.maxBytes else { throw DeskTeamTemplate.Failure.invalid }
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                let bytes = try file.read(upToCount: DeskTeamTemplate.maxBytes + 1) ?? Data()
                self.imported = try DeskTeamTemplate.read(bytes)
                self.refresh()
                self.status = "Preview only. Apply, then save the current arrangement to keep it in \(self.preset.title)."
            } catch {
                self.status = error.localizedDescription
            }
        }
    }

    func exportTemplate() {
        guard let window, !busy, !topologyPending, let plan else { return }
        do {
            let data = try DeskTeamTemplate.export(plan, displays: displays)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "Squirky-\(preset.rawValue).json"
            panel.message = "Share the \(plan.placements.count) previewed positions and app identifiers. Window titles and display identities stay private."
            panel.beginSheetModal(for: window) { [weak self] response in
                guard response == .OK, let url = panel.url else { return }
                do {
                    try data.write(to: url, options: .atomic)
                    self?.status = "Exported \(plan.placements.count) app positions."
                } catch {
                    self?.status = error.localizedDescription
                }
            }
        } catch {
            status = error.localizedDescription
        }
    }

    @objc private func windowFocused() {
        if hasAccessibility != AXIsProcessTrusted() { refresh() }
    }

    func allowAccessibility() {
        requestAccessibilityPermissionFromUser()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func pauseChanged() {
        if UserDefaults.standard.bool(forKey: "Squirky.Paused") { meeting.stop() }
    }

    @objc private func willSleep() {
        meeting.stop()
        sleeping = true
        invalidatePreview()
    }

    @objc private func didWake() {
        sleeping = false
        displayChanged()
    }

    private func invalidatePreview() {
        pendingRefresh?.cancel()
        topologyPending = true
        choosingWindows = false
        plan = nil
        canUndo = false
        status = "Updating the preview for your displays…"
    }

    @objc private func displayChanged() {
        invalidatePreview()
        guard !sleeping else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.topologyPending = false
            guard self.window?.isVisible == true, !self.busy else { return }
            self.status = ""
            self.refresh()
        }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: work)
    }

    func prepareSave() {
        refresh()
        guard !topologyPending, !busy else { return }
        selectedIDs = []
        choosingWindows = true
    }

    func save() {
        guard !busy, !topologyPending, !selectedIDs.isEmpty else { return }
        let oldWindows = windows.filter { selectedIDs.contains($0.id) }
        let liveDisplays = backend.displays()
        let inventory = backend.windows()
        let liveWindows = inventory.filter { selectedIDs.contains($0.id) }
        guard sameDisplays(displays, liveDisplays), liveWindows.count == selectedIDs.count,
              oldWindows.count == liveWindows.count,
              oldWindows.allSatisfy({ old in liveWindows.contains {
                  $0.id == old.id && $0.bundleID == old.bundleID && $0.title == old.title && $0.frame.equalTo(old.frame)
              } }) else {
            choosingWindows = false
            refresh()
            status = "The displays or selected windows changed. Choose the windows again."
            return
        }
        guard let saved = DeskWorkspacePlanner.capture(displays: liveDisplays, windows: liveWindows, allWindows: inventory) else {
            choosingWindows = false
            status = "These windows could not be matched to a connected display."
            return
        }
        do {
            let data = try JSONEncoder().encode(saved)
            UserDefaults.standard.set(data, forKey: storageKey)
            imported = nil
            choosingWindows = false
            refresh()
            status = "Saved the arrangement for \(preset.title)."
        } catch {
            choosingWindows = false
            status = "Could not save this arrangement. \(error.localizedDescription)"
        }
    }

    func restoreStarter() {
        guard !busy, !topologyPending else { return }
        UserDefaults.standard.removeObject(forKey: storageKey)
        refresh()
        status = "Showing the starter layout for \(preset.title)."
    }

    private func sameDisplays(_ previous: [DeskWorkspaceDisplay], _ next: [DeskWorkspaceDisplay]) -> Bool {
        previous.count == next.count && previous.allSatisfy { old in
            next.contains { $0.id == old.id && $0.frame.equalTo(old.frame) }
        }
    }

    private func samePreview(_ previous: DeskWorkspacePlan, _ next: DeskWorkspacePlan) -> Bool {
        previous.placements.count == next.placements.count && previous.placements.allSatisfy { old in
            next.placements.contains {
                $0.window.id == old.window.id && $0.window.bundleID == old.window.bundleID &&
                $0.window.frame.equalTo(old.window.frame) && $0.display.id == old.display.id &&
                $0.target.equalTo(old.target)
            }
        }
    }

    func apply() {
        guard !UserDefaults.standard.bool(forKey: "Squirky.Paused") else {
            status = "Resume Squirky before moving windows."
            return
        }
        guard !busy, !topologyPending, let previous = plan, !previous.placements.isEmpty else { return }
        let previousDisplays = displays
        refresh()
        guard let current = plan, sameDisplays(previousDisplays, displays), samePreview(previous, current) else {
            status = "The displays or windows changed. Review the updated preview before applying."
            return
        }
        let targetDisplays = displays
        busy = true
        canUndo = false
        status = "Applying \(preset.title)…"
        Task {
            let result = await backend.apply(current.placements, displays: targetDisplays)
            complete(result)
        }
    }

    func undo() {
        guard !busy, !topologyPending, backend.canUndo else { return }
        busy = true
        canUndo = false
        status = "Restoring window positions…"
        Task {
            let result = await backend.undo()
            complete(result)
        }
    }

    private func complete(_ result: String) {
        busy = false
        if let queued = queuedPreset { imported = nil; preset = queued; queuedPreset = nil }
        refresh()
        status = result
    }
}

@MainActor
private struct DeskWorkspacesView: View {
    @ObservedObject var store: DeskWorkspaces
    @AppStorage("Squirky.Paused") private var paused = false
    @ObservedObject var meeting: DeskMeetingMode
    @State private var confirmStarter = false
    @State private var restoringPreset: DeskWorkspacePreset = .aiDev

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Workspace", selection: Binding(get: { store.preset }, set: { store.choose($0) })) {
                    ForEach(DeskWorkspacePreset.allCases, id: \.self) { preset in
                        Text(preset.title).tag(preset)
                    }
                }.pickerStyle(.menu).frame(maxWidth: 310)
                Spacer()
                Menu("Team templates") {
                    Button("Import and preview…", action: store.importTemplate)
                    Button("Export preview…", action: store.exportTemplate)
                        .disabled(store.plan?.placements.isEmpty != false)
                }.fixedSize().disabled(store.topologyPending)
                Button(action: store.refresh) { Image(systemName: "arrow.clockwise") }
                    .help("Refresh preview").accessibilityLabel("Refresh preview")
            }.disabled(store.busy)
            HStack {
                Text(store.imported != nil ? "Team template" : store.hasSavedLayout ? "Saved arrangement" : "Starter layout").font(.headline)
                Spacer()
                if store.imported != nil {
                    Button("Exit preview") { store.choose(store.preset) }
                } else if store.hasSavedLayout {
                    Button("Restore starter layout…") {
                        restoringPreset = store.preset
                        confirmStarter = true
                    }
                }
                Button("Save current arrangement…", action: store.prepareSave)
            }.disabled(store.busy || store.topologyPending || store.displays.isEmpty || !store.hasAccessibility)
            if store.preset == .meetings || meeting.until != nil {
                DeskMeetingPanel(meeting: meeting)
            }
            if paused {
                Text("Resume Squirky to apply a workspace.").foregroundColor(.secondary)
            } else if !store.hasSavedLayout && store.imported == nil {
                Text(store.preset.suggestion + " Refresh to preview, then apply. Undo restores your last switch.")
                    .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !store.hasAccessibility {
                HStack {
                    Text("Squirky needs Accessibility access to read and position windows.")
                    Spacer()
                    Button("Open Accessibility Settings…", action: store.allowAccessibility)
                }
                Spacer()
            } else if let plan = store.plan {
                WorkspacePreviewMap(displays: store.displays, placements: plan.placements)
                    .frame(minHeight: 120, idealHeight: 190, maxHeight: 235)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(Array(plan.placements.enumerated()), id: \.element.window.id) { index, move in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundColor(.secondary)
                                    .frame(minWidth: 19, alignment: .trailing)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(move.window.app).fontWeight(.medium)
                                    if !move.window.title.isEmpty && move.window.title != move.window.app {
                                        Text(move.window.title).font(.caption).foregroundColor(.secondary).lineLimit(1)
                                    }
                                }
                                Spacer()
                                Text(workspaceLocation(move)).font(.caption).foregroundColor(.secondary)
                            }.accessibilityElement(children: .combine)
                        }
                        ForEach(Array(plan.notes.enumerated()), id: \.offset) { _, note in
                            Text(note).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        if plan.placements.isEmpty && plan.notes.isEmpty {
                            Text("Open a window for this workspace, then refresh its preview.").foregroundColor(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 2)
                }
            } else {
                Spacer()
            }
            Divider()
            HStack(alignment: .center) {
                Text(store.status).font(.callout).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Undo last switch", action: store.undo).disabled(!store.canUndo)
                Group {
                    if store.imported != nil {
                        Button("Apply template", action: store.apply)
                    } else {
                        Button("Apply workspace", action: store.apply).keyboardShortcut(.defaultAction)
                    }
                }.disabled(paused || store.busy || store.plan?.placements.isEmpty != false)
            }
        }
        .padding(20)
        .sheet(isPresented: $store.choosingWindows) { WorkspaceSaveSheet(store: store) }
        .alert("Restore the \(restoringPreset.title) starter layout?", isPresented: $confirmStarter) {
            Button("Cancel", role: .cancel) {}
            Button("Restore", role: .destructive) {
                if store.preset == restoringPreset { store.restoreStarter() }
            }
        } message: {
            Text("This replaces the saved arrangement. Your open windows stay in place.")
        }
    }

    private func workspaceLocation(_ move: DeskWorkspacePlacement) -> String {
        let relative = move.target.offsetBy(dx: -move.display.frame.minX, dy: -move.display.frame.minY)
        let x = Int(relative.minX.rounded()), y = Int(relative.minY.rounded())
        let width = Int(relative.width.rounded()), height = Int(relative.height.rounded())
        return "\(move.display.workspaceLabel(in: store.displays)) · \(x), \(y) · \(width) × \(height)"
    }
}

@MainActor
private struct WorkspaceSaveSheet: View {
    @ObservedObject var store: DeskWorkspaces
    @State private var confirmReplace = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Save \(store.preset.title)").font(.title2.weight(.semibold))
            Text("Choose the windows to remember at their current positions.").foregroundColor(.secondary)
            if store.windows.isEmpty {
                Text("No movable windows are available.").padding(.vertical)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(store.windows, id: \.id) { window in
                            Toggle(isOn: Binding(get: { store.selectedIDs.contains(window.id) }, set: { included in
                                if included { store.selectedIDs.insert(window.id) }
                                else { store.selectedIDs.remove(window.id) }
                            })) {
                                VStack(alignment: .leading) {
                                    Text(window.app)
                                    if !window.title.isEmpty && window.title != window.app {
                                        Text(window.title).font(.caption).foregroundColor(.secondary).lineLimit(1)
                                    }
                                }
                            }.toggleStyle(.checkbox)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Divider()
            HStack {
                Text("\(store.selectedIDs.count) selected").font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("Cancel") { store.choosingWindows = false }.keyboardShortcut(.cancelAction)
                Button("Save arrangement") {
                    if store.hasSavedLayout { confirmReplace = true } else { store.save() }
                }.disabled(store.selectedIDs.isEmpty)
            }
        }
        .padding(20).frame(width: 490, height: 360)
        .alert("Replace the saved \(store.preset.title) arrangement?", isPresented: $confirmReplace) {
            Button("Cancel", role: .cancel) {}
            Button("Replace", action: store.save)
        } message: {
            Text("The selected windows and their current positions will become this workspace’s layout.")
        }
    }
}

private struct WorkspacePreviewMap: View {
    let displays: [DeskWorkspaceDisplay]
    let placements: [DeskWorkspacePlacement]

    var body: some View {
        GeometryReader { geometry in
            let extent = displays.reduce(CGRect.null) { $0.union($1.frame) }
            if extent.width > 0 && extent.height > 0 && !extent.isNull {
                let scale = max(0, min((geometry.size.width - 20) / extent.width, (geometry.size.height - 20) / extent.height))
                let left = (geometry.size.width - extent.width * scale) / 2
                let top = (geometry.size.height - extent.height * scale) / 2
                ZStack(alignment: .topLeading) {
                    ForEach(displays, id: \.id) { display in
                        let frame = display.frame
                        let moves = placements.enumerated().filter { $0.element.display.id == display.id }
                        let groups = Dictionary(grouping: moves, by: { NSValue(rect: $0.element.target) })
                            .values.sorted { $0[0].offset < $1[0].offset }
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: .controlBackgroundColor))
                            ForEach(groups, id: \.[0].element.window.id) { shared in
                                let move = shared[0].element
                                let rect = move.target.intersection(frame)
                                if !rect.isNull && !rect.isEmpty {
                                    let width = max(1, rect.width * scale - 2), height = max(1, rect.height * scale - 2)
                                    ZStack(alignment: .center) {
                                        RoundedRectangle(cornerRadius: 3).fill(Color.accentColor.opacity(0.19))
                                        RoundedRectangle(cornerRadius: 3).strokeBorder(Color.accentColor.opacity(0.75), lineWidth: 1)
                                        if width > 16 && height > 14 {
                                            let numbers = shared.map { String($0.offset + 1) }.joined(separator: ", ")
                                            let label = shared.count == 1 ? move.window.app : "\(shared.count) windows"
                                            Text(width > 70 ? "\(numbers)  \(label)" : numbers)
                                                .font(.caption2.weight(.medium)).lineLimit(1).padding(.horizontal, 3)
                                        }
                                    }
                                    .frame(width: width, height: height)
                                    .offset(x: (rect.minX - frame.minX) * scale + 1, y: (rect.minY - frame.minY) * scale + 1)
                                }
                            }
                            Text(display.workspaceLabel(in: displays)).font(.caption2).lineLimit(1).padding(.horizontal, 4)
                                .background(Color(nsColor: .windowBackgroundColor).opacity(0.94)).cornerRadius(2)
                                .padding(3)
                        }
                        .frame(width: frame.width * scale, height: frame.height * scale, alignment: .topLeading)
                        .clipped()
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.secondary.opacity(0.7)))
                        .offset(x: left + (frame.minX - extent.minX) * scale, y: top + (frame.minY - extent.minY) * scale)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .underPageBackgroundColor)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Display preview. \(displays.map { $0.workspaceLabel(in: displays) }.joined(separator: ", ")). Window destinations are listed below.")
    }
}

private extension DeskWorkspaceDisplay {
    func workspaceLabel(in displays: [DeskWorkspaceDisplay]) -> String {
        let matches = displays.filter { $0.name == name }
        guard matches.count > 1 else { return name }
        let ordered = matches.sorted {
            if $0.frame.minX != $1.frame.minX { return $0.frame.minX < $1.frame.minX }
            if $0.frame.minY != $1.frame.minY { return $0.frame.minY < $1.frame.minY }
            return $0.id < $1.id
        }
        guard let index = ordered.firstIndex(where: { $0.id == id }) else { return name }
        return "\(name) (\(index + 1))"
    }
}
