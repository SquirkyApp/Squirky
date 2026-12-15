import Foundation
import CoreGraphics
import CryptoKit

enum DeskWorkspacePreset: String, CaseIterable, Codable {
    case aiDev = "ai-dev", research, meetings
    case design, prepress, support, projects, management
    var title: String {
        switch self {
        case .aiDev: return "AI Dev"
        case .research: return "Research"
        case .meetings: return "Meetings"
        case .design: return "Design"
        case .prepress: return "Prepress"
        case .support: return "Customer Service"
        case .projects: return "Project Management"
        case .management: return "Management"
        }
    }

    var suggestion: String {
        switch self {
        case .aiDev: return "Open a coding tool, a terminal and a browser."
        case .research: return "Open a browser, your notes and a PDF or reference manager."
        case .meetings: return "Open your meeting app, your notes and a browser."
        case .design: return "Open Illustrator or another design app, Finder and a reference browser."
        case .prepress: return "Open a PDF, your production browser and Finder."
        case .support: return "Open your inbox, team chat and a browser for orders."
        case .projects: return "Open your project board in a browser, team chat and a calendar."
        case .management: return "Open a dashboard in your browser, your inbox and a calendar."
        }
    }
}

struct DeskWorkspaceDisplay: Equatable {
    let id: String
    let name: String
    let frame: CGRect
}

struct DeskWorkspaceWindow: Equatable {
    let id: UInt32
    let bundleID: String
    let app: String
    let title: String
    let frame: CGRect
}

struct DeskWorkspacePlacement: Equatable {
    let window: DeskWorkspaceWindow
    let display: DeskWorkspaceDisplay
    let target: CGRect
}

struct DeskWorkspacePlan: Equatable {
    let placements: [DeskWorkspacePlacement]
    let notes: [String]
}

struct DeskSavedWorkspace: Codable {
    fileprivate struct Entry: Codable {
        let bundleID: String
        let app: String
        let titleDigest: String?
        let requiresTitleMatch: Bool?
        let displayID: String
        let displayName: String
        let relativeFrame: CGRect
    }
    fileprivate let version: Int
    fileprivate let salt: UUID
    fileprivate let entries: [Entry]
}

enum DeskWorkspacePlanner {
    private static func usable(_ frame: CGRect) -> Bool {
        !frame.isNull && !frame.isInfinite && frame.origin.x.isFinite && frame.origin.y.isFinite
            && frame.size.width.isFinite && frame.size.height.isFinite && frame.size.width > 0 && frame.size.height > 0
    }

    fileprivate static func available(_ displays: [DeskWorkspaceDisplay]) -> [DeskWorkspaceDisplay] {
        let groups = Dictionary(grouping: displays, by: \.id)
        return displays.filter { !$0.id.isEmpty && groups[$0.id]?.count == 1 && usable($0.frame) }.sorted {
            let a = $0.frame.width * $0.frame.height, b = $1.frame.width * $1.frame.height
            return a == b ? $0.id < $1.id : a > b
        }
    }

    private static func digest(_ title: String, salt: UUID) -> String? {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        guard !text.isEmpty else { return nil }
        return Data(SHA256.hash(data: Data((salt.uuidString + text).utf8))).base64EncodedString()
    }

    fileprivate static func bounded(_ frame: CGRect, inside screen: CGRect) -> CGRect {
        let w = min(screen.width, frame.width), h = min(screen.height, frame.height)
        return CGRect(x: min(max(screen.minX, frame.minX), screen.maxX - w),
                      y: min(max(screen.minY, frame.minY), screen.maxY - h), width: w, height: h)
    }

    fileprivate static func scaled(_ unit: CGRect, on screen: CGRect) -> CGRect {
        let left = (screen.minX + unit.minX * screen.width).rounded()
        let top = (screen.minY + unit.minY * screen.height).rounded()
        let right = (screen.minX + unit.maxX * screen.width).rounded()
        let bottom = (screen.minY + unit.maxY * screen.height).rounded()
        return CGRect(x: left, y: top, width: max(1, right - left), height: max(1, bottom - top))
    }

