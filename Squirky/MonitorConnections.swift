import AppKit
import Combine
import SwiftUI

/// One connection opportunity per stable display UUID. Screen/work-area changes
/// are debounced; volume and Dock notifications never constitute new connections.
final class DeskMonitorConnections: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = DeskMonitorConnections()
    struct Display: Identifiable, Equatable {
        let id: String
        let name: String
        let number: Int
    }
    @Published private(set) var displays: [Display] = []
    @Published private(set) var detectingDisplays = true
    @Published private(set) var current: Display?
    @Published private(set) var status = "Choose what should happen when a monitor connects."
    @Published private(set) var revision = 0
    private static let deskSpeakerKey = "Squirky.Monitor.DeskSpeakers.v1"
    private static let profileKey = "Squirky.Monitor.ConnectionProfiles.v1"
    private var rules: DeskMonitorConnectionRules
    private var queue: [String] = []
    private var errors: [String: String] = [:]
    private var observer: NSObjectProtocol?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var suspended = false
    private var paused: Bool { UserDefaults.standard.bool(forKey: "Squirky.Paused") }

    func pauseChanged() {
        if paused {
            generation += 1
            waiting.values.forEach { $0.cancel() }
            waiting.removeAll()
            if let id = current?.id {
                dismissPrompt()
                queue.insert(id, at: 0)
            }
        } else {
            schedule()
        }
    }

    func reconnect() {
        guard !stopping, !suspended, !paused else { return }
        schedule()
        let controls = DeskMonitorControls.shared
        controls.audio.retryNativeSpeakerFollow()
        controls.audio.refreshAfterDeviceChange()
        controls.brightness.refreshAfterDeviceChange()
        controls.updateKeyboardTap()
    }
    private var settle: DispatchWorkItem?
    // A transient missing endpoint during a dock change must not displace
    // the selected virtual speakers. Release the hold on probe exhaustion.
    var holdAutomaticFallback: Bool { suspended || settle != nil }
    private var probe = DeskConnectionProbe()
    private var refreshOnResume = false
    private var wakeChecks: [DispatchWorkItem] = []
    private var watchdog: Timer?
    private var connectionMediaUID: String?
    private var waiting: [String: DispatchWorkItem] = [:]
    private var promptWindow: NSWindow?
    private var preferencesWindow: NSWindow?
    private var presenting = false
    private var stopping = false
    private var generation = 0

    private override init() {
        let data = UserDefaults.standard.data(forKey: Self.profileKey)
        let profiles = data.flatMap { try? JSONDecoder().decode([String: DeskMonitorConnectionProfile].self, from: $0) } ?? [:]
        rules = DeskMonitorConnectionRules(profiles: profiles, deskSpeakers: UserDefaults.standard.dictionary(forKey: Self.deskSpeakerKey) as? [String: String] ?? [:])
        super.init()
    }

    func start() {
        guard observer == nil else { return }
        stopping = false
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                         object: nil, queue: .main) { [weak self] _ in self?.schedule() }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                suspended = true
                refreshOnResume = true
                probe = DeskConnectionProbe()
                wakeChecks.forEach { $0.cancel() }
                wakeChecks.removeAll()
                detectingDisplays = true
                generation += 1
                settle?.cancel()
                settle = nil
                for uuid in waiting.keys {
                    _ = rules.requestPrompt(for: uuid)
                    enqueue(uuid, error: "The Mac slept while these speakers were connecting. Review your saved choice.")
                }
                waiting.values.forEach { $0.cancel() }
                waiting.removeAll()
            })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.suspended = false
                self?.schedule()
                self?.checkAfterWake()
            })
        }
        watchdog = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            self?.checkConnection()
        }
        schedule()
    }

    // Some docks publish the prior desktop first and enumerate HDMI later.
    // Recheck even if AppKit never posts a second screen-change notification.
    private func checkAfterWake() {
        wakeChecks.forEach { $0.cancel() }
        wakeChecks = [2.0, 5.0, 10.0, 20.0].map { delay in
            let check = DispatchWorkItem { [weak self] in
                guard let self, !suspended, !stopping else { return }
                checkConnection()
                if settle == nil { DeskMonitorControls.shared.audio.refresh() }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: check)
            return check
        }
    }

    func audioTopologyChanged() {
        guard observer != nil else { return }
        checkConnection()
    }

    func detachedVideoOutput(_ uid: String, previouslyDetached: Bool) -> Bool {
        guard !suspended, !detectingDisplays, !stopping, !paused else { return previouslyDetached }
        return rules.detachedVideoOutput(uid)
    }

    private func checkConnection() {
        guard !suspended, !stopping, settle == nil, let found = attachedDisplays() else { return }
        if detectingDisplays || numbers(found) != numbers(displays) { schedule() }
    }

    private func numbers(_ found: [Display]) -> [String: Int] {
        found.reduce(into: [:]) { $0[$1.id] = $1.number }
    }

    func stop() {
        stopping = true
        watchdog?.invalidate()
        watchdog = nil
        wakeChecks.forEach { $0.cancel() }
        wakeChecks.removeAll()
        generation += 1
        settle?.cancel()
        settle = nil
        probe = DeskConnectionProbe()
        waiting.values.forEach { $0.cancel() }
        waiting.removeAll()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        promptWindow?.orderOut(nil)
    }

    private func schedule() {
        guard !suspended, !stopping, settle == nil else { return }
        connectionMediaUID = DeskMonitorControls.shared.audio.defaultUID
        detectingDisplays = true
        sampleAfterDelay()
    }

    private func sampleAfterDelay() {
        let work = DispatchWorkItem { [weak self] in
            guard let self, !stopping, !suspended else { return }
            settle = nil
            let found = attachedDisplays()
            let snapshot = found.map { self.numbers($0) }
            switch probe.observe(snapshot) {
            case .retry: sampleAfterDelay()
            case .accept:
                if let found { discover(found) }
            case .deferToWatchdog:
                // Keep the last confirmed profiles. The next watchdog tick
                // resumes discovery even when AppKit has stopped notifying.
                if !paused { DeskMonitorControls.shared.audio.refresh() }
            }
        }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func attachedDisplays() -> [Display]? {
        let screens = NSScreen.screens
        guard !stopping, !suspended, !screens.isEmpty else { return nil }
        var found: [Display] = []
        for screen in screens {
            guard let number = getScreenNumber(screen: screen) else { return nil }
            let id = CGDirectDisplayID(number)
            guard CGDisplayIsBuiltin(id) == 0 else { continue }
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
            found.append(Display(id: CFUUIDCreateString(nil, uuid) as String, name: screen.localizedName, number: number))
        }
        return Set(found.map(\.id)).count == found.count ? found : nil
    }

    func rememberSpeakerSelection(_ uid: String, live: Set<String>) {
        guard !paused, let setup = confirmedSetup else { return }
        let ids = Set(setup.displays)
        guard rules.rememberSpeaker(uid, displays: ids, live: live) ||
              rules.rememberDeskSpeaker(uid, displays: ids, live: live) else { return }
        for id in ids { waiting.removeValue(forKey: id)?.cancel() }
        persist()
        status = "Saved the selected speakers for this monitor."
    }

    func connectedSpeakerChoices(live: Set<String>) -> [(display: String, speaker: String)]? {
        guard !detectingDisplays, !paused, let found = attachedDisplays(), numbers(found) == numbers(displays) else { return nil }
        let ids = Set(found.map(\.id))
        guard ids.count == found.count, rules.pending.isDisjoint(with: ids) else { return nil }
        if let choice = rules.deskChoice {
            return live.contains(choice.speaker) ? [choice] : nil
        }
        let configured = found.filter { rules.profiles[$0.id]?.speakerUID != nil }
        guard configured.count == 1, let display = configured.first,
              let uid = rules.profiles[display.id]?.availableSpeaker(in: live), !uid.isEmpty else { return nil }
        return [(display.id, uid)]
    }

    var confirmedSetup: DeskSetup? {
        guard !detectingDisplays, let found = attachedDisplays(), numbers(found) == numbers(displays) else { return nil }
        return DeskSetup(ids: found.map(\.id), builtIn: NSScreen.screens.count > found.count)
    }

    private func notifyActions() {
        let ready = rules.pending.isEmpty && current == nil
        DispatchQueue.main.async {
            DeskActionCenter.shared.refreshConnection(ready: ready)
        }
    }

    private func discover(_ found: [Display]) {
        defer { notifyActions() }
        let changed = numbers(found) != numbers(displays)
        displays = found
        detectingDisplays = false
        let audio = DeskMonitorControls.shared.audio
        // Keep the previous connection set until resume. Otherwise a saved
        // display first observed during a pause consumes its only apply event.
        guard !paused else { revision += 1; return }
        let events = rules.observe(Set(found.map(\.id)), followMacOSSelection: audio.followMacOSSelection)
        // Several saved monitors arriving together must not race to pin the same
        // keyboard or select different speakers. Ask instead of guessing a winner.
        let applying = events.compactMap { event -> DeskMonitorConnectionProfile? in
            if case .apply(_, let profile) = event { return profile }
            return nil
        }
        let competing = applying.filter { $0.controlBrightness }.count > 1 ||
            applying.filter { $0.speakerUID != nil }.count > 1
        for event in events {
            switch event {
            case .prompt(let uuid): enqueue(uuid)
            case .apply(let uuid, let profile):
                if competing {
                    _ = rules.requestPrompt(for: uuid)
                    enqueue(uuid, error: "Several remembered monitors connected together. Confirm which controls to use.")
                } else {
                    audio.refresh()
                    applyRemembered(uuid, profile: profile, expectedMediaUID: connectionMediaUID, attempt: 0)
                }
            case .disconnected(let uuid):
                waiting.removeValue(forKey: uuid)?.cancel()
                queue.removeAll { $0 == uuid }
                errors.removeValue(forKey: uuid)
                if DeskMonitorControls.shared.brightness.connectionDisplayUUID == uuid {
                    DeskMonitorControls.shared.brightness.useConnectionDisplay(nil)
                }
                if current?.id == uuid { dismissPrompt() }
            }
        }
        if found.isEmpty && changed {
            status = "External monitor disconnected. Following macOS audio."
        }
        if changed || refreshOnResume {
            // Identical display IDs can hide replacement audio/DDC handles.
            refreshOnResume = false
            DeskMonitorControls.shared.brightness.refreshAfterDeviceChange()
            audio.refreshAfterDeviceChange()
        } else {
            // Even an unchanged screen list can end a deferred HAL fallback.
            audio.refresh()
        }
        revision += 1
        presentNext()
    }

    private func applyRemembered(_ uuid: String, profile: DeskMonitorConnectionProfile,
                                 expectedMediaUID: String?, attempt: Int) {
        guard !stopping, !suspended, !paused, displays.contains(where: { $0.id == uuid }) else { return }
        func retry() {
            let token = generation
            let work = DispatchWorkItem { [weak self] in
                guard let self, generation == token else { return }
                waiting.removeValue(forKey: uuid)
                applyRemembered(uuid, profile: profile, expectedMediaUID: expectedMediaUID, attempt: attempt + 1)
            }
            waiting[uuid] = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
        }
        guard !detectingDisplays, let live = attachedDisplays(), numbers(live) == numbers(displays) else {
            schedule()
            if attempt < 6 { retry(); return }
            if rules.requestPrompt(for: uuid) != nil {
                enqueue(uuid, error: "The display connection changed while waiting for audio. Review the speaker choice.")
            }
            return
        }
        let controls = DeskMonitorControls.shared
        let audio = controls.audio
        var profile = profile
        if !audio.policy.allowsAutomation { profile.speakerUID = nil }
        if let choice = rules.deskChoice, choice.display != uuid { profile.speakerUID = nil }
        var writeSource = expectedMediaUID
        if profile.speakerUID != nil {
            audio.refresh()
            if audio.permitsSpeakerReconnect(from: expectedMediaUID) {
                writeSource = audio.defaultUID
            } else {
                // Keep the native selection and still apply display controls.
                profile.speakerUID = nil
            }
        }
        if profile.speakerUID != nil {
            let liveUIDs = Set(audio.externalMonitorOutputs.map(\.id))
            // Give the preferred endpoint time to enumerate before using a saved alternate.
            guard let speaker = profile.availableSpeaker(in: liveUIDs),
                  speaker == profile.speakerUID || attempt >= 2 else {
                guard attempt < 6 else {
                    _ = rules.requestPrompt(for: uuid)
                    enqueue(uuid, error: "The saved speakers are unavailable. Choose another output or keep the current setup.")
                    return
                }
                retry()
                return
            }
            profile.speakerUID = speaker
        }
        if let error = configure(profile, for: uuid, expectedMediaUID: writeSource) {
            _ = rules.requestPrompt(for: uuid)
            enqueue(uuid, error: error)
        } else {
            status = "Remembered controls applied for \(displays.first(where: { $0.id == uuid })?.name ?? "monitor")."
        }
    }

    /// Returns an actionable error rather than saving a failed routing choice.
    private func configure(_ profile: DeskMonitorConnectionProfile, for uuid: String, expectedMediaUID: String? = nil) -> String? {
        guard !paused else { return "Resume Squirky before applying changes." }
        guard attachedDisplays()?.contains(where: { $0.id == uuid }) == true else { return "This monitor is no longer connected." }
        let controls = DeskMonitorControls.shared
        if profile.controlBrightness || profile.speakerUID != nil {
            guard AXIsProcessTrusted() else { return "Allow keyboard controls in Accessibility, then click Apply again." }
            controls.keyboardEnabled = true
            guard controls.keyboardActive else { return controls.keyboardMessage }
        }
        if let uid = profile.speakerUID {
            let audio = controls.audio
            audio.refresh()
            guard audio.externalMonitorOutputs.contains(where: { $0.id == uid }) else { return "Those speakers are no longer available." }
            audio.enabled = true
            guard audio.selectPlaybackOutput(uid, expectedMediaUID: expectedMediaUID) else { return audio.routeMessage.isEmpty ? "The speaker switch could not be confirmed." : audio.routeMessage }
            audio.followMacOSSelection = true
        }
        if profile.controlBrightness {
            controls.brightness.useConnectionDisplay(uuid)
            controls.brightnessKeysTargetSamsung = true
        } else if controls.brightness.connectionDisplayUUID == uuid {
            controls.brightness.useConnectionDisplay(nil)
        }
        return nil
    }

    private func enqueue(_ uuid: String, error: String? = nil) {
        guard displays.contains(where: { $0.id == uuid }) else { return }
        if let error { errors[uuid] = error }
        if current?.id != uuid && !queue.contains(uuid) { queue.append(uuid) }
        presentNext()
    }

    private func presentNext() {
        guard !stopping, !suspended, !detectingDisplays, !paused, !presenting, current == nil, !queue.isEmpty else { return }
        let uuid = queue.removeFirst()
        guard let display = displays.first(where: { $0.id == uuid }) else { presentNext(); return }
        presenting = true
        current = display
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Squirky — Monitor connected"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: DeskMonitorConnectionPrompt(
            model: self, display: display, profile: rules.profiles[uuid], initialMessage: errors[uuid]))
        window.center()
        promptWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        presenting = false
    }

    private func dismissPrompt() {
        promptWindow?.orderOut(nil)
        promptWindow?.delegate = nil
        promptWindow = nil
        current = nil
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === promptWindow,
              let uuid = current?.id else { return }
        _ = rules.dismiss(displayUUID: uuid)
        dismissPrompt()
        resumeAfterPrompt()
    }

    func apply(_ display: Display, brightness: Bool, speakerUID: String?, remember: Bool) -> String? {
        guard current?.id == display.id else { return "This connection prompt is no longer current." }
        let profile = DeskMonitorConnectionProfile(controlBrightness: brightness, speakerUID: speakerUID)
        if let error = configure(profile, for: display.id) { return error }
        finish(display, profile: profile, remember: remember)
        return nil
    }

    func keep(_ display: Display, remember: Bool) {
        guard current?.id == display.id else { return }
        finish(display, profile: .init(controlBrightness: false, speakerUID: nil), remember: remember)
    }

    private func finish(_ display: Display, profile: DeskMonitorConnectionProfile, remember: Bool) {
        _ = rules.resolve(displayUUID: display.id, profile: profile, remember: remember)
        persist()
        status = remember ? "Saved connection choices for \(display.name)." : "Connection choice applied for \(display.name)."
        errors.removeValue(forKey: display.id)
        dismissPrompt()
        resumeAfterPrompt()
    }

    private func resumeAfterPrompt() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !stopping, !suspended else { return }
            if rules.pending.isEmpty { DeskMonitorControls.shared.audio.refreshAfterDeviceChange() }
            presentNext()
            notifyActions()
        }
    }

    private func persist() {
        UserDefaults.standard.set(rules.deskSpeakers, forKey: Self.deskSpeakerKey)
        if let data = try? JSONEncoder().encode(rules.profiles) { UserDefaults.standard.set(data, forKey: Self.profileKey) }
        revision += 1
    }

    func review(_ display: Display) {
        waiting.removeValue(forKey: display.id)?.cancel()
        if let _ = rules.requestPrompt(for: display.id) { enqueue(display.id) }
        if current?.id == display.id { promptWindow?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    }

    func hasProfile(_ display: Display) -> Bool { rules.profiles[display.id] != nil }
    func forget(_ display: Display) { rules.forget(displayUUID: display.id); persist(); status = "Forgot remembered connection choices for \(display.name)." }

    func showPreferences() {
        popover?.performClose(nil)
        if preferencesWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 550, height: 380),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "Squirky — Monitor connections"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: DeskMonitorConnectionPreferences(model: self))
            window.center()
            preferencesWindow = window
        }
        preferencesWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct DeskMonitorConnectionPrompt: View {
    @ObservedObject var model: DeskMonitorConnections
    @ObservedObject private var audio = DeskMonitorControls.shared.audio
    let display: DeskMonitorConnections.Display
    @State private var brightness: Bool
    @State private var useSpeakers: Bool
    @State private var speakerUID: String
    @State private var remember = false
    @State private var message: String

    init(model: DeskMonitorConnections, display: DeskMonitorConnections.Display,
         profile: DeskMonitorConnectionProfile?, initialMessage: String?) {
        self.model = model
        self.display = display
        _brightness = State(initialValue: profile?.controlBrightness ?? false)
        _useSpeakers = State(initialValue: profile?.speakerUID != nil)
        _speakerUID = State(initialValue: profile?.speakerUID ?? "")
        _message = State(initialValue: initialMessage ?? "")
        _remember = State(initialValue: profile != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(display.name) connected").font(.title2).fontWeight(.semibold)
            Text("Choose what your keyboard should control.")
            Toggle("Use brightness keys for this monitor", isOn: $brightness)
            Text("Pins brightness keys to this display while connected. Leave unchecked to keep your current brightness mode.")
                .font(.caption).foregroundColor(.secondary)
            Toggle("Use this monitor’s speakers for macOS audio", isOn: $useSpeakers)
            if useSpeakers {
                Picker("Speakers", selection: $speakerUID) {
                    Text("Choose speakers…").tag("")
                    ForEach(audio.externalMonitorOutputs) { output in Text(audio.externalOutputLabel(output)).tag(output.id) }
                    if !speakerUID.isEmpty && !audio.externalMonitorOutputs.contains(where: { $0.id == speakerUID }) {
                        Text("Saved speakers (unavailable)").tag(speakerUID)
                    }
                }
                HStack {
                    Text("Choose the matching HDMI, DisplayPort or USB connection.").font(.caption).foregroundColor(.secondary)
                    Button("Refresh") { audio.refreshAfterDeviceChange() }
                }
                Text("Squirky Audio supplies keyboard volume when the output needs it. Teams may require its own speaker selection.")
                    .font(.caption).foregroundColor(.secondary)
            }
            Toggle("Remember these choices for this monitor", isOn: $remember)
            if !AXIsProcessTrusted() {
                Button("Allow keyboard controls…") { DeskMonitorControls.shared.requestKeyboardPermission() }
            }
            if !message.isEmpty { Text(message).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0)
            HStack {
                Button("Keep current setup") { model.keep(display, remember: remember) }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Apply") {
                    message = model.apply(display, brightness: brightness, speakerUID: useSpeakers ? speakerUID : nil, remember: remember) ?? ""
                }.keyboardShortcut(.defaultAction)
                    .disabled(useSpeakers && !audio.externalMonitorOutputs.contains(where: { $0.id == speakerUID }))
            }
        }.padding(24).frame(minWidth: 520, minHeight: 480)
            .onAppear { audio.beginVisibleMonitoring(); audio.refresh() }
            .onDisappear { audio.endVisibleMonitoring() }
    }
}

private struct DeskMonitorConnectionPreferences: View {
    @ObservedObject var model: DeskMonitorConnections
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Monitor connections").font(.title2).fontWeight(.semibold)
                Text("New monitors ask before changing keyboard brightness or speakers. Remembered choices apply once on reconnect. Your manual speaker changes still take precedence.")
                    .font(.callout)
                if model.displays.isEmpty { Text("No external monitors connected.").foregroundColor(.secondary) }
                ForEach(model.displays) { display in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(display.name).fontWeight(.medium)
                            Text(model.hasProfile(display) ? "Connection choices remembered" : "Ask on connection").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Review…") { model.review(display) }
                        if model.hasProfile(display) { Button("Forget") { model.forget(display) } }
                    }
                }
                Divider()
                Text(model.status).font(.caption).foregroundColor(.secondary)
            }.padding(24)
        }
    }
}
