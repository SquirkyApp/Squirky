import AppKit

/// The Stream Deck URL can briefly focus Squirky. Keep the last coding app across that handoff.
struct DeskAIToolCycle {
    static let xcodeBundle = "com.apple.dt.Xcode"
    static let additionalApp = UserDefaults.standard.string(forKey: "Squirky.AI.AdditionalBundleID")
    static let order = [
        "com.openai.codex",
        "com.anthropic.claudefordesktop",
        "com.google.antigravity",
        "com.google.antigravity-ide",
    ] + [additionalApp, xcodeBundle].compactMap { $0 }

    private(set) var lastActive: String?
    private(set) var awaiting: String?

    mutating func observed(_ id: String?) {
        guard let id, Self.order.contains(id), awaiting == nil || awaiting == id else { return }
        lastActive = id
        awaiting = nil
    }

    mutating func requested(_ id: String) { awaiting = id }
    mutating func timedOut() { awaiting = nil }

    func next(running: Set<String>, frontmost: String?) -> String? {
        let front = frontmost.flatMap { Self.order.contains($0) ? $0 : nil }
        let anchor = awaiting ?? front ?? lastActive
        let start = anchor.flatMap { Self.order.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        for offset in Self.order.indices {
            let id = Self.order[(start + offset) % Self.order.count]
            if running.contains(id) { return id }
        }
        return nil
    }
}

@MainActor
final class DeskAIToolSwitcher: NSObject {
    private static let shared = DeskAIToolSwitcher()
    private var cycle = DeskAIToolCycle()
    private var verification: DispatchWorkItem?
    private var queuedPresses = 0

    private override init() {
        super.init()
        let workspace = NSWorkspace.shared
        cycle.observed(workspace.frontmostApplication?.bundleIdentifier)
        workspace.notificationCenter.addObserver(self, selector: #selector(didActivate(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
    }

    static func start() { _ = shared }

    @objc private func didActivate(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        let pending = cycle.awaiting
        cycle.observed(app?.bundleIdentifier)
        if pending != nil && cycle.awaiting == nil { continuePresses() }
    }

    static func next() {
        shared.queuedPresses += 1
        shared.processPress()
    }

    private func continuePresses() {
        if queuedPresses > 0 { DispatchQueue.main.async { self.processPress() } }
    }

    private func processPress() {
        guard queuedPresses > 0, cycle.awaiting == nil else { return }
        queuedPresses -= 1
        let workspace = NSWorkspace.shared
        let apps = workspace.runningApplications.filter {
            guard let id = $0.bundleIdentifier else { return false }
            return DeskAIToolCycle.order.contains(id) && !$0.isTerminated &&
                $0.isFinishedLaunching && $0.activationPolicy == .regular
        }
        guard let id = cycle.next(running: Set(apps.compactMap(\.bundleIdentifier)),
                                         frontmost: workspace.frontmostApplication?.bundleIdentifier),
              let app = apps.first(where: { $0.bundleIdentifier == id }) else {
            queuedPresses = 0
            DeskToolFeedback.show("Open a coding app to use Next AI.")
            return
        }
        focus(app, id: id)
    }

    private func focus(_ app: NSRunningApplication, id: String) {
        verification?.cancel()
        cycle.timedOut()
        if app.isActive {
            cycle.observed(id)
            continuePresses()
            return
        }
        let accepted: Bool
        if #available(macOS 14.0, *) {
            if NSApp.isActive {
                NSApp.yieldActivation(to: app)
                accepted = app.activate(from: .current, options: [])
            } else {
                accepted = app.activate(options: [])
            }
        } else {
            accepted = app.activate(options: [.activateIgnoringOtherApps])
        }
        guard accepted else {
            queuedPresses = 0
            DeskToolFeedback.show("Couldn’t switch to " + (app.localizedName ?? "the coding app") + ".")
            return
        }
        cycle.requested(id)
        let check = DispatchWorkItem { [weak self] in
            guard let self, self.cycle.awaiting == id else { return }
            self.cycle.timedOut()
            if app.isActive {
                self.cycle.observed(id)
                self.continuePresses()
            } else {
                self.queuedPresses = 0
                DeskToolFeedback.show("Couldn’t bring " + (app.localizedName ?? "the coding app") + " to the front.")
            }
        }
        verification = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: check)
    }

    enum Target: String, CaseIterable {
        case codex, claude, antigravity
        var title: String { self == .antigravity ? "Antigravity" : rawValue.capitalized }
        var identifiers: [String] {
            switch self {
            case .codex: return ["com.openai.codex"]
            case .claude: return ["com.anthropic.claudefordesktop"]
            case .antigravity: return ["com.google.antigravity", "com.google.antigravity-ide"]
            }
        }
    }

    static func open(_ target: Target) { open(target.identifiers, title: target.title) }
    static func openAdditionalApp() {
        guard let id = DeskAIToolCycle.additionalApp else { return }
        open([id], title: "AI Agents")
    }
    static func openXcode() { open([DeskAIToolCycle.xcodeBundle], title: "Xcode") }

    private static func open(_ identifiers: [String], title: String) {
        shared.queuedPresses = 0
        shared.verification?.cancel()
        shared.cycle.timedOut()
        for id in identifiers {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .first(where: { !$0.isTerminated && $0.activationPolicy == .regular }) {
                shared.focus(app, id: id)
                return
            }
        }
        let workspace = NSWorkspace.shared
        for id in identifiers {
            guard let url = workspace.urlForApplication(withBundleIdentifier: id),
                  Bundle(url: url)?.bundleIdentifier == id else { continue }
            workspace.openApplication(at: url, configuration: .init()) { _, error in
                if error != nil {
                    DispatchQueue.main.async { DeskToolFeedback.show("Couldn’t open " + title + ".") }
                }
            }
            return
        }
        DeskToolFeedback.show("Install " + title + " to use this action.")
    }
}