    static func capture(displays: [DeskWorkspaceDisplay], windows: [DeskWorkspaceWindow],
                        allWindows: [DeskWorkspaceWindow]? = nil) -> DeskSavedWorkspace? {
        let screens = available(displays)
        let salt = UUID()
        let inventory = Dictionary(grouping: allWindows ?? windows, by: \.bundleID)
        let titleCounts = inventory.mapValues { siblings in
            Dictionary(grouping: siblings.compactMap { digest($0.title, salt: salt) }, by: { $0 }).mapValues(\.count)
        }
        let entries: [DeskSavedWorkspace.Entry] = windows.sorted { $0.id < $1.id }.compactMap { window in
            guard !window.bundleID.isEmpty, usable(window.frame) else { return nil }
            var best: DeskWorkspaceDisplay?
            var largest: CGFloat = 0
            for display in screens {
                let area = window.frame.intersection(display.frame)
                if !area.isNull && area.width * area.height > largest {
                    best = display
                    largest = area.width * area.height
                }
            }
            guard let display = best else { return nil }
            let f = bounded(window.frame, inside: display.frame), d = display.frame
            let relative = CGRect(x: (f.minX - d.minX) / d.width, y: (f.minY - d.minY) / d.height,
                                  width: f.width / d.width, height: f.height / d.height)
            // Two identically titled windows at save time remain ambiguous even if one later closes.
            let key = digest(window.title, salt: salt).flatMap { key in
                titleCounts[window.bundleID]?[key] == 1 ? key : nil
            }
            return DeskSavedWorkspace.Entry(bundleID: window.bundleID, app: window.app,
                                            titleDigest: key,
                                            requiresTitleMatch: (inventory[window.bundleID]?.count ?? 0) > 1,
                                            displayID: display.id, displayName: display.name, relativeFrame: relative)
        }
        guard !entries.isEmpty, entries.count == windows.count else { return nil }
        return DeskSavedWorkspace(version: 1, salt: salt, entries: entries)
    }

    static func plan(_ preset: DeskWorkspacePreset, saved: DeskSavedWorkspace?,
                     displays: [DeskWorkspaceDisplay], windows: [DeskWorkspaceWindow]) -> DeskWorkspacePlan {
        let screens = available(displays)
        guard !screens.isEmpty else { return DeskWorkspacePlan(placements: [], notes: ["No connected display is available."]) }
        let live = windows.filter { !$0.bundleID.isEmpty && usable($0.frame) }
        guard let saved else { return starter(preset, screens: screens, windows: live) }
        guard saved.version == 1 else {
            return DeskWorkspacePlan(placements: [], notes: ["This arrangement was saved by an unsupported version of Squirky."])
        }
        let byDisplay = Dictionary(uniqueKeysWithValues: screens.map { ($0.id, $0) })
        let byApp = Dictionary(grouping: live, by: \.bundleID)
        let savedByApp = Dictionary(grouping: saved.entries, by: \.bundleID)
        var placements = [DeskWorkspacePlacement]()
        var notes = [String]()
        for entry in saved.entries {
            guard let display = byDisplay[entry.displayID] else {
                notes.append("\(entry.app) will stay in place. Its saved display, \(entry.displayName), is disconnected.")
                continue
            }
            guard usable(entry.relativeFrame) else {
                notes.append("\(entry.app) has an invalid saved position.")
                continue
            }
            let candidates = byApp[entry.bundleID] ?? []
            let savedSiblings = savedByApp[entry.bundleID] ?? []
            let window: DeskWorkspaceWindow?
            if entry.requiresTitleMatch != true && savedSiblings.count == 1 && candidates.count == 1 {
                window = candidates.first
            } else if let key = entry.titleDigest, savedSiblings.filter({ $0.titleDigest == key }).count == 1 {
                let matches = candidates.filter { digest($0.title, salt: saved.salt) == key }
                window = matches.count == 1 ? matches.first : nil
            } else {
                window = nil
            }
            guard let window else {
                notes.append(candidates.isEmpty ? "\(entry.app) has no open window available." :
                             "A saved \(entry.app) window could not be uniquely identified and will be skipped.")
                continue
            }
            let target = bounded(scaled(entry.relativeFrame, on: display.frame), inside: display.frame)
            placements.append(DeskWorkspacePlacement(window: window, display: display, target: target))
        }
        return DeskWorkspacePlan(placements: placements, notes: Array(Set(notes)).sorted())
    }

