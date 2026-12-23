import SwiftUI
import AppKit

@MainActor
final class DeskSession: ObservableObject {
    static let shared = DeskSession()
    @Published private(set) var paused = UserDefaults.standard.bool(forKey: "Squirky.Paused")
    @Published private(set) var safeMode = false
    @Published private(set) var shortcutReady = false
    private let launches = DeskLaunchGuard(defaults: .standard)
    private let emergency = GlobalHotkey(shortcut: "Control+Option+Command+P") {
        Task { @MainActor in DeskSession.shared.togglePause() }
        return noErr
    }

    func begin() {
        safeMode = launches.begin(at: Date()) || ProcessInfo.processInfo.arguments.contains("--safe-mode")
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak self] in
            if deskZonesReady.isReady { self?.launches.ready() }
        }
        if paused { GlobalHotkey.suspend(true) }
        updateIcon()
    }

    func installShortcut() {
        if !paused { DeskClipboardTools.shared.start() }
        emergency.availableDuringPause = true
        shortcutReady = emergency.register(exclusive: true) == noErr
    }

    func togglePause() {
        guard !safeMode else { return }
        paused.toggle()
        UserDefaults.standard.set(paused, forKey: "Squirky.Paused")
        if paused {
            DeskActionCenter.shared.cancel()
            if isQuickSnapping { quickSnapper.close() }
            DeskClipboardTools.shared.stop()
            DeskScreenshots.shared.stop()
        }
        GlobalHotkey.suspend(paused)
        DeskZoneTabs.shared.setPaused(paused)
        NotificationCenter.default.post(name: Notification.Name("SquirkyPauseChanged"), object: nil)
        if !paused { DeskClipboardTools.shared.start() }
        if !paused { DeskScreenshots.shared.registerShortcut() }
        updateIcon()
    }

    private func updateIcon() {
        statusItem?.button?.image = (paused || safeMode)
            ? NSImage(systemSymbolName: "pause.circle.fill", accessibilityDescription: "Squirky paused")
            : AppBrand.menuBarIcon()
        statusItem?.button?.toolTip = safeMode ? "Squirky safe mode" : (paused ? "Resume Squirky" : "Squirky")
    }

    func finish() {
        if !safeMode { DeskClipboardTools.shared.stop() }
        emergency.unregister()
        launches.ready()
    }

    func exportReport() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Squirky-health.json"
        panel.message = "Includes versions, permission status, device and group counts, and audio readiness. No titles, serial numbers, clipboard data or images."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let diagnostic = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Squirky/Diagnostics/zone-tabs.json")
            let counts = try? JSONSerialization.jsonObject(with: Data(contentsOf: diagnostic)) as? [String: Any]
            let report = DeskSupportReport(version: appVersion, build: appBuild,
                system: ProcessInfo.processInfo.operatingSystemVersionString, screens: NSScreen.screens.count,
                accessible: AXIsProcessTrusted(), screenRecording: CGPreflightScreenCaptureAccess(),
                paused: paused, safeMode: safeMode, tabGroups: counts?["groups"] as? Int,
                reservationFailures: counts?["reservationFailures"] as? Int,
                managedAudioInstalled: DeskAudioDriverSetup.legacy || FileManager.default.fileExists(atPath: "/Library/Audio/Plug-Ins/HAL/SquirkyAudio.driver"),
                managedAudioConnected: !safeMode && DeskMonitorControls.shared.audio.liveManagedTarget != nil)
            try report.data().write(to: url, options: .atomic)
        } catch { NSApp.presentError(error) }
    }

    func settingsCheckpoint(restore: Bool) {
        let file = appSettings.filePath
        let backup = file.deletingLastPathComponent().appendingPathComponent("WindowSettings.checkpoint.json")
        do {
            let data = try Data(contentsOf: restore ? backup : file)
            let saved = try JSONDecoder().decode(AppSettingsData.self, from: data)
            guard saved.version == 2 else { throw CocoaError(.fileReadCorruptFile) }
            let alert = NSAlert()
            alert.messageText = restore ? "Restore window settings?" : "Save window settings?"
            alert.informativeText = restore
                ? "This replaces snapping, appearance and shortcut preferences. Quit and reopen Squirky to reload shortcuts."
                : "This replaces the previous local checkpoint. Layouts, device preferences and captures stay separate."
            alert.addButton(withTitle: restore ? "Restore" : "Save")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            try data.write(to: restore ? file : backup, options: .atomic)
            if restore { appSettings.load() }
        } catch { NSApp.presentError(error) }
    }
}
