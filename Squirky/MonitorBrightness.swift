import AppKit
import IOKit
import Darwin

enum DeskBrightnessRange {
    static func levels(_ logical: Double, extended: Bool) -> (hardware: Double, transmission: Double) {
        let level = min(1, max(0, logical))
        guard extended else { return (level, 1) }
        return (max(0, 2 * level - 1), level >= 0.5 ? 1 : 0.1 + 1.8 * level)
    }

    static func logical(hardware: Double, extended: Bool, preserving previous: Double? = nil) -> Double {
        let value = min(1, max(0, hardware))
        guard extended else { return value }
        // Hardware zero alone cannot describe the lower software-dimming range.
        if value <= 0.02, let previous, previous < 0.5 { return max(0, previous) }
        return 0.5 + 0.5 * value
    }
}

enum DeskBrightnessTargetRules {
    static func target(external: [UInt32], preferred: UInt32? = nil, pointer: UInt32?, main: UInt32?) -> UInt32? {
        if let preferred, external.contains(preferred) { return preferred }
        if let pointer, external.contains(pointer) { return pointer }
        if let main, external.contains(main) { return main }
        return external.count == 1 ? external[0] : nil
    }

    /// Unlike the settings panel's external fallback, a keyboard key over the
    /// built-in screen must reach native macOS even while monitors are attached.
    static func keyboardTarget(displays: [UInt32], preferred: UInt32?, pointer: UInt32?, main: UInt32?) -> UInt32? {
        if let preferred, displays.contains(preferred) { return preferred }
        if let pointer, displays.contains(pointer) { return pointer }
        if let main, displays.contains(main) { return main }
        return displays.count == 1 ? displays[0] : nil
    }
}

protocol DeskBrightnessHardware: AnyObject {
    func readBrightness() -> (current: UInt16, maximum: UInt16)?
    func setBrightness(_ value: UInt16) -> Bool
}

/// Brand-independent brightness with conservative physical route matching.
/// DDC requires a unique external display/service and validated Get VCP response.
/// Failed DDC routes use a clearly labeled, click-through overlay, never gamma tables.
final class DeskMonitorBrightnessController: ObservableObject {
    @Published private(set) var brightness: Double = 1
    @Published private(set) var available = false
    @Published private(set) var hardwareAvailable = false
    @Published private(set) var message = "Looking for external displays…"
    @Published private(set) var targetName = "External display"
    @Published private(set) var targetDisplayID: CGDirectDisplayID?
    struct DisplayChoice: Identifiable, Equatable {
        let id: String // Stable display UUID; never persist transient display IDs.
        let name: String
    }
    @Published private(set) var displayChoices: [DisplayChoice] = []
    /// Empty means Automatic. A disconnected choice is retained for reconnect,
    /// while available displays and then native macOS remain usable.
    @Published private(set) var connectionDisplayUUID: String?
    var effectiveDisplayUUID: String { connectionDisplayUUID ?? preferredDisplayUUID }

    /// Connection profiles are session overrides, never a rewrite of the user's
    /// underlying pointer/fixed-display preference.
    func useConnectionDisplay(_ uuid: String?) {
        guard connectionDisplayUUID != uuid else { return }
        connectionDisplayUUID = uuid
        refreshAfterDeviceChange()
    }

    func selectDisplay(_ uuid: String) {
        connectionDisplayUUID = nil
        preferredDisplayUUID = uuid
        refreshAfterDeviceChange()
    }

    @Published var preferredDisplayUUID: String = "" {
        didSet {
            guard oldValue != preferredDisplayUUID else { return }
            connectionDisplayUUID = nil
            UserDefaults.standard.set(preferredDisplayUUID, forKey: "Squirky.Monitor.PreferredDisplayUUID")
            refreshAfterDeviceChange()
        }
    }
    @Published var extendedRangeEnabled = false {
        didSet {
            guard oldValue != extendedRangeEnabled else { return }
            UserDefaults.standard.set(extendedRangeEnabled, forKey: "Squirky.Monitor.ExtendedBrightnessRange")
            generation += 1; requestGeneration += 1
            confirmedLogicalLevel = nil
            if hardwareAvailable {
                brightness = DeskBrightnessRange.logical(hardware: confirmedHardwareBrightness, extended: extendedRangeEnabled)
                confirmedLogicalLevel = brightness
                overlayTransmission = 1
                updateOverlay()
                refresh()
            } else {
                refresh()
            }
        }
    }
    var backendLabel: String { hardwareAvailable ? "Monitor brightness" : "Software dimming" }

