import AppKit
import CoreAudio
import SwiftUI

/// Configuration of the bundled HAL companion uses its public CoreAudio box
/// protocol. It never writes the old Proxy driver's settings.
final class DeskAudioDriverSetup: ObservableObject {
    @Published private(set) var installed = false
    @Published private(set) var targetUID = ""
    @Published private(set) var message = ""
    static let legacy = !FileManager.default.fileExists(atPath: "/Library/Audio/Plug-Ins/HAL/SquirkyAudio.driver") &&
        FileManager.default.fileExists(atPath: "/Library/Audio/Plug-Ins/HAL/DeskZonesAudio.driver")
    static let deviceUID = legacy ? "DeskZonesAudioDevice_UID" : "SquirkyAudioDevice_UID"
    private let boxUID = DeskAudioDriverSetup.legacy ? "DeskZonesAudioBox_UID" : "SquirkyAudioBox_UID"
    init() { refresh() }

    private func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
    private func box() -> AudioObjectID? {
        var uid: CFString = boxUID as CFString
        var object: AudioObjectID = 0
        var property = address(kAudioHardwarePropertyTranslateUIDToBox)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafePointer(to: &uid) { AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property, UInt32(MemoryLayout<CFString>.size), $0, &size, &object) }
        return status == noErr && object != 0 ? object : nil
    }
    private func identify(_ box: AudioObjectID, _ value: Int32) -> OSStatus {
        var property = address(kAudioObjectPropertyIdentify)
        var value = value
        return AudioObjectSetPropertyData(box, &property, 0, nil, 4, &value)
    }
    func refresh() {
        guard let object = box() else {
            installed = false; targetUID = ""
            message = "Squirky Audio is not installed. Only fixed-volume speakers need this driver."
            return
        }
        installed = true
        targetUID = ""
        guard identify(object, Int32(getpid())) == noErr,
              identify(object, -1) == noErr else { message = "Could not read driver target."; return }
        var property = address(kAudioObjectPropertyName)
        var result: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = withUnsafeMutablePointer(to: &result) { AudioObjectGetPropertyData(object, &property, 0, nil, &size, $0) }
        if status == noErr {
            targetUID = result as String
            message = targetUID.isEmpty ? "Choose the external speaker output before routing audio through Squirky." : "Driver target: \(targetUID)"
        } else { message = "Driver target read failed (\(status))." }
    }
    static let knownTargetsKey = "Squirky.Audio.KnownSamsungTargetUIDs"
    private static let initialLevelPendingKey = "Squirky.Audio.InitialLevelPending"
    static var rememberedTargets: [String] {
        let defaults = UserDefaults.standard
        // Upgrade the previously configured single-monitor destination without
        // approving any new monitor simply because its model name matches.
        var targets = defaults.stringArray(forKey: knownTargetsKey) ?? []
        if let previous = defaults.string(forKey: "Squirky.Audio.ManagedTargetUID"),
           !previous.isEmpty, !targets.contains(previous) { targets.append(previous) }
        return targets
    }

    /// Low-level driver configuration deliberately does not access the audio
    /// controller: topology refreshes may call it without recursively refreshing.
    /// Caller must establish that this is an available physical external speaker UID.
    @discardableResult func configureTarget(_ uid: String, rememberSelection: Bool = true) -> Bool {
        guard !UserDefaults.standard.bool(forKey: "Squirky.Paused"),
              !UserDefaults.standard.bool(forKey: "Squirky.Audio.NativeOnly"),
              !uid.isEmpty, uid != Self.deviceUID, uid != "ProxyAudioDevice_UID",
              let object = box() else { message = "External speaker target is unavailable."; return false }
        let previousTargets = Self.rememberedTargets
        guard identify(object, Int32(getpid())) == noErr else { message = "Driver configuration registration failed."; return false }
        var property = address(kAudioObjectPropertyName)
        var config: CFString = "outputDevice=\(uid)" as CFString
        let status = withUnsafePointer(to: &config) { AudioObjectSetPropertyData(object, &property, 0, nil, UInt32(MemoryLayout<CFString>.size), $0) }
        refresh()
        guard status == noErr, targetUID == uid else { message = "External speaker target was not confirmed; inspect the output before playing audio."; return false }
        let defaults = UserDefaults.standard
        defaults.set(uid, forKey: "Squirky.Audio.ManagedTargetUID")
        guard rememberSelection else { return true }
        // A fresh driver starts silent. Initialize it once, separately from
        // ordinary destination changes; never infer first use from zero gain.
        if previousTargets.isEmpty { defaults.set(true, forKey: Self.initialLevelPendingKey) }
        defaults.set([uid] + previousTargets.filter { $0 != uid }, forKey: Self.knownTargetsKey)
        // Retargeting preserves the virtual driver's existing volume and mute.
        // The device UID remains stable for macOS and keyboard volume handling.
        guard identify(object, Int32(getpid())) == noErr else { return true }
        var deviceName: CFString = "deviceName=Squirky Audio" as CFString
        let renameStatus = withUnsafePointer(to: &deviceName) { AudioObjectSetPropertyData(object, &property, 0, nil, UInt32(MemoryLayout<CFString>.size), $0) }
        message = renameStatus == noErr ? "External speaker destination saved." : "Speaker destination saved; audio name could not be updated."
        return true
    }

    @discardableResult func configureExternalOutput(targetUID requestedUID: String? = nil) -> Bool {
        let audio = DeskMonitorControls.shared.audio
        audio.refresh()
        guard audio.policy.allowsAutomation else { message = "Resume managed audio first."; return false }
        let candidates = audio.externalMonitorOutputs
        let target = requestedUID.flatMap { uid in candidates.first { $0.id == uid } }
            ?? (requestedUID == nil && candidates.count == 1 ? candidates.first : nil)
        guard let target else {
            message = "Choose connected HDMI, DisplayPort/USB-C or USB speakers."
            return false
        }
        guard configureTarget(target.id) else { return false }
        audio.refreshAfterDeviceChange()
        audio.selectedUID = Self.deviceUID
        message = "External speaker target verified. Choose Use Squirky Audio to switch media and system sounds."
        return true
    }
    @discardableResult func useDriver(includeSystemSounds: Bool = true, expectedMediaUID: String? = nil) -> Bool {
        refresh()
        let audio = DeskMonitorControls.shared.audio
        defer {
            // A failed/cancelled route write must never leave the panel attached
            // to the companion while playback stayed on a native device.
            audio.refresh(discoverTopology: false)
            if let actual = audio.defaultUID, audio.selectedUID != actual { audio.selectedUID = actual }
        }
        audio.refresh()
        guard audio.policy.allowsAutomation, installed, !targetUID.isEmpty,
              audio.externalMonitorOutputs.contains(where: { $0.id == targetUID }),
              let driver = audio.outputs.first(where: { $0.id == Self.deviceUID }) else {
            message = "Confirm a connected external speaker driver target first."
            return false
        }
        func expectedRouteStillSelected() -> Bool {
            guard let expectedMediaUID else { return true }
            var routeProperty = address(kAudioHardwarePropertyDefaultOutputDevice)
            var liveID = AudioDeviceID(0)
            var size = UInt32(MemoryLayout<AudioDeviceID>.size)
            let routeStatus = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &routeProperty, 0, nil, &size, &liveID)
            var uidProperty = address(kAudioDevicePropertyDeviceUID)
            var liveUID: CFString = "" as CFString
            size = UInt32(MemoryLayout<CFString>.size)
            let uidStatus = withUnsafeMutablePointer(to: &liveUID) { AudioObjectGetPropertyData(liveID, &uidProperty, 0, nil, &size, $0) }
            guard routeStatus == noErr, uidStatus == noErr, liveUID as String == expectedMediaUID else {
                return false
            }
            return true
        }
        func cancelNativeFollow() -> Bool {
            audio.refresh()
            audio.selectedUID = audio.defaultUID ?? ""
            message = "macOS selected different speakers; keeping that choice."
            return false
        }
        guard expectedRouteStillSelected() else { return cancelNativeFollow() }
        // Selecting another destination keeps the driver's saved volume/mute;
        // changing a route must not unexpectedly raise or lower its gain.
        audio.selectedUID = driver.id
        if UserDefaults.standard.bool(forKey: Self.initialLevelPendingKey) {
            guard audio.setEffectiveVolume(0.5) else {
                message = "Could not initialize a bounded first-use level; route unchanged."
                return false
            }
            UserDefaults.standard.set(false, forKey: Self.initialLevelPendingKey)
        }
        guard expectedRouteStillSelected() else { return cancelNativeFollow() }
        let selectors = includeSystemSounds ? [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] : [kAudioHardwarePropertyDefaultOutputDevice]
        for selector in selectors {
            var property = address(selector)
            var id = driver.deviceID
            let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property, 0, nil, 4, &id)
            if status != noErr { audio.refresh(); message = "Audio route change failed (\(status)); inspect media and system routes."; return false }
        }
        audio.refresh()
        let success = audio.defaultUID == Self.deviceUID && (!includeSystemSounds || audio.systemUID == Self.deviceUID)
        if success { DeskMonitorControls.shared.keyboardEnabled = true }
        message = success ? (includeSystemSounds ? "External speaker controls are active for media and system sounds." : "Keyboard and app volume follow the speakers selected in macOS.") : "Audio route readback did not match."
        return success
    }
}

