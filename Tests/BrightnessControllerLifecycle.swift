import AppKit
final class FakeBrightnessHardware: DeskBrightnessHardware {
    private let lock = NSLock()
    private var current: UInt16 = 60
    var readFails = false
    var writeFloor: UInt16 = 0
    private var attempts = 0
    private var writes = 0
    var writeAttempts: Int { lock.lock(); defer { lock.unlock() }; return writes }
    var readAttempts: Int { lock.lock(); defer { lock.unlock() }; return attempts }
    func readBrightness() -> (current: UInt16, maximum: UInt16)? {
        usleep(30_000)
        lock.lock(); defer { lock.unlock() }
        attempts += 1
        return readFails ? nil : (current, 100)
    }
    func setBrightness(_ value: UInt16) -> Bool {
        usleep(60_000)
        lock.lock(); writes += 1; current = max(writeFloor, value); lock.unlock()
        return true
    }
}
@main struct BrightnessLifecycle {
    static func pump(_ seconds: Double = 0.5) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    static func near(_ actual: Double, _ expected: Double) { precondition(abs(actual - expected) < 0.00001, "\(actual) != \(expected)") }
    static func main() {
        _ = NSApplication.shared
        func displayID(_ screen: NSScreen) -> CGDirectDisplayID {
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        }
        let builtIns = NSScreen.screens.filter { CGDisplayIsBuiltin(displayID($0)) != 0 }
        let externalScreens = NSScreen.screens.filter { CGDisplayIsBuiltin(displayID($0)) == 0 }
        let initialScreens = builtIns + externalScreens.prefix(1)
        var screens = Array(initialScreens)
        let hardware = FakeBrightnessHardware()
        var transmission = 1.0
        let c = DeskMonitorBrightnessController(hardwareProvider: { hardware }, overlaySink: { transmission = $0 }, connectedScreens: { screens })
        pump()
        if !c.available {
            precondition(c.targetDisplayID == nil && !c.hardwareAvailable)
            near(transmission, 1)
            var changed = true
            c.setBrightness(0.2) { changed = $0 }; pump()
            precondition(!changed)
            print("Built-in-only controller passed: no external target, no overlay, brightness writes rejected. Samsung lifecycle cases require a connected monitor and were skipped.")
            return
        }
        precondition(c.hardwareAvailable, "Samsung must be connected for hardware lifecycle cases")
        c.extendedRangeEnabled = false; pump()
        near(c.brightness, 0.6)
        c.extendedRangeEnabled = true; pump()
        near(c.brightness, 0.8); near(transmission, 1)
        c.setBrightness(0.25); pump()
        near(c.brightness, 0.25); near(transmission, 0.55)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        near(transmission, 1)
        precondition(!c.available)
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        // Check before the injected DDC reader returns. The panel must already
        // reflect the newly discovered screen and its remembered dimming.
        near(transmission, 0.55)
        pump()
        near(c.brightness, 0.25); near(transmission, 0.55)
        if externalScreens.count > 1 {
            workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
            screens = builtIns + [externalScreens[1]]
            workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
            near(transmission, 1)
            pump()
            near(transmission, 1)
            screens = Array(initialScreens)
            c.refreshAfterDeviceChange()
            near(transmission, 0.55)
            pump()
            print("Wake onto another monitor and return passed with injected screen sets.")
        }
        c.refresh(); c.refresh(); pump()
        near(c.brightness, 0.25); near(transmission, 0.55)
        hardware.writeFloor = 1
        c.setBrightness(0.125); pump()
        near(c.brightness, 0.125); near(transmission, 0.325)
        c.refresh(); pump()
        near(c.brightness, 0.125); near(transmission, 0.325)
        hardware.readFails = true
        c.setBrightness(0.1); pump()
        precondition(!c.hardwareAvailable)
        near(c.brightness, 0.325); near(transmission, 0.325)
        hardware.readFails = false
        c.refresh(); pump()
        c.setBrightness(0.25); pump()
        c.setBrightness(0.1)
        c.restoreSoftwareBrightness(); pump()
        near(transmission, 1)
        c.setBrightness(0.25); pump()
        c.setBrightness(0.125)
        c.extendedRangeEnabled = false; pump()
        near(transmission, 1)
        // The screen may arrive before DDC is ready. Recovery must happen
        // without an explicit refresh, then stop probing once hardware works.
        let lateHardware = FakeBrightnessHardware()
        lateHardware.readFails = true
        let recovering = DeskMonitorBrightnessController(hardwareProvider: { lateHardware }, overlaySink: { _ in }, connectedScreens: { screens })
        pump(0.12)
        precondition(recovering.available && !recovering.hardwareAvailable)
        lateHardware.readFails = false
        pump(0.45)
        precondition(recovering.hardwareAvailable, "Late DDC readiness must recover within the connection window")
        let successfulAttempts = lateHardware.readAttempts
        pump(1.1)
        precondition(lateHardware.readAttempts == successfulAttempts, "Confirmed hardware must stop reconnect probes")
        recovering.refreshAfterDeviceChange()
        recovering.refreshAfterDeviceChange()
        pump()
        precondition(recovering.hardwareAvailable, "New topology invalidates older probe generations safely")
        lateHardware.readFails = true
        recovering.refreshAfterDeviceChange()
        pump(0.12)
        precondition(!recovering.hardwareAvailable)
        recovering.setBrightness(0.3)
        lateHardware.readFails = false
        pump(0.6)
        precondition(!recovering.hardwareAvailable, "Manual software dimming cancels late hardware adoption")
        near(recovering.brightness, 0.3)
        // A key arriving during DDC discovery must use the confirmed backlight,
        // not a temporary software fallback that the probe would later replace.
        let external = externalScreens[0]
        var pointerID: CGDirectDisplayID? = displayID(external)
        let keyboardHardware = FakeBrightnessHardware()
        var keyboardTransmission = 1.0
        let keyboard = DeskMonitorBrightnessController(hardwareProvider: { keyboardHardware }, overlaySink: { keyboardTransmission = $0 },
                                                       keyboardPointerProvider: { pointerID }, connectedScreens: { screens })
        let savedPreference = UserDefaults.standard.string(forKey: "Squirky.Monitor.PreferredDisplayUUID")
        defer { UserDefaults.standard.set(savedPreference, forKey: "Squirky.Monitor.PreferredDisplayUUID") }
        keyboard.preferredDisplayUUID = ""
        keyboard.extendedRangeEnabled = false
        pump()
        keyboard.refresh()
        var firstCompleted: Bool?, secondCompleted: Bool?
        precondition(keyboard.consumeKeyboardAdjustment(by: -0.0625) { firstCompleted = $0 })
        precondition(keyboard.consumeKeyboardAdjustment(by: -0.0625) { secondCompleted = $0 })
        pump()
        near(keyboard.brightness, 0.48)
        precondition(firstCompleted == false && secondCompleted == true)
        precondition(keyboardHardware.writeAttempts == 1, "Pending repeat keys must coalesce into one hardware write")
        if let builtIn = NSScreen.screens.first(where: { CGDisplayIsBuiltin(displayID($0)) != 0 }) {
            keyboard.extendedRangeEnabled = true; pump()
            keyboard.setBrightness(0.25); pump()
            near(keyboardTransmission, 0.55)
            let writesBeforeNative = keyboardHardware.writeAttempts
            keyboard.refresh()
            var cancelledResult: Bool?
            precondition(keyboard.consumeKeyboardAdjustment(by: -0.125) { cancelledResult = $0 })
            pointerID = displayID(builtIn)
            precondition(!keyboard.consumeKeyboardAdjustment(by: -0.125))
            precondition(!keyboard.available && keyboard.targetName == builtIn.localizedName)
            pump()
            precondition(cancelledResult == false && keyboardHardware.writeAttempts == writesBeforeNative,
                         "A queued external key must not write after selecting native brightness")
            near(keyboardTransmission, 0.55) // Native selection must not brighten Samsung.
            pointerID = displayID(external)
            var recovered: Bool?
            precondition(keyboard.consumeKeyboardAdjustment(by: 0.0625) { recovered = $0 })
            pump()
            precondition(recovered == true && keyboard.hardwareAvailable)
            near(keyboard.brightness, 0.3125)
        }
        let externalUUID = CFUUIDCreateString(nil, CGDisplayCreateUUIDFromDisplayID(displayID(external))!.takeRetainedValue()) as String
        keyboard.selectDisplay("")
        keyboard.useConnectionDisplay(externalUUID)
        pump()
        precondition(keyboard.preferredDisplayUUID.isEmpty && keyboard.effectiveDisplayUUID == externalUUID,
                     "Connection profiles must not rewrite the saved pointer preference")
        keyboard.useConnectionDisplay(nil)
        precondition(keyboard.effectiveDisplayUUID.isEmpty, "Disconnect restores the underlying pointer mode")
        keyboard.useConnectionDisplay(externalUUID)
        keyboard.selectDisplay("")
        precondition(keyboard.connectionDisplayUUID == nil && keyboard.effectiveDisplayUUID.isEmpty,
                     "A manual brightness selection must replace the connection override")
        print("Connection brightness overrides passed: temporary pin, unchanged saved preference, disconnect restoration and manual override. Injected hardware only.")
        print("Keyboard lifecycle passed: background discovery, coalesced repeats, native target cancellation and external recovery. Injected hardware only.")
        print("Controller lifecycle passed: enable, overlapping refresh, near-min readback, failure, restore during I/O, mode switch during I/O, delayed DDC recovery, bounded probe stop, overlapping topology refresh, software dimming retained during readiness. No DDC writes or rendered overlays.")
    }
}
