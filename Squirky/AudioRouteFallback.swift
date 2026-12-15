import Foundation

/// Consult this gate again immediately before a delayed output change.
struct DeskAudioRoutingPolicy {
    let enabled: Bool
    let paused: Bool
    let nativeOnly: Bool

    var allowsAutomation: Bool { enabled && !paused && !nativeOnly }

    func allowsFallback(discovering: Bool, usingDriver: Bool, repairing: Bool) -> Bool {
        allowsAutomation && !discovering && !(usingDriver && repairing)
    }

    func shouldBridge(softwareVolumeNeeded: Bool, driverPresent: Bool) -> Bool {
        allowsAutomation && softwareVolumeNeeded && driverPresent
    }

    func maySwitch(expected: String?, current: String?, target: String, liveTarget: String?) -> Bool {
        enabled && !paused && expected != nil && current == expected && !target.isEmpty && liveTarget == target
    }
}

/// Each route owns only the fallback it actually selected. The UID survives an
/// app restart; the connection latch prevents fighting later manual choices.
struct DeskAudioRouteFallback {
    private(set) var fallbackUID: String?
    private var handledConnection = false

    init(fallbackUID: String? = nil) { self.fallbackUID = fallbackUID }

    /// Only accept a changed source if we made that fallback ourselves.
    func permitsReconnect(expected: String?, current: String?, managed: String, followNative: Bool) -> Bool {
        guard let current, let expected else { return false }
        if expected == managed && current == fallbackUID { return true }
        guard current == expected else { return false }
        return !followNative || current == managed || current == "BuiltInSpeakerDevice" || current == fallbackUID
    }

    mutating func didChooseManually() {
        fallbackUID = nil
        handledConnection = true
    }

    mutating func resetConnection() { handledConnection = false }

    mutating func destination(current: String?, managed: String, targetAvailable: Bool,
                              eligible: [String], companion: String?, builtIn: String?,
                              automaticallyConnect: Bool = false, managedAvailable: Bool = true,
                              restoreOwnedFallback: Bool = true, connectionReady: Bool = true) -> String? {
        // A transient unknown route must not erase an owned fallback or consume
        // the connection before CoreAudio has published a usable default.
        if let current, let fallbackUID, current != fallbackUID { self.fallbackUID = nil }
        if !targetAvailable || !managedAvailable { handledConnection = false }
        if targetAvailable {
            guard managedAvailable, connectionReady, let current else { return nil }
            let firstReady = !handledConnection
            handledConnection = true
            if restoreOwnedFallback, fallbackUID != nil, current == fallbackUID { return managed }
            guard automaticallyConnect, firstReady, let builtIn, current == builtIn else { return nil }
            return managed
        }
        guard current == managed else { return nil }
        // Never send private meeting audio to an arbitrary available output.
        return [companion, builtIn].compactMap { $0 }.first(where: eligible.contains)
    }

    mutating func didFailSwitch() { handledConnection = false }

    mutating func didSwitch(to uid: String, managed: String) {
        fallbackUID = uid == managed ? nil : uid
    }
}

/// Remembered Samsung destinations are explicit user approvals, not model-name
/// matches. Keep an available active target; otherwise use the most recently
/// selected remembered target that is physically connected.
enum DeskSamsungAudioTarget {
    static func resolve(current: String, remembered: [String], available: [String]) -> String? {
        if available.contains(current) { return current }
        return remembered.first { !$0.isEmpty && available.contains($0) }
    }
}

/// Rebind only the virtual driver's destination when moving between remembered desks.
/// Two observations of the same display and HAL objects avoid acting on an incomplete hot-plug.
struct DeskAudioTargetRecovery {
    static func unavailable(translatedID: UInt32, listed: Bool, alive: UInt32?) -> Bool {
        // A failed query is inconclusive. A retained, explicitly dead endpoint
        // must not block reattachment to the new monitor.
        translatedID == 0 ? !listed : alive == 0
    }

    struct Candidate: Equatable {
        let previous: String
        let display: String
        let speaker: String
        let deviceID: UInt32
        let driverID: UInt32
    }

    enum Action: Equatable { case none, wait(TimeInterval), configure(String) }
    private var candidate: Candidate?
    private var nextAttempt: TimeInterval = 0
    private var attempts = 0
    private static let maxAttempts = 3

    static func candidate(previous: String, previousUnavailable: Bool, driverID: UInt32,
                          choices: [(display: String, speaker: String)]?,
                          liveExternal: [String: UInt32]) -> Candidate? {
        guard !previous.isEmpty, previousUnavailable, driverID != 0,
              let choices, choices.count == 1, let pair = choices.first,
              pair.speaker != previous, let device = liveExternal[pair.speaker] else { return nil }
        return Candidate(previous: previous, display: pair.display, speaker: pair.speaker,
                         deviceID: device, driverID: driverID)
    }

    var pending: Bool { candidate != nil && attempts < Self.maxAttempts }

    mutating func observe(_ next: Candidate?, at now: TimeInterval) -> Action {
        if candidate != next {
            candidate = next
            attempts = 0
            nextAttempt = now + 1
        }
        guard pending, let next else { return .none }
        if now < nextAttempt { return .wait(nextAttempt - now) }
        attempts += 1
        nextAttempt = now + Double(attempts)
        return .configure(next.speaker)
    }
}


/// One bridge attempt per continuous native choice; failures never spin/retry
/// on level callbacks. A different native choice or explicit reset rearms it.
struct DeskNativeAudioFollow {
    private var attemptedUID: String?
    mutating func reset() { attemptedUID = nil }
    mutating func candidate(current: String?, managed: String, eligible: [String],
                            enabled: Bool, driverAvailable: Bool) -> String? {
        if let current, current != attemptedUID { attemptedUID = nil }
        guard enabled, driverAvailable, let current, current != managed,
              eligible.contains(current), attemptedUID != current else { return nil }
        attemptedUID = current
        return current
    }
}