struct DeskExternalSpeakersPicker: View {
    @ObservedObject var audio: DeskAudioController
    @ObservedObject var driver: DeskAudioDriverSetup

    var body: some View {
        if !audio.externalMonitorOutputs.isEmpty {
            Picker("External speakers", selection: Binding(
                get: { audio.externalMonitorOutputs.contains { $0.id == audio.managedTargetUID } ? audio.managedTargetUID : "" },
                set: { uid in
                    guard !uid.isEmpty else { return }
                    if audio.chooseSpeakers(uid) { driver.refresh() }
                })) {
                Text("Choose connected speakers").tag("")
                ForEach(audio.externalMonitorOutputs) { output in
                    Text(audio.externalOutputLabel(output)).tag(output.id)
                }
            }
            Text("Remembers each selected monitor for home and office. Switching keeps your volume and mute setting.")
                .font(.caption).foregroundColor(.secondary)
        }
    }
}

struct DeskAudioDriverSetupView: View {
    @StateObject private var driver = DeskAudioDriverSetup()
    @ObservedObject private var audio = DeskMonitorControls.shared.audio
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            DisclosureGroup("Advanced audio driver setup") {
                DeskExternalSpeakersPicker(audio: audio, driver: driver)
                Text(driver.message).font(.caption).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Refresh driver") { driver.refresh() }
                    Button("Configure external output") { driver.configureExternalOutput() }.disabled(!driver.installed)
                    Button("Use Squirky Audio") { driver.useDriver() }.disabled(!driver.installed || driver.targetUID.isEmpty)
                }
            }
        }.padding(20).frame(width: 520).disabled(!audio.policy.allowsAutomation)
            .onChange(of: audio.outputs.map(\.id)) { _ in driver.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in driver.refresh() }
    }
}

