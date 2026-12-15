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
import Cocoa

struct ScreenSpacePair: Hashable, Codable {
    let screen: Int
    let space: Int
}

class SpaceLayoutPreferences: UserData, ObservableObject {
    @Published private(set) var revision = 0
    private var pendingLayoutRefresh: DispatchWorkItem?
    private var sleeping = false
    private var displayStore = DeskDisplayLayoutStore()
    private var storeURL: URL { filePath.deletingLastPathComponent().appendingPathComponent("DisplayLayouts.json") }
    var spaces: [ScreenSpacePair: String] = [:]
    static let defaultConfigFileName = "SpaceLayoutPreferences.json"

    override init(name: String = "SpaceLayoutPreferences", data: String = "{}", fileName: String = SpaceLayoutPreferences.defaultConfigFileName) {
        super.init(name: name, data: data, fileName: fileName)
    }

    static func displayUUID(for screenNumber: Int) -> String? {
        guard NSScreen.screens.contains(where: { getScreenNumber(screen: $0) == screenNumber }),
              let uuid = CGDisplayCreateUUIDFromDisplayID(CGDirectDisplayID(screenNumber))?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    static func connectedScreen(forDisplayUUID uuid: String?) -> NSScreen? {
        let screens = NSScreen.screens
        var identities = [Int: String]()
        for screen in screens {
            if let number = getScreenNumber(screen: screen), let identity = displayUUID(for: number) {
                identities[number] = identity
            }
        }
        guard let number = DeskRememberedDisplay.screenNumber(uuid: uuid, connected: identities) else { return nil }
        return screens.first { getScreenNumber(screen: $0) == number }
    }

    private func saveDisplayStore() {
        do { try JSONEncoder().encode(displayStore).write(to: storeURL, options: .atomic) }
        catch { debugLog("Could not save display layouts: \(error)") }
        revision += 1
        NotificationCenter.default.post(name: .deskZoneAssignmentsChanged, object: nil)
    }

    func set(screenNumber: Int, spaceNumber: Int, layoutName: String) {
        guard let identity = Self.displayUUID(for: screenNumber), let layout = userLayouts.layouts[layoutName] else { return }
        displayStore.set(display: identity, space: spaceNumber, layoutID: layout.id, perDesktop: appSettings.selectPerDesktopLayout)
        saveDisplayStore()
    }

    func get(screenNumber: Int, spaceNumber: Int) -> String? {
        guard let identity = Self.displayUUID(for: screenNumber) else { return nil }
        let valid = Set(userLayouts.layouts.values.map { $0.id })
        if let id = displayStore.layout(display: identity, space: spaceNumber,
            perDesktop: appSettings.selectPerDesktopLayout, validIDs: valid) {
            return userLayouts.layoutName(id: id)
        }
        if displayStore.displays.isEmpty,
           let legacy = spaces[ScreenSpacePair(screen: screenNumber, space: spaceNumber)], userLayouts.layouts[legacy] != nil {
            return legacy
        }
        // A removed preset must not inherit another monitor's active layout.
        return userLayouts.layouts["Side by Side"] != nil ? "Side by Side" : userLayouts.layouts.keys.sorted().first
    }

    /// Migration runs before views are presented, never inside a SwiftUI getter.
    @discardableResult
    func prepareConnectedDisplays() -> Bool {
        let screens = NSScreen.screens
        guard !sleeping, !screens.isEmpty else { return false }
        // Import numeric-ID preferences only during the first UUID migration.
        // After redocking, the same number can belong to a different monitor.
        let migrateLegacy = displayStore.displays.isEmpty
        var discovered: [String: DeskDisplayLayoutStore.Choice] = [:]
        for screen in screens {
            guard let number = getScreenNumber(screen: screen), let identity = Self.displayUUID(for: number),
                  let space = Self.getCurrentSpaceNumber(on: screen) else { return false }
            guard displayStore.displays[identity] == nil else { continue }
            let legacy = migrateLegacy ? spaces[ScreenSpacePair(screen: number, space: space)] : nil
            let fallback = CGDisplayIsBuiltin(CGDirectDisplayID(number)) != 0 ? "Side by Side" : "Split Screen"
            let name = legacy.flatMap { userLayouts.layouts[$0] != nil ? $0 : nil } ?? fallback
            guard let layout = userLayouts.layouts[name] else { continue }
            var choice = DeskDisplayLayoutStore.Choice(layoutID: layout.id)
            if migrateLegacy {
                for (pair, name) in spaces where pair.screen == number {
                    if let id = userLayouts.layouts[name]?.id { choice.desktops[String(pair.space)] = id }
                }
            }
            discovered[identity] = choice
        }
        if !discovered.isEmpty {
            displayStore.displays.merge(discovered) { existing, _ in existing }
            saveDisplayStore()
        }
        return true
    }

    func setCurrent(layoutName: String) {
        guard let (screenNumber, spaceNumber) = SpaceLayoutPreferences.getCurrentScreenAndSpace() else {
            debugLog("Unable to get the current screen and space")
            return
        }

        set(screenNumber: screenNumber, spaceNumber: spaceNumber, layoutName: layoutName)
    }

    func getCurrent() -> String? {
        guard let (screenNumber, spaceNumber) = SpaceLayoutPreferences.getCurrentScreenAndSpace() else {
            debugLog("Unable to get the current screen and space")
            return nil
        }

        debugLog("Getting layout for screen \(screenNumber) and space \(spaceNumber)")

        return get(screenNumber: screenNumber, spaceNumber: spaceNumber)
    }

    static func getCurrentScreenAndSpace() -> (Int, Int)? {
        guard let focusedScreen = getFocusedScreen() else { return nil }

        let screenIndex = getScreenNumber(screen: focusedScreen)

        guard let screenIndex else { return nil }
        guard let spaceNumber = getCurrentSpaceNumber(on: focusedScreen) else { return nil }

        debugLog("getCurrentScreenAndSpace(): screenIndex: \(screenIndex), spaceNumber: \(spaceNumber)")

        return (screenIndex, spaceNumber)
    }

    /// Capture a single synchronous read for all displays in one phase.
    /// Never carry it across an asynchronous window operation or wake.
    static func spaceSnapshot() -> (NSScreen?) -> Int? {
        let connection = CGSMainConnectionID()
        let activeSpaceID = CGSGetActiveSpace(connection)
        guard let managedSpaces = CGSCopyManagedDisplaySpaces(connection)?.takeRetainedValue() as? [[String: Any]] else {
            return { _ in nil }
        }
        return { screen in
            var identifier: String?
            if let screen {
                guard let number = getScreenNumber(screen: screen),
                      let uuid = SpaceLayoutPreferences.displayUUID(for: number) else { return nil }
                identifier = uuid
            }
            return DeskDisplaySpaceRules.currentNumber(display: identifier, activeSpaceID: activeSpaceID,
                                                       managedDisplays: managedSpaces)
        }
    }

    static func getCurrentSpaceNumber(on screen: NSScreen? = nil) -> Int? {
        spaceSnapshot()(screen)
    }

    override func save() {
        do {
            let jsonData = try JSONEncoder().encode(spaces)
            let jsonString = String(data: jsonData, encoding: .utf8) ?? "{}"
            data = jsonString
            super.save()
        } catch {
            debugLog("Error saving SpaceLayoutPreferences: \(error)")
        }
    }

    override func load() {
        super.load()
        if let data = try? Data(contentsOf: storeURL), let store = try? JSONDecoder().decode(DeskDisplayLayoutStore.self, from: data) {
            displayStore = store
        }
        do {
            if let jsonData = data.data(using: .utf8) {
                spaces = try JSONDecoder().decode([ScreenSpacePair: String].self, from: jsonData)
                debugLog("Preferences loaded successfully.")
            }
        } catch {
            debugLog("Error loading SpaceLayoutPreferences: \(error)")
        }
    }
    
    func switchToCurrent() {
        guard !sleeping, pendingLayoutRefresh == nil, let name = getCurrent(),
              userLayouts.currentLayoutName != name else { return }
        if isEditing { stopEditing() }
        userLayouts.currentLayout.hideAllWindows()
        userLayouts.currentLayoutName = name
    }

    private func hideLayoutControls() {
        if isEditing { stopEditing() }
        if #available(macOS 12.0, *), quickSnapper.isOpen { quickSnapper.close() }
        setIsFitting(false)
        layoutSwitcherPanel.hide()
        for layout in userLayouts.layouts.values { layout.hideAllWindows() }
    }

    private func scheduleLayoutRefresh(retries: Int = 4) {
        guard !sleeping else { return }
        pendingLayoutRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingLayoutRefresh = nil
            if !self.prepareConnectedDisplays() && retries > 0 {
                self.scheduleLayoutRefresh(retries: retries - 1)
                return
            }
            self.switchToCurrent()
            self.revision += 1
        }
        pendingLayoutRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func startObserving() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self, !self.sleeping else { return }
                self.sleeping = true
                self.pendingLayoutRefresh?.cancel()
                self.pendingLayoutRefresh = nil
                self.hideLayoutControls()
            }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.sleeping = false
                self?.scheduleLayoutRefresh()
            }
        }
        let changed: (Notification) -> Void = { [weak self] _ in
            guard let self, !self.sleeping else { return }
            if self.pendingLayoutRefresh == nil { self.hideLayoutControls() }
            self.scheduleLayoutRefresh()
        }
        workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                              object: nil, queue: .main, using: changed)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main, using: changed)
        scheduleLayoutRefresh()
    }
}
