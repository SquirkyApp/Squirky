import AppKit
import CoreAudio
import SwiftUI

struct DeskAudioOutput: Identifiable, Equatable {
    let id: String // Stable CoreAudio UID, not the transient AudioDeviceID.
    let deviceID: AudioDeviceID
    let name: String
}

struct DeskAudioChannel: Identifiable, Equatable {
    let id: UInt32
    let volume: Double
    let writable: Bool
}

final class DeskAudioController: ObservableObject {
    @Published private(set) var outputs: [DeskAudioOutput] = []
    @Published private(set) var defaultUID: String?
    @Published private(set) var systemUID: String?
    @Published private(set) var volume: Double?
    @Published private(set) var channels: [DeskAudioChannel] = []
    @Published private(set) var muted: Bool?
    @Published private(set) var canSetVolume = false
    @Published private(set) var canSetMute = false
    @Published private(set) var message = ""
    @Published private(set) var routeMessage = ""
    @Published private(set) var nativeOnly = UserDefaults.standard.bool(forKey: "Squirky.Audio.NativeOnly")
    var policy: DeskAudioRoutingPolicy {
        DeskAudioRoutingPolicy(enabled: enabled, paused: UserDefaults.standard.bool(forKey: "Squirky.Paused"),
                               nativeOnly: nativeOnly)
    }

    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "Squirky.Audio.Enabled")
            refresh()
        }
    }
    @Published var selectedUID: String {
        didSet {
            UserDefaults.standard.set(selectedUID, forKey: "Squirky.Audio.OutputUID")
            if !updatingSelection { refresh() }
        }
    }
    @Published var automaticallyUseSamsung: Bool {
        didSet {
            UserDefaults.standard.set(automaticallyUseSamsung, forKey: "Squirky.Audio.AutomaticallyUseSamsung")
            mediaFallback.resetConnection()
            alertFallback.resetConnection()
            refreshAfterDeviceChange()
        }
    }
    @Published var followMacOSSelection: Bool {
        didSet {
            UserDefaults.standard.set(followMacOSSelection, forKey: "Squirky.Audio.FollowMacOSSelection")
            nativeFollow.reset()
            refresh()
        }
    }
    private var nativeFollow = DeskNativeAudioFollow()
    private var nativeFollowInProgress = false
    private var updatingSelection = false
    private var mediaFallback = DeskAudioRouteFallback(fallbackUID: UserDefaults.standard.string(forKey: "Squirky.Audio.MediaFallbackUID"))
    private var alertFallback = DeskAudioRouteFallback(fallbackUID: UserDefaults.standard.string(forKey: "Squirky.Audio.AlertFallbackUID"))
    private var connectionRefreshes: [DispatchWorkItem] = []
    @Published private(set) var managedTargetUID = UserDefaults.standard.string(forKey: "Squirky.Audio.ManagedTargetUID") ?? ""
    @Published private(set) var liveManagedTarget: DeskAudioOutput?
    @Published private(set) var physicalOutputs: [DeskAudioOutput] = []
    func permitsSpeakerReconnect(from expected: String?) -> Bool {
        mediaFallback.permitsReconnect(expected: expected, current: defaultUID,
            managed: DeskAudioDriverSetup.deviceUID, followNative: followMacOSSelection)
    }

    private var detachedVideoUIDs = Set<String>()
    private var verifiedTargetUID: String?
    private var targetReadRetries = 0
    private var readyEndpoint: String?
    private var endpointReadyAfter = Date.distantPast
    private var endpointRefresh: DispatchWorkItem?
    private var targetRecovery = DeskAudioTargetRecovery()
    private var recoveryRefresh: DispatchWorkItem?
    private var savedChannelOffsets: [UInt32: Double] = [:]
    private var offsetsUID = ""
    private var silentChannels: Set<UInt32> = []

    /// Keyboard events must never change a saved device after the user switches output.
    var canControlDefaultOutput: Bool {
        enabled && selectedUID == defaultUID && selected != nil &&
        (canSetVolume || channels.contains { $0.writable })
    }

    var selectedOutputIsBuiltIn: Bool {
        guard let output = selected else { return false }
        return read(output.deviceID, kAudioDevicePropertyTransportType, initial: UInt32(0)) == kAudioDeviceTransportTypeBuiltIn
    }

    private var volumeElements: [UInt32] {
        canSetVolume ? [kAudioObjectPropertyElementMain] : channels.filter { $0.writable }.map { $0.id }
    }

    private func decibelRange(_ object: AudioDeviceID, element: UInt32) -> AudioValueRange? {
        guard let range = read(object, kAudioDevicePropertyVolumeRangeDecibels,
                               scope: kAudioDevicePropertyScopeOutput, element: element,
                               initial: AudioValueRange()),
              range.mMinimum.isFinite, range.mMaximum.isFinite,
              range.mMaximum > range.mMinimum else { return nil }
        return range
    }

    private func decibels(_ object: AudioDeviceID, element: UInt32) -> Double? {
        guard let value = read(object, kAudioDevicePropertyVolumeDecibels,
                               scope: kAudioDevicePropertyScopeOutput, element: element,
                               initial: Float32(0)), value.isFinite else { return nil }
        return Double(value)
    }

    /// Nominal dB position reported by HAL, rather than the driver's arbitrary scalar taper.
    /// It is not an acoustic loudness measurement of the monitor's speakers.
    @Published private(set) var effectiveVolume: Double?

    private struct ListenerKey: Hashable {
        let object: AudioObjectID
        let selector: AudioObjectPropertySelector
        let scope: AudioObjectPropertyScope
        let element: UInt32
        var property: AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
        }
    }
    private var listeners: [ListenerKey: AudioObjectPropertyListenerBlock] = [:]
    private var desiredListeners: Set<ListenerKey> = []
    private var pendingRefresh: DispatchWorkItem?
    private var pendingTopology = false
    private var inspectedDevice: AudioDeviceID?
    private var inspectedUID = ""
    private var cachedRanges: [UInt32: AudioValueRange] = [:]
    private var cachedDecibels: [UInt32: Double] = [:]
    private var cachedControlListeners: Set<ListenerKey> = []
    private var visibleMonitorCount = 0
    private var visibleTimer: Timer?
    private var lastValueRefresh = Date.distantPast
    private var lastControlDiscovery = Date.distantPast

    /// Only visible controls need a fallback for drivers that omit HAL notifications.
    /// The common run-loop mode keeps external key changes visible during slider drags.
    func beginVisibleMonitoring() {
        visibleMonitorCount += 1
        guard visibleTimer == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, self.enabled, Date().timeIntervalSince(self.lastValueRefresh) >= 0.2 else { return }
            self.refresh(discoverTopology: false)
        }
        visibleTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func endVisibleMonitoring() {
        visibleMonitorCount = max(0, visibleMonitorCount - 1)
        guard visibleMonitorCount == 0 else { return }
        visibleTimer?.invalidate()
        visibleTimer = nil
    }
    private var selected: DeskAudioOutput? { outputs.first { $0.id == selectedUID } }

    var externalMonitorOutputs: [DeskAudioOutput] {
        outputs.filter { output in
            guard output.id != DeskAudioDriverSetup.deviceUID,
                  let transport = read(output.deviceID, kAudioDevicePropertyTransportType, initial: UInt32(0)),
                  transport != kAudioDeviceTransportTypeVirtual, transport != kAudioDeviceTransportTypeAggregate,
                  [kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeUSB].contains(transport) else { return false }
            return read(output.deviceID, kAudioDevicePropertyDeviceIsAlive, initial: UInt32(0)) == 1
        }
    }

    private func requiresSoftwareVolume(_ output: DeskAudioOutput) -> Bool {
        if writable(output.deviceID, kAudioDevicePropertyVolumeScalar) { return false }
        return !(UInt32(1)...32).contains { writable(output.deviceID, kAudioDevicePropertyVolumeScalar, element: $0) }
    }

    func externalOutputLabel(_ output: DeskAudioOutput) -> String {
        let transport = read(output.deviceID, kAudioDevicePropertyTransportType, initial: UInt32(0))
        let connection: String
        switch transport {
        case kAudioDeviceTransportTypeHDMI: connection = "HDMI"
        case kAudioDeviceTransportTypeDisplayPort: connection = "DisplayPort/USB-C"
        case kAudioDeviceTransportTypeUSB: connection = "USB"
        default: connection = "External"
        }
        return "\(output.name) — \(connection) · \(output.id.suffix(8))"
    }

    init() {
        followMacOSSelection = UserDefaults.standard.object(forKey: "Squirky.Audio.FollowMacOSSelection") as? Bool ?? true
        enabled = UserDefaults.standard.bool(forKey: "Squirky.Audio.Enabled")
        automaticallyUseSamsung = UserDefaults.standard.object(forKey: "Squirky.Audio.AutomaticallyUseSamsung") as? Bool ?? true
        selectedUID = UserDefaults.standard.string(forKey: "Squirky.Audio.OutputUID") ?? ""
        refresh()
    }

    deinit {
        pendingRefresh?.cancel()
        endpointRefresh?.cancel()
        recoveryRefresh?.cancel()
        connectionRefreshes.forEach { $0.cancel() }
        visibleTimer?.invalidate()
        removeListeners()
    }

    /// Display and HAL publication can arrive separately during HDMI hot-plug.
    /// Retry only this bounded readiness window; volume notifications do not start it.
    func refreshAfterDeviceChange() {
        connectionRefreshes.forEach { $0.cancel() }
        connectionRefreshes = []
        refresh()
        guard enabled else { return }
        for delay in [0.3, 1.0, 2.0, 4.0] {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.enabled else { return }
                self.refresh()
            }
            connectionRefreshes.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, element: UInt32 = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    private func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, element: UInt32 = kAudioObjectPropertyElementMain, initial: T) -> T? {
        var property = address(selector, scope: scope, element: element)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let result = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &property, 0, nil, &size, pointer)
        }
        guard result == noErr else { return nil }
        return value
    }

    private func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var property = address(selector)
        var value: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let result = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &property, 0, nil, &size, pointer)
        }
        guard result == noErr else { return nil }
        return value as String
    }

    // A failed alive query or a temporarily missing stream does not prove removal.
    private func confirmedUnavailable(_ uid: String) -> Bool {
        if detachedVideoUIDs.contains(uid) { return true }
        var property = address(kAudioHardwarePropertyTranslateUIDToDevice)
        var name = uid as CFString
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let result = withUnsafePointer(to: &name) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property,
                UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        guard result == noErr, size == MemoryLayout<AudioDeviceID>.size else { return false }
        var alive: UInt32?
        if device != kAudioObjectUnknown {
            guard string(device, kAudioDevicePropertyDeviceUID) == uid else { return false }
            alive = read(device, kAudioDevicePropertyDeviceIsAlive, initial: UInt32(1))
        }
        return DeskAudioTargetRecovery.unavailable(translatedID: device,
            listed: outputs.contains { $0.id == uid }, alive: alive)
    }

    private func scheduleRecoveryRefresh(after delay: TimeInterval) {
        guard recoveryRefresh == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.recoveryRefresh = nil
            self?.refresh()
        }
        recoveryRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func recoverDriverTarget(_ driver: DeskAudioDriverSetup?, driverID: AudioDeviceID?, mediaID: AudioDeviceID?) {
        var candidate: DeskAudioTargetRecovery.Candidate?
        if followMacOSSelection, !nativeFollowInProgress, let driverID, let previous = driver?.targetUID,
           !previous.isEmpty, confirmedUnavailable(previous),
           let choices = DeskMonitorConnections.shared.connectedSpeakerChoices(live: Set(externalMonitorOutputs.map(\.id))), choices.count == 1 {
            let external = externalMonitorOutputs
            // A physical output selected in macOS can already be awaiting native-follow configuration.
            if !external.contains(where: { $0.deviceID == mediaID && $0.id != choices[0].speaker && requiresSoftwareVolume($0) }) {
                let available = external.reduce(into: [String: UInt32]()) { $0[$1.id] = $1.deviceID }
                candidate = DeskAudioTargetRecovery.candidate(previous: previous, previousUnavailable: true, driverID: driverID,
                                                             choices: choices, liveExternal: available)
            }
        }
        let now = ProcessInfo.processInfo.systemUptime
        switch targetRecovery.observe(candidate, at: now) {
        case .wait(let delay):
            scheduleRecoveryRefresh(after: delay)
        case .configure(let uid):
            if let driver, driver.configureTarget(uid, rememberSelection: false) {
                managedTargetUID = uid
                verifiedTargetUID = uid
                targetRecovery = DeskAudioTargetRecovery()
                routeMessage = "Squirky Audio reconnected to " + name(for: uid) + "."
            } else {
                routeMessage = driver?.message ?? "The external speaker target could not be confirmed."
                if case .wait(let delay) = targetRecovery.observe(candidate, at: now) {
                    scheduleRecoveryRefresh(after: delay)
                }
            }
        case .none:
            recoveryRefresh?.cancel()
            recoveryRefresh = nil
        }
    }

    private func writable(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, element: UInt32 = kAudioObjectPropertyElementMain) -> Bool {
        var property = address(selector, scope: kAudioDevicePropertyScopeOutput, element: element)
        var result: DarwinBoolean = false
        return AudioObjectIsPropertySettable(object, &property, &result) == noErr && result.boolValue
    }

    private func watch(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, element: UInt32 = kAudioObjectPropertyElementMain) {
        desiredListeners.insert(ListenerKey(object: object, selector: selector, scope: scope, element: element))
    }

    private func scheduleRefresh(topology: Bool) {
        pendingTopology = pendingTopology || topology
        guard pendingRefresh == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let discover = self.pendingTopology
            self.pendingRefresh = nil
            self.pendingTopology = false
            if discover {
                DeskMonitorConnections.shared.audioTopologyChanged()
                self.refreshAfterDeviceChange()
            }
            else { self.refresh(discoverTopology: false) }
        }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(20), execute: work)
    }

    private func reconcileListeners() {
        for key in Array(listeners.keys) where !desiredListeners.contains(key) {
            var property = key.property
            AudioObjectRemovePropertyListenerBlock(key.object, &property, .main, listeners.removeValue(forKey: key)!)
        }
        for key in desiredListeners where listeners[key] == nil {
            var property = key.property
            let topology = key.selector == kAudioDevicePropertyDeviceIsAlive || key.selector == kAudioHardwarePropertyDevices || key.selector == kAudioDevicePropertyStreams || key.selector == kAudioObjectPropertyControlList
            let callback: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.scheduleRefresh(topology: topology) }
            if AudioObjectAddPropertyListenerBlock(key.object, &property, .main, callback) == noErr {
                listeners[key] = callback
            }
        }
    }

    private func removeListeners() {
        desiredListeners = []
        reconcileListeners()
    }

    private func clearControls() {
        if volume != nil { volume = nil }
        if muted != nil { muted = nil }
        if !channels.isEmpty { channels = [] }
        if canSetVolume { canSetVolume = false }
        if canSetMute { canSetMute = false }
        if effectiveVolume != nil { effectiveVolume = nil }
        cachedRanges = [:]
        cachedDecibels = [:]
        cachedControlListeners = []
        inspectedDevice = nil
        inspectedUID = ""
    }

    /// Explicit refresh discovers topology. HAL level callbacks and writes use
    /// the cached channel layout; healthy reads never publish an empty interim UI.
    func refresh(discoverTopology: Bool = true) {
        pendingRefresh?.cancel()
        pendingRefresh = nil
        // A hot-plug can invalidate cached IDs before topology notifications arrive.
        let staleDevice = selected.map { string($0.deviceID, kAudioDevicePropertyDeviceUID) != $0.id } ?? false
        let missingControls = !canSetVolume && !channels.contains { $0.writable }
        let retryControls = missingControls && Date().timeIntervalSince(lastControlDiscovery) >= 1
        let activeID: AudioDeviceID? = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, initial: AudioDeviceID(0))
        let unknownRoute = activeID.map { id in id != 0 && !outputs.contains { $0.deviceID == id } } ?? false
        let discover = discoverTopology || pendingTopology || staleDevice || retryControls || unknownRoute
        pendingTopology = false
        desiredListeners = []
        defer { reconcileListeners() }
        guard enabled else {
            verifiedTargetUID = nil
            if liveManagedTarget != nil { liveManagedTarget = nil }
            targetRecovery = DeskAudioTargetRecovery()
            recoveryRefresh?.cancel()
            recoveryRefresh = nil
            if !outputs.isEmpty { outputs = [] }
            if !physicalOutputs.isEmpty { physicalOutputs = [] }
            if defaultUID != nil { defaultUID = nil }
            if systemUID != nil { systemUID = nil }
            clearControls()
            message = "Audio controls are off. No audio routing is changed."
            return
        }
        let system = AudioObjectID(kAudioObjectSystemObject)
        watch(system, kAudioHardwarePropertyDevices)
        watch(system, kAudioHardwarePropertyDefaultOutputDevice)
        watch(system, kAudioHardwarePropertyDefaultSystemOutputDevice)
        if discover || outputs.isEmpty {
            var property = address(kAudioHardwarePropertyDevices)
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr else {
                liveManagedTarget = nil
                clearControls()
                message = "CoreAudio devices are unavailable. Refresh to retry."
                return
            }
            var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
            let result: OSStatus = size == 0 ? noErr : devices.withUnsafeMutableBytes { bytes in
                AudioObjectGetPropertyData(system, &property, 0, nil, &size, bytes.baseAddress!)
            }
            guard result == noErr else {
                liveManagedTarget = nil
                clearControls()
                message = "CoreAudio enumeration failed (\(result))."
                return
            }
            var detached = Set<String>()
            let found = devices.compactMap { device -> DeskAudioOutput? in
                var streams = address(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
                var streamSize: UInt32 = 0
                guard AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &streamSize) == noErr, streamSize > 0,
                      let uid = string(device, kAudioDevicePropertyDeviceUID) else { return nil }
                if let transport = read(device, kAudioDevicePropertyTransportType, initial: UInt32(0)),
                   transport == kAudioDeviceTransportTypeHDMI || transport == kAudioDeviceTransportTypeDisplayPort,
                   DeskMonitorConnections.shared.detachedVideoOutput(uid, previouslyDetached: detachedVideoUIDs.contains(uid)) {
                    detached.insert(uid)
                    return nil
                }
                return DeskAudioOutput(id: uid, deviceID: device, name: string(device, kAudioObjectPropertyName) ?? uid)
            }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            detachedVideoUIDs = detached
            if outputs != found { outputs = found }
        }
        // A virtual output stays listed even when its HDMI destination vanishes.
        // Inspect the actual target and move only routes still using our driver.
        let managedOutput = outputs.first { $0.id == DeskAudioDriverSetup.deviceUID }
        let driver = (discover && managedOutput != nil) ? DeskAudioDriverSetup() : nil
        if managedOutput == nil { verifiedTargetUID = nil }
        if let driver {
            let target = driver.targetUID
            verifiedTargetUID = target.isEmpty ? nil : target
            if !target.isEmpty {
                managedTargetUID = target
                targetReadRetries = 0
                UserDefaults.standard.set(target, forKey: "Squirky.Audio.ManagedTargetUID")
            } else if targetReadRetries < 3 {
                // HAL may publish topology before the driver's Box is ready.
                // Keep a verified identity and bound retries for a cold start.
                targetReadRetries += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    guard let self, self.enabled else { return }
                    self.refresh()
                }
            }
        }
        let physical = outputs.filter { output in
            watch(output.deviceID, kAudioDevicePropertyDeviceIsAlive)
            guard let transport = read(output.deviceID, kAudioDevicePropertyTransportType, initial: UInt32(0)),
                  transport != kAudioDeviceTransportTypeVirtual, transport != kAudioDeviceTransportTypeAggregate,
                  output.id != DeskAudioDriverSetup.deviceUID, output.id != "ProxyAudioDevice_UID" else { return false }
            return read(output.deviceID, kAudioDevicePropertyDeviceIsAlive, initial: UInt32(0)) == 1
        }
        if physicalOutputs != physical { physicalOutputs = physical }
        let managedAvailable = managedOutput != nil
        if !policy.allowsAutomation {
            targetRecovery = DeskAudioTargetRecovery()
            recoveryRefresh?.cancel()
            recoveryRefresh = nil
        } else if discover {
            recoverDriverTarget(driver, driverID: managedOutput?.deviceID, mediaID: activeID)
        }
        let monitors = DeskMonitorConnections.shared
        if policy.allowsAutomation, discover, !monitors.detectingDisplays,
           automaticallyUseSamsung, !followMacOSSelection, managedAvailable {
            let samsungUIDs = externalMonitorOutputs.map(\.id)
            if let target = DeskSamsungAudioTarget.resolve(current: managedTargetUID,
                remembered: DeskAudioDriverSetup.rememberedTargets, available: samsungUIDs),
               target != managedTargetUID {
                let driver = DeskAudioDriverSetup()
                if driver.configureTarget(target) {
                    managedTargetUID = target
                    verifiedTargetUID = target
                    mediaFallback.resetConnection()
                    alertFallback.resetConnection()
                }
            }
        }
        let destination = physical.first { $0.id == verifiedTargetUID }
        if liveManagedTarget != destination { liveManagedTarget = destination }
        let targetAvailable = !managedTargetUID.isEmpty && physical.contains { $0.id == managedTargetUID }
        // HAL can publish a target before macOS finishes its own route fallback.
        // Rearm for an actual endpoint change, and wait for that endpoint to
        // settle before consuming the one-shot automatic route opportunity.
        let endpoint = physical.first { $0.id == managedTargetUID }.flatMap { target in
            outputs.first { $0.id == DeskAudioDriverSetup.deviceUID }.map {
                "\(target.id):\(target.deviceID):\($0.deviceID)"
            }
        }
        if endpoint != readyEndpoint {
            endpointRefresh?.cancel()
            endpointRefresh = nil
            readyEndpoint = endpoint
            endpointReadyAfter = Date().addingTimeInterval(0.7)
            mediaFallback.resetConnection()
            alertFallback.resetConnection()
            if endpoint != nil {
                let work = DispatchWorkItem { [weak self] in self?.refresh() }
                endpointRefresh = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: work)
            }
        }
        let connectionReady = Date() >= endpointReadyAfter
        // Only the positively identified Mac speaker device is an automatic
        // source. A wired headphone output may also report BuiltIn transport.
        let builtIn = physical.first {
            $0.id == "BuiltInSpeakerDevice" &&
            read($0.deviceID, kAudioDevicePropertyTransportType, initial: UInt32(0)) == kAudioDeviceTransportTypeBuiltIn
        }?.id
        let previousDefault = defaultUID
        let initialMainID = read(system, kAudioHardwarePropertyDefaultOutputDevice, initial: AudioDeviceID(0))
        let initialAlertID = read(system, kAudioHardwarePropertyDefaultSystemOutputDevice, initial: AudioDeviceID(0))
        let initialMedia = outputs.first { $0.deviceID == initialMainID }?.id
        let initialAlerts = outputs.first { $0.deviceID == initialAlertID }?.id
        func switchRoute(_ selector: AudioObjectPropertySelector, to uid: String?, expected: String?) -> Bool {
            guard policy.allowsAutomation, let uid, let output = outputs.first(where: { $0.id == uid }),
                  let current = read(system, selector, initial: AudioDeviceID(0)),
                  policy.maySwitch(expected: expected, current: string(current, kAudioDevicePropertyDeviceUID),
                                   target: uid, liveTarget: string(output.deviceID, kAudioDevicePropertyDeviceUID))
            else { return false }
            var property = address(selector), id = output.deviceID
            guard AudioObjectSetPropertyData(system, &property, 0, nil, 4, &id) == noErr else { return false }
            return read(system, selector, initial: AudioDeviceID(0)) == id
        }
        let managed = DeskAudioDriverSetup.deviceUID
        let eligible = physical.map { $0.id }
        // CoreAudio can disappear and return without a new display event.
        // Only reclaim our own temporary fallback for an approved live target.
        let restoreFallback: Bool
        if followMacOSSelection, targetAvailable, verifiedTargetUID == managedTargetUID,
           mediaFallback.fallbackUID != nil || alertFallback.fallbackUID != nil {
            let choices = monitors.connectedSpeakerChoices(live: Set(externalMonitorOutputs.map(\.id)))
            restoreFallback = choices?.count == 1 && choices?.first?.speaker == managedTargetUID
        } else {
            restoreFallback = automaticallyUseSamsung && !followMacOSSelection
        }
        let mediaAllowed = policy.allowsFallback(discovering: monitors.holdAutomaticFallback,
            usingDriver: initialMedia == managed, repairing: targetRecovery.pending)
        let mediaDestination = !mediaAllowed ? nil : mediaFallback.destination(current: initialMedia, managed: managed,
            targetAvailable: targetAvailable, eligible: eligible, companion: initialAlerts, builtIn: builtIn,
            automaticallyConnect: automaticallyUseSamsung && !followMacOSSelection, managedAvailable: managedAvailable,
            restoreOwnedFallback: restoreFallback, connectionReady: connectionReady)
        if let mediaDestination {
            if switchRoute(kAudioHardwarePropertyDefaultOutputDevice, to: mediaDestination, expected: initialMedia) {
                mediaFallback.didSwitch(to: mediaDestination, managed: managed)
            } else { mediaFallback.didFailSwitch() }
        }
        let alertAllowed = policy.allowsFallback(discovering: monitors.holdAutomaticFallback,
            usingDriver: initialAlerts == managed, repairing: targetRecovery.pending)
        let alertDestination = !alertAllowed ? nil : alertFallback.destination(current: initialAlerts, managed: managed,
            targetAvailable: targetAvailable, eligible: eligible, companion: initialMedia, builtIn: builtIn,
            automaticallyConnect: automaticallyUseSamsung && !followMacOSSelection, managedAvailable: managedAvailable,
            restoreOwnedFallback: restoreFallback, connectionReady: connectionReady)
        if let alertDestination {
            if switchRoute(kAudioHardwarePropertyDefaultSystemOutputDevice, to: alertDestination, expected: initialAlerts) {
                alertFallback.didSwitch(to: alertDestination, managed: managed)
            } else { alertFallback.didFailSwitch() }
        }
        UserDefaults.standard.set(mediaFallback.fallbackUID, forKey: "Squirky.Audio.MediaFallbackUID")
        UserDefaults.standard.set(alertFallback.fallbackUID, forKey: "Squirky.Audio.AlertFallbackUID")
        let mainID = read(system, kAudioHardwarePropertyDefaultOutputDevice, initial: AudioDeviceID(0))
        let alertID = read(system, kAudioHardwarePropertyDefaultSystemOutputDevice, initial: AudioDeviceID(0))
        let media = outputs.first { $0.deviceID == mainID }?.id
        let alerts = outputs.first { $0.deviceID == alertID }?.id
        if defaultUID != media { defaultUID = media }
        if systemUID != alerts { systemUID = alerts }
        // Follow the active route after disconnect or a native Sound-menu change.
        if let media, media != previousDefault || selectedUID == previousDefault || (media != initialMedia && selectedUID == initialMedia) || selectedUID == managed && !targetAvailable || !outputs.contains(where: { $0.id == selectedUID }) {
            if selectedUID != media {
                updatingSelection = true
                selectedUID = media
                updatingSelection = false
            }
        }
        followNativeOutputIfNeeded(media, driverAvailable: managedAvailable)
        guard let output = selected,
              string(output.deviceID, kAudioDevicePropertyDeviceUID) == selectedUID else {
            clearControls()
            message = selectedUID.isEmpty ? "Choose an output to inspect its controls." : "Saved output disconnected. No available system output was found."
            return
        }
        let inspect = discover || inspectedDevice != output.deviceID || inspectedUID != selectedUID
        if inspect {
            lastControlDiscovery = Date()
            cachedControlListeners = []
            var controlList = address(kAudioObjectPropertyControlList)
            var byteCount: UInt32 = 0
            if AudioObjectGetPropertyDataSize(output.deviceID, &controlList, 0, nil, &byteCount) == noErr, byteCount > 0 {
                var controls = [AudioObjectID](repeating: 0, count: Int(byteCount) / MemoryLayout<AudioObjectID>.size)
                let status = controls.withUnsafeMutableBytes { AudioObjectGetPropertyData(output.deviceID, &controlList, 0, nil, &byteCount, $0.baseAddress!) }
                if status == noErr {
                    for control in controls {
                        for selector in [kAudioLevelControlPropertyScalarValue, kAudioLevelControlPropertyDecibelValue, kAudioBooleanControlPropertyValue] {
                            var property = address(selector)
                            if AudioObjectHasProperty(control, &property) {
                                cachedControlListeners.insert(ListenerKey(object: control, selector: selector, scope: property.mScope, element: property.mElement))
                            }
                        }
                    }
                }
            }
        }
        desiredListeners.formUnion(cachedControlListeners)
        watch(output.deviceID, kAudioObjectPropertyControlList)
        watch(output.deviceID, kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
        let scalar = read(output.deviceID, kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, initial: Float32(0))
        let newVolume = scalar.flatMap { $0.isFinite ? Double(min(1, max(0, $0))) : nil }
        let mainWritable = newVolume != nil && (inspect ? writable(output.deviceID, kAudioDevicePropertyVolumeScalar) : canSetVolume)
        if newVolume != nil { watch(output.deviceID, kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput) }
        var newChannels: [DeskAudioChannel] = []
        if !mainWritable {
            let elements = inspect ? Array(UInt32(1)...32) : channels.map { $0.id }
            for element in elements {
                if let value = read(output.deviceID, kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: element, initial: Float32(0)), value.isFinite {
                    let canWrite = inspect ? writable(output.deviceID, kAudioDevicePropertyVolumeScalar, element: element) : channels.first { $0.id == element }?.writable == true
                    newChannels.append(DeskAudioChannel(id: element, volume: Double(min(1, max(0, value))), writable: canWrite))
                    watch(output.deviceID, kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: element)
                }
            }
        }
        let flag = read(output.deviceID, kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput, initial: UInt32(0))
        let newMuted = flag.map { $0 != 0 }
        let muteWritable = flag != nil && (inspect ? writable(output.deviceID, kAudioDevicePropertyMute) : canSetMute)
        if flag != nil { watch(output.deviceID, kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput) }
        let elements = mainWritable ? [kAudioObjectPropertyElementMain] : newChannels.filter { $0.writable }.map { $0.id }
        if inspect { cachedRanges = [:] }
        var newDB: [UInt32: Double] = [:]
        var positions: [Double] = []
        for element in elements {
            if inspect { cachedRanges[element] = decibelRange(output.deviceID, element: element) }
            newDB[element] = decibels(output.deviceID, element: element)
            if let range = cachedRanges[element], let db = newDB[element] {
                let level = mainWritable ? newVolume : newChannels.first { $0.id == element }?.volume
                let position = selectedUID == DeskAudioDriverSetup.deviceUID
                    ? AudioVolumeMapping.managedPosition(forDecibels: db)
                    : AudioVolumeMapping.position(forDecibels: db, minimumDecibels: max(-60, range.mMinimum), maximumDecibels: range.mMaximum)
                positions.append(level == 0 ? 0 : position)
                watch(output.deviceID, kAudioDevicePropertyVolumeDecibels, scope: kAudioDevicePropertyScopeOutput, element: element)
            }
        }
        // Native scalar percentages must agree with macOS Sound on every output.
        // Only our companion needs its explicitly calibrated dB mapping.
        let nativePosition = mainWritable ? newVolume : newChannels.filter { $0.writable }.map { $0.volume }.max()
        let newEffective = selectedUID != DeskAudioDriverSetup.deviceUID ? nativePosition :
            (!elements.isEmpty && positions.count == elements.count ? positions.max() : nativePosition)
        lastValueRefresh = Date()
        cachedDecibels = newDB
        inspectedDevice = output.deviceID
        inspectedUID = selectedUID
        if volume != newVolume { volume = newVolume }
        if channels != newChannels { channels = newChannels }
        if muted != newMuted { muted = newMuted }
        if canSetVolume != mainWritable { canSetVolume = mainWritable }
        if canSetMute != muteWritable { canSetMute = muteWritable }
        if effectiveVolume != newEffective { effectiveVolume = newEffective }
        let newMessage = (mainWritable || newChannels.contains { $0.writable }) ? "Volume controls follow the selected output. Stereo balance is retained." : "This direct output has no volume control. Select a connected HDMI, DisplayPort or USB output through Squirky Audio to control its volume."
        if message != newMessage { message = newMessage }
    }

    private func validateSelection(_ object: AudioDeviceID) -> Bool {
        guard enabled, !selectedUID.isEmpty,
              string(object, kAudioDevicePropertyDeviceUID) == selectedUID else {
            refresh()
            message = "The selected output changed or disconnected. No change was sent; choose or reconnect the output."
            return false
        }
        return true
    }

    private func write<T>(_ object: AudioObjectID, selector: AudioObjectPropertySelector, element: UInt32 = kAudioObjectPropertyElementMain, value: T) {
        guard validateSelection(object) else { return }
        var property = address(selector, scope: kAudioDevicePropertyScopeOutput, element: element)
        var copy = value
        let result = withUnsafePointer(to: &copy) { pointer in
            AudioObjectSetPropertyData(object, &property, 0, nil, UInt32(MemoryLayout<T>.size), pointer)
        }
        refresh(discoverTopology: false)
        if result != noErr { message = "CoreAudio change failed (\(result)); the device state was read again." }
    }

    func setVolume(_ value: Double) {
        guard enabled, canSetVolume, value.isFinite, let output = selected else { return }
        write(output.deviceID, selector: kAudioDevicePropertyVolumeScalar, value: Float32(min(1, max(0, value))))
    }

    func setChannelVolume(_ element: UInt32, value: Double) {
        guard enabled, value.isFinite, let output = selected,
              channels.contains(where: { $0.id == element && $0.writable }) else { return }
        write(output.deviceID, selector: kAudioDevicePropertyVolumeScalar, element: element, value: Float32(min(1, max(0, value))))
    }

    @discardableResult
    func toggleMute(requireDefaultOutput: Bool = false) -> Bool {
        refresh(discoverTopology: false)
        guard enabled, canSetMute, let output = selected, let current = muted else { return false }
        if requireDefaultOutput {
            let actual = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, initial: AudioDeviceID(0))
            guard actual == output.deviceID else { return false }
        }
        write(output.deviceID, selector: kAudioDevicePropertyMute, value: UInt32(current ? 0 : 1))
        return muted == !current
    }

    @discardableResult
    func adjustVolume(step: Double) -> Bool {
        refresh(discoverTopology: false)
        guard canControlDefaultOutput, step.isFinite, let current = effectiveVolume else { return false }
        let target = selectedUID == DeskAudioDriverSetup.deviceUID
            ? AudioVolumeMapping.managedPosition(after: step, from: current)
            : current + step
        return setEffectiveVolume(target, requireDefaultOutput: true)
    }

    /// Our companion uses its calibrated -30...0 dB range; native outputs use macOS scalar positions. All channel values are
    /// read before mutation, retaining stereo offsets instead of flattening balance.
    @discardableResult
    func setEffectiveVolume(_ value: Double, requireDefaultOutput: Bool = false) -> Bool {
        guard value.isFinite else { return false }
        refresh(discoverTopology: false)
        guard enabled, let output = selected, validateSelection(output.deviceID) else { return false }
        if requireDefaultOutput && !canControlDefaultOutput { return false }
        let target = min(1, max(0, value))
        let elements = volumeElements
        guard !elements.isEmpty else { return false }
        if offsetsUID != selectedUID { savedChannelOffsets = [:]; silentChannels = []; offsetsUID = selectedUID }
        let dbValues = elements.compactMap { cachedDecibels[$0] }
        let ranges = elements.compactMap { cachedRanges[$0] }
        let useDB = selectedUID == DeskAudioDriverSetup.deviceUID && dbValues.count == elements.count && ranges.count == elements.count &&
            elements.allSatisfy { writable(output.deviceID, kAudioDevicePropertyVolumeDecibels, element: $0) }
        var writes: [(UInt32, AudioObjectPropertySelector, Float32)] = []
        if useDB, let highest = dbValues.max() {
            if (effectiveVolume ?? 0) > 0 {
                savedChannelOffsets = Dictionary(uniqueKeysWithValues: zip(elements, dbValues).map { ($0.0, $0.1 - highest) })
                silentChannels = Set(elements.filter { element in
                    read(output.deviceID, kAudioDevicePropertyVolumeScalar, scope: kAudioDevicePropertyScopeOutput, element: element, initial: Float32(0)) == 0
                })
            }
            for (index, element) in elements.enumerated() {
                if target == 0 || silentChannels.contains(element) {
                    writes.append((element, kAudioDevicePropertyVolumeScalar, 0))
                } else {
                    let range = ranges[index]
                    let base = selectedUID == DeskAudioDriverSetup.deviceUID
                        ? AudioVolumeMapping.managedDecibels(for: target)
                        : AudioVolumeMapping.decibels(for: target, minimumDecibels: max(-60, range.mMinimum), maximumDecibels: range.mMaximum)
                    let db = min(range.mMaximum, max(range.mMinimum, base + (savedChannelOffsets[element] ?? 0)))
                    writes.append((element, kAudioDevicePropertyVolumeDecibels, Float32(db)))
                }
            }
        } else {
            let current = canSetVolume ? [volume ?? 0] : elements.map { element in channels.first { $0.id == element }?.volume ?? 0 }
            let highest = current.max() ?? 0
            for (index, element) in elements.enumerated() {
                let scalar = highest > 0 ? target * current[index] / highest : target
                writes.append((element, kAudioDevicePropertyVolumeScalar, Float32(scalar)))
            }
        }
        var failure: OSStatus = noErr
        for (element, selector, value) in writes {
            guard validateSelection(output.deviceID) else { return false }
            if requireDefaultOutput {
                let actual = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, initial: AudioDeviceID(0))
                guard actual == output.deviceID else { refresh(); return false }
            }
            var property = address(selector, scope: kAudioDevicePropertyScopeOutput, element: element)
            var copy = value
            let result = AudioObjectSetPropertyData(output.deviceID, &property, 0, nil, UInt32(MemoryLayout<Float32>.size), &copy)
            if result != noErr { failure = result; break }
        }
        // Increasing volume unmutes when a real mute control exists.
        if failure == noErr, target > 0, muted == true, canSetMute {
            var property = address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
            var flag: UInt32 = 0
            failure = AudioObjectSetPropertyData(output.deviceID, &property, 0, nil, 4, &flag)
        }
        refresh(discoverTopology: false)
        if failure != noErr { message = "Volume change failed (\(failure)); current channel state was read again." }
        return failure == noErr
    }

    /// A speaker choice changes playback and its controls as one explicit action.
    /// External display/USB endpoints use the companion when native volume is unavailable.
    @discardableResult
    func selectPlaybackOutput(_ uid: String, expectedMediaUID: String? = nil) -> Bool {
        guard !policy.paused else { routeMessage = "Resume Squirky before changing speakers."; return false }
        defer {
            routeMessage = message
            let state: [String: Any] = ["time": ISO8601DateFormatter().string(from: Date()),
                "requestedUID": uid, "mediaUID": defaultUID ?? "", "systemUID": systemUID ?? "",
                "controlUID": selectedUID, "targetUID": managedTargetUID,
                "canControl": canControlDefaultOutput, "result": message]
            if let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
               let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
                let directory = root.appendingPathComponent("Squirky/Diagnostics", isDirectory: true)
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try? data.write(to: directory.appendingPathComponent("audio-route.json"), options: .atomic)
            }
        }
        refresh()
        guard enabled, let output = outputs.first(where: { $0.id == uid }) else {
            message = "That speaker output is no longer connected."
            return false
        }
        if let expectedMediaUID, defaultUID != expectedMediaUID {
            message = "Keeping your newer macOS speaker selection."
            return false
        }
        let needsVolume = externalMonitorOutputs.contains(where: { $0.id == uid }) && requiresSoftwareVolume(output)
        let driverPresent = outputs.contains { $0.id == DeskAudioDriverSetup.deviceUID }
        if needsVolume, !nativeOnly, !driverPresent {
            message = "This output has fixed volume. Choose Use native audio to switch directly or install the optional driver."
            return false
        }
        if policy.shouldBridge(softwareVolumeNeeded: needsVolume, driverPresent: driverPresent) {
            let setup = DeskAudioDriverSetup()
            guard setup.configureExternalOutput(targetUID: uid) else { message = setup.message; return false }
            let success = setup.useDriver(expectedMediaUID: expectedMediaUID)
            message = setup.message
            return success
        }
        if uid == DeskAudioDriverSetup.deviceUID {
            guard !nativeOnly else { message = "Resume managed audio before selecting the driver."; return false }
            let setup = DeskAudioDriverSetup()
            let success = setup.useDriver(expectedMediaUID: expectedMediaUID)
            message = setup.message
            return success
        }
        // Finish the current connection opportunity before a manual choice;
        // subsequent readiness refreshes must not undo the choice.
        mediaFallback.didChooseManually()
        alertFallback.didChooseManually()
        var status: OSStatus = noErr
        let supportsAlerts = read(output.deviceID, kAudioDevicePropertyDeviceCanBeDefaultSystemDevice,
                                  scope: kAudioDevicePropertyScopeOutput, initial: UInt32(0)) == 1
        let switchAlerts = supportsAlerts && (!nativeOnly || systemUID == DeskAudioDriverSetup.deviceUID)
        let selectors = switchAlerts ? [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] :
            [kAudioHardwarePropertyDefaultOutputDevice]
        for selector in selectors {
            let system = AudioObjectID(kAudioObjectSystemObject)
            let expected = selector == kAudioHardwarePropertyDefaultOutputDevice ? defaultUID : systemUID
            let liveTarget = string(output.deviceID, kAudioDevicePropertyDeviceUID)
            guard let current = read(system, selector, initial: AudioDeviceID(0)),
                  liveTarget == uid,
                  current == output.deviceID || policy.maySwitch(expected: expected, current: string(current, kAudioDevicePropertyDeviceUID),
                                                                 target: uid, liveTarget: liveTarget),
                  read(output.deviceID, kAudioDevicePropertyDeviceIsAlive, initial: UInt32(0)) == 1 else {
                refresh()
                message = "The speaker connection changed. Check macOS Sound before trying again."
                return false
            }
            if current == output.deviceID { continue }
            var property = address(selector)
            var id = output.deviceID
            status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &property, 0, nil, 4, &id)
            if status != noErr { break }
        }
        refresh()
        let success = status == noErr && defaultUID == uid && (!switchAlerts || systemUID == uid)
        if success { selectedUID = uid }
        message = success ? "Playback now uses \(output.name)." + (needsVolume ? " Use its physical volume control." : "") + (switchAlerts ? "" : " System alerts remain on their current output.") : "Speaker switch was not confirmed (\(status)). Refresh and try again."
        return success
    }

    /// Defer companion setup until the current read finishes. Recheck the live
    /// route before committing so a newer native choice always wins.
    private func followNativeOutputIfNeeded(_ current: String?, driverAvailable: Bool) {
        guard policy.allowsAutomation, !nativeFollowInProgress else { return }
        // Only probe the current physical endpoint. Managed level callbacks
        // never enumerate other devices or their channel controls.
        let physical = current.flatMap { uid in outputs.first { $0.id == uid } }
        let candidates: [String]
        if followMacOSSelection, driverAvailable, let physical,
           current != DeskAudioDriverSetup.deviceUID,
           externalMonitorOutputs.contains(where: { $0.id == physical.id }), requiresSoftwareVolume(physical) {
            candidates = [physical.id]
        } else { candidates = [] }
        guard let uid = nativeFollow.candidate(current: current, managed: DeskAudioDriverSetup.deviceUID,
            eligible: candidates, enabled: followMacOSSelection, driverAvailable: driverAvailable) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.policy.allowsAutomation, self.followMacOSSelection,
                  let liveID = self.read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, initial: AudioDeviceID(0)),
                  self.string(liveID, kAudioDevicePropertyDeviceUID) == uid else { return }
            self.nativeFollowInProgress = true
            defer { self.nativeFollowInProgress = false }
            self.mediaFallback.didChooseManually()
            let setup = DeskAudioDriverSetup()
            guard setup.configureTarget(uid) else { self.routeMessage = setup.message; return }
            _ = setup.useDriver(includeSystemSounds: false, expectedMediaUID: uid)
            self.routeMessage = setup.message
        }
    }

    func useNativeAudio(_ output: DeskAudioOutput, expectedMediaUID: String?) {
        guard enabled, !policy.paused, let expectedMediaUID else { return }
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard let current = read(system, kAudioHardwarePropertyDefaultOutputDevice, initial: AudioDeviceID(0)),
              policy.maySwitch(expected: expectedMediaUID, current: string(current, kAudioDevicePropertyDeviceUID),
                               target: output.id, liveTarget: string(output.deviceID, kAudioDevicePropertyDeviceUID)),
              read(output.deviceID, kAudioDevicePropertyDeviceIsAlive, initial: UInt32(0)) == 1 else {
            routeMessage = "The speaker connection changed. Keeping your current settings."
            return
        }
        // Fence queued native-follow and saved profile writes before refreshing HAL.
        nativeOnly = true
        UserDefaults.standard.set(true, forKey: "Squirky.Audio.NativeOnly")
        nativeFollow.reset()
        mediaFallback.didChooseManually()
        alertFallback.didChooseManually()
        refresh()
        guard physicalOutputs.contains(output) else {
            routeMessage = "That physical output changed. Choose a connected speaker in macOS Sound."
            return
        }
        _ = selectPlaybackOutput(output.id, expectedMediaUID: expectedMediaUID)
    }

    func resumeManagedAudio() {
        guard enabled, !policy.paused else { return }
        nativeOnly = false
        UserDefaults.standard.set(false, forKey: "Squirky.Audio.NativeOnly")
        routeMessage = ""
        retryNativeSpeakerFollow()
    }

    func retryNativeSpeakerFollow() {
        nativeFollow.reset()
        refresh()
    }

    @discardableResult
    func chooseSpeakers(_ uid: String) -> Bool {
        guard selectPlaybackOutput(uid) else { return false }
        if policy.allowsAutomation {
            let live = externalMonitorOutputs.filter { output in
                guard let transport = read(output.deviceID, kAudioDevicePropertyTransportType, initial: UInt32(0))
                else { return false }
                return transport == kAudioDeviceTransportTypeHDMI || transport == kAudioDeviceTransportTypeDisplayPort
            }
            DeskMonitorConnections.shared.rememberSpeakerSelection(uid, live: Set(live.map(\.id)))
        }
        return true
    }

    func useAsDefaultOutput() { chooseSpeakers(selectedUID) }

    func name(for uid: String?) -> String { outputs.first { $0.id == uid }?.name ?? "Unavailable" }
}