struct AudioInstallerView: View {
    @ObservedObject var audio: DeskAudioController
    @State private var confirm = false
    @State private var message = ""
    @State private var checking = false
    @State private var waiting = false

    var body: some View {
        #if arch(arm64)
        if !audio.outputs.contains(where: { $0.id == DeskAudioDriverSetup.deviceUID }) {
            VStack(alignment: .leading, spacing: 6) {
                if AudioInstaller.package != nil {
                    Button("Install Squirky Audio…") { confirm = true }
                        .disabled(checking)
                        .alert("Install monitor volume controls?", isPresented: $confirm) {
                            Button("Cancel", role: .cancel) {}
                            Button("Open Installer") { openInstaller() }
                        } message: {
                            Text("macOS will ask for administrator approval. This installs a system audio driver and briefly interrupts playback, calls and recording. Brightness works without it.")
                        }
                    Text("For HDMI and other fixed-volume speakers. Brightness requires no driver.")
                } else {
                    Text("This build has no audio installer. Use a full Squirky download for HDMI volume. Brightness requires no driver.")
                }
                if !message.isEmpty { Text(message) }
            }.font(.callout)
             .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                 if waiting { audio.refreshAfterDeviceChange() }
             }
        }
        #else
        Text("Squirky Audio requires Apple silicon. Native speaker controls remain available.").font(.callout)
        #endif
    }

    private func openInstaller() {
        guard !checking, let url = AudioInstaller.package else { return }
        checking = true
        let expected = Bundle.main.object(forInfoDictionaryKey: "SquirkyAudioPackageSHA256") as? String
        DispatchQueue.global(qos: .userInitiated).async {
            let valid = AudioInstaller.matches(url, expected: expected)
            DispatchQueue.main.async {
                checking = false
                guard valid else {
                    message = "Installer verification failed. Download a fresh copy of Squirky."
                    return
                }
                waiting = NSWorkspace.shared.open(url)
                message = waiting ? "Finish in macOS Installer. Return here to choose your speakers." :
                    "Could not open macOS Installer. Check your copy of Squirky."
            }
        }
    }
}
