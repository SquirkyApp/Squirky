import Foundation

/// Last observed identities are only for scheduling. Every AX operation still
/// checks the current OS grant, including after delayed background work.
struct WindowAccessChanges {
    struct Change {
        var added: [pid_t: String]
        var removed: Set<pid_t>
        var keyboardChanged: Bool
        var needsRecovery: Bool { !added.isEmpty || !removed.isEmpty || keyboardChanged }
    }

    private var known = [pid_t: String]()
    private var broad: Bool?

    mutating func update(allowed: [pid_t: String], systemWide: Bool) -> Change {
        defer { known = allowed; broad = systemWide }
        let added = allowed.filter { known[$0.key] != $0.value }
        let removed = Set(known.keys.filter { known[$0] != allowed[$0] })
        return Change(added: added, removed: removed, keyboardChanged: broad.map { $0 != systemWide } ?? false)
    }
}
