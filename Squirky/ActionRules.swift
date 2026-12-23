import Foundation

/// Links can be opened from a browser. Only expose interactive tools and
/// previews. Never take arguments, apply a layout, or capture a whole screen.
enum DeskActionRoute {
    static let links: Set<String> = [
        "palette", "automations", "next-ai", "open-xcode", "text", "region", "window",
        "library", "audio", "layouts", "tabs", "preferences", "snap", "connections",
        "pointer", "measure", "color", "projects", "workspaces", "ai-codex", "ai-claude", "ai-antigravity"
    ]
    static let aliases = ["settings": "preferences", "screenshots": "library", "screen-text": "text",
                          "ai-agents": "ai-agents", "palette": "palette", "next-ai": "next-ai", "open-xcode": "open-xcode",
                          "audio": "audio", "layouts": "layouts", "tabs": "tabs"]

    static func resolve(_ raw: String, presets: [String]) -> String? {
        let original = raw.lowercased()
        let link = original.hasPrefix("deskzones://") ? "squirky://" + original.dropFirst("deskzones://".count) : original
        guard link.hasPrefix("squirky://") else { return nil }
        let path = String(link.dropFirst("squirky://".count))
        if let old = aliases[path] { return old }
        for preset in presets where path == "workspace/" + preset || path == "action/workspace-" + preset {
            return "workspace-" + preset
        }
        guard path.hasPrefix("action/") else { return nil }
        let id = String(path.dropFirst(7))
        return links.contains(id) ? id : nil
    }
}

struct DeskSetup: Codable, Equatable {
    let displays: [String]
    let builtIn: Bool

    init?(ids: [String], builtIn: Bool) {
        guard !ids.contains(""), Set(ids).count == ids.count, builtIn || !ids.isEmpty else { return nil }
        displays = ids.sorted()
        self.builtIn = builtIn
    }
}

struct DeskPreviewRule: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var setup: DeskSetup
    var preset: String
    var enabled: Bool
}

struct DeskPreviewTrigger {
    private(set) var current: DeskSetup?
    private(set) var pending: DeskPreviewRule?

    mutating func observe(_ setup: DeskSetup?, rules: [DeskPreviewRule], paused: Bool) {
        guard let setup else { pending = nil; return }
        guard !paused else { current = setup; pending = nil; return }
        guard setup != current else { return }
        let initial = current == nil
        current = setup
        let matches = rules.filter { $0.enabled && $0.setup == setup }
        pending = !initial && matches.count == 1 ? matches[0] : nil
    }

    mutating func consume(live: DeskSetup?, rules: [DeskPreviewRule], paused: Bool) -> String? {
        defer { pending = nil }
        guard let pending, live == current, live == pending.setup, !paused,
              rules.filter({ $0.enabled && $0.setup == live }) == [pending] else { return nil }
        return "workspace-" + pending.preset
    }

    mutating func cancel() { pending = nil }
}