/// A listening aid, not an acoustic pass/fail test. It never changes routing,
/// mute, or the user's volume and explicitly targets the active playback device.
final class DeskAudioSoundTest: NSObject, ObservableObject, NSSoundDelegate {
    @Published private(set) var message = "Plays through the selected speakers at their current volume."
    @Published private(set) var playing = false
    private var sound: NSSound?
    private let playbackQueue = DispatchQueue(label: "Squirky.SoundTest")
    private var playbackWork: DispatchWorkItem?
    private var deadline: DispatchWorkItem?
    private let makeSound: () -> NSSound?

    init(makeSound: @escaping () -> NSSound? = {
        NSSound(contentsOfFile: "/System/Library/Sounds/Glass.aiff", byReference: false)
    }) {
        self.makeSound = makeSound
        super.init()
    }

    func play(using audio: DeskAudioController) {
        stop()
        audio.refresh()
        guard audio.enabled, let route = audio.defaultUID,
              audio.selectedUID == route,
              let output = audio.outputs.first(where: { $0.id == route }) else {
            message = "Choose connected speakers before playing the test."
            return
        }
        if route == DeskAudioDriverSetup.deviceUID {
            let setup = DeskAudioDriverSetup()
            guard setup.installed, audio.outputs.contains(where: { $0.id == setup.targetUID }) else {
                message = "The external audio target is disconnected."
                return
            }
        }
        guard audio.muted != true, audio.effectiveVolume.map({ $0 > 0 }) ?? true else {
            message = "Unmute and raise the volume, then try again."
            return
        }
        guard let sample = makeSound() else {
            message = "The macOS test sound could not be loaded."
            return
        }
        sound = sample
        playing = true
        message = "Starting \(output.name) test…"
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            sample.playbackDeviceIdentifier = route
            sample.volume = 1
            sample.delegate = self
            let started = sample.play()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.sound === sample else { return }
                if started {
                    self.message = "Playing through \(output.name) — listen for the chime."
                } else {
                    self.finish(sample, message: "Playback could not start. Check the selected speakers.")
                }
            }
        }
        playbackWork = work
        playbackQueue.async(execute: work)
        // A delayed/missing NSSound callback must not leave the UI stuck. Stop
        // is dispatched too: CoreAudio startup/teardown never blocks the UI.
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.sound === sample else { return }
            self.finish(sample, message: "Test ended. If you heard nothing, check the selected speakers.")
        }
        deadline = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + max(3, min(10, sample.duration + 2)), execute: timeout)
    }

    func stop() {
        let wasPlaying = playing
        deadline?.cancel()
        deadline = nil
        playbackWork?.cancel()
        playbackWork = nil
        if let sample = sound {
            playbackQueue.async { sample.delegate = nil; sample.stop() }
        }
        sound = nil
        playing = false
        if wasPlaying { message = "Test stopped." }
    }

    private func finish(_ sample: NSSound, message: String) {
        guard sound === sample else { return }
        stop()
        self.message = message
    }

    func sound(_ sound: NSSound, didFinishPlaying successfully: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.finish(sound, message: successfully ? "Test finished." : "Playback was interrupted. Try again.")
        }
    }
}