    private let queue = DispatchQueue(label: "Squirky.Display.DDC", qos: .userInitiated)
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var connectionRefreshes: [DispatchWorkItem] = []
    private var panel: NSPanel?
    private var targetUUID: String?
    private var generation = 0
    private var requestGeneration = 0
    private var ddc: DeskBrightnessHardware?
    private let hardwareProvider: (() -> DeskBrightnessHardware?)?
    private let overlaySink: ((Double) -> Void)?
    private let connectedScreens: () -> [NSScreen]
    private let keyboardPointerProvider: (() -> CGDirectDisplayID?)?
    private var probingGeneration: Int?
    private var pendingKeyboardAdjustment: (uuid: String, generation: Int, delta: Double, completion: ((Bool) -> Void)?)?
    private var maximum: UInt16 = 100
    private var suspended = false
    private var confirmedHardwareBrightness: Double = 1
    private var confirmedLogicalLevel: Double?
    private var overlayTransmission: Double = 1
    private var savedLevels: [String: (transmission: Double, logical: Double?)] = [:]

    init(hardwareProvider: (() -> DeskBrightnessHardware?)? = nil, overlaySink: ((Double) -> Void)? = nil,
         keyboardPointerProvider: (() -> CGDirectDisplayID?)? = nil, connectedScreens: @escaping () -> [NSScreen] = { NSScreen.screens }) {
        self.connectedScreens = connectedScreens
        self.hardwareProvider = hardwareProvider
        self.overlaySink = overlaySink
        self.keyboardPointerProvider = keyboardPointerProvider
        extendedRangeEnabled = UserDefaults.standard.bool(forKey: "Squirky.Monitor.ExtendedBrightnessRange")
        preferredDisplayUUID = UserDefaults.standard.string(forKey: "Squirky.Monitor.PreferredDisplayUUID") ?? ""
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.refreshAfterDeviceChange() })
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.cancelConnectionRefreshes()
                self?.suspended = true
                self?.generation += 1
                self?.cancelPendingKeyboardAdjustment()
                self?.probingGeneration = nil
                self?.hideOverlay()
                self?.available = false
            })
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.suspended = false
                self?.refreshAfterDeviceChange()
            })
        }
        refreshAfterDeviceChange()
    }

    deinit {
        cancelConnectionRefreshes()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        panel?.orderOut(nil)
    }

    private func cancelConnectionRefreshes() {
        connectionRefreshes.forEach { $0.cancel() }
        connectionRefreshes.removeAll()
    }

    /// Display publication can precede its DDC service after docking or wake.
    /// Retry only this bounded connection window, stopping once hardware works.
    /// Keys keep using the cached target and never wait for these probes.
    func refreshAfterDeviceChange() {
        cancelConnectionRefreshes()
        refresh()
        guard !suspended else { return }
        for delay in [0.3, 1.0, 2.0, 4.0] {
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.suspended, !self.hardwareAvailable else { return }
                self.refresh()
            }
            connectionRefreshes.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func externalScreens() -> [NSScreen] {
        connectedScreens().filter {
            guard let id = ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else { return false }
            return CGDisplayIsBuiltin(id) == 0
        }
    }

    private func preferredScreen() -> NSScreen? {
        let screens = externalScreens()
        func id(_ screen: NSScreen) -> UInt32 {
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        }
        let target = DeskBrightnessTargetRules.target(external: screens.map(id),
            preferred: screens.first { identity(id($0)) == effectiveDisplayUUID }.map(id),
            pointer: connectedScreens().first { $0.frame.contains(NSEvent.mouseLocation) }.map(id),
            main: NSScreen.main.map(id))
        // A choice does not authorize guessing among physical I2C routes.
        return screens.first { id($0) == target }
    }

    private func identity(_ id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    private func currentScreen() -> NSScreen? {
        guard !suspended, let uuid = targetUUID else { return nil }
        return externalScreens().first {
            let id = ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            return identity(id) == uuid
        }
    }

    func refresh() {
        refresh(targeting: preferredScreen())
    }

    private func refresh(targeting screen: NSScreen?) {
        cancelPendingKeyboardAdjustment()
        probingGeneration = nil
        generation += 1
        let token = generation
        displayChoices = externalScreens().compactMap { screen in
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            guard let uuid = identity(id) else { return nil }
            return DisplayChoice(id: uuid, name: screen.localizedName)
        }
        if let uuid = targetUUID {
            savedLevels[uuid] = (overlayTransmission, confirmedLogicalLevel)
        }
        guard !suspended, let screen,
              let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
              let uuid = identity(id) else {
            available = false; hardwareAvailable = false; ddc = nil; confirmedLogicalLevel = nil
            hideOverlay(); targetDisplayID = nil; targetUUID = nil
            overlayTransmission = 1; brightness = 1; targetName = "Mac display"
            message = "Brightness keys use macOS for the built-in display. Connect an external display for Squirky controls."
            return
        }
        let previousUUID = targetUUID
        let previousLevel = previousUUID == uuid ? confirmedLogicalLevel : savedLevels[uuid]?.logical
        if targetUUID != uuid {
            panel?.orderOut(nil)
            overlayTransmission = savedLevels[uuid]?.transmission ?? 1
            brightness = overlayTransmission
            confirmedLogicalLevel = nil
        }
        targetUUID = uuid; targetDisplayID = id; targetName = screen.localizedName
        // AppKit may have moved the old panel to a surviving display. Bind
        // its frame to the current target before starting the asynchronous probe.
        updateOverlay()
        available = true; hardwareAvailable = false; ddc = nil
        // Retain the existing picture while checking DDC. The logical extended
        // level must never be interpreted as overlay transmission during a probe.
        message = "Software dimming; checking monitor brightness support…"
        // Unique external IOAV service is required. Never guess among several adapters.
        let allowHardware = externalScreens().count == 1
        probingGeneration = token
        queue.async { [weak self] in
            let candidate: DeskBrightnessHardware?
            if !allowHardware { candidate = nil }
            else if let provider = self?.hardwareProvider { candidate = provider() }
            else { candidate = DeskDisplayDDC.uniqueExternalService() }
            let reading = candidate?.readBrightness()
            DispatchQueue.main.async {
                guard let self = self, self.generation == token, self.targetUUID == uuid, self.currentScreen() != nil else { return }
                if let reading = reading {
                    self.ddc = candidate; self.maximum = reading.maximum
                    self.hardwareAvailable = true
                    self.confirmedHardwareBrightness = Double(reading.current) / Double(reading.maximum)
                    self.brightness = DeskBrightnessRange.logical(hardware: self.confirmedHardwareBrightness,
                        extended: self.extendedRangeEnabled, preserving: previousLevel)
                    self.confirmedLogicalLevel = self.brightness
                    self.overlayTransmission = DeskBrightnessRange.levels(self.brightness, extended: self.extendedRangeEnabled).transmission
                    self.updateOverlay()
                    self.message = "Monitor brightness over DDC/CI."
                } else {
                    self.confirmedLogicalLevel = nil
                    self.brightness = self.overlayTransmission
                    self.message = "Software dimming: this connection did not return valid DDC brightness data. Backlight and macOS Control Center are unchanged."
                    self.updateOverlay()
                }
                self.probingGeneration = nil
                self.applyPendingKeyboardAdjustment()
            }
        }
    }

    private func cancelPendingKeyboardAdjustment() {
        let pending = pendingKeyboardAdjustment
        pendingKeyboardAdjustment = nil
        pending?.completion?(false)
    }

    private func applyPendingKeyboardAdjustment() {
        guard let pending = pendingKeyboardAdjustment else { return }
        pendingKeyboardAdjustment = nil
        guard pending.generation == generation, pending.uuid == targetUUID, currentScreen() != nil else {
            pending.completion?(false)
            return
        }
        adjustBrightness(by: pending.delta, completion: pending.completion)
    }

    /// Resolve the keyboard's display immediately, without blocking on DDC.
    /// Returns false for a native display so the event can continue to macOS.
    @discardableResult
    func consumeKeyboardAdjustment(by delta: Double, completion: ((Bool) -> Void)? = nil) -> Bool {
        guard delta.isFinite, !suspended else { return false }
        let screens = connectedScreens()
        func id(_ screen: NSScreen) -> UInt32 {
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        }
        let preferred = externalScreens().first { identity(id($0)) == effectiveDisplayUUID }.map(id)
        let pointer = keyboardPointerProvider?() ?? screens.first { $0.frame.contains(NSEvent.mouseLocation) }.map(id)
        let target = DeskBrightnessTargetRules.keyboardTarget(displays: screens.map(id), preferred: preferred,
            pointer: pointer, main: NSScreen.main.map(id))
        guard let screen = screens.first(where: { id($0) == target }) else { return false }
        let displayID = id(screen)
        guard CGDisplayIsBuiltin(displayID) == 0 else {
            cancelConnectionRefreshes()
            cancelPendingKeyboardAdjustment()
            generation += 1; requestGeneration += 1; probingGeneration = nil
            if let uuid = targetUUID { savedLevels[uuid] = (overlayTransmission, confirmedLogicalLevel) }
            // Changing the key's recipient must not brighten an external
            // display that already has a dimming overlay. Keep that rendered
            // panel until explicitly restored, retargeted, slept or disconnected.
            targetUUID = nil; targetDisplayID = displayID; targetName = screen.localizedName
            available = false; hardwareAvailable = false; ddc = nil; confirmedLogicalLevel = nil
            overlayTransmission = 1; brightness = 1
            message = "Brightness keys use macOS for \(screen.localizedName)."
            return false
        }
        guard let uuid = identity(displayID) else { return false }
        if targetUUID != uuid || !available {
            cancelConnectionRefreshes()
            refresh(targeting: screen)
        }
        if probingGeneration == generation {
            let previous = pendingKeyboardAdjustment
            previous?.completion?(false)
            let sum = min(1, max(-1, (previous?.delta ?? 0) + delta))
            pendingKeyboardAdjustment = (uuid, generation, sum, completion)
        } else {
            adjustBrightness(by: delta, completion: completion)
        }
        return true
    }

    func adjustBrightness(by delta: Double, completion: ((Bool) -> Void)? = nil) {
        setBrightness(brightness + delta, completion: completion)
    }

    func setBrightness(_ value: Double, completion: ((Bool) -> Void)? = nil) {
        cancelPendingKeyboardAdjustment()
        guard value.isFinite, available, currentScreen() != nil else { completion?(false); return }
        let requested = min(1, max(hardwareAvailable ? 0 : 0.1, value))
        guard hardwareAvailable, let service = ddc else {
            // A late hardware probe must not undo a dimming choice the user
            // made while this connection was still using the software path.
            cancelConnectionRefreshes()
            generation += 1
            brightness = requested; overlayTransmission = requested; updateOverlay(); completion?(true); return
        }
        brightness = requested
        let levels = DeskBrightnessRange.levels(requested, extended: extendedRangeEnabled)
        requestGeneration += 1
        let request = requestGeneration, token = generation, uuid = targetUUID, maxValue = maximum
        queue.async { [weak self] in
            // Recheck the physical target immediately before any write.
            let stillConnected = DispatchQueue.main.sync { [weak self] in
                guard let self = self else { return false }
                return self.generation == token && self.requestGeneration == request && self.targetUUID == uuid && self.currentScreen() != nil
            }
            guard stillConnected else { DispatchQueue.main.async { completion?(false) }; return }
            let result = service.setBrightness(UInt16((levels.hardware * Double(maxValue)).rounded()))
            let reading = result ? service.readBrightness() : nil
            DispatchQueue.main.async {
                guard let self = self, self.generation == token, self.requestGeneration == request, self.targetUUID == uuid else { completion?(false); return }
                if let reading = reading {
                    self.confirmedHardwareBrightness = Double(reading.current) / Double(reading.maximum)
                    let confirmed = abs(self.confirmedHardwareBrightness - levels.hardware) <= 0.02
                    self.brightness = DeskBrightnessRange.logical(hardware: self.confirmedHardwareBrightness,
                        extended: self.extendedRangeEnabled, preserving: confirmed ? requested : nil)
                    self.confirmedLogicalLevel = self.brightness
                    self.overlayTransmission = confirmed ? levels.transmission : 1
                    self.updateOverlay()
                    completion?(confirmed)
                } else {
                    self.hardwareAvailable = false; self.ddc = nil; self.brightness = self.overlayTransmission
                    self.confirmedLogicalLevel = nil
                    self.updateOverlay()
                    self.message = "Monitor did not confirm brightness. Software dimming is available; try the key again."
                    completion?(false)
                }
            }
        }
    }

    func restoreSoftwareBrightness() {
        cancelPendingKeyboardAdjustment()
        probingGeneration = nil
        cancelConnectionRefreshes()
        generation += 1; requestGeneration += 1
        overlayTransmission = 1; updateOverlay()
        brightness = hardwareAvailable
            ? DeskBrightnessRange.logical(hardware: confirmedHardwareBrightness, extended: extendedRangeEnabled)
            : 1
        confirmedLogicalLevel = hardwareAvailable ? brightness : nil
    }

    private func hideOverlay() {
        panel?.orderOut(nil)
        overlaySink?(1)
    }

    private func updateOverlay() {
        if let overlaySink {
            overlaySink(currentScreen() == nil ? 1 : min(1, max(0.1, overlayTransmission)))
            return
        }
        guard let screen = currentScreen(), overlayTransmission < 0.999 else { panel?.orderOut(nil); return }
        if panel == nil {
            let window = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isOpaque = false; window.backgroundColor = .black
            window.hasShadow = false; window.ignoresMouseEvents = true
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 1)
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.hidesOnDeactivate = false
            panel = window
        }
        if panel?.frame != screen.frame { panel?.setFrame(screen.frame, display: true) }
        panel?.alphaValue = 1 - min(1, max(0.1, overlayTransmission))
        panel?.orderFrontRegardless()
    }
}

