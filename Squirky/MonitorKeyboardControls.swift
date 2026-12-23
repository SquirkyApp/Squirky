import AppKit
import ApplicationServices
import Combine
import SwiftUI

/// Some Apple keyboards deliver brightness as dedicated key events instead of
/// NX_SYSDEFINED media events. Ordinary F1/F2 remain application keys.
enum DeskBrightnessKey {
    static func decode(type: UInt32, keyCode: Int, data1: Int, subtype: Int16, alternateFunctionKeys: Bool = false) -> (direction: Int, pressed: Bool)? {
        if type == 10 || type == 11 {
            if keyCode == 144 || keyCode == 145 { return (keyCode == 144 ? 1 : -1, type == 10) }
            // Logitech Options+ can translate MX Keys brightness into F14/F15.
            if alternateFunctionKeys, keyCode == 107 || keyCode == 113 { return (keyCode == 113 ? 1 : -1, type == 10) }
            return nil
        }
        guard type == 14, subtype == 8 else { return nil }
        let code = (data1 >> 16) & 0xffff
        let state = (data1 >> 8) & 0xff
        guard (code == 2 || code == 3), (state == 0x0a || state == 0x0b) else { return nil }
        return (code == 2 ? 1 : -1, state == 0x0a)
    }
}

/// A single owner for external-device keys. Built-in routes pass through to macOS.
final class DeskMonitorControls: ObservableObject {
    static let shared = DeskMonitorControls()
    let audio = DeskAudioController()
    let brightness = DeskMonitorBrightnessController()
    @Published var keyboardEnabled: Bool {
        didSet {
            UserDefaults.standard.set(keyboardEnabled, forKey: "Squirky.Monitor.Keyboard")
            updateKeyboardTap()
        }
    }
    @Published var brightnessKeysTargetSamsung: Bool {
        didSet { UserDefaults.standard.set(brightnessKeysTargetSamsung, forKey: "Squirky.Monitor.BrightnessKeysTargetSamsung"); updateKeyboardTap() }
    }
    @Published var logitechBrightnessKeys: Bool {
        didSet { UserDefaults.standard.set(logitechBrightnessKeys, forKey: "Squirky.Monitor.LogitechBrightnessKeys"); updateKeyboardTap() }
    }
    @Published private(set) var keyboardMessage = ""
    @Published private(set) var keyboardActive = false
    @Published private(set) var brightnessKeyMessage = "Press a brightness key to check external display routing."
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var observers: [NSObjectProtocol] = []
    private var keyboardRecovery: DispatchWorkItem?
    private var keyboardHealthCheck: DispatchWorkItem?
    private let osd = DeskMonitorOSD()
    private var controlsWindow: NSWindow?
    private var brightnessKeyConsumed = false

    private init() {
        keyboardEnabled = UserDefaults.standard.bool(forKey: "Squirky.Monitor.Keyboard")
        brightnessKeysTargetSamsung = UserDefaults.standard.object(forKey: "Squirky.Monitor.BrightnessKeysTargetSamsung") as? Bool ?? true
        logitechBrightnessKeys = UserDefaults.standard.bool(forKey: "Squirky.Monitor.LogitechBrightnessKeys")
    }