    private static let mail = ["com.apple.mail", "com.microsoft.outlook"]
    private static let chat = ["com.microsoft.teams2", "com.microsoft.teams", "com.tinyspeck.slackmacgap", "com.apple.mobilesms"]
    private static let calendar = ["com.apple.ical", "com.flexibits.fantastical2.mac"]
    private static let browser = ["com.apple.safari", "com.google.chrome", "com.microsoft.edgemac", "org.mozilla.firefox", "company.thebrowser.browser", "app.zen-browser.zen"]
    private static let writing = ["com.apple.notes", "com.microsoft.onenote.mac", "md.obsidian", "notion.id", "com.apple.iwork.pages", "com.apple.textedit"]
    private static let terminal = ["com.googlecode.iterm2", "com.mitchellh.ghostty", "com.apple.terminal", "dev.warp.warp-stable"]

    private static func starter(_ preset: DeskWorkspacePreset, screens: [DeskWorkspaceDisplay],
                                windows: [DeskWorkspaceWindow]) -> DeskWorkspacePlan {
        let roles: [[String]]
        switch preset {
        case .aiDev:
            roles = [["com.openai.codex", "com.microsoft.vscode", "com.todesktop.230313mzl4w4u92", "com.google.antigravity", "com.anthropic.claudefordesktop", "com.apple.dt.xcode"], terminal, browser]
        case .research:
            roles = [browser, writing, ["com.apple.preview", "org.zotero.zotero", "com.adobe.reader"]]
        case .design:
            roles = [["com.adobe.illustrator", "com.adobe.photoshop", "com.figma.desktop", "com.seriflabs.affinitydesigner2"], ["com.apple.finder"], browser]
        case .prepress:
            roles = [["com.adobe.acrobat.pro", "com.adobe.reader", "com.apple.preview"], browser, ["com.apple.finder"]]
        case .support:
            roles = [mail, chat, browser]
        case .projects:
            roles = [browser, chat, calendar]
        case .management:
            roles = [browser, mail, calendar]
        case .meetings:
            roles = [["com.microsoft.teams2", "com.microsoft.teams", "us.zoom.xos", "com.cisco.webex2", "com.apple.facetime"], writing, browser]
        }
        let grouped = Dictionary(grouping: windows) { $0.bundleID.lowercased() }
        var chosen: [DeskWorkspaceWindow] = []
        var notes = ["Suggested positions for open apps. Save your arrangement to personalize this workspace."]
        for role in roles {
            for id in role {
                guard let candidates = grouped[id] else { continue }
                if candidates.count == 1 {
                    chosen.append(candidates[0])
                    break
                }
                notes.append("\(candidates[0].app) has multiple windows. Save your arrangement to place them individually.")
            }
        }
        if chosen.isEmpty { notes.append("No matching apps have an available window.") }
        let full = CGRect(x: 0, y: 0, width: 1, height: 1)
        let placements = chosen.enumerated().map { index, window -> DeskWorkspacePlacement in
            let display: DeskWorkspaceDisplay, unit: CGRect
            if screens.count >= chosen.count {
                display = screens[index]
                unit = full
            } else if screens.count > 1 {
                display = index == 0 ? screens[0] : screens[1]
                unit = index == 0 ? full : CGRect(x: 0, y: Double(index - 1) / 2, width: 1, height: 0.5)
            } else {
                display = screens[0]
                let sideHeight = 1 / CGFloat(chosen.count - 1)
                unit = index == 0 ? CGRect(x: 0, y: 0, width: 0.62, height: 1) :
                    CGRect(x: 0.62, y: CGFloat(index - 1) * sideHeight, width: 0.38, height: sideHeight)
            }
            let target = bounded(scaled(unit, on: display.frame), inside: display.frame)
            return DeskWorkspacePlacement(window: window, display: display, target: target)
        }
        return DeskWorkspacePlan(placements: placements, notes: notes)
    }
}

