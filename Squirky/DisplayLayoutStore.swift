import Foundation

/// Persistent display UUIDs and layout IDs survive reconnects and preset renames.
struct DeskDisplayLayoutStore: Codable {
    struct Choice: Codable {
        var layoutID: String
        var desktops: [String: String] = [:]
    }
    var version = 1
    var displays: [String: Choice] = [:]

    func layout(display: String, space: Int, perDesktop: Bool, validIDs: Set<String>) -> String? {
        guard let choice = displays[display] else { return nil }
        if perDesktop, let override = choice.desktops[String(space)], validIDs.contains(override) { return override }
        return validIDs.contains(choice.layoutID) ? choice.layoutID : nil
    }

    mutating func set(display: String, space: Int, layoutID: String, perDesktop: Bool) {
        var choice = displays[display] ?? Choice(layoutID: layoutID)
        choice.layoutID = layoutID
        if perDesktop { choice.desktops[String(space)] = layoutID }
        displays[display] = choice
    }
}

/// A Core Graphics display number is valid only for the current configuration.
/// Return a destination only when one connected screen has the saved identity.
enum DeskRememberedDisplay {
    static func screenNumber(uuid: String?, connected: [Int: String]) -> Int? {
        guard let uuid else { return nil }
        let matches = connected.filter { $0.value.caseInsensitiveCompare(uuid) == .orderedSame }
        return matches.count == 1 ? matches.first?.key : nil
    }
}
