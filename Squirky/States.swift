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
import CoreGraphics
import AppKit

struct AppIdentity: Codable, Hashable {
    var bundleIdentifier: String?
    var localizedName: String?
    var executablePath: String?

    init(bundleIdentifier: String?, localizedName: String?, executablePath: String?) {
        self.bundleIdentifier = bundleIdentifier
        self.localizedName = localizedName
        self.executablePath = executablePath
    }

    init(app: NSRunningApplication) {
        self.bundleIdentifier = app.bundleIdentifier
        self.localizedName = app.localizedName
        self.executablePath = app.executableURL?.path
    }

    var stableKey: String? {
        if let bundleIdentifier, !bundleIdentifier.isEmpty {
            return bundleIdentifier.lowercased()
        }

        if let executablePath, !executablePath.isEmpty {
            return executablePath.lowercased()
        }

        if let localizedName, !localizedName.isEmpty {
            return localizedName.lowercased()
        }

        return nil
    }
}

struct CodableRect: Codable, Equatable {
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat

    init(rect: CGRect) {
        self.x = rect.origin.x
        self.y = rect.origin.y
        self.width = rect.size.width
        self.height = rect.size.height
    }

    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

struct GridSelectionSnapshot: Codable, Equatable {
    var minRow: Int
    var maxRow: Int
    var minCol: Int
    var maxCol: Int
}

struct ZoneAssignment: Codable, Equatable {
    var windowId: UInt32
    var appIdentity: AppIdentity?
    var screenNumber: Int
    var workspaceNumber: Int
    var layoutId: String
    var layoutName: String
    var zoneNumbers: [Int]
    var gridSelection: GridSelectionSnapshot?
    var originalFrame: CodableRect?
    var assignedAt: Date
    var displayUUID: String? = nil

    var primaryZoneNumber: Int {
        zoneNumbers.first ?? -1
    }
}

struct AppZoneHistoryEntry: Codable, Equatable {
    var appIdentity: AppIdentity
    var screenNumber: Int
    var workspaceNumber: Int
    var layoutId: String
    var layoutName: String
    var zoneNumbers: [Int]
    var gridSelection: GridSelectionSnapshot?
    var updatedAt: Date
    var wasTabGroup: Bool? = nil
    var displayUUID: String? = nil
}

struct AppZoneHistoryData: Codable {
    var version: Int = 1
    var history: [String: AppZoneHistoryEntry] = [:]
}

class OriginalWindowProperties {
    static var windowSizeMap: [UInt32: CGSize] = [:]
    static var windowPositionMap: [UInt32: CGPoint] = [:]
    
    static func update(windowID: UInt32) {
        let windowList = CGWindowListCopyWindowInfo(.optionIncludingWindow, windowID) as NSArray?
        
        guard let windowInfoList = windowList as? [[String: AnyObject]], let windowInfo = windowInfoList.first else {
            debugLog("Failed to retrieve window info")
            return
        }
        
        if let boundsDict = windowInfo[kCGWindowBounds as String] as? [String: CGFloat] {
            let width = boundsDict["Width"] ?? 0
            let height = boundsDict["Height"] ?? 0
            let size = CGSize(width: width, height: height)
            windowSizeMap[windowID] = size
            
            let x = boundsDict["X"] ?? 0
            let y = boundsDict["Y"] ?? 0
            let position = CGPoint(x: x, y: y)
            windowPositionMap[windowID] = position
        } else {
            debugLog("Failed to retrieve window bounds")
        }
    }
    
    static func getWindowSize(for windowID: UInt32) -> CGSize? {
        return windowSizeMap[windowID]
    }
    
    static func getWindowPosition(for windowID: UInt32) -> CGPoint? {
        return windowPositionMap[windowID]
    }

    static func getWindowFrame(for windowID: UInt32) -> CGRect? {
        guard let size = getWindowSize(for: windowID),
              let position = getWindowPosition(for: windowID)
        else { return nil }

        return CGRect(origin: position, size: size)
    }
}

class PlacedWindows {
    static var windows: [UInt32: Int] = [:]
    static var elements: [UInt32: AXUIElement] = [:]
    static var layouts: [UInt32: String] = [:]
    static var workspaces: [UInt32: Int] = [:]
    static var screens: [UInt32: Int] = [:]
    static var assignments: [UInt32: ZoneAssignment] = [:]
    
    static func place(windowId: UInt32, screenNumber: Int, workspaceNumber: Int, layoutName: String, sectionNumber: Int, element: AXUIElement) {
        place(windowId: windowId,
              screenNumber: screenNumber,
              workspaceNumber: workspaceNumber,
              layoutName: layoutName,
              zoneNumbers: [sectionNumber],
              gridSelection: nil,
              element: element)
    }

    static func place(windowId: UInt32,
                      screenNumber: Int,
                      workspaceNumber: Int,
                      layoutName: String,
                      zoneNumbers: [Int],
                      gridSelection: GridSelectionSnapshot?,
                      element: AXUIElement)
    {
        let normalizedZones = zoneNumbers.isEmpty ? [-1] : zoneNumbers.sorted()
        windows[windowId] = normalizedZones.first ?? -1
        elements[windowId] = element
        layouts[windowId] = layoutName
        screens[windowId] = screenNumber
        workspaces[windowId] = workspaceNumber

        let layout = userLayouts.layouts[layoutName]
        let identity = appIdentity(from: element)
        let assignment = ZoneAssignment(
            windowId: windowId,
            appIdentity: identity,
            screenNumber: screenNumber,
            workspaceNumber: workspaceNumber,
            layoutId: layout?.id ?? layoutName,
            layoutName: layoutName,
            zoneNumbers: normalizedZones,
            gridSelection: gridSelection,
            originalFrame: OriginalWindowProperties.getWindowFrame(for: windowId).map { CodableRect(rect: $0) },
            assignedAt: Date(),
            displayUUID: SpaceLayoutPreferences.displayUUID(for: screenNumber)
        )

        assignments[windowId] = assignment
        appZoneHistory.record(assignment: assignment)
        NotificationCenter.default.post(name: .deskZoneAssignmentsChanged, object: nil, userInfo: ["placedWindowID": windowId])
    }
    