    func start() {
        observers.append(NotificationCenter.default.addObserver(forName: Notification.Name("SquirkyPauseChanged"),
                                                                  object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            updateKeyboardTap()
            DeskMonitorConnections.shared.pauseChanged()
            audio.refreshAfterDeviceChange()
        })
        audio.refreshAfterDeviceChange()
        if audio.enabled, audio.defaultUID == DeskAudioDriverSetup.deviceUID {
            audio.selectedUID = DeskAudioDriverSetup.deviceUID
        }
        updateKeyboardTap()
        DeskMonitorConnections.shared.start()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.audio.refreshAfterDeviceChange()
                self?.brightness.refreshAfterDeviceChange()
                self?.recoverKeyboardAfterDeviceChange()
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                 object: nil, queue: .main) { [weak self] _ in
            self?.audio.refreshAfterDeviceChange()
            self?.recoverKeyboardAfterDeviceChange()
        })
    }

    func showWindow() {
        popover?.performClose(nil)
        if controlsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 700), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "Squirky — Audio and display controls"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: ScrollView {
                VStack(spacing: 0) {
                    DeskAudioControlsView()
                    DeskMonitorControlsView()
                    DeskAudioDriverSetupView()
                }.frame(maxWidth: .infinity)
            })
            window.center()
            controlsWindow = window
        }
        controlsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func stop() {
        DeskMonitorConnections.shared.stop()
        keyboardRecovery?.cancel()
        keyboardHealthCheck?.cancel()
        keyboardRecovery = nil
        keyboardHealthCheck = nil
        removeTap()
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        brightness.restoreSoftwareBrightness()
    }

    private var shortcuts: [GlobalHotkey] = []
    private var shortcutGeneration = 0

    // Register only the requested combinations. macOS retains normal media keys.
    private func useShortcuts(_ enabled: Bool) {
        shortcutGeneration += 1
        let generation = shortcutGeneration
        Task { @MainActor [weak self] in
            guard let self, generation == self.shortcutGeneration else { return }
            for shortcut in self.shortcuts { shortcut.unregister() }
            self.shortcuts.removeAll()
            guard enabled, self.keyboardEnabled, !self.audio.policy.paused else { return }
            let prefix = "Control+Option+Command+"
            var keys = ["Left", "Right", "M"]
            if self.brightnessKeysTargetSamsung {
                keys += ["Down", "Up"]
                if self.logitechBrightnessKeys { keys += ["F14", "F15"] }
            }
            var conflicts = [String]()
            for key in keys {
                let shortcut = GlobalHotkey(shortcut: key.hasPrefix("F") ? key : prefix + key) { [weak self] in
                    guard let self, self.keyboardEnabled, !self.audio.policy.paused else { return noErr }
                    switch key {
                    case "Up", "Down", "F14", "F15":
                        guard self.brightnessKeysTargetSamsung else { return noErr }
                        let delta = (key == "Up" || key == "F15") ? 0.0625 : -0.0625
                        let handled = self.brightness.consumeKeyboardAdjustment(by: delta) { [weak self] ok in self?.showBrightnessResult(ok) }
                        self.brightnessKeyMessage = handled ? "Brightness → \(self.brightness.targetName)" : "Use the Mac brightness keys for the built-in display."
                    default:
                        self.audio.refresh(discoverTopology: false)
                        if !self.volumeKey(code: key == "M" ? 7 : key == "Right" ? 0 : 1) {
                            self.keyboardMessage = "This output has no adjustable volume. Select a controllable speaker in macOS Sound."
                        }
                    }
                    return noErr
                }
                if shortcut.register() == noErr { self.shortcuts.append(shortcut) }
                else { conflicts.append(key) }
            }
            self.keyboardActive = !self.shortcuts.isEmpty
            self.keyboardMessage = conflicts.isEmpty ? "Shortcut mode • macOS handles the normal media keys." :
                "Unavailable shortcuts: " + conflicts.joined(separator: ", ")
        }
    }

    /// Rebind after display changes settle; a docking/wake transition can
    /// invalidate the session tap independently of the stored preference.
    private func recoverKeyboardAfterDeviceChange() {
        keyboardRecovery?.cancel()
        keyboardHealthCheck?.cancel()
        let recovery = DispatchWorkItem { [weak self] in self?.updateKeyboardTap() }
        keyboardRecovery = recovery
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: recovery)
        let healthCheck = DispatchWorkItem { [weak self] in
            guard let self, self.keyboardEnabled else { return }
            if let tap = self.tap, CFMachPortIsValid(tap), CGEvent.tapIsEnabled(tap: tap) { return }
            self.updateKeyboardTap()
        }
        keyboardHealthCheck = healthCheck
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: healthCheck)
    }

    func updateKeyboardTap() {
        removeTap()
        guard !audio.policy.paused else { keyboardMessage = "Squirky is paused. macOS handles media keys."; return }
        guard keyboardEnabled else { keyboardMessage = "Keyboard controls are off."; return }
        guard WindowAccess.globalKeys else {
            useShortcuts(true)
            return
        }
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<DeskMonitorControls>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if owner.keyboardEnabled, let tap = owner.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            return owner.handle(event) ? nil : Unmanaged.passUnretained(event)
        }
        // Capture both Apple brightness encodings before macOS handles them.
        // Key-down/up events are filtered to dedicated brightness codes 144/145.
        guard let newTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                            options: .defaultTap, eventsOfInterest: (1 << 14) | (1 << 10) | (1 << 11),
                                            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let newSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0) else {
            useShortcuts(true)
            return
        }
        tap = newTap
        source = newSource
        CFRunLoopAddSource(CFRunLoopGetMain(), newSource, .commonModes)
        CGEvent.tapEnable(tap: newTap, enable: true)
        keyboardActive = true
        keyboardMessage = "Volume keys follow macOS Sound; this panel stays in sync. Brightness keys use the selected display mode. Quit other monitor-key utilities to avoid duplicate handling."
    }

    private func removeTap() {
        useShortcuts(false)
        keyboardActive = false
        brightnessKeyConsumed = false
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private func handle(_ event: CGEvent) -> Bool {
        guard keyboardEnabled, !audio.policy.paused, let key = NSEvent(cgEvent: event) else { return false }
        let fine = key.modifierFlags.contains([.shift, .option])
        let step = fine ? 1.0 / 64 : 1.0 / 16
        // data1/subtype are only meaningful for system-defined events.
        let systemDefined = key.type == .systemDefined
        if let brightnessKey = DeskBrightnessKey.decode(type: event.type.rawValue,
                                                       keyCode: Int(event.getIntegerValueField(.keyboardEventKeycode)),
                                                       data1: systemDefined ? key.data1 : 0,
                                                       subtype: systemDefined ? key.subtype.rawValue : 0,
                                                       alternateFunctionKeys: logitechBrightnessKeys) {
            guard brightnessKey.pressed else {
                let consumed = brightnessKeyConsumed
                brightnessKeyConsumed = false
                return consumed
            }
            guard brightnessKeysTargetSamsung else { brightnessKeyConsumed = false; return false }
            let consumed = brightness.consumeKeyboardAdjustment(by: Double(brightnessKey.direction) * step) { [weak self] success in
                self?.showBrightnessResult(success)
            }
            brightnessKeyConsumed = consumed
            brightnessKeyMessage = consumed ? "Brightness keys → \(brightness.targetName)." : "Brightness keys → native macOS display."
            return consumed
        }

        guard systemDefined, key.subtype.rawValue == 8 else { return false }
        let code = (key.data1 >> 16) & 0xffff
        let state = (key.data1 >> 8) & 0xff
        guard state == 0x0a || state == 0x0b else { return false }
        let down = state == 0x0a
        if [0, 1, 7].contains(code) {
            // Refresh before the guard so stale controls can recover even with
            // the settings window closed. Built-in outputs retain native keys.
            audio.refresh(discoverTopology: false)
            let target = audio.outputs.first { $0.id == audio.selectedUID }
            guard !audio.nativeOnly, audio.canControlDefaultOutput, target != nil, audio.selectedUID == DeskAudioDriverSetup.deviceUID else { return false }
            guard down else { return true }
            return volumeKey(code: code, step: step)
        }
        return false
    }

    @discardableResult func volumeKey(code: Int, step: Double = 1.0 / 16) -> Bool {
        let changed = code == 7 ? audio.toggleMute(requireDefaultOutput: true) : audio.adjustVolume(step: code == 0 ? step : -step)
        if changed {
            osd.show(symbol: audio.muted == true ? "speaker.slash.fill" : "speaker.wave.2.fill",
                     title: audio.muted == true ? "Muted" : "Volume", level: audio.muted == true ? 0 : (audio.effectiveVolume ?? 0),
                     detail: audio.name(for: audio.selectedUID), displayID: brightness.targetDisplayID)
        }
        return changed
    }

    func adjustBrightness(by step: Double) {
        brightness.adjustBrightness(by: step) { [weak self] success in self?.showBrightnessResult(success) }
    }

    private func showBrightnessResult(_ success: Bool) {
        guard success else { return }
        osd.show(symbol: "sun.max.fill", title: "Brightness", level: brightness.brightness,
                 detail: brightness.hardwareAvailable
                    ? (brightness.extendedRangeEnabled && brightness.brightness < 0.5 ? "\(brightness.targetName) · Extended dimming" : "\(brightness.targetName) · Hardware")
                    : "\(brightness.targetName) · Software dimming",
                 displayID: brightness.targetDisplayID)
    }

}

