import Foundation

@main struct MonitorConnectionChecks {
    static func main() throws {
        typealias Profile = DeskMonitorConnectionProfile
        typealias Event = DeskMonitorConnectionRules.Event
        let keep = Profile(controlBrightness: false, speakerUID: nil)
        let samsung = Profile(controlBrightness: true, speakerUID: "hdmi-samsung-uid")
        var desks = DeskMonitorConnectionRules(profiles: [
            "home": samsung, "office": Profile(controlBrightness: true, speakerUID: "dp", alternateSpeakerUIDs: ["hdmi"])
        ])
        precondition(!desks.detachedVideoOutput("dp"))
        _ = desks.observe(["home"])
        precondition(desks.detachedVideoOutput("dp") && desks.detachedVideoOutput("hdmi"))
        precondition(!desks.detachedVideoOutput("unknown"))
        _ = desks.observe(nil)
        precondition(!desks.detachedVideoOutput("hdmi-samsung-uid"))
        _ = desks.observe(["new"])
        precondition(!desks.detachedVideoOutput("dp"), "An unknown dock must still offer setup")
        _ = desks.observe(["office"])
        var route = DeskAudioRouteFallback()
        for _ in 0..<3 {
            _ = desks.observe([])
            precondition(desks.detachedVideoOutput("dp"), "Ignore a stale, still-alive video speaker")
            precondition(route.destination(current: "driver", managed: "driver",
                targetAvailable: !desks.detachedVideoOutput("dp"), eligible: ["mac"],
                companion: "driver", builtIn: "mac") == "mac")
            route.didSwitch(to: "mac", managed: "driver")
            precondition(route.permitsReconnect(expected: "driver", current: "mac", managed: "driver", followNative: true))
            precondition(desks.observe(["office"], followMacOSSelection: true).count == 1)
            precondition(desks.observe(["office"]).isEmpty)
            precondition(!desks.detachedVideoOutput("dp") && !desks.detachedVideoOutput("hdmi"))
            for ready in [false, true] {
                let target = route.destination(current: "mac", managed: "driver", targetAvailable: true,
                    eligible: ["mac", "dp"], companion: nil, builtIn: "mac", connectionReady: ready)
                precondition(target == (ready ? "driver" : nil))
            }
            route.didSwitch(to: "driver", managed: "driver")
        }
        precondition(!route.permitsReconnect(expected: "driver", current: "BuiltInSpeakerDevice", managed: "driver", followNative: true))
        precondition(!route.permitsReconnect(expected: "headset", current: "headset", managed: "driver", followNative: true))
        precondition(route.permitsReconnect(expected: "BuiltInSpeakerDevice", current: "BuiltInSpeakerDevice", managed: "driver", followNative: true))
        var nativeFollow = DeskMonitorConnectionRules(profiles: ["samsung": samsung])
        precondition(nativeFollow.observe(nil, followMacOSSelection: true).isEmpty)
        precondition(nativeFollow.observe(["samsung"], followMacOSSelection: true) ==
            [.apply(displayUUID: "samsung", profile: Profile(controlBrightness: true, speakerUID: nil))])
        precondition(nativeFollow.profiles["samsung"] == samsung, "Pinned audio clients still need the stored destination")
        _ = nativeFollow.observe([], followMacOSSelection: true)
        precondition(nativeFollow.observe(["samsung"], followMacOSSelection: true) ==
            [.apply(displayUUID: "samsung", profile: samsung)], "A later cable connection still gets its approved speaker action")
        var rules = DeskMonitorConnectionRules()

        precondition(rules.observe(nil).isEmpty)
        precondition(rules.observe(["samsung"]) == [.prompt(displayUUID: "samsung")], "Initial attached monitor offers setup")
        precondition(rules.pending == ["samsung"])
        for _ in 0..<20 {
            precondition(rules.observe(["samsung"]).isEmpty, "Dock moves/wake/readiness cannot repeat a prompt")
        }
        precondition(rules.requestPrompt(for: "samsung") == nil, "An already queued/open prompt cannot duplicate")
        precondition(rules.observe(nil).isEmpty && rules.connected == ["samsung"] && rules.pending == ["samsung"], "Incomplete UUID snapshot cannot disconnect or discard a prompt")
        precondition(!rules.resolve(displayUUID: "unknown", profile: samsung, remember: true))
        precondition(rules.resolve(displayUUID: "samsung", profile: samsung, remember: true))
        precondition(!rules.resolve(displayUUID: "samsung", profile: keep, remember: true), "Stale callbacks cannot replace the saved choice")
        precondition(rules.profiles["samsung"] == samsung)
        precondition(rules.observe(["samsung"]).isEmpty, "An apply failure does not spin or reassert routes")

        precondition(rules.observe([]) == [.disconnected(displayUUID: "samsung")])
        precondition(rules.observe(["samsung"]) == [.apply(displayUUID: "samsung", profile: samsung)], "Remembered selection reapplies only after reconnection")
        precondition(rules.observe(["samsung"]).isEmpty, "Automatic apply is one shot even if it fails")
        precondition(rules.requestPrompt(for: "samsung") == .prompt(displayUUID: "samsung"), "Explicit review allows retry/change")
        precondition(rules.dismiss(displayUUID: "samsung"), "Window close consumes the current prompt")
        precondition(!rules.dismiss(displayUUID: "samsung"), "Stale close callbacks have no effect")
        precondition(rules.profiles["samsung"] == samsung, "Closing review preserves remembered settings")
        precondition(rules.observe(["samsung"]).isEmpty, "Closing does not reopen on repeated notifications")
        precondition(rules.requestPrompt(for: "samsung") == .prompt(displayUUID: "samsung"))
        precondition(rules.resolve(displayUUID: "samsung", profile: keep, remember: true))
        _ = rules.observe([])
        precondition(rules.observe(["samsung"]) == [.apply(displayUUID: "samsung", profile: keep)], "Remembered Keep leaves routing unchanged without another prompt")

        let data = try JSONEncoder().encode(rules.profiles)
        let saved = try JSONDecoder().decode([String: Profile].self, from: data)
        var relaunched = DeskMonitorConnectionRules(profiles: saved)
        precondition(relaunched.observe(["samsung"]) == [.apply(displayUUID: "samsung", profile: keep)], "Profile storage survives app relaunch without persisting transient IDs")

        precondition(rules.requestPrompt(for: "samsung") != nil)
        precondition(rules.resolve(displayUUID: "samsung", profile: samsung, remember: false))
        precondition(rules.profiles["samsung"] == nil)
        precondition(rules.observe(["samsung"]).isEmpty, "Unremembered choices last for the current connection")
        _ = rules.observe([])
        precondition(rules.observe(["samsung"]) == [.prompt(displayUUID: "samsung")])
        precondition(rules.observe([]) == [.disconnected(displayUUID: "samsung")])
        precondition(rules.pending.isEmpty)
        precondition(!rules.resolve(displayUUID: "samsung", profile: samsung, remember: true), "Prompt resolved after unplug cannot save stale intent")

        var probe = DeskConnectionProbe()
        for i in 0..<100 {
            let prior = ["old": i]
            let replacement = ["new": i]
            precondition(probe.observe(prior) == .retry)
            precondition(probe.observe(nil) == .retry)
            precondition(probe.observe(prior) == .retry)
            precondition(probe.observe(replacement) == .retry)
            precondition(probe.observe(["new": i + 1]) == .retry)
            precondition(probe.observe(["new": i + 1]) == .accept)
            precondition(probe.observe([:]) == .retry)
            precondition(probe.observe([:]) == .accept)
        }
        for _ in 0..<7 { precondition(probe.observe(nil) == .retry) }
        precondition(probe.observe(nil) == .deferToWatchdog)
        precondition(probe.observe(["home": 5]) == .retry)
        precondition(probe.observe(["home": 5]) == .accept)
        print("PASS: unstable UUIDs, renumbered displays, bounded discovery and confirmed disconnects")

        var wake = DeskMonitorConnectionRules(profiles: ["home": keep, "office": samsung])
        _ = wake.observe(["home"])
        precondition(wake.observe(nil).isEmpty && wake.observe(["home"]).isEmpty)
        precondition(wake.observe(["office"]) == [.disconnected(displayUUID: "home"),
            .apply(displayUUID: "office", profile: samsung)], "Late display replacement after initial stale wake snapshot")
        precondition(wake.observe(["office"]).isEmpty, "Follow-up checks must preserve later manual choices")

        let original = Data(#"{"controlBrightness":false,"speakerUID":"office"}"#.utf8)
        let old = try JSONDecoder().decode(Profile.self, from: original)
        var pairing = DeskMonitorConnectionRules(profiles: ["screen": old])
        _ = pairing.observe(["screen"], followMacOSSelection: true)
        precondition(!pairing.rememberSpeaker("home", displays: ["screen"], live: ["other"]))
        precondition(!pairing.rememberSpeaker("home", displays: ["other"], live: ["home"]))
        precondition(pairing.rememberSpeaker("home", displays: ["screen"], live: ["home"]))
        let paired = try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(pairing.profiles["screen"]!))
        precondition(!paired.controlBrightness && paired.speakerUID == "home")
        for _ in 0..<100 {
            precondition(paired.availableSpeaker(in: ["office"]) == "office")
            precondition(paired.availableSpeaker(in: ["unknown"]) == nil)
            precondition(paired.availableSpeaker(in: ["home"]) == "home")
            precondition(paired.availableSpeaker(in: ["home", "office"]) == "home")
        }
        var third = paired
        third.prefer("third")
        precondition(third.availableSpeaker(in: ["home", "office"]) == nil)
        _ = pairing.observe(["screen", "second"])
        precondition(!pairing.rememberSpeaker("other", displays: ["screen", "second"], live: ["other"]))
        _ = pairing.observe(["screen"])
        _ = pairing.requestPrompt(for: "screen")
        precondition(!pairing.rememberSpeaker("other", displays: ["screen"], live: ["other"]))
        _ = pairing.resolve(displayUUID: "screen", profile: keep, remember: true)
        precondition(!pairing.rememberSpeaker("home", displays: ["screen"], live: ["home"]))
        print("PASS: migrate single saved endpoint, home/office swaps, pending, ambiguous and keep-current choices")

        let deskProfiles = ["left": paired, "right": Profile(controlBrightness: false, speakerUID: "other")]
        var desk = DeskMonitorConnectionRules(profiles: deskProfiles)
        _ = desk.observe(["left", "right"])
        precondition(!desk.rememberDeskSpeaker("unknown", displays: ["left","right"], live: ["unknown"]))
        precondition(desk.rememberDeskSpeaker("office", displays: ["left","right"], live: ["office","other"]))
        var returnToDesk = DeskMonitorConnectionRules(profiles: deskProfiles, deskSpeakers: desk.deskSpeakers)
        _ = returnToDesk.observe([])
        let returning = returnToDesk.observe(["right","left"])
        let selected = returning.compactMap { event -> String? in
            guard case .apply(_, let profile) = event else { return nil }
            return profile.speakerUID
        }
        precondition(selected == ["office"])
        precondition(returnToDesk.observe(["left","right"]).isEmpty)
        _ = returnToDesk.observe(["left"])
        precondition(returnToDesk.deskChoice == nil && returnToDesk.profiles["left"] == paired)
        returnToDesk.forget(displayUUID: "right")
        precondition(returnToDesk.deskSpeakers.isEmpty)
        print("PASS: exact multi-monitor preference, persistence, reconnect, duplicate and forget")

        var multiple = DeskMonitorConnectionRules(profiles: ["saved": samsung])
        precondition(multiple.observe(["new-b", "saved", "new-a"]) == [Event.prompt(displayUUID: "new-a"), .prompt(displayUUID: "new-b"), .apply(displayUUID: "saved", profile: samsung)], "Multiple monitors have deterministic independent opportunities")
        precondition(multiple.resolve(displayUUID: "new-a", profile: keep, remember: false))
        precondition(multiple.pending == ["new-b"])
        precondition(multiple.observe(["saved", "new-a"]) == [.disconnected(displayUUID: "new-b")])
        precondition(multiple.pending.isEmpty)
        multiple.forget(displayUUID: "saved")
        precondition(multiple.observe(["saved", "new-a"]).isEmpty, "Forget does not unexpectedly reopen or force a route mid-connection")
        _ = multiple.observe(["new-a"])
        precondition(multiple.observe(["saved", "new-a"]) == [.prompt(displayUUID: "saved")])
        print("Monitor connection checks passed: initial setup, per-UUID choices, prompt deduplication, nil discovery, disconnect cancellation, remembered/temporary choices, one-shot failed apply, explicit review and JSON reload.")
    }
}