struct DeskAudioControlsView: View {
    @ObservedObject private var audio = DeskMonitorControls.shared.audio
    @StateObject private var soundTest = DeskAudioSoundTest()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Audio controls").font(.title2)
            AudioInstallerView(audio: audio)
            Toggle("Enable Squirky audio controls", isOn: $audio.enabled)
            if audio.enabled { DeskAudioHealthView(audio: audio) }
            if !audio.nativeOnly {
                Toggle("Follow macOS speaker selection", isOn: $audio.followMacOSSelection)
                    .disabled(!audio.enabled)
                if audio.followMacOSSelection {
                    Button("Retry speaker sync") { audio.retryNativeSpeakerFollow() }
                }
                Text("With speaker sync enabled, volume keys follow macOS Sound. Fixed-volume outputs need the optional Squirky Audio driver for software volume.")
                    .font(.caption).foregroundColor(.secondary)
                Toggle("Automatically use remembered external speakers when connected", isOn: $audio.automaticallyUseSamsung)
                    .disabled(!audio.enabled || audio.followMacOSSelection)
            }
            if audio.enabled {
                if !audio.nativeOnly {
                    Text("Speakers").font(.headline)
                    Text("HDMI and DisplayPort choices are remembered for paired monitors. For multiple displays, pair each speaker in Monitor Connections first.")
                        .font(.caption).foregroundColor(.secondary)
                    ForEach(audio.physicalOutputs) { output in
                        let active = audio.defaultUID == output.id ||
                            (audio.defaultUID == DeskAudioDriverSetup.deviceUID && audio.managedTargetUID == output.id)
                        Button {
                            audio.chooseSpeakers(output.id)
                        } label: {
                            HStack {
                                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                                Text(audio.externalMonitorOutputs.contains { $0.id == output.id } ? audio.externalOutputLabel(output) : output.name)
                                Spacer()
                                if active { Text("Active").font(.caption).foregroundColor(.secondary) }
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Use \(output.name) speakers")
                    }
                }
                if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.microsoft.teams2").isEmpty {
                    Text("Teams can use a separate speaker. Choose the system default in Teams to follow macOS or select a physical output there directly.")
                        .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if !audio.routeMessage.isEmpty {
                    Text(audio.routeMessage).font(.caption).fixedSize(horizontal: false, vertical: true)
                }
                if let unified = audio.effectiveVolume {
                    HStack {
                        Text("Volume")
                        Slider(value: Binding(get: { audio.effectiveVolume ?? 0 }, set: { audio.setEffectiveVolume($0) }), in: 0...1)
                            .accessibilityLabel("Unified volume")
                        Text("\(Int((unified * 100).rounded()))%").monospacedDigit().frame(width: 45)
                    }
                    Text("Volume follows the selected speakers. Channel balance is retained.").font(.caption).foregroundColor(.secondary)
                }
                HStack {
                    Button(soundTest.playing ? "Stop test" : "Test sound") {
                        if soundTest.playing { soundTest.stop() } else { soundTest.play(using: audio) }
                    }
                    Text(soundTest.message).font(.caption).foregroundColor(.secondary)
                }
                DisclosureGroup("Advanced audio outputs and channels") {
                    Text("Media: \(audio.name(for: audio.defaultUID))\nSystem sounds: \(audio.name(for: audio.systemUID))").font(.caption)
                    HStack {
                        Button("Refresh") { audio.refresh() }
                    }
                if let volume = audio.volume {
                    HStack {
                        Slider(value: Binding(get: { audio.volume ?? 0 }, set: { audio.setVolume($0) }), in: 0...1)
                            .disabled(!audio.canSetVolume)
                            .accessibilityLabel("Device volume scalar")
                        Text("\(Int((volume * 100).rounded()))%").monospacedDigit().frame(width: 45)
                    }
                }
                ForEach(audio.channels) { channel in
                    HStack {
                        Text("Channel \(channel.id)").frame(width: 75, alignment: .leading)
                        Slider(value: Binding(get: { audio.channels.first { $0.id == channel.id }?.volume ?? 0 }, set: { audio.setChannelVolume(channel.id, value: $0) }), in: 0...1)
                            .disabled(!channel.writable)
                            .accessibilityLabel("Channel \(channel.id) volume scalar")
                        Text("\(Int((channel.volume * 100).rounded()))%").monospacedDigit().frame(width: 45)
                    }
                }
                }
                Button(audio.muted == true ? "Unmute" : "Mute") { audio.toggleMute() }
                    .disabled(!audio.canSetMute)
                if !audio.canSetMute { Text("Mute is unavailable for this output.").font(.caption).foregroundColor(.secondary) }
            }
            Text(audio.message).font(.callout).fixedSize(horizontal: false, vertical: true)
            Text("Apps with their own speaker settings may bypass the macOS default. Test sound confirms the selected route only when you hear the chime.")
                .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 520)
        .onAppear { audio.beginVisibleMonitoring() }
        .onDisappear { soundTest.stop(); audio.endVisibleMonitoring() }
    }
}

