import Foundation
@main struct AudioRouteFallbackChecks {
    static func main() {
        let active = DeskAudioRoutingPolicy(enabled: true, paused: false, nativeOnly: false)
        let paused = DeskAudioRoutingPolicy(enabled: true, paused: true, nativeOnly: false)
        let disabledPolicy = DeskAudioRoutingPolicy(enabled: false, paused: false, nativeOnly: false)
        let bypass = DeskAudioRoutingPolicy(enabled: true, paused: false, nativeOnly: true)
        for usingDriver in [true, false] {
            precondition(!active.allowsFallback(discovering: true, usingDriver: usingDriver, repairing: false))
            precondition(active.allowsFallback(discovering: false, usingDriver: usingDriver, repairing: false))
            precondition(active.allowsFallback(discovering: false, usingDriver: usingDriver, repairing: true) == !usingDriver)
        }
        for policy in [paused, disabledPolicy, bypass] {
            precondition(!policy.allowsFallback(discovering: false, usingDriver: false, repairing: false))
            precondition(!policy.allowsAutomation)
            precondition(!policy.shouldBridge(softwareVolumeNeeded: true, driverPresent: true))
        }
        precondition(active.shouldBridge(softwareVolumeNeeded: true, driverPresent: true))
        precondition(!active.shouldBridge(softwareVolumeNeeded: false, driverPresent: true))
        precondition(!active.shouldBridge(softwareVolumeNeeded: true, driverPresent: false))
        for policy in [active, bypass] {
            precondition(policy.maySwitch(expected: "driver", current: "driver", target: "HDMI", liveTarget: "HDMI"))
            precondition(!policy.maySwitch(expected: "driver", current: "BT", target: "HDMI", liveTarget: "HDMI"),
                         "A later manual route choice wins")
            precondition(!policy.maySwitch(expected: "driver", current: "driver", target: "HDMI", liveTarget: "USB"),
                         "Reject recycled CoreAudio IDs")
            precondition(!policy.maySwitch(expected: nil, current: nil, target: "HDMI", liveTarget: "HDMI"))
        }
        for policy in [paused, disabledPolicy] {
            precondition(!policy.maySwitch(expected: "driver", current: "driver", target: "HDMI", liveTarget: "HDMI"))
        }
        let managed = "driver"
        let old = "old-HDMI", new = "office-DP"
        let pair = (display: "office-monitor", speaker: new)
        func candidate(target: String = old, absent: Bool = true, driver: UInt32 = 7,
                       choices: [(display: String, speaker: String)]? = [pair],
                       live: [String: UInt32] = [new: 99]) -> DeskAudioTargetRecovery.Candidate? {
            DeskAudioTargetRecovery.candidate(previous: target, previousUnavailable: absent, driverID: driver,
                                              choices: choices, liveExternal: live)
        }
        precondition(DeskAudioTargetRecovery.unavailable(translatedID: 9, listed: true, alive: 0))
        precondition(!DeskAudioTargetRecovery.unavailable(translatedID: 9, listed: true, alive: nil))
        precondition(!DeskAudioTargetRecovery.unavailable(translatedID: 9, listed: false, alive: 1))
        precondition(!DeskAudioTargetRecovery.unavailable(translatedID: 0, listed: true, alive: nil))
        precondition(DeskAudioTargetRecovery.unavailable(translatedID: 0, listed: false, alive: nil))
        let repair = candidate()
        precondition(repair?.speaker == new)
        precondition(candidate(target: "") == nil && candidate(absent: false) == nil && candidate(driver: 0) == nil,
                     "Require a known, confirmed absent driver target")
        precondition(candidate(choices: nil) == nil && candidate(choices: []) == nil && candidate(live: [:]) == nil)
        precondition(candidate(choices: [pair, ("another", new)]) == nil, "Two display profiles cannot race")
        precondition(candidate(live: ["identical-model-other-uid": 99]) == nil, "No name-based matching")
        precondition(candidate(target: new) == nil, "Preserve the already configured destination")
        var recovery = DeskAudioTargetRecovery()
        precondition(recovery.observe(repair, at: 0) == .wait(1) && recovery.pending)
        precondition(recovery.observe(nil, at: 0.5) == .none && !recovery.pending, "Cancel on missing or incomplete topology")
        precondition(recovery.observe(repair, at: 1) == .wait(1))
        precondition(recovery.observe(candidate(live: [new: 100]), at: 1.9) == .wait(1), "Re-enumeration needs fresh confirmation")
        precondition(recovery.observe(repair, at: 3) == .wait(1))
        precondition(recovery.observe(repair, at: 4) == .configure(new))
        precondition(recovery.observe(repair, at: 4) == .wait(1))
        precondition(recovery.observe(repair, at: 5) == .configure(new))
        precondition(recovery.observe(repair, at: 5) == .wait(2))
        precondition(recovery.observe(repair, at: 7) == .configure(new) && !recovery.pending)
        precondition(recovery.observe(repair, at: 20) == .none, "Exhausted repair releases normal fallback")
        precondition(recovery.observe(nil, at: 21) == .none && recovery.observe(repair, at: 22) == .wait(1))
        var swaps = DeskAudioTargetRecovery()
        for cycle in 0..<100 {
            let start = Double(cycle * 10)
            let prior = cycle.isMultiple(of: 2) ? old : new
            let next = prior == old ? new : old
            let destination = [(display: "display-" + next, speaker: next)]
            let stale = candidate(target: prior, choices: destination, live: [prior: 99])
            precondition(swaps.observe(stale, at: start) == .none)
            let arriving = candidate(target: prior, choices: destination, live: [next: 99])
            precondition(swaps.observe(arriving, at: start + 1) == .wait(1))
            precondition(swaps.observe(nil, at: start + 1.5) == .none)
            let settled = candidate(target: prior, choices: destination, live: [next: 100])
            precondition(swaps.observe(settled, at: start + 2) == .wait(1))
            precondition(swaps.observe(settled, at: start + 3) == .configure(next))
            let configured = candidate(target: next, choices: destination, live: [next: 100])
            precondition(swaps.observe(configured, at: start + 4) == .none && !swaps.pending)
        }
        print("PASS: 100 simulated speaker swaps with reused device IDs and interrupted enumeration")
        var follow = DeskNativeAudioFollow()
        func bridge(_ uid: String?, enabled: Bool = true, available: Bool = true) -> String? {
            follow.candidate(current: uid, managed: managed, eligible: ["hdmi", "dp"], enabled: enabled, driverAvailable: available)
        }
        precondition(bridge("builtin") == nil)
        precondition(bridge("headphones") == nil)
        precondition(bridge("hdmi", available: false) == nil)
        precondition(bridge("hdmi", enabled: false) == nil)
        precondition(bridge("hdmi") == "hdmi")
        precondition(bridge("hdmi") == nil, "Failure must not spin on callbacks")
        precondition(bridge(nil) == nil)
        precondition(bridge("hdmi") == nil, "Unknown transient route must not rearm retry")
        precondition(bridge("dp") == "dp", "New native choice wins")
        precondition(bridge(managed) == nil, "Managed notifications must not loop")
        precondition(bridge("dp") == "dp", "A later physical re-selection can bridge")
        follow.reset()
        precondition(bridge("dp") == "dp")
        var settling = DeskAudioRouteFallback()
        precondition(settling.destination(current: "speakers", managed: managed, targetAvailable: true,
            eligible: ["speakers"], companion: nil, builtIn: "speakers", automaticallyConnect: true,
            connectionReady: false) == nil, "Do not route before the newly published endpoint settles")
        precondition(settling.destination(current: "speakers", managed: managed, targetAvailable: true,
            eligible: ["speakers"], companion: nil, builtIn: "speakers", automaticallyConnect: true) == managed,
            "Settling must not consume the one-shot adoption opportunity")
        var settlingDisconnect = DeskAudioRouteFallback()
        precondition(settlingDisconnect.destination(current: managed, managed: managed, targetAvailable: false,
            eligible: ["speakers"], companion: nil, builtIn: "speakers", connectionReady: false) == "speakers",
            "Disconnect escape must remain immediate during settling")
        var media = DeskAudioRouteFallback()
        func resolve(_ current: String?, _ connected: Bool, _ companion: String? = nil) -> String? {
            media.destination(current: current, managed: managed, targetAvailable: connected,
                              eligible: ["speakers", "headphones", "other monitor"], companion: companion, builtIn: "speakers")
        }
        precondition(resolve(managed, true) == nil)
        precondition(resolve(managed, false) == "speakers")
        precondition(resolve(managed, false, "headphones") == "headphones")
        precondition(resolve("headphones", false) == nil)
        precondition(resolve(managed, false) == "speakers")
        media.didSwitch(to: "speakers", managed: managed)
        precondition(resolve("speakers", false) == nil)
        precondition(resolve("speakers", true) == managed)
        media.didSwitch(to: managed, managed: managed)
        precondition(resolve("speakers", true) == nil)
        media.didSwitch(to: "speakers", managed: managed)
        precondition(resolve("headphones", true) == nil, "Respect manual output changes")
        precondition(media.fallbackUID == nil)
        var alerts = DeskAudioRouteFallback()
        precondition(alerts.destination(current: managed, managed: managed, targetAvailable: false,
            eligible: [], companion: nil, builtIn: nil) == nil)
        precondition(alerts.destination(current: managed, managed: managed, targetAvailable: false,
            eligible: ["other monitor"], companion: nil, builtIn: nil) == nil, "Never choose an arbitrary physical destination")
        precondition(alerts.fallbackUID == nil, "A failed/unattempted switch must not record ownership")
        func automatic(_ route: inout DeskAudioRouteFallback, current: String?, connected: Bool = true,
                       driver: Bool = true, enabled: Bool = true) -> String? {
            route.destination(current: current, managed: managed, targetAvailable: connected,
                              eligible: ["speakers", "headphones", "other monitor"], companion: nil,
                              builtIn: "speakers", automaticallyConnect: enabled, managedAvailable: driver,
                              restoreOwnedFallback: enabled)
        }
        var cold = DeskAudioRouteFallback()
        precondition(automatic(&cold, current: "speakers") == managed, "Connected startup adopts built-in output")
        cold.didSwitch(to: managed, managed: managed)
        precondition(automatic(&cold, current: "speakers") == nil, "Later manual built-in selection wins on same connection")
        precondition(automatic(&cold, current: "speakers", connected: false) == nil)
        precondition(automatic(&cold, current: "speakers") == managed, "A new attachment rearms automatic adoption")

        var manual = DeskAudioRouteFallback(fallbackUID: "speakers")
        manual.didChooseManually()
        precondition(automatic(&manual, current: "speakers") == nil, "An explicit speaker choice must win over pending adoption and owned fallback")
        precondition(manual.fallbackUID == nil)
        manual.resetConnection()
        precondition(automatic(&manual, current: "speakers") == managed, "A real new connection can adopt again")
        var failed = DeskAudioRouteFallback()
        precondition(automatic(&failed, current: "speakers") == managed)
        failed.didFailSwitch()
        precondition(automatic(&failed, current: "speakers") == managed, "A failed route write can retry during readiness window")
        failed.didSwitch(to: managed, managed: managed)
        precondition(automatic(&failed, current: "speakers") == nil, "Successful retry consumes automatic attempt")

        var delayed = DeskAudioRouteFallback()
        precondition(automatic(&delayed, current: "speakers", connected: false) == nil)
        precondition(automatic(&delayed, current: "speakers", driver: false) == nil, "Missing driver cannot become default")
        precondition(automatic(&delayed, current: nil) == nil, "Unknown default does not consume connection")
        precondition(automatic(&delayed, current: "speakers") == managed, "Delayed ready hardware gets first attempt")
        delayed.didSwitch(to: managed, managed: managed)
        precondition(automatic(&delayed, current: "speakers", driver: false) == nil)
        precondition(automatic(&delayed, current: "speakers") == managed, "Driver reappearance rearms readiness")

        var headphones = DeskAudioRouteFallback()
        precondition(automatic(&headphones, current: "headphones") == nil, "Cold start respects external output")
        precondition(automatic(&headphones, current: "speakers") == nil, "Later fallback to speakers must not hijack same connection")
        var other = DeskAudioRouteFallback()
        precondition(automatic(&other, current: "other monitor") == nil, "Keep another monitor selected")

        var oldSession = DeskAudioRouteFallback()
        oldSession.didSwitch(to: "speakers", managed: managed)
        var restarted = DeskAudioRouteFallback(fallbackUID: oldSession.fallbackUID)
        precondition(automatic(&restarted, current: nil, connected: false) == nil)
        precondition(restarted.fallbackUID == "speakers", "Transient unknown output keeps persisted ownership")
        precondition(automatic(&restarted, current: "speakers") == managed, "Owned fallback survives process restart")
        var override = DeskAudioRouteFallback(fallbackUID: "speakers")
        precondition(automatic(&override, current: "headphones") == nil)
        precondition(override.fallbackUID == nil, "Explicit route change invalidates saved ownership")

        var disabled = DeskAudioRouteFallback(fallbackUID: "speakers")
        precondition(automatic(&disabled, current: "speakers", enabled: false) == nil, "Off disables owned reconnect restoration")
        precondition(automatic(&disabled, current: managed, connected: false, enabled: false) == "speakers", "Off still escapes a disconnected managed driver")
        var wired = DeskAudioRouteFallback()
        precondition(wired.destination(current: "wired-headphones", managed: managed, targetAvailable: true,
            eligible: ["speakers", "wired-headphones"], companion: nil, builtIn: "speakers",
            automaticallyConnect: true) == nil, "BuiltIn transport alone does not make wired headphones an automatic source")
        var independentMedia = DeskAudioRouteFallback()
        var independentAlerts = DeskAudioRouteFallback()
        precondition(automatic(&independentMedia, current: "headphones") == nil)
        precondition(automatic(&independentAlerts, current: "speakers") == managed, "Alert route is independent of explicit media output")
        let home = "home-HDMI", office = "office-HDMI", otherSamsung = "office-DP"
        precondition(DeskSamsungAudioTarget.resolve(current: home, remembered: [office, home], available: [office, otherSamsung]) == office,
                     "Use only remembered office speakers when home disconnects")
        precondition(DeskSamsungAudioTarget.resolve(current: office, remembered: [home, office], available: [home, office, otherSamsung]) == office,
                     "Keep current available target even when anotherSamsung remembered monitor appears")
        precondition(DeskSamsungAudioTarget.resolve(current: home, remembered: [home], available: [office, otherSamsung]) == nil,
                     "Identical model names never approve a new monitor")
        precondition(DeskSamsungAudioTarget.resolve(current: home, remembered: [office, home], available: []) == nil,
                     "No physical target leaves routing fallback in charge")
        precondition(DeskSamsungAudioTarget.resolve(current: "", remembered: [office, home], available: [office, home]) == office,
                     "Use most recent explicit selection when multiple approved destinations return")
        for _ in 0..<100 {
            var cycle = DeskAudioRouteFallback()
            precondition(automatic(&cycle, current: "speakers") == managed)
            cycle.didChooseManually()
            precondition(automatic(&cycle, current: "speakers") == nil)
            precondition(automatic(&cycle, current: managed, connected: false) == "speakers")
            cycle.didSwitch(to: "speakers", managed: managed)
            precondition(automatic(&cycle, current: "headphones") == nil)
            precondition(cycle.fallbackUID == nil)
        }
        print("Audio fallback passed: pause and bypass, 100 simulated choice and disconnect cycles, disconnect, persisted reconnect, cold startup, one-shot user override, delayed readiness, missing/reappearing driver, failed-write retry, toggle off, independent routes.")
    }
}
