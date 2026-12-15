import Foundation
import CoreGraphics

@main struct WorkspacePlanChecks {
    static let laptop = DeskWorkspaceDisplay(id: "internal", name: "MacBook",
                                             frame: CGRect(x: 0, y: 24, width: 1600, height: 1000))
    static let monitor = DeskWorkspaceDisplay(id: "external-A", name: "Samsung",
                                              frame: CGRect(x: -2000, y: -80, width: 2000, height: 1200))
    static func window(_ id: UInt32, _ bundle: String, _ title: String, _ frame: CGRect? = nil) -> DeskWorkspaceWindow {
        DeskWorkspaceWindow(id: id, bundleID: bundle, app: bundle, title: title, frame: frame ?? laptop.frame)
    }

    static func main() throws {
        let left = CGRect(x: -1800, y: 40, width: 1000, height: 600)
        let right = CGRect(x: -1000, y: 160, width: 1000, height: 600)
        let a = window(1, "editor", "Private document A", left)
        let b = window(2, "editor", "Private document B", right)
        let c = window(3, "browser", "Confidential site", laptop.frame)
        let original = [a, b, c]
        let displays = [monitor, laptop]
        let saved = DeskWorkspacePlanner.capture(displays: displays, windows: original)!
        let bytes = try JSONEncoder().encode(saved)
        let json = String(decoding: bytes, as: UTF8.self)
        precondition(!original.contains { json.contains($0.title) }, "Window titles must remain local to live UI")
        let restored = try JSONDecoder().decode(DeskSavedWorkspace.self, from: bytes)
        let movedMonitor = DeskWorkspaceDisplay(id: monitor.id, name: "Renamed",
                                               frame: CGRect(x: 500, y: -900, width: 1000, height: 600))
        let live = [window(44, "browser", "Next site"), window(33, "editor", b.title), window(22, "editor", a.title)]
        func plan(_ screens: [DeskWorkspaceDisplay], _ windows: [DeskWorkspaceWindow]) -> DeskWorkspacePlan {
            DeskWorkspacePlanner.plan(.aiDev, saved: restored, displays: screens, windows: windows)
        }
        let result = plan([laptop, movedMonitor], live)
        precondition(result.notes.isEmpty && result.placements.map(\.window.id) == [22, 33, 44])
        precondition(result.placements.map(\.target) == [CGRect(x: 600, y: -840, width: 500, height: 300),
                                                         CGRect(x: 1000, y: -780, width: 500, height: 300), laptop.frame])
        precondition(plan([movedMonitor, laptop], live.reversed()) == result)
        let unplug = plan([laptop], live)
        precondition(unplug.placements.map(\.window.id) == [44] && unplug.notes.contains { $0.contains("disconnected") })
        precondition(plan([laptop, laptop], live).placements.isEmpty, "Do not address displays by ambiguous ID")

        let duplicate = plan(displays, [window(10, "editor", a.title), window(11, "editor", a.title), c])
        precondition(duplicate.placements.map(\.window.id) == [3] && duplicate.notes.count == 1)
        let removed = plan(displays, [window(10, "editor", b.title), c])
        precondition(removed.placements.map(\.window.id) == [10, 3] && removed.notes.count == 1)
        let originalDuplicates = DeskWorkspacePlanner.capture(displays: displays, windows: [a, window(2, "editor", a.title, right)])!
        let pending = DeskWorkspacePlanner.plan(.aiDev, saved: originalDuplicates, displays: displays, windows: [a])
        precondition(pending.placements.isEmpty && !pending.notes.isEmpty)
        let subset = DeskWorkspacePlanner.capture(displays: displays, windows: [a], allWindows: original)!
        let wrongSibling = DeskWorkspacePlanner.plan(.aiDev, saved: subset, displays: displays, windows: [b])
        precondition(wrongSibling.placements.isEmpty && !wrongSibling.notes.isEmpty)
        let correctSibling = DeskWorkspacePlanner.plan(.aiDev, saved: subset, displays: displays, windows: [a])
        precondition(correctSibling.placements.map(\.window.id) == [a.id])
        let identicalSibling = window(900, a.bundleID, a.title)
        let ambiguousSubset = DeskWorkspacePlanner.capture(displays: displays, windows: [a], allWindows: [a, identicalSibling])!
        let survivor = DeskWorkspacePlanner.plan(.aiDev, saved: ambiguousSubset, displays: displays, windows: [identicalSibling])
        precondition(survivor.placements.isEmpty)
        let unseen = window(55, "editor", "new", CGRect(x: 20000, y: -40000, width: 100, height: 100))
        precondition(DeskWorkspacePlanner.capture(displays: displays, windows: [unseen]) == nil)
        precondition(DeskWorkspacePlanner.capture(displays: displays, windows: [a, unseen]) == nil)
        precondition(DeskWorkspacePlanner.capture(displays: [], windows: original) == nil)

        let terminal = window(4, "com.apple.Terminal", "console")
        let browser = window(5, "com.apple.Safari", "")
        let editor = window(6, "com.openai.codex", "developer")
        let notes = window(7, "com.apple.Notes", "")
        let call = window(8, "com.microsoft.teams2", "")
        let pdf = window(9, "com.apple.Preview", "")
        let design = window(10, "com.adobe.Illustrator", "Client")
        let finder = window(11, "com.apple.finder", "Private files")
        let mail = window(12, "com.apple.mail", "Mail")
        let calendar = window(13, "com.apple.iCal", "Today")
        let starters = [terminal, browser, editor, notes, call, pdf, design, finder, mail, calendar]
        let odd = DeskWorkspaceDisplay(id: "odd", name: "Odd sizes", frame: CGRect(x: -100, y: 25, width: 1001, height: 805))
        for preset in DeskWorkspacePreset.allCases {
            let expected: [UInt32]
            switch preset {
            case .aiDev: expected = [6, 4, 5]
            case .research: expected = [5, 7, 9]
            case .meetings: expected = [8, 7, 5]
            case .design: expected = [10, 11, 5]
            case .prepress: expected = [9, 5, 11]
            case .support: expected = [12, 8, 5]
            case .projects: expected = [5, 8, 13]
            case .management: expected = [5, 12, 13]
            }
            for screens in [[odd], displays, displays + [odd]] {
                let starter = DeskWorkspacePlanner.plan(preset, saved: nil, displays: screens, windows: starters)
                precondition(starter.placements.map(\.window.id) == expected)
                let teamFile = try DeskTeamTemplate.export(starter, displays: screens)
                let team = try DeskTeamTemplate.read(teamFile)
                let preview = team.preview(displays: screens.reversed(), windows: starters.reversed())
                precondition(preview.placements == starter.placements)
                precondition(Set(starter.placements.map(\.display.id)).count == screens.count)
                for (index, placement) in starter.placements.enumerated() {
                    precondition(placement.display.frame.contains(placement.target))
                    for other in starter.placements.dropFirst(index + 1) where other.display.id == placement.display.id {
                        let overlap = placement.target.intersection(other.target)
                        precondition(overlap.isNull || overlap.isEmpty, "Suggested windows overlap")
                    }
                }
            }
        }
        let openMeeting = DeskWorkspacePlanner.plan(.meetings, saved: nil, displays: [laptop], windows: [call])
        precondition(openMeeting.placements.first?.target == laptop.frame)
        let several = DeskWorkspacePlanner.plan(.aiDev, saved: nil, displays: [laptop],
                                                  windows: [editor, window(10, editor.bundleID, "other"), terminal])
        precondition(several.placements.map(\.window.id) == [4] && several.notes.contains { $0.contains("multiple windows") })
        let empty = DeskWorkspacePlanner.plan(.research, saved: nil, displays: displays, windows: [call])
        precondition(empty.placements.isEmpty && empty.notes.contains { $0.contains("No matching apps") })
        let privateWindow = DeskWorkspaceWindow(id: 333, bundleID: "com.vendor.app",
            app: "Personal name", title: "Private document", frame: left)
        let privatePlan = DeskWorkspacePlan(placements: [.init(window: privateWindow, display: monitor, target: left)],
                                            notes: ["Private note"])
        let shared = try DeskTeamTemplate.export(privatePlan, displays: displays)
        let text = String(decoding: shared, as: UTF8.self)
        for privateText in [privateWindow.title, privateWindow.app, monitor.id, monitor.name, "Private note", "salt", "titleDigest"] {
            precondition(!text.contains(privateText))
        }
        let template = try DeskTeamTemplate.read(shared)
        let local = template.preview(displays: [laptop], windows: [privateWindow])
        precondition(local.placements.first?.target == CGRect(x: 160, y: 124, width: 800, height: 500))
        precondition(template.preview(displays: [], windows: [privateWindow]).placements.isEmpty)
        precondition(template.preview(displays: [laptop], windows: [privateWindow, privateWindow]).placements.isEmpty)
        precondition((try? DeskTeamTemplate.export(result, displays: [movedMonitor, laptop])) == nil)
        precondition((try? DeskTeamTemplate.read(Data(repeating: 0, count: 65537))) == nil)
        for bad in ["{", "{}", text.replacingOccurrences(of: "com.vendor.app", with: "/Applications/Bad.app"),
                    text.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 2"),
                    text.replacingOccurrences(of: "\"screen\" : 0", with: "\"screen\" : -1"),
                    text.replacingOccurrences(of: "\"width\" : 0.5", with: "\"width\" : 2")] {
            precondition((try? DeskTeamTemplate.read(Data(bad.utf8))) == nil)
        }
        print("Workspace planner checks passed including eight role previews, portable team files, privacy, ambiguity and invalid inputs")
    }
}
