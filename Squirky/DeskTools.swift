import AppKit

@MainActor
enum DeskTools {
    static var presets: [String] { DeskWorkspacePreset.allCases.map(\.rawValue) }

    static func openURL(_ url: URL) {
        guard let id = DeskActionRoute.resolve(url.absoluteString, presets: presets) else { return }
        run(id: id)
    }

    static func run(id: String) {
        guard !DeskSession.shared.safeMode else { return }
        guard let action = actions().first(where: { $0.id == id }) else {
            DeskToolFeedback.show("This action is unavailable right now.")
            return
        }
        action.perform()
    }

    static func showPalette() {
        guard !DeskSession.shared.safeMode, !DeskSession.shared.paused else { return }
        popover?.performClose(nil)
        DeskCommandPalette.shared.show(actions: actions())
    }

    static func actions() -> [DeskPaletteAction] {
        let captures = DeskScreenshots.shared
        let recorder = DeskScreenRecorder.shared
        var actions = [DeskPaletteAction]()
        func add(_ id: String, _ title: String, _ detail: String, _ keywords: [String], _ perform: @escaping () -> Void) {
            actions.append(.init(id: id, title: title, detail: detail, keywords: keywords) {
                guard !DeskSession.shared.safeMode else { return }
                guard !DeskSession.shared.paused || ["preferences", "audio", "connections", "stop-recording"].contains(id) else {
                    DeskToolFeedback.show("Resume Squirky to use this action.")
                    return
                }
                popover?.performClose(nil)
                perform()
            })
        }

        add("automations", "Actions and Automations", "Assign shortcuts, copy links and configure desk rules.", ["logitech", "stream deck", "keyboard", "dock"]) { DeskActionCenter.shared.show() }
        add("repair", "Repair My Desk", "Review connected devices and recover window groups.", ["dock", "wake", "monitor", "troubleshoot"]) { DeskActionCenter.shared.show(repair: true) }
        add("projects", "Project Launcher", "Review a project folder, apps and web links.", ["development", "folder", "repo"]) { DeskProjectLauncher.shared.show() }
        add("workspaces", "Workspaces", "Preview, apply or undo a workspace.", ["layout", "windows"]) { DeskWorkspaces.shared.show() }
        if DeskAIToolCycle.additionalApp != nil {
            add("ai-agents", "Open AI Agents", "Switch to your configured AI app.", ["agents"], DeskAIToolSwitcher.openAdditionalApp)
        }
        add("open-xcode", "Open Xcode", "Switch to Xcode.", ["ide"], DeskAIToolSwitcher.openXcode)
        add("preferences", "Squirky Settings", "Configure modules and recovery.", ["settings", "support"]) { DeskSettings.show(.general) }
        add("clipboard", "Clipboard Tools", "Plain text and opt-in session history.", ["paste", "history"]) { DeskClipboardTools.shared.show() }
        add("shortcuts", "Keyboard Shortcuts", "Review keyboard bindings and the pause shortcut.", ["keys", "help"]) { DeskSettings.show(.keys) }
        add("colors", "Recent Colors", "Copy a color sampled during this session.", ["palette", "hex"]) { DeskScreenColor.recentColors() }
        add("rename", "Batch Rename", "Preview and rename a selection of files.", ["files", "finder"]) { DeskBatchRename.show() }
        if !DeskSession.shared.paused {
            add("measure", "Screen Ruler", "Measure a rectangle on the current display.", ["pixels", "size"]) { DeskScreenUtilities.showRuler() }
            add("pointer", "Spotlight Pointer", "Highlight the mouse for ten seconds.", ["mouse", "presentation"]) { DeskScreenUtilities.spotlight() }
            if #available(macOS 14.0, *) {
                add("pin", "Pin Live Window Preview", "Keep a read-only thumbnail on top. Close it to stop capture.", ["always on top", "picture"]) { DeskWindowPreview.shared.choose() }
            }
        }
        for target in DeskAIToolSwitcher.Target.allCases {
            add("ai-" + target.rawValue, "Open " + target.title, "Focus the running app or open it if installed.", ["coding", "ai", "developer"]) {
                DeskAIToolSwitcher.open(target)
            }
        }
        add("next-ai", "Next AI Coding Tool", "Switch to the next open AI coding app.", ["codex", "claude", "antigravity", "cycle"], DeskAIToolSwitcher.next)
        add("text", "Copy Text from Screen", "Select a region and copy its text.", ["ocr", "extract", "clipboard"], captures.copyScreenText)
        add("color", "Pick Screen Color", "Sample a pixel and copy its sRGB hex code.", ["eyedropper", "colour", "hex", "design"], DeskScreenColor.pick)
        add("region", "Capture Region", "Drag a rectangle to copy and annotate.", ["screenshot", "snip"], captures.captureRegion)
        add("window", "Capture Window", "Choose a window for a screenshot.", ["screenshot", "snip"], captures.captureWindow)
        if let screen = getFocusedScreen(), let id = getScreenNumber(screen: screen),
           let uuid = SpaceLayoutPreferences.displayUUID(for: id) {
            add("display", "Capture This Display", "Take a screenshot of " + screen.localizedName + ".", ["monitor", "full screen"]) {
                guard let current = SpaceLayoutPreferences.connectedScreen(forDisplayUUID: uuid) else {
                    DeskToolFeedback.show("That display has disconnected.")
                    return
                }
                captures.captureDisplay(current)
            }
        }
        add("snap", "Open Quick Snapper", "Choose a window and place it in a zone.", ["snap", "window manager", "fancyzones"]) {
            guard AXIsProcessTrusted() else {
                DeskToolFeedback.show("Choose apps to control in Squirky Settings → Privacy.")
                return
            }
            quickSnapper.open()
        }
        add("library", "Open Screenshots", "Capture, annotate, pin, or reopen a saved image.", ["library", "comment", "reference"], captures.showWindow)
        add("audio", "Audio and Display Controls", "Choose speakers and adjust volume or brightness.", ["monitor", "sound", "Samsung"], DeskMonitorControls.shared.showWindow)
        add("layouts", "Display Layouts", "Choose the zone layout for each display.", ["windows", "zones", "snap"], DeskDisplayLayoutsWindow.shared.show)
        add("tabs", "Zone Tabs and Dock Badges", "Manage windows grouped in a zone.", ["stack", "dock"], DeskZoneTabs.shared.showWindow)
        for preset in DeskWorkspacePreset.allCases {
            add("workspace-" + preset.rawValue, "Preview " + preset.title + " Workspace",
                "See where your windows will go on connected displays.", ["workspaces", "stream deck", "arrange", "undo"]) {
                DeskWorkspaces.shared.show(preset)
            }
        }
        add("connections", "Monitor Connection Preferences", "Review what happens when a display connects.", ["dock", "screen", "keyboard"], DeskMonitorConnections.shared.showPreferences)
        add("browser", "Full Page Capture Setup", "Set up the browser extension for full-page screenshots.", ["Chrome", "scrolling"], captures.showBrowserCapture)
        if #available(macOS 15.0, *) {
            if recorder.isRecording {
                add("stop-recording", "Stop Screen Recording", "Finish the current MP4.", ["video", "record"]) {
                    recorder.stop()
                    captures.showWindow()
                }
            } else if !recorder.isBusy {
                add("record", "Record Screen or Window", "Choose a source and where to save the MP4.", ["video", "meeting"]) {
                    recorder.start()
                    if !recorder.isBusy { DeskToolFeedback.show(recorder.status) }
                }
            }
        }
        add("palette", "Command Palette", "Search available actions.", ["commands"], showPalette)
        return actions
    }
}
