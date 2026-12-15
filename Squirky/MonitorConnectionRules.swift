import Foundation

/// Only user choices are persisted. UUIDs identify displays across connections;
/// audio uses CoreAudio UIDs, never transient display/audio device numbers.
struct DeskMonitorConnectionProfile: Codable, Equatable {
    var controlBrightness: Bool
    /// nil means leave the user's current macOS speaker selection alone.
    var speakerUID: String?
    // The same display UUID can be presented by multiple docks. Only keep
    // previously selected endpoints for this display, never match by name.
    var alternateSpeakerUIDs: [String]? = nil

    func availableSpeaker(in live: Set<String>) -> String? {
        guard let speakerUID else { return nil }
        if live.contains(speakerUID) { return speakerUID }
        let matches = live.intersection(alternateSpeakerUIDs ?? [])
        return matches.count == 1 ? matches.first : nil
    }

    mutating func prefer(_ uid: String) {
        let previous = [speakerUID].compactMap { $0 } + (alternateSpeakerUIDs ?? [])
        alternateSpeakerUIDs = Array(previous.filter { !$0.isEmpty && $0 != uid }.prefix(8))
        speakerUID = uid
    }
}

/// A connection opportunity is consumed when emitted, not after successful I/O.
/// Repeated wake, work-area or device-readiness notifications cannot repeatedly
/// present prompts or force a saved speaker route over a later manual choice.
struct DeskMonitorConnectionRules {
    enum Event: Equatable {
        case prompt(displayUUID: String)
        case apply(displayUUID: String, profile: DeskMonitorConnectionProfile)
        case disconnected(displayUUID: String)
    }

    private(set) var profiles: [String: DeskMonitorConnectionProfile]
    private(set) var connected: Set<String> = []
    private(set) var pending: Set<String> = []
    private var hasObservedDisplays = false
    private(set) var deskSpeakers: [String: String] = [:]
    private var deskKey: String { connected.sorted().joined(separator: "|") }

    var deskChoice: (display: String, speaker: String)? {
        guard connected.count > 1, let uid = deskSpeakers[deskKey],
              let display = speakerOwner(uid) else { return nil }
        return (display, uid)
    }

    private func speakerOwner(_ uid: String) -> String? {
        let matches = connected.filter { profiles[$0]?.availableSpeaker(in: [uid]) == uid }
        return matches.count == 1 ? matches.first : nil
    }

    mutating func rememberDeskSpeaker(_ uid: String, displays: Set<String>, live: Set<String>) -> Bool {
        guard displays.count > 1, displays == connected, live.contains(uid), !uid.isEmpty,
              pending.isEmpty, speakerOwner(uid) != nil else { return false }
        deskSpeakers[deskKey] = uid
        return true
    }

    init(profiles: [String: DeskMonitorConnectionProfile] = [:], deskSpeakers: [String: String] = [:]) {
        self.deskSpeakers = deskSpeakers
        self.profiles = profiles
    }

    /// Only a confirmed, explicit display-audio choice can update a profile.
    /// With multiple monitors, require the per-display settings picker.
    mutating func rememberSpeaker(_ uid: String, displays: Set<String>, live: Set<String>) -> Bool {
        guard !uid.isEmpty, live.contains(uid), displays.count == 1, displays == connected,
              let id = displays.first, !pending.contains(id),
              var profile = profiles[id], profile.speakerUID != nil,
              profile.speakerUID != uid else { return false }
        profile.prefer(uid)
        profiles[id] = profile
        return true
    }

    /// HAL can keep an HDMI/DP output alive after its video display has left.
    /// Use only a settled desktop and exact speaker pairings. Leave unpaired
    /// devices visible during setup, including a dock that changed its UUID.
    func detachedVideoOutput(_ uid: String) -> Bool {
        guard hasObservedDisplays else { return false }
        if connected.isEmpty { return true }
        if connected.contains(where: { profiles[$0] == nil || pending.contains($0) }) { return false }
        let owners = profiles.filter { $0.value.availableSpeaker(in: [uid]) == uid }.keys
        return !owners.isEmpty && connected.isDisjoint(with: owners)
    }

