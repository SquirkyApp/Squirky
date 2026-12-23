import AppKit
import ApplicationServices

/// Missing keys mean "no badge" only when the app is not in `unavailable`.
/// Badges belong to the application, not an individual window or conversation.
struct DockBadgeSnapshot {
    let values: [String: String]
    let unavailable: Set<String>
}

enum DeskDockBadgeValue: Equatable {
    case text(String)
    case none
    case unavailable

    static func decode(error: AXError, value: AnyObject?) -> DeskDockBadgeValue {
        if error == .noValue { return .none }
        guard error == .success else { return .unavailable }
        guard let value else { return .none }
        guard let text = value as? String else { return .unavailable }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .none : .text(text)
    }
}

/// Own and call this object on one serial utility queue, never on the main queue.
/// It does not create a timer or request permissions. The caller owns opt-in polling.
final class DeskDockBadgeReader {
    private let statusAttribute = "AXStatusLabel" as CFString
    private var dockPID: pid_t?
    private var tiles: [String: AXUIElement] = [:]
    private var nextDiscovery: TimeInterval = 0
    private var lastRequested = Set<String>()
    private let callTimeout: Float = 0.05
    private let sweepBudget: TimeInterval = 0.35
    private let discoveryInterval: TimeInterval = 5

    func reset() {
        dockPID = nil
        tiles.removeAll()
        nextDiscovery = 0
        lastRequested.removeAll()
    }

    func read(bundleIDs: Set<String>) -> DockBadgeSnapshot {
        guard !bundleIDs.isEmpty else {
            reset()
            return DockBadgeSnapshot(values: [:], unavailable: [])
        }
        guard WindowAccess.allows("com.apple.dock"),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
                .first(where: { !$0.isTerminated }) else {
            reset()
            return DockBadgeSnapshot(values: [:], unavailable: bundleIDs)
        }
        if dockPID != dock.processIdentifier {
            reset()
            dockPID = dock.processIdentifier
        }
        tiles = tiles.filter { bundleIDs.contains($0.key) }
        if !bundleIDs.isSubset(of: lastRequested) { nextDiscovery = 0 }
        lastRequested = bundleIDs

        let deadline = ProcessInfo.processInfo.systemUptime + sweepBudget
        var values: [String: String] = [:]
        var unavailable = Set<String>()
        var unresolved = bundleIDs

        for bundleID in bundleIDs.sorted() {
            guard let tile = tiles[bundleID] else { continue }
            let result = readBadge(tile, before: deadline)
            switch result {
            case .text(let text):
                values[bundleID] = text
                unresolved.remove(bundleID)
            case .none:
                unresolved.remove(bundleID)
            case .unavailable:
                // An invalid reference may mean the Dock recreated its tiles.
                // Remove it, but rate-limit rediscovery rather than tight-looping.
                tiles.removeValue(forKey: bundleID)
            }
        }

        let now = ProcessInfo.processInfo.systemUptime
        if !unresolved.isEmpty, now >= nextDiscovery, now < deadline {
            nextDiscovery = now + discoveryInterval
            let found = discoverTiles(pid: dock.processIdentifier, matching: unresolved, before: deadline)
            for (bundleID, tile) in found {
                tiles[bundleID] = tile
                switch readBadge(tile, before: deadline) {
                case .text(let text):
                    values[bundleID] = text
                    unresolved.remove(bundleID)
                case .none:
                    unresolved.remove(bundleID)
                case .unavailable:
                    break
                }
            }
        }
        unavailable.formUnion(unresolved)
        return DockBadgeSnapshot(values: values, unavailable: unavailable)
    }

    private func readBadge(_ tile: AXUIElement, before deadline: TimeInterval) -> DeskDockBadgeValue {
        var value: CFTypeRef?
        let result = copy(tile, attribute: statusAttribute, value: &value, before: deadline)
        return DeskDockBadgeValue.decode(error: result, value: value)
    }

    /// Bounded breadth-first traversal, independent of localized Dock item names.
    /// The app's bundle ID is resolved from its tile URL; titles are not identities.
    private func discoverTiles(pid: pid_t, matching bundleIDs: Set<String>, before deadline: TimeInterval) -> [String: AXUIElement] {
        let root = AXUIElementCreateApplication(pid)
        var queue: [(AXUIElement, Int)] = [(root, 0)]
        var cursor = 0
        var found: [String: AXUIElement] = [:]
        while cursor < queue.count, cursor < 180, ProcessInfo.processInfo.systemUptime < deadline {
            let (element, depth) = queue[cursor]
            cursor += 1
            var role: CFTypeRef?
            let roleResult = copy(element, attribute: kAXRoleAttribute as CFString, value: &role, before: deadline)
            if roleResult == .success, role as? String == "AXDockItem" {
                var urlValue: CFTypeRef?
                if copy(element, attribute: kAXURLAttribute as CFString, value: &urlValue, before: deadline) == .success,
                   let url = urlValue as? URL, url.isFileURL,
                   let identity = Bundle(url: url)?.bundleIdentifier,
                   bundleIDs.contains(identity) {
                    found[identity] = element
                    if found.count == bundleIDs.count { break }
                }
            }
            guard depth < 5 else { continue }
            var children: CFTypeRef?
            if copy(element, attribute: kAXChildrenAttribute as CFString, value: &children, before: deadline) == .success,
               let elements = children as? [AXUIElement] {
                let capacity = max(0, 180 - queue.count)
                queue.append(contentsOf: elements.prefix(capacity).map { ($0, depth + 1) })
            }
        }
        return found
    }

    private func copy(_ element: AXUIElement, attribute: CFString, value: inout CFTypeRef?, before deadline: TimeInterval) -> AXError {
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0 else { return .cannotComplete }
        AXUIElementSetMessagingTimeout(element, min(callTimeout, Float(remaining)))
        return AXUIElementCopyAttributeValue(element, attribute, &value)
    }
}
