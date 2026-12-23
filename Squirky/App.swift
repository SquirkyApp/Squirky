//
// Squirky, macOS system utility for managing windows on your Mac.
// 
// https://visualgraphx.com
// 
// Copyright (C) 2026 VisualGraphX
// 
// Previously maintained by VisualGraphX.
// Licensed under GNU General Public License v3.0
// See LICENSE file.
//

import Foundation
import SwiftUI

let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown"
let appBuild = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "Unknown"

class SquirkyReady: ObservableObject {
    @Published var isReady: Bool = false
    var refreshAccess: (() -> Void)?
}

let deskZonesReady = SquirkyReady()
let appUpdater = AppUpdater()

@available(macOS 12.0, *)
let quickSnapper = QuickSnapper()

@available(macOS 12.0, *)
let cycleForwardHotkey = GlobalHotkey() {
    cycleWindowsInZone(forward: true)
    return noErr
}

@available(macOS 12.0, *)
let cycleBackwardHotkey = GlobalHotkey() {
    cycleWindowsInZone(forward: false)
    return noErr
}

var layoutHotkeys: [Int: GlobalHotkey] = [:]

var hasAccessibilityPermission = false
var statusItem: NSStatusItem!
var popover: NSPopover!

var updateFailedDialog: UpdateFailedDialog?

var rightMouseMonitor: Any?
var flagsMonitorToken: Any?
var mouseUpMonitor: Any?
var mouseDownMonitor: Any?
var mouseDragMonitor: Any?
var axObserversByPID: [pid_t: AXObserver] = [:]
var observedAppPIDs: Set<pid_t> = []
var observedWindowKeys: Set<String> = []

var isPreview: Bool {
    return ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
}

