import Foundation

/// Resolve a display's own desktop without borrowing the Dock's active desktop.
/// `Main` is WindowServer's single shared display record when separate Spaces
/// are disabled. Explicit display lookups otherwise require an exact UUID.
enum DeskDisplaySpaceRules {
    static func currentNumber(display identifier: String?, activeSpaceID: UInt64,
                              managedDisplays: [[String: Any]]) -> Int? {
        func index(in display: [String: Any], spaceID: UInt64) -> Int? {
            guard let spaces = display["Spaces"] as? [[String: Any]],
                  let index = spaces.firstIndex(where: { ($0["ManagedSpaceID"] as? NSNumber)?.uint64Value == spaceID }) else { return nil }
            return index + 1
        }

        if let identifier {
            let exact = managedDisplays.first { ($0["Display Identifier"] as? String) == identifier }
            let shared = managedDisplays.count == 1 &&
                managedDisplays.first?["Display Identifier"] as? String == "Main" ? managedDisplays.first : nil
            guard let display = exact ?? shared,
                  let current = display["Current Space"] as? [String: Any],
                  let id = (current["ManagedSpaceID"] as? NSNumber)?.uint64Value else { return nil }
            return index(in: display, spaceID: id)
        }

        // Legacy callers without a screen explicitly request the global active
        // desktop. This path is never used as an explicit-display fallback.
        for display in managedDisplays {
            if let number = index(in: display, spaceID: activeSpaceID) { return number }
        }
        return nil
    }
}
