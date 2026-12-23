import AppKit
import ApplicationServices

enum WindowAccess {
    static var scoped: Bool {
        if #available(macOS 27.3, *) { return true }
        return false
    }

    static func allows(_ id: String?) -> Bool {
        guard let id, !id.isEmpty, id != Bundle.main.bundleIdentifier else { return false }
        if #available(macOS 27.3, *) {
            let options: [String: Any] = [kAXTrustedCheckOptionTargetBundleIdentifier as String: id]
            return AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
        return AXIsProcessTrusted()
    }

    static func allows(pid: pid_t) -> Bool {
        guard pid > 0, pid != ProcessInfo.processInfo.processIdentifier else { return false }
        if !scoped { return AXIsProcessTrusted() }
        return allows(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier)
    }

    // A partial AX grant must never be taken as consent to intercept global keys.
    static var globalKeys: Bool {
        if #available(macOS 27.3, *) {
            let options: [String: Any] = [kAXTrustedCheckOptionTargetBundleIdentifier as String:
                                          kAXTrustedCheckTargetAllApplications as String]
            return AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
        return AXIsProcessTrusted()
    }

    static func request(_ ids: Set<String>) {
        guard #available(macOS 27.3, *) else { return }
        let targets = ids.filter { id in
            !id.isEmpty && id != Bundle.main.bundleIdentifier &&
            id != kAXTrustedCheckTargetAllApplications as String &&
            (NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.activationPolicy == .regular })) &&
            !allows(id)
        }.sorted()
        guard !targets.isEmpty else { return }
        let options: [String: Any] = [kAXTrustedCheckOptionTargetBundleIdentifier as String: targets,
                                       kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    // Invoked only by the confirmation action in PermissionSetup.
    static func requestSystemWideAfterConfirmation() {
        guard #available(macOS 27.3, *), !globalKeys else { return }
        let options: [String: Any] = [
            kAXTrustedCheckOptionTargetBundleIdentifier as String: kAXTrustedCheckTargetAllApplications as String,
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true
        ]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    static func escapeMonitor(_ handler: @escaping (NSEvent) -> Void) -> Any? {
        guard globalKeys else { return nil }
        return NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: handler)
    }
}