@main
struct SquirkyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings {}
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, Sendable {
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !DeskSession.shared.safeMode else { return }
        for url in urls {
            if url.isFileURL {
                DeskScreenshots.shared.importImage(at: url, copyToClipboard: true)
            } else {
                DispatchQueue.main.async { DeskTools.openURL(url) }
            }
        }
    }

    // Closing a utility window leaves snapping, capture and controls running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if DeskSession.shared.safeMode { DeskSettings.show(.support) } else { DeskTools.showPalette() }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if isPreview {
            debugLog("Running in preview mode, skipping setup.")
            
            deskZonesReady.isReady = true
            
            return
        }
        
        NSApp.setActivationPolicy(.accessory)
        
        checkIfRunning()
        createTrayIcon()
        DeskSession.shared.begin()
        setupPopover()
        if DeskSession.shared.safeMode {
            deskZonesReady.isReady = true
            DeskSettings.show(.support)
            return
        }
        checkUpdateState()
        DeskAIToolSwitcher.start()
        DeskMonitorControls.shared.start()
        if ProcessInfo.processInfo.arguments.contains("--screenshots") {
            DispatchQueue.main.async { DeskScreenshots.shared.showWindow() }
        }
        userLayouts.load()
        spaceLayoutPreferences.prepareConnectedDisplays()
        if ProcessInfo.processInfo.arguments.contains("--display-layouts") {
            DispatchQueue.main.async { DeskDisplayLayoutsWindow.shared.show() }
        }
        if ProcessInfo.processInfo.arguments.contains("--zone-tabs") {
            DispatchQueue.main.async { DeskZoneTabs.shared.showWindow() }
        }
        GlobalHotkey.setup()
        DeskSession.shared.installShortcut()
        DeskCommandShortcut.shared.start()
        DeskActionBindings.shared.start()
        deskZonesReady.refreshAccess = { [weak self] in self?.reconcileAccess() }
        let defaults = UserDefaults.standard
        if ProcessInfo.processInfo.arguments.contains("--permission-setup") ||
            (!onboardingState.hasCompletedOnboarding && !DeskSession.shared.paused &&
             !defaults.bool(forKey: "Squirky.DidOfferSetup") && !ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("--") })) {
            defaults.set(true, forKey: "Squirky.DidOfferSetup")
            DispatchQueue.main.async { DeskSettings.show(.privacy) }
        }
        DeskScreenshots.shared.registerShortcut()
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(accessSettingsClosed(_:)),
                              name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(accessSettingsClosed(_:)),
                              name: NSWorkspace.didWakeNotification, object: nil)
        reconcileAccess()
        if !hasAccessibilityPermission { deskZonesReady.isReady = true }
    }

    @MainActor private var windowControlsStarted = false
    @MainActor private var accessChanges = WindowAccessChanges()

    @MainActor @objc private func accessSettingsClosed(_ note: Notification) {
        if note.name == NSWorkspace.didDeactivateApplicationNotification {
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == "com.apple.systempreferences" else { return }
        }
        // A grant may become effective just after returning from Settings.
        for delay in [0.25, 1.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.reconcileAccess()
            }
        }
    }

    @MainActor private func reconcileAccess() {
        guard !DeskSession.shared.safeMode else { return }
        hasAccessibilityPermission = AXIsProcessTrusted()
        let broad = WindowAccess.globalKeys
        var allowed = [pid_t: String]()
        if hasAccessibilityPermission {
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                guard let id = app.bundleIdentifier, WindowAccess.allows(id) else { continue }
                allowed[app.processIdentifier] = id
            }
        }
        let changes = accessChanges.update(allowed: allowed, systemWide: broad)
        if changes.keyboardChanged && windowControlsStarted {
            DeskMonitorControls.shared.updateKeyboardTap()
            DeskScreenshots.shared.registerShortcut()
        }
        if !windowControlsStarted {
            if hasAccessibilityPermission { startWindowControls() }
            return
        }
        // Apps launched after the previous check can already have observers.
        // Revoke those too, even if the grant came and went between checks.
        let stale = Set(axObserversByPID.keys.filter { !WindowAccess.allows(pid: $0) })
        guard changes.needsRecovery || !stale.isEmpty else { return }
        for pid in changes.removed.union(stale) { stopObserving(pid: pid) }
        for (pid, id) in changes.added {
            guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == id else { continue }
            startObserving(pid: pid)
            // Registration for future creations misses windows already open at grant time.
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard WindowAccess.allows(pid: pid),
                      NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == id else { return }
                let root = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(root, 0.15)
                var value: CFTypeRef?
                guard AXUIElementCopyAttributeValue(root, kAXWindowsAttribute as CFString, &value) == .success,
                      let windows = value as? [AXUIElement] else { return }
                DispatchQueue.main.async {
                    guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == id else { return }
                    for window in windows {
                        AXUIElementSetMessagingTimeout(window, 0.1)
                        self?.startObserving(pid: pid, element: window)
                    }
                }
            }
        }
        DeskZoneTabs.shared.windowAccessChanged()
    }

    private func stopObserving(pid: pid_t) {
        if let observer = axObserversByPID.removeValue(forKey: pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observedAppPIDs.remove(pid)
        observedWindowKeys = observedWindowKeys.filter { !$0.hasPrefix("\(pid):") }
    }

    @MainActor private func startWindowControls() {
        guard !windowControlsStarted, AXIsProcessTrusted(), !DeskSession.shared.safeMode else { return }
        windowControlsStarted = true
        deskZonesReady.isReady = false
        hasAccessibilityPermission = true
        DeskMonitorControls.shared.updateKeyboardTap()
        monitorActivations()
        DeskZoneTabs.shared.start()
        
        if #available(macOS 12.0, *) {
            quickSnapper.setup()
        }
        
        Thread { [self] in
            let apps = NSWorkspace.shared.runningApplications
            
            for app in apps {
                guard WindowAccess.allows(app.bundleIdentifier) else { continue }
                let pid = app.processIdentifier
                let element = AXUIElementCreateApplication(pid)
                
                AXUIElementSetMessagingTimeout(element, 0.15)
                var windowListRef: CFTypeRef?
                let result = AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &windowListRef)
                if result != .success { continue }

                guard let windowList = windowListRef as? [AXUIElement] else {
                    continue
                }

                if result == .success {
                    Task { @MainActor in
                        startObserving(pid: pid)
                    }
                    
                    for window in windowList {
                        Task { @MainActor in
                            startObserving(pid: pid, element: window)
                        }
                    }
                }
            }
            
            debugLog("All apps are being observed for window movement.")
            
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                                              object: nil, queue: .main) { notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let pid = app.processIdentifier
                guard NSRunningApplication(processIdentifier: pid) == nil else { return }
                self.stopObserving(pid: pid)
            }
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification,
                                                              object: nil, queue: nil) { notification in
                if let userInfo = notification.userInfo,
                   let launchedApp = userInfo[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                    guard WindowAccess.allows(launchedApp.bundleIdentifier) else { return }
                    debugLog("Newly launched app is being observed: \(launchedApp)")
                    Task { @MainActor in
                        self.startObserving(pid: launchedApp.processIdentifier)
                    }
                    // Some apps create their first window before AX observation
                    // is installed. Recheck only this newly launched process.
                    for delay in [0.8, 2.0, 4.0] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                            guard !launchedApp.isTerminated, !DeskSession.shared.paused else { return }
                            guard WindowAccess.allows(pid: launchedApp.processIdentifier) else { return }
                            let app = AXUIElementCreateApplication(launchedApp.processIdentifier)
                            AXUIElementSetMessagingTimeout(app, 0.1)
                            var value: CFTypeRef?
                            guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
                                  let windows = value as? [AXUIElement] else { return }
                            for window in windows {
                                AXUIElementSetMessagingTimeout(window, 0.1)
                                guard isStandardWindow(window) else { continue }
                                self.startObserving(pid: launchedApp.processIdentifier, element: window)
                                restoreReopenedTabWindow(window)
                            }
                        }
                    }
                }
            }
            
            Task { @MainActor in
                mouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { event in
                    guard !DeskSession.shared.paused else { return }
                    onMouseDown(event: event)
                }
                
                mouseDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { event in
                    guard !DeskSession.shared.paused else { return }
                    onMouseDragged(event: event)
                }
                
                mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { event in
                    guard !DeskSession.shared.paused else { return }
                    onMouseUp(event: event)
                }
                
                spaceLayoutPreferences.startObserving()
                monitorShortcuts()
                monitorRightClick()
                
                spaceLayoutPreferences.switchToCurrent()
                
                deskZonesReady.isReady = true
                
                if #available(macOS 12.0, *) {
                    cycleForwardHotkey.register(for: appSettings.cycleWindowsForwardShortcut)
                    cycleBackwardHotkey.register(for: appSettings.cycleWindowsBackwardShortcut)
                    registerLayoutHotkeys()
                }
            }
        }
        .start()
        
    }
    
    
    func checkIfRunning() {
        let notificationName = "\(AppBrand.notificationNamespace).CheckIfRunning"
        let uniqueNotification = Notification.Name(notificationName)
        
        let runningApps = NSWorkspace.shared.runningApplications
        let isRunning = runningApps.contains {
            $0.bundleIdentifier == Bundle.main.bundleIdentifier && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }
        
        if isRunning {
            DistributedNotificationCenter.default().postNotificationName(
                uniqueNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            
            let alert = NSAlert()
            alert.window.level = .screenSaver
            alert.window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            alert.alertStyle = .critical
            alert.messageText = "\(AppBrand.name) is already running"
            alert.informativeText = "Another instance of \(AppBrand.name) is already running. This instance will exit."
            alert.addButton(withTitle: "OK")
            
            alert.window.center()
            
            alert.window.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            
            alert.runModal()
            
            NSApp.terminate(nil)
            return
        }
    }
    
    func checkUpdateState() {
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown"

        if updateState.hasFailedUpdate(currentVersion: currentVersion) || updateState.targetVersion != nil {
            updateState.clearUpdateAttempt()
        }
        
        appUpdater.start()
    }
    
    func showUpdateFailedDialog() {
        if updateFailedDialog == nil {
            updateFailedDialog = UpdateFailedDialog()
        }
        
        updateFailedDialog?.show()
    }
    
    func createTrayIcon() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        if let button = statusItem?.button {
            button.image = AppBrand.menuBarIcon()
            button.setAccessibilityLabel(AppBrand.name)
            button.toolTip = AppBrand.name
            
            button.action = #selector(togglePopover)
            button.target = self
        }
    }
    
    @MainActor func setupPopover() {
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentSize = NSSize(width: 360, height: 496)

        if DeskSession.shared.safeMode {
            popover.contentViewController = makeStableHostingViewController(rootView: DeskSafeMenu())
        } else {
            popover.contentViewController = makeStableHostingViewController(rootView: DeskMenu())
        }
    }
    
    @objc func quitApp() {
        NSApp.terminate(nil)
    }
    
    @MainActor @objc func togglePopover(sender: AnyObject?) {
        if let button = statusItem?.button {
            if popover.isShown {
                closePopover(sender: sender)
            } else {
                showPopover(sender: button)
            }
        }
    }
    
    @MainActor func showPopover(sender: NSStatusBarButton) {
        if !DeskSession.shared.safeMode && isQuickSnapping {
            quickSnapper.close()
        }
        // Leave room for the menu bar and popover arrow on the current screen.
        // The settings body scrolls; the header and footer stay visible.
        let visible = sender.window?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        popover.contentSize = DeskSession.shared.safeMode ? NSSize(width: 270, height: 132) :
            NSSize(width: min(360, max(300, visible.width - 32)), height: min(496, max(260, visible.height - 50)))
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
    }
    
    func closePopover(sender: AnyObject?) {
        PopoverState.shared.shouldStopListening = true
        popover.performClose(sender)
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            PopoverState.shared.shouldStopListening = false
        }
    }
    
    func popoverWillClose(_ notification: Notification) {
        PopoverState.shared.shouldStopListening = true
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            PopoverState.shared.shouldStopListening = false
        }
    }
    
    func monitorActivations() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(handleAppActivation(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowDidBecomeKey(_:)),
            name: NSWindow.didBecomeKeyNotification,
            object: nil
        )
    }

    @objc func handleAppActivation(_ notification: Notification) {
        guard !isQuickSnapping,
              !isEditing,
              !isFitting,
              !isSnapResizing
        else { return }

        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
           WindowAccess.allows(app.bundleIdentifier) {
            startObserving(pid: app.processIdentifier)
        }
        spaceLayoutPreferences.switchToCurrent()
    }

    @objc func handleWindowDidBecomeKey(_ notification: Notification) {
        guard !isQuickSnapping,
              !isEditing,
              !isFitting,
              !isSnapResizing
        else { return }
        
        spaceLayoutPreferences.switchToCurrent()
    }
    
    func startObserving(pid: pid_t, element: AXUIElement? = nil) {
        guard WindowAccess.allows(pid: pid), let observer = observer(for: pid) else { return }

        if let element {
            registerWindowNotifications(observer: observer, pid: pid, element: element)
        } else {
            registerApplicationNotifications(observer: observer, pid: pid)
        }
    }

    private func observer(for pid: pid_t) -> AXObserver? {
        if let existingObserver = axObserversByPID[pid] {
            return existingObserver
        }

        let observerPtr: UnsafeMutablePointer<AXObserver?> = UnsafeMutablePointer<AXObserver?>.allocate(capacity: 1)
        defer { observerPtr.deallocate() }

        let result = AXObserverCreate(pid, onObserverNotification, observerPtr)
        guard result == .success, let observer = observerPtr.pointee else {
            debugLog("Failed to create observer: \(result)")
            return nil
        }

        axObserversByPID[pid] = observer
        CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
        return observer
    }

    private func registerApplicationNotifications(observer: AXObserver, pid: pid_t) {
        guard !observedAppPIDs.contains(pid) else { return }

        let appElement = AXUIElementCreateApplication(pid)
        let createdResult = AXObserverAddNotification(observer, appElement, kAXWindowCreatedNotification as CFString, nil)

        if createdResult == .success || createdResult == .notificationAlreadyRegistered {
            observedAppPIDs.insert(pid)
        } else {
            debugLog("Failed to observe app window creation for pid \(pid): \(createdResult)")
        }
    }

    private func registerWindowNotifications(observer: AXObserver, pid: pid_t, element: AXUIElement) {
        let windowId = getWindowID(from: element) ?? 0
        let key = "\(pid):\(windowId)"
        guard !observedWindowKeys.contains(key) else { return }

        let movedResult = AXObserverAddNotification(observer, element, kAXWindowMovedNotification as CFString, nil)
        guard movedResult == .success || movedResult == .notificationAlreadyRegistered else {
            debugLog("Failed to observe window movement for pid \(pid), window \(windowId): \(movedResult)")
            return
        }

        let resizedResult = AXObserverAddNotification(observer, element, kAXWindowResizedNotification as CFString, nil)
        guard resizedResult == .success || resizedResult == .notificationAlreadyRegistered else {
            debugLog("Failed to observe window resize for pid \(pid), window \(windowId): \(resizedResult)")
            return
        }

        let destroyedResult = AXObserverAddNotification(observer, element, kAXUIElementDestroyedNotification as CFString, nil)
        guard destroyedResult == .success || destroyedResult == .notificationAlreadyRegistered else {
            debugLog("Failed to observe window destruction for pid \(pid), window \(windowId): \(destroyedResult)")
            return
        }

        observedWindowKeys.insert(key)
    }
    
    func monitorShortcuts() {
        var modifierKeyTask: DispatchWorkItem?
        var snapKeyUsed = false
        
        flagsMonitorToken = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { event in
            if !deskZonesReady.isReady || UserDefaults.standard.bool(forKey: "Squirky.Paused") { return }
            var modifierKey: NSEvent.ModifierFlags = .control
            
            if appSettings.modifierKey == "Command" {
                modifierKey = .command
            } else if appSettings.modifierKey == "Option" {
                modifierKey = .option
            }
            
            // Changing Shift/Option while Control remains down must not cancel
            // the pending overlay or dismiss an already visible layout.
            if !event.modifierFlags.contains(modifierKey) {
                modifierKeyTask?.cancel()
                modifierKeyTask = nil
            }
            
            if isEditing || isQuickSnapping {
                return
            }

            if edgeExpandResizePreview != nil && !isEdgeExpandResizeModifierPressed() {
                clearEdgeExpandResizePreview()
            }

            if appSettings.enableEdgeExpandSnap && isEdgeExpandResizeModifierPressed() {
                modifierKeyTask?.cancel()
                modifierKeyTask = nil
                return
            }
            
            if appSettings.snapKey != "None" {
                var snapKey: NSEvent.ModifierFlags = .shift
                
                if appSettings.snapKey == "Control" {
                    snapKey = .control
                } else if appSettings.snapKey == "Command" {
                    snapKey = .command
                } else if appSettings.snapKey == "Option" {
                    snapKey = .option
                }
                
                let snapKeyIsPressed = event.modifierFlags.contains(snapKey) || isSnapKeyPressed()

                if snapKeyIsPressed && isMovingAWindow {
                    if let name = spaceLayoutPreferences.getCurrent(), name != userLayouts.currentLayoutName {
                        userLayouts.setCurrentLayout(name: name)
                    }
                    snapKeyUsed = true
                    beginSnapKeyFitting()
                } else if (snapKeyUsed || isSnapKeyDrivenFitting) && !snapKeyIsPressed {
                    snapKeyUsed = false
                    stopSnapKeyFittingIfNeeded()
                }
                
                if !snapKeyIsPressed {
                    snapKeyUsed = false
                }
            }
            
            if !snapKeyUsed && !isSnapKeyDrivenFitting && appSettings.modifierKey != "None" && event.type == .flagsChanged {
                if event.modifierFlags.contains(modifierKey), !isFitting,
                   let layoutName = spaceLayoutPreferences.getCurrent(), layoutName != userLayouts.currentLayoutName {
                    userLayouts.setCurrentLayout(name: layoutName)
                }
                
                let delay = Double(appSettings.modifierKeyDelay) / 1000.0
                
                if event.modifierFlags.contains(modifierKey) {
                    if !isFitting {
                        modifierKeyTask = DispatchWorkItem {
                            if isFitting {
                                if userLayouts.currentLayout.layoutType == .zone {
                                    userLayouts.currentLayout.layoutWindow.show(showSnapResizers: true)
                                } else {
                                    userLayouts.currentLayout.show()
                                }
                                if userLayouts.currentLayout.layoutType == .zone {
                                    _ = getHoveredSectionWindow()
                                }
                            }
                        }
                        
                        setIsFitting(true)
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: modifierKeyTask!)
                    }
                } else {
                    modifierKeyTask?.cancel()
                    modifierKeyTask = nil
                    
                    if isFitting {
                        setIsFitting(false)
                        if !isQuickSnapping {
                            userLayouts.currentLayout.hide()
                        }
                    }
                }
            }
            if isFitting && userLayouts.currentLayout.layoutType == .zone {
                _ = getHoveredSectionWindow()
            }
        }
    }
    
    private func monitorRightClick() {
        rightMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .rightMouseDown) { event in
            if !deskZonesReady.isReady || UserDefaults.standard.bool(forKey: "Squirky.Paused") { return }
            if event.buttonNumber != 1 { return }
            if !appSettings.snapWithRightClick { return }
            if isEditing { return }
            if isQuickSnapping { return }
            if isSnapResizing { return }
            if !isMovingAWindow { return }
            
            if !isFitting {
                if let layoutName = spaceLayoutPreferences.getCurrent()
                {
                    userLayouts.currentLayoutName = layoutName
                }

                userLayouts.currentLayout.show()
                if userLayouts.currentLayout.layoutType == .grid {
                    userLayouts.currentLayout.gridLayoutWindow?.setAnchorAtMousePosition()
                }
                setIsFitting(true)
            } else {
                userLayouts.currentLayout.hide()
                setIsFitting(false)
            }
        }
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        DeskSession.shared.finish()
        guard !DeskSession.shared.safeMode else { return }
        DeskActionBindings.shared.stop()
        DeskZoneTabs.shared.stop()
        DeskScreenshots.shared.stop()
        DeskMonitorControls.shared.stop()
        for token in [mouseDownMonitor, mouseDragMonitor, mouseUpMonitor, rightMouseMonitor, flagsMonitorToken] {
            if let token { NSEvent.removeMonitor(token) }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if DeskSession.shared.safeMode { return .terminateNow }
        return DeskScreenRecorder.shared.approveTermination() && DeskScreenshots.shared.approveTermination() ? .terminateNow : .terminateCancel
    }
}

@MainActor func showAccessibilityPermissionPopover() {
    DeskSettings.show(.privacy)
}

@MainActor func refreshAccessibilityPermissionIfGranted() {
    deskZonesReady.refreshAccess?()
}