    /// The initial valid snapshot counts as a connection opportunity. A caller
    /// must pass nil while display identity discovery is incomplete; absence of
    /// UUIDs during such a transition does not prove physical disconnection.
    mutating func observe(_ externalUUIDs: Set<String>?, followMacOSSelection: Bool = false) -> [Event] {
        guard let externalUUIDs else { return [] }
        let preserveLaunchRoute = !hasObservedDisplays && followMacOSSelection
        hasObservedDisplays = true
        let next = Set(externalUUIDs.filter { !$0.isEmpty })
        let removed = connected.subtracting(next).sorted()
        let added = next.subtracting(connected).sorted()
        connected = next
        pending.subtract(removed)
        var events = removed.map { Event.disconnected(displayUUID: $0) }
        for uuid in added {
            if var profile = profiles[uuid] {
                // Opening Squirky with an attached display isn't a cable connection.
                // Retain its speaker mapping for apps that select the virtual output.
                if preserveLaunchRoute { profile.speakerUID = nil }
                events.append(.apply(displayUUID: uuid, profile: profile))
            } else {
                pending.insert(uuid)
                events.append(.prompt(displayUUID: uuid))
            }
        }
        if !preserveLaunchRoute, !added.isEmpty, let choice = deskChoice {
            events = events.map { event in
                guard case .apply(let id, var profile) = event else { return event }
                profile.speakerUID = id == choice.display ? choice.speaker : nil
                profile.alternateSpeakerUIDs = nil
                return .apply(displayUUID: id, profile: profile)
            }
            if !added.contains(choice.display) {
                events.append(.apply(displayUUID: choice.display, profile: .init(controlBrightness: profiles[choice.display]?.controlBrightness ?? false, speakerUID: choice.speaker)))
            }
        }
        return events
    }

    /// Resolving, cancelling or closing a prompt is terminal for this connection.
    /// The caller represents "Keep current setup" as false/nil. Remembering that
    /// choice therefore suppresses future prompts without changing any route.
    @discardableResult
    mutating func resolve(displayUUID: String, profile: DeskMonitorConnectionProfile,
                          remember: Bool) -> Bool {
        guard connected.contains(displayUUID), pending.remove(displayUUID) != nil else { return false }
        if remember { profiles[displayUUID] = profile }
        else { profiles.removeValue(forKey: displayUUID) }
        if connected.count > 1 {
            if remember, let uid = profile.speakerUID { deskSpeakers[deskKey] = uid }
            else if deskChoice == nil { deskSpeakers.removeValue(forKey: deskKey) }
        }
        return true
    }

    /// Explicit settings review can reopen a handled opportunity; passive
    /// notifications cannot. Duplicate queued or open reviews are rejected.
    mutating func requestPrompt(for displayUUID: String) -> Event? {
        guard connected.contains(displayUUID), pending.insert(displayUUID).inserted else { return nil }
        return .prompt(displayUUID: displayUUID)
    }

    /// Closing a setup/review window consumes only this prompt opportunity.
    /// It cannot silently forget an existing profile or change routing intent.
    @discardableResult
    mutating func dismiss(displayUUID: String) -> Bool {
        pending.remove(displayUUID) != nil
    }

    mutating func forget(displayUUID: String) {
        deskSpeakers = deskSpeakers.filter { !$0.key.components(separatedBy: "|").contains(displayUUID) }
        profiles.removeValue(forKey: displayUUID)
    }
}

/// Sample on a fixed cadence even during a burst of AppKit notifications.
/// An empty external set is valid, missing identities are not.
struct DeskConnectionProbe {
    enum Decision { case retry, accept, deferToWatchdog }
    private var previous: [String: Int]?
    private var attempts = 0

    mutating func observe(_ snapshot: [String: Int]?) -> Decision {
        attempts += 1
        if let snapshot, snapshot == previous {
            self = Self()
            return .accept
        }
        previous = snapshot
        if attempts >= 8 {
            self = Self()
            return .deferToWatchdog
        }
        return .retry
    }
}
