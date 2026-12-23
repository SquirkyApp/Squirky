import AppKit
import ApplicationServices

/// Workspace snapshots and Accessibility both use Quartz points relative to the primary display.
@MainActor
final class DeskWorkspaceWindows {
    private struct Change {
        let id: UInt32
        let bundleID: String
        let element: AXUIElement
        let original: CGRect
        var applied: CGRect
        let restoreTabs: (AXUIElement) -> Void
    }
    private var changes: [Change] = []
    private var undoDisplays: [DeskWorkspaceDisplay] = []
    private var operating = false
    var canUndo: Bool { !changes.isEmpty }

    func displays() -> [DeskWorkspaceDisplay] {
        let coordinates = DisplayCoordinates.current
        return NSScreen.screens.compactMap { screen in
            guard let number = getScreenNumber(screen: screen),
                  let uuid = SpaceLayoutPreferences.displayUUID(for: number) else { return nil }
            return DeskWorkspaceDisplay(id: uuid, name: screen.localizedName,
                                        frame: coordinates.axRect(fromAppKit: screen.visibleFrame))
        }
    }

    private func visibleWindows() -> [[String: Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    }

    /// Never wait on another app while rendering a preview. AX eligibility is checked before moving.
    func windows() -> [DeskWorkspaceWindow] {
        visibleWindows().compactMap { row in
            guard let id = (row[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  pid != ProcessInfo.processInfo.processIdentifier,
                  (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                  !appSettings.isExcluded(runningApplication: app), let bundle = app.bundleIdentifier, WindowAccess.allows(bundle),
                  let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 1, frame.height > 1 else { return nil }
            return DeskWorkspaceWindow(id: id, bundleID: bundle, app: app.localizedName ?? bundle,
                                       title: row[kCGWindowName as String] as? String ?? "", frame: frame)
        }
    }

    private func visibleOwner(id: UInt32, bundleID: String) -> pid_t? {
        guard let row = visibleWindows().first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id }),
              let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              pid != ProcessInfo.processInfo.processIdentifier,
              (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
              let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier == bundleID, WindowAccess.allows(bundleID),
              app.activationPolicy == .regular, !appSettings.isExcluded(runningApplication: app) else { return nil }
        return pid
    }

    private func sameDisplays(_ expected: [DeskWorkspaceDisplay]) -> Bool {
        let current = displays()
        guard !expected.isEmpty, current.count == expected.count,
              Set(expected.map(\.id)).count == expected.count else { return false }
        return expected.allSatisfy { saved in current.contains { $0.id == saved.id && $0.frame == saved.frame } }
    }

    private func acquireTabs(_ ids: Set<UInt32>) async -> Bool {
        for _ in 0..<8 {
            if DeskZoneTabs.shared.beginWorkspaceMove(ids: ids) { return true }
            if Task.isCancelled { return false }
            try? await Task.sleep(nanoseconds: 70_000_000)
        }
        return false
    }

    func apply(_ placements: [DeskWorkspacePlacement], displays expected: [DeskWorkspaceDisplay]) async -> String {
        guard !operating else { return "A workspace change is already in progress." }
        guard AXIsProcessTrusted() else { return "Choose apps to control in Squirky Settings → Privacy." }
        guard !placements.isEmpty else { return "No matching windows to move." }
        guard sameDisplays(expected) else { return "The display arrangement changed. Refresh the preview and try again." }
        let ids = Set(placements.map(\.window.id))
        guard ids.count == placements.count, placements.allSatisfy({ p in
            expected.contains(p.display) && p.target.width > 0 && p.target.height > 0 &&
                p.display.frame.contains(p.target)
        }) else { return "The preview contains an invalid window placement. Refresh it and try again." }

        operating = true
        defer { operating = false }
        guard await acquireTabs(ids) else { return "Squirky is adjusting windows or displays. Try again when the desktop settles." }
        defer { DeskZoneTabs.shared.endWorkspaceMove() }
        let topologyReady = DeskZoneTabs.shared.placementStillValid()
        let ready = { !Task.isCancelled && topologyReady() && self.sameDisplays(expected) }
        var moved: [Change] = []
        var matched = 0
        var issues: [String] = []
        for p in placements {
            guard ready() else { issues.append("The display arrangement changed. Refresh the preview."); break }
            let window = p.window
            guard let pid = visibleOwner(id: window.id, bundleID: window.bundleID),
                  let handle = await WorkspaceAX.lookup(pid: pid, id: window.id),
                  let before = await WorkspaceAX.frame(handle),
                  DeskWorkspaceFrameWriter.matches(before, window.frame) else {
                issues.append("\(window.app) moved, closed, or cannot be resized.")
                continue
            }
            if DeskWorkspaceFrameWriter.matches(before, p.target) { matched += 1; continue }
            let allowed = { ready() && self.visibleOwner(id: window.id, bundleID: window.bundleID) == pid }
            let write = await writeFrame(p.target, from: before, on: handle, allowed: allowed)
            if write.attempted, write.frame.map({ !DeskWorkspaceFrameWriter.matches($0, before) }) ?? true {
                let restore = DeskZoneTabs.shared.releaseWorkspaceWindow(window.id)
                moved.append(Change(id: window.id, bundleID: window.bundleID, element: handle, original: before,
                                    applied: write.frame ?? p.target, restoreTabs: restore))
            }
            if let frame = write.frame, DeskWorkspaceFrameWriter.matches(frame, p.target) {
                matched += 1
            } else {
                issues.append("\(window.app) could not confirm the requested frame.")
            }
        }
        if !moved.isEmpty {
            changes = moved
            undoDisplays = expected
        }
        return status("Applied \(matched) of \(placements.count) window placements.", issues)
    }

    func undo() async -> String {
        guard !operating else { return "A workspace change is already in progress." }
        guard canUndo else { return "There is no workspace change to undo." }
        guard AXIsProcessTrusted() else { return "Restore window access for these apps to undo moves." }
        let expected = undoDisplays
        guard sameDisplays(expected) else { return "Reconnect the original displays and restore their arrangement to undo this workspace." }
        operating = true
        defer { operating = false }
        guard await acquireTabs(Set(changes.map(\.id))) else { return "Squirky is adjusting windows or displays. Try Undo again shortly." }
        defer { DeskZoneTabs.shared.endWorkspaceMove() }
        let topologyReady = DeskZoneTabs.shared.placementStillValid()
        let ready = { !Task.isCancelled && topologyReady() && self.sameDisplays(expected) }
        var pending: [Change] = []
        var restored = 0
        var preserved = 0
        var issues: [String] = []
        for var change in changes.reversed() {
            guard ready() else { pending.append(change); continue }
            var pid: pid_t = 0
            guard AXUIElementGetPid(change.element, &pid) == .success,
                  visibleOwner(id: change.id, bundleID: change.bundleID) == pid else {
                // A window may be temporarily hidden or on a different Space. Keep its original AX identity for retry.
                pending.append(change)
                continue
            }
            guard let current = await WorkspaceAX.frame(change.element) else { pending.append(change); continue }
            guard DeskWorkspaceFrameWriter.matches(current, change.applied), PlacedWindows.assignment(for: change.id) == nil else {
                preserved += 1
                continue
            }
            let allowed = { ready() && self.visibleOwner(id: change.id, bundleID: change.bundleID) == pid }
            let write = await writeFrame(change.original, from: current, on: change.element, allowed: allowed)
            if let frame = write.frame, DeskWorkspaceFrameWriter.matches(frame, change.original), ready() {
                change.restoreTabs(change.element)
                restored += 1
            } else {
                if write.attempted, let frame = write.frame { change.applied = frame }
                pending.append(change)
            }
        }
        changes = Array(pending.reversed())
        if preserved > 0 { issues.append("Kept later changes to \(preserved) windows.") }
        if !pending.isEmpty { issues.append("\(pending.count) windows are unavailable or still need Undo.") }
        return status("Restored \(restored) windows.", issues)
    }

    private func status(_ summary: String, _ issues: [String]) -> String {
        var seen = Set<String>()
        let unique = issues.filter { seen.insert($0).inserted }
        return ([summary] + unique).joined(separator: " ")
    }

    private func writeFrame(_ target: CGRect, from expected: CGRect, on element: AXUIElement, allowed: () -> Bool) async -> (attempted: Bool, frame: CGRect?) {
        await DeskWorkspaceFrameWriter.write(target, expected: expected,
                                             canWrite: { allowed() && NSEvent.pressedMouseButtons == 0 },
                                             read: { await WorkspaceAX.frame(element) },
                                             resize: { await WorkspaceAX.resize(element, to: $0) },
                                             move: { await WorkspaceAX.move(element, to: $0) })
    }
}

private enum WorkspaceAX {
    static func lookup(pid: pid_t, id: UInt32) async -> AXUIElement? {
        await Task.detached(priority: .userInitiated) {
            guard WindowAccess.allows(pid: pid) else { return nil }
            let root = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root, 0.15)
            var list: CFTypeRef?
            guard AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &list) == .success,
                  let items = list as? [AXUIElement] else { return nil }
            let deadline = ProcessInfo.processInfo.systemUptime + 0.75
            for element in items {
                guard ProcessInfo.processInfo.systemUptime < deadline else { break }
                AXUIElementSetMessagingTimeout(element, 0.15)
                guard getWindowID(from: element) == id, isStandardWindow(element) else { continue }
                var full: CFTypeRef?
                AXUIElementCopyAttributeValue(element, "AXFullScreen" as CFString, &full)
                var position = DarwinBoolean(false), size = DarwinBoolean(false)
                guard (full as? NSNumber)?.boolValue != true,
                      AXUIElementIsAttributeSettable(element, kAXPositionAttribute as CFString, &position) == .success, position.boolValue,
                      AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &size) == .success, size.boolValue else { return nil }
                return element
            }
            return nil
        }.value
    }

    static func frame(_ element: AXUIElement) async -> CGRect? {
        await Task.detached(priority: .userInitiated) {
            guard let position = copyAXPoint(element, attribute: kAXPositionAttribute),
                  let size = copyAXSize(element, attribute: kAXSizeAttribute) else { return nil }
            return CGRect(origin: position, size: size)
        }.value
    }

    static func resize(_ element: AXUIElement, to size: CGSize) async {
        await Task.detached(priority: .userInitiated) {
            var size = size
            if let value = AXValueCreate(.cgSize, &size) {
                AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
            }
        }.value
    }

    static func move(_ element: AXUIElement, to point: CGPoint) async {
        await Task.detached(priority: .userInitiated) {
            var point = point
            if let value = AXValueCreate(.cgPoint, &point) {
                AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
            }
        }.value
    }
}