/// A team file carries only application identifiers and proportional rectangles.
/// Neither the private saved layout nor local display identities cross this boundary.
struct DeskTeamTemplate: Codable {
    static let maxBytes = 65_536

    private struct Item: Codable {
        let bundleID: String
        let screen: Int
        let x, y, width, height: Double
    }
    private let version: Int
    private let items: [Item]

    enum Failure: LocalizedError {
        case invalid, duplicate
        var errorDescription: String? {
            switch self {
            case .invalid: return "Choose a valid Squirky template with 1–48 apps and a file size up to 64 KB."
            case .duplicate: return "Shared templates support one window per app. Save a local arrangement to place multiple windows from one app."
            }
        }
    }

    private func validate() throws {
        guard version == 1, (1...48).contains(items.count) else { throw Failure.invalid }
        var seen = Set<String>()
        for item in items {
            guard !item.bundleID.isEmpty, item.bundleID.utf8.count <= 255,
                  item.bundleID.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                      || (48...57).contains($0) || [45, 46].contains($0) }),
                  (0..<16).contains(item.screen), item.x >= 0, item.y >= 0,
                  item.width > 0, item.height > 0, item.x + item.width <= 1.000001,
                  item.y + item.height <= 1.000001 else { throw Failure.invalid }
            guard seen.insert(item.bundleID.lowercased()).inserted else { throw Failure.duplicate }
        }
    }

    static func read(_ data: Data) throws -> Self {
        guard data.count <= maxBytes,
              let template = try? JSONDecoder().decode(Self.self, from: data) else { throw Failure.invalid }
        try template.validate()
        return template
    }

    static func export(_ plan: DeskWorkspacePlan, displays: [DeskWorkspaceDisplay]) throws -> Data {
        let screens = DeskWorkspacePlanner.available(displays)
        let entries = try plan.placements.map { move -> Item in
            guard let index = screens.firstIndex(of: move.display) else { throw Failure.invalid }
            let frame = move.display.frame
            return Item(bundleID: move.window.bundleID, screen: index,
                        x: (move.target.minX - frame.minX) / frame.width,
                        y: (move.target.minY - frame.minY) / frame.height,
                        width: move.target.width / frame.width, height: move.target.height / frame.height)
        }
        let template = Self(version: 1, items: entries)
        try template.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(template)
        guard data.count <= maxBytes else { throw Failure.invalid }
        return data
    }

    func preview(displays: [DeskWorkspaceDisplay], windows: [DeskWorkspaceWindow]) -> DeskWorkspacePlan {
        let screens = DeskWorkspacePlanner.available(displays)
        let byApp = Dictionary(grouping: windows, by: { $0.bundleID.lowercased() })
        var moves = [DeskWorkspacePlacement]()
        var notes = ["Screens are matched by usable area, largest first. Only open apps with one eligible window can move."]
        for item in items {
            guard screens.indices.contains(item.screen) else {
                notes.append("\(item.bundleID) needs display \(item.screen + 1), which is unavailable.")
                continue
            }
            let matches = byApp[item.bundleID.lowercased()] ?? []
            guard matches.count == 1, let window = matches.first else {
                notes.append("\(item.bundleID) has \(matches.count) eligible windows. Open exactly one and refresh.")
                continue
            }
            let screen = screens[item.screen]
            let frame = CGRect(x: item.x, y: item.y, width: item.width, height: item.height)
            let target = DeskWorkspacePlanner.bounded(DeskWorkspacePlanner.scaled(frame, on: screen.frame), inside: screen.frame)
            guard target.width >= 80, target.height >= 60 else {
                notes.append("\(window.app) would be too small on this display and will be skipped.")
                continue
            }
            moves.append(.init(window: window, display: screen, target: target))
        }
        return .init(placements: moves, notes: notes)
    }
}
