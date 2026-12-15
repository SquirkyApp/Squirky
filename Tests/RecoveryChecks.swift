import Foundation

@main struct Checks {
    static func main() throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let guardrail = DeskLaunchGuard(defaults: defaults)
        let date = Date()
        precondition(!guardrail.begin(at: date))
        precondition(!guardrail.begin(at: date.addingTimeInterval(40)))
        precondition(guardrail.begin(at: date.addingTimeInterval(60)))
        guardrail.ready()
        precondition(!guardrail.begin(at: date.addingTimeInterval(70)))
        precondition(!guardrail.begin(at: date.addingTimeInterval(80)))
        precondition(!guardrail.begin(at: date.addingTimeInterval(300)))
        let report = DeskSupportReport(version: "1", build: "3", system: "15", screens: 2,
            accessible: true, screenRecording: false, paused: true, safeMode: true,
            tabGroups: 3, reservationFailures: 0, managedAudioInstalled: true, managedAudioConnected: false)
        let data = try JSONSerialization.jsonObject(with: report.data()) as! [String: Any]
        precondition(Set(data.keys) == ["version","build","system","screens","accessible","screenRecording",
            "paused","safeMode","tabGroups","reservationFailures","managedAudioInstalled","managedAudioConnected"])
        print("Launch recovery and support report allowlist passed")
    }
}