/// Small original protocol implementation; references: MonitorControl Arm64DDC and
/// waydabber/m1ddc. No vendor source is incorporated. Private IOAV functions are
/// resolved dynamically so unsupported OS versions fail closed.
private final class DeskDisplayDDC: DeskBrightnessHardware {
    typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    typealias Read = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    typealias Write = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    let service: CFTypeRef
    let read: Read
    let write: Write
    init(service: CFTypeRef, read: @escaping Read, write: @escaping Write) { self.service = service; self.read = read; self.write = write }

    static func uniqueExternalService() -> DeskDisplayDDC? {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let createSymbol = dlsym(handle, "IOAVServiceCreateWithService"),
              let readSymbol = dlsym(handle, "IOAVServiceReadI2C"),
              let writeSymbol = dlsym(handle, "IOAVServiceWriteI2C") else { return nil }
        let create = unsafeBitCast(createSymbol, to: Create.self)
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var candidates: [CFTypeRef] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            let location = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, nil, 0)?.takeRetainedValue() as? String
            if location == "External", let service = create(nil, entry)?.takeRetainedValue() { candidates.append(service) }
        }
        guard candidates.count == 1 else { return nil }
        return DeskDisplayDDC(service: candidates[0], read: unsafeBitCast(readSymbol, to: Read.self), write: unsafeBitCast(writeSymbol, to: Write.self))
    }

    func readBrightness() -> (current: UInt16, maximum: UInt16)? {
        for _ in 0..<3 {
            var request: [UInt8] = [0x82, 0x01, 0x10]
            // Include the source-address byte (0x51) in Get VCP too. Some
            // reference implementations omit it and accept corrupt replies.
            request.append(request.reduce(UInt8(0x6e ^ 0x51), ^))
            let sent = request.withUnsafeMutableBytes { write(service, 0x37, 0x51, $0.baseAddress!, UInt32($0.count)) }
            guard sent == KERN_SUCCESS else { return nil }
            usleep(60_000)
            var response = [UInt8](repeating: 0, count: 11)
            let status = response.withUnsafeMutableBytes { read(service, 0x37, 0, $0.baseAddress!, UInt32($0.count)) }
            guard status == KERN_SUCCESS else { continue }
            guard response[0] == 0x6e, response[1] == 0x88, response[2] == 0x02,
                  response[3] == 0, response[4] == 0x10,
                  response.reduce(UInt8(0x50), ^) == 0 else { continue }
            let maximum = UInt16(response[6]) << 8 | UInt16(response[7])
            let current = UInt16(response[8]) << 8 | UInt16(response[9])
            guard maximum > 0, maximum <= 100, current <= maximum else { return nil }
            return (current, maximum)
        }
        return nil
    }

    func setBrightness(_ value: UInt16) -> Bool {
        guard value <= 100 else { return false }
        var packet: [UInt8] = [0x84, 0x03, 0x10, UInt8(value >> 8), UInt8(value & 255)]
        packet.append(packet.reduce(UInt8(0x6e ^ 0x51), ^))
        return packet.withUnsafeMutableBytes { write(service, 0x37, 0x51, $0.baseAddress!, UInt32($0.count)) } == KERN_SUCCESS
    }
}