    /// Same physical display, new WindowServer number. Keep snap time, tab
    /// membership, and history intact without moving the actual window.
    static func rebind(windowId: UInt32, toDisplayNumber number: Int) {
        guard var assignment = assignments[windowId] else { return }
        assignment.screenNumber = number
        screens[windowId] = number
        assignments[windowId] = assignment
    }

    /// Restore the original snap time and identity when undoing a workspace move.
    static func restore(_ assignment: ZoneAssignment, element: AXUIElement) {
        let id = assignment.windowId
        windows[id] = assignment.primaryZoneNumber
        elements[id] = element
        layouts[id] = assignment.layoutName
        screens[id] = assignment.screenNumber
        workspaces[id] = assignment.workspaceNumber
        assignments[id] = assignment
        NotificationCenter.default.post(name: .deskZoneAssignmentsChanged, object: nil, userInfo: ["placedWindowID": id])
    }

    static func unplace(windowId: UInt32) {
        windows.removeValue(forKey: windowId)
        elements.removeValue(forKey: windowId)
        layouts.removeValue(forKey: windowId)
        screens.removeValue(forKey: windowId)
        workspaces.removeValue(forKey: windowId)
        assignments.removeValue(forKey: windowId)
        NotificationCenter.default.post(name: .deskZoneAssignmentsChanged, object: nil, userInfo: ["removedWindowID": windowId])
    }
    
    static func isPlaced(windowId: UInt32) -> Bool {
        return windows.keys.contains(windowId)
    }
    
    static func isPlaced(layoutName: String, windowId: UInt32) -> Bool {
        return layouts.keys.contains(windowId) && layouts[windowId] == layoutName
    }

    static func assignment(for windowId: UInt32) -> ZoneAssignment? {
        assignments[windowId]
    }
}

class AppZoneHistory: UserData, ObservableObject {
    @Published private(set) var history: [String: AppZoneHistoryEntry] = [:]

    init() {
        super.init(name: "AppZoneHistory", data: "{}", fileName: "AppZoneHistory.json")
    }

    override func load() {
        super.load()

        guard let jsonData = data.data(using: .utf8) else { return }

        do {
            let decoded = try JSONDecoder().decode(AppZoneHistoryData.self, from: jsonData)
            history = decoded.history
        } catch {
            debugLog("Error parsing app zone history JSON: \(error)")
        }
    }

    override func save() {
        do {
            let decoded = AppZoneHistoryData(version: 1, history: history)
            let jsonData = try JSONEncoder().encode(decoded)
            if let jsonString = String(data: jsonData, encoding: .utf8) {
                data = jsonString
                super.save()
            }
        } catch {
            debugLog("Error encoding app zone history JSON: \(error)")
        }
    }

    func record(assignment: ZoneAssignment) {
        guard let identity = assignment.appIdentity,
              let key = identity.stableKey,
              !appSettings.isExcluded(appIdentity: identity)
        else { return }

        history[key] = AppZoneHistoryEntry(
            appIdentity: identity,
            screenNumber: assignment.screenNumber,
            workspaceNumber: assignment.workspaceNumber,
            layoutId: assignment.layoutId,
            layoutName: assignment.layoutName,
            zoneNumbers: assignment.zoneNumbers,
            gridSelection: assignment.gridSelection,
            updatedAt: Date(),
            wasTabGroup: history[key].map { old in
                old.wasTabGroup == true && old.displayUUID != nil && old.displayUUID == assignment.displayUUID &&
                old.workspaceNumber == assignment.workspaceNumber && old.layoutId == assignment.layoutId &&
                old.zoneNumbers == assignment.zoneNumbers && old.gridSelection == assignment.gridSelection
            } ?? false,
            displayUUID: assignment.displayUUID
        )
        save()
    }

    func history(for identity: AppIdentity?) -> AppZoneHistoryEntry? {
        guard let key = identity?.stableKey else { return nil }
        return history[key]
    }

    func rememberTabGroup(_ assignments: [ZoneAssignment]) {
        guard assignments.count > 1 else { return }
        var changed = false
        for assignment in assignments {
            guard let key = assignment.appIdentity?.stableKey,
                  var entry = history[key], entry.wasTabGroup != true,
                  entry.displayUUID != nil, entry.displayUUID == assignment.displayUUID,
                  entry.workspaceNumber == assignment.workspaceNumber,
                  entry.layoutId == assignment.layoutId,
                  entry.zoneNumbers == assignment.zoneNumbers,
                  entry.gridSelection == assignment.gridSelection else { continue }
            entry.wasTabGroup = true
            history[key] = entry
            changed = true
        }
        if changed { save() }
    }

    func forgetTabGroup(for identity: AppIdentity?) {
        guard let key = identity?.stableKey, var entry = history[key], entry.wasTabGroup == true else { return }
        entry.wasTabGroup = false
        history[key] = entry
        save()
    }
}

let appZoneHistory = AppZoneHistory()