private final class DeskMonitorOSD {
    private var panel: NSPanel?
    private var hide: DispatchWorkItem?
    func show(symbol: String, title: String, level: Double, detail: String, displayID: CGDirectDisplayID?) {
        hide?.cancel()
        let screen = NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID } ?? NSScreen.main
        guard let screen else { return }
        if panel == nil {
            let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 150), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
            window.ignoresMouseEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            window.hasShadow = true
            panel = window
        }
        let value = min(1, max(0, level))
        panel?.contentView = NSHostingView(rootView: VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 30))
            HStack { Text(title); Spacer(); Text("\(Int((value * 100).rounded()))%").monospacedDigit() }
            ProgressView(value: value).accessibilityLabel("\(title) level")
            Text(detail).font(.caption).lineLimit(1)
        }.padding(22).frame(width: 300, height: 150).background(.regularMaterial).cornerRadius(18))
        panel?.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 150, y: screen.visibleFrame.minY + 70))
        panel?.orderFrontRegardless()
        let work = DispatchWorkItem { [weak self] in self?.panel?.orderOut(nil) }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }
}

struct DeskMonitorControlsView: View {
    @ObservedObject private var controls = DeskMonitorControls.shared
    @ObservedObject private var brightness = DeskMonitorControls.shared.brightness
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Keyboard volume and brightness", isOn: $controls.keyboardEnabled)
            Text(controls.keyboardMessage).font(.caption).fixedSize(horizontal: false, vertical: true)
            if controls.keyboardEnabled && !controls.keyboardActive {
                HStack {
                    Text("Check for shortcut conflicts.")
                    Button("Retry") { controls.updateKeyboardTap(); brightness.refresh() }
                }
            } else if controls.keyboardActive {
                Text("Keyboard controls active").font(.caption).foregroundColor(.secondary)
            }
            if controls.keyboardEnabled && !WindowAccess.globalKeys {
                Text("Hold ⌃⌥⌘ and press ← / → for volume, M to mute, or ↓ / ↑ for external brightness. MX Keys can also send F14 / F15.").font(.callout)
            }
            Toggle("Control external brightness with keyboard", isOn: $controls.brightnessKeysTargetSamsung)
            Toggle("Logitech MX Keys brightness (F14/F15)", isOn: $controls.logitechBrightnessKeys)
            Text(controls.brightnessKeyMessage).font(.caption).foregroundColor(.secondary)
            Text(controls.brightnessKeysTargetSamsung
                 ? "Automatic follows the screen under your pointer, including the Mac display. Choose a fixed external display below to keep brightness keys on it."
                 : "Brightness keys pass directly to macOS.")
                .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Monitor connection preferences…") { DeskMonitorConnections.shared.showPreferences() }
            Divider()
            Picker("Brightness display", selection: Binding(get: { brightness.effectiveDisplayUUID }, set: { brightness.selectDisplay($0) })) {
                Text("Automatic — screen under pointer").tag("")
                ForEach(brightness.displayChoices) { display in
                    Text(display.name).tag(display.id)
                }
                if !brightness.effectiveDisplayUUID.isEmpty,
                   !brightness.displayChoices.contains(where: { $0.id == brightness.effectiveDisplayUUID }) {
                    Text("Saved display (disconnected)").tag(brightness.effectiveDisplayUUID)
                }
            }
            Text(brightness.targetName).font(.headline)
            Text(brightness.message).font(.caption).fixedSize(horizontal: false, vertical: true)
            Toggle("Extended brightness range", isOn: $brightness.extendedRangeEnabled)
            Text("Adds software dimming below the monitor’s minimum backlight. The darkest setting keeps the picture visible.")
                .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Brightness")
                Spacer()
                Text(brightness.available ? "\(Int((brightness.brightness * 100).rounded()))%" : "Native macOS").monospacedDigit()
            }
            HStack {
                Button("Brightness −") { controls.adjustBrightness(by: -1.0 / 16) }
                Slider(value: Binding(get: { brightness.brightness }, set: { brightness.setBrightness($0) }), in: (brightness.hardwareAvailable ? 0 : 0.1)...1)
                    .accessibilityLabel("External display brightness")
                Button("Brightness +") { controls.adjustBrightness(by: 1.0 / 16) }
            }.disabled(!brightness.available)
            HStack {
                Button("Volume −") { controls.volumeKey(code: 1) }
                Button("Mute / unmute") { controls.volumeKey(code: 7) }
                Button("Volume +") { controls.volumeKey(code: 0) }
            }
        }.padding(.horizontal, 20).padding(.bottom, 20).frame(width: 520)
    }
}
