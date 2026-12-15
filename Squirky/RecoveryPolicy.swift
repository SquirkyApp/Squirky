import Foundation

/// Count only interrupted startups. An ordinary long-running app quit, OS update
/// or a single force quit must not silently change the user's settings.
struct DeskLaunchGuard {
    let defaults: UserDefaults
    private static let key = "Squirky.UnfinishedStarts"
    func begin(at now: Date) -> Bool {
        let recent = (defaults.array(forKey: Self.key) as? [Date] ?? []).filter {
            (0..<180).contains(now.timeIntervalSince($0))
        }
        defaults.set(Array((recent + [now]).suffix(3)), forKey: Self.key)
        return recent.count >= 2
    }

    func ready() { defaults.removeObject(forKey: Self.key) }
}

/// An allowlist, never a copy of the app's logs, device IDs or preferences.
struct DeskSupportReport: Encodable {
    let version: String
    let build: String
    let system: String
    let screens: Int
    let accessible: Bool
    let screenRecording: Bool
    let paused: Bool
    let safeMode: Bool
    let tabGroups: Int?
    let reservationFailures: Int?
    let managedAudioInstalled: Bool
    let managedAudioConnected: Bool

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