private struct DeskAudioHealthView: View {
    @ObservedObject var audio: DeskAudioController
    @ObservedObject private var brightness = DeskMonitorControls.shared.brightness
    @ObservedObject private var connections = DeskMonitorConnections.shared
    @AppStorage("Squirky.Paused") private var paused = false
    @State private var requested: DeskAudioOutput?
    @State private var expectedMediaUID: String?

    private var routing: String {
        if audio.defaultUID == DeskAudioDriverSetup.deviceUID {
            guard let target = audio.liveManagedTarget else { return "Squirky Audio destination unavailable" }
            return "Squirky Audio → " + audio.externalOutputLabel(target)
        }
        return "macOS → " + audio.name(for: audio.defaultUID)
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Text("Device health").font(.headline)
                Text(connections.detectingDisplays ? "Checking displays…" :
                     connections.displays.isEmpty ? "No external display" : connections.displays.map(\.name).joined(separator: ", "))
                Text(brightness.available ? "\(brightness.targetName) · \(brightness.backendLabel)" : "Native macOS brightness")
                Text(routing).fontWeight(.medium)
                Text("System sounds → " + audio.name(for: audio.systemUID))
                if audio.defaultUID == nil || (audio.defaultUID == DeskAudioDriverSetup.deviceUID && audio.liveManagedTarget == nil) {
                    Label("Choose connected speakers in macOS Sound or use native audio below.", systemImage: "exclamationmark.triangle")
                }
                HStack {
                    Button("Reconnect") { connections.reconnect() }
                    Menu("Use native audio") {
                        ForEach(audio.physicalOutputs) { output in
                            Button(audio.externalMonitorOutputs.contains(output) ? audio.externalOutputLabel(output) : output.name) {
                                expectedMediaUID = audio.defaultUID
                                requested = output
                            }
                        }
                    }.disabled(audio.physicalOutputs.isEmpty || audio.defaultUID == nil)
                    if audio.nativeOnly {
                        Button("Resume managed audio") { audio.resumeManagedAudio() }
                    }
                }.disabled(paused)
                if paused { Text("Squirky is paused. Use macOS Sound to change speakers.") }
                if audio.nativeOnly {
                    Text("Automatic audio switching is off. Apps with a dedicated speaker choice keep their own route.")
                }
            }.font(.callout).frame(maxWidth: .infinity, alignment: .leading).padding(6)
        }.alert(item: $requested) { output in
            Alert(title: Text("Use \(output.name) directly?"),
                  message: Text("Lower the physical speaker volume before switching. Direct HDMI or DisplayPort can play at full level. Automatic routing stays off until you resume managed audio."),
                  primaryButton: .default(Text("Use native audio")) { audio.useNativeAudio(output, expectedMediaUID: expectedMediaUID) },
                  secondaryButton: .cancel())
        }
    }
}
