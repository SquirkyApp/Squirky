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

import Cocoa
import ApplicationServices
import SwiftUI
import Accessibility
import CoreGraphics

var deskWindowManagementPaused: Bool { UserDefaults.standard.bool(forKey: "Squirky.Paused") }
var deskSnapRequests = DeskSnapRequests()

func cancelDeskSnapGesture() {
    deskSnapRequests.cancelAll()
    clearEdgeExpandResizePreview()
    if isFitting && !isQuickSnapping && !isEditing { userLayouts.currentLayout.hide() }
    layoutSwitcherPanel.hide()
    setIsFitting(false)
    isMovingAWindow = false
    movingWindowInfo = nil
    draggedWindowElement = nil
    draggedWindowInitialPosition = nil
    windowMovingOnScreen = nil
    placedWindowMoveStartPosition = nil
    toLeaveElement = nil
    toLeaveSectionWindow = nil
    toLeaveGridRect = nil
    previousPosition = nil
    previousVelocity = nil
    previousTime = nil
    shakeMagnitudeCount = 0
    resetMultiZoneSelection()
}

var userLayouts: UserLayouts = .init()
var layoutSwitcherPanel: LayoutSwitcherPanel = .init()
var updateState: UpdateState = .init()
var toLeaveElement: AXUIElement?
var toLeaveSectionWindow: SectionWindow?
var toLeaveGridRect: NSRect?

var isFitting = false
var isEditing = false
var isQuickSnapping = false
var isSnapResizing = false
var isSwitcherUsed = false

var movingWindowInfo: (element: AXUIElement, windowId: UInt32)?
var isMovingAWindow = false
var isSnapKeyDrivenFitting = false
var draggedWindowElement: AXUIElement?
var draggedWindowInitialPosition: CGPoint?
var selectedMultiZoneSectionNumbers: Set<Int> = []
var edgeExpandResizeInProgressWindowIDs: Set<UInt32> = []
var edgeExpandResizePreview: (layoutName: String, ownsFitting: Bool)?

var windowMovingOnScreen: NSScreen? = nil
var placedWindowMoveStartPosition: CGPoint?

func setIsFitting(_ fitting: Bool) {
    isFitting = fitting
    if !fitting {
        isSnapKeyDrivenFitting = false
    }
}

func isSnapKeyPressed() -> Bool {
    isModifierKeyPressed(named: appSettings.snapKey)
}

func isMultiZoneModifierPressed() -> Bool {
    appSettings.enableMultiZoneSpan && isModifierKeyPressed(named: appSettings.multiZoneModifierKey)
}

func isEdgeExpandResizeModifierPressed() -> Bool {
    isModifierKeyPressed(named: "Shift") &&
        isModifierKeyPressed(named: "Option") &&
        isModifierKeyPressed(named: "Control")
}

func isModifierKeyPressed(named modifierName: String) -> Bool {
    guard modifierName != "None" else { return false }

    let eventFlags = NSEvent.modifierFlags
    let sessionFlags = CGEventSource.flagsState(.combinedSessionState)

    let combined = eventFlags.union(NSEvent.ModifierFlags(rawValue: UInt(sessionFlags.rawValue)))
    return DeskZoneSpanRules.modifierPressed(named: modifierName, flags: combined)
}

func resetMultiZoneSelection() {
    selectedMultiZoneSectionNumbers.removeAll()

    for sectionWindow in userLayouts.currentLayout.layoutWindow.sectionWindows {
        sectionWindow.isSelectedForMultiZone = false
    }
}

func clearEdgeExpandResizePreview() {
    guard let preview = edgeExpandResizePreview else { return }

    if let layout = userLayouts.layouts[preview.layoutName] {
        for sectionWindow in layout.layoutWindow.sectionWindows {
            sectionWindow.isSelectedForMultiZone = false
            sectionWindow.isHovered = false
        }

        if preview.ownsFitting, !isQuickSnapping {
            layout.hide()
        }
    }

    if preview.ownsFitting {
        setIsFitting(false)
    }

    edgeExpandResizePreview = nil
    selectedMultiZoneSectionNumbers.removeAll()
}

private func updateEdgeExpandResizePreview(context: EdgeExpandResizeContext,
                                           targetZoneNumbers: [Int]) {
    let layoutWindow = context.layout.layoutWindow
    let ownsFitting = !isFitting
    let existingOwnsFitting = edgeExpandResizePreview?.ownsFitting

    if ownsFitting {
        setIsFitting(true)
    }

    if edgeExpandResizePreview?.layoutName != context.layoutName {
        clearEdgeExpandResizePreview()
    }

    edgeExpandResizePreview = (layoutName: context.layoutName,
                               ownsFitting: existingOwnsFitting ?? ownsFitting)

    layoutWindow.show()
    layoutSwitcherPanel.hide()

    let selectedNumbers = Set(targetZoneNumbers)
    selectedMultiZoneSectionNumbers = selectedNumbers

    for sectionWindow in layoutWindow.sectionWindows {
        let isSelected = selectedNumbers.contains(sectionWindow.number)
        sectionWindow.isSelectedForMultiZone = isSelected
        sectionWindow.isHovered = isSelected
        if isSelected {
            sectionWindow.window.orderFrontRegardless()
        }
    }
}

func updateMultiZoneSelection(with hoveredSectionWindow: SectionWindow?,
                              mouseLocation: NSPoint,
                              on screen: NSScreen) {
    guard !isEdgeExpandResizeModifierPressed() else {
        resetMultiZoneSelection()
        return
    }

    guard isMultiZoneModifierPressed() else {
        resetMultiZoneSelection()
        return
    }

    guard let anchorNumber = sectionNumberContaining(mouseLocation: mouseLocation, on: screen) ??
            hoveredSectionWindow?.number,
          anchorNumber > 0
    else {
        selectedMultiZoneSectionNumbers.removeAll()
        return
    }

    var candidateNumbers = spanCandidateSectionNumbers(anchorNumber: anchorNumber,
                                                       mouseLocation: mouseLocation,
                                                       on: screen)

    if candidateNumbers.count > 1,
       validSpanZoneAXRect(layout: userLayouts.currentLayout,
                           sectionNumbers: Array(candidateNumbers),
                           on: screen) == nil {
        candidateNumbers = [anchorNumber]
    }

    selectedMultiZoneSectionNumbers = candidateNumbers
}

private func spanCandidateSectionNumbers(anchorNumber: Int,
                                         mouseLocation: NSPoint,
                                         on screen: NSScreen) -> Set<Int> {
    if let seamNumbers = sharedSeamSectionNumbers(anchorNumber: anchorNumber,
                                                  mouseLocation: mouseLocation,
                                                  on: screen),
       validSpanZoneAXRect(layout: userLayouts.currentLayout,
                           sectionNumbers: Array(seamNumbers),
                           on: screen) != nil {
        return seamNumbers
    }

    return [anchorNumber]
}

private func sharedSeamSectionNumbers(anchorNumber: Int,
                                      mouseLocation: NSPoint,
                                      on screen: NSScreen) -> Set<Int>? {
    let edgeThreshold = DeskZoneSpanRules.hoverThreshold(appSettings.multiZoneEdgeThreshold)
    guard edgeThreshold > 0 else { return nil }

    let zoneRects = userLayouts.currentLayout.sectionConfigs.compactMap { number, sectionConfig -> (number: Int, rect: NSRect)? in
        guard number > 0 else { return nil }

        let rect = sectionConfig.getRect(on: screen)
        guard rect.width > 1, rect.height > 1 else { return nil }
        return (number, rect)
    }

    var bestMatch: (numbers: Set<Int>, distance: CGFloat)?

    for leftIndex in zoneRects.indices {
        for rightIndex in zoneRects.indices where rightIndex > leftIndex {
            let first = zoneRects[leftIndex]
            let second = zoneRects[rightIndex]
            guard first.number == anchorNumber || second.number == anchorNumber else { continue }
            // An invalid nearby pair must not mask another valid shared edge.
            guard validSpanZoneAXRect(layout: userLayouts.currentLayout,
                                     sectionNumbers: [first.number, second.number], on: screen) != nil else { continue }

            if let distance = verticalSeamDistance(mouseLocation: mouseLocation,
                                                   first: first.rect,
                                                   second: second.rect,
                                                   threshold: edgeThreshold),
               bestMatch == nil || distance < bestMatch!.distance {
                bestMatch = ([first.number, second.number], distance)
            }

            if let distance = horizontalSeamDistance(mouseLocation: mouseLocation,
                                                     first: first.rect,
                                                     second: second.rect,
                                                     threshold: edgeThreshold),
               bestMatch == nil || distance < bestMatch!.distance {
                bestMatch = ([first.number, second.number], distance)
            }
        }
    }

    return bestMatch?.numbers
}

private func sectionNumberContaining(mouseLocation: NSPoint, on screen: NSScreen) -> Int? {
    userLayouts.currentLayout.sectionConfigs
        .filter { number, sectionConfig in
            number > 0 && sectionConfig.getRect(on: screen).contains(mouseLocation)
        }
        .sorted { first, second in
            let firstRect = first.value.getRect(on: screen)
            let secondRect = second.value.getRect(on: screen)
            return (firstRect.width * firstRect.height) < (secondRect.width * secondRect.height)
        }
        .first?
        .key
}

private func verticalSeamDistance(mouseLocation: NSPoint,
                                  first: NSRect,
                                  second: NSRect,
                                  threshold: CGFloat) -> CGFloat? {
    let overlapMinY = max(first.minY, second.minY)
    let overlapMaxY = min(first.maxY, second.maxY)
    guard overlapMaxY >= overlapMinY,
          mouseLocation.y >= overlapMinY,
          mouseLocation.y <= overlapMaxY
    else { return nil }

    let seamCandidates = [
        abs(first.maxX - second.minX) <= threshold ? first.maxX : nil,
        abs(second.maxX - first.minX) <= threshold ? second.maxX : nil
    ].compactMap { $0 }

    return seamCandidates
        .map { abs(mouseLocation.x - $0) }
        .filter { $0 <= threshold }
        .min()
}

private func horizontalSeamDistance(mouseLocation: NSPoint,
                                    first: NSRect,
                                    second: NSRect,
                                    threshold: CGFloat) -> CGFloat? {
    let overlapMinX = max(first.minX, second.minX)
    let overlapMaxX = min(first.maxX, second.maxX)
    guard overlapMaxX >= overlapMinX,
          mouseLocation.x >= overlapMinX,
          mouseLocation.x <= overlapMaxX
    else { return nil }

    let seamCandidates = [
        abs(first.maxY - second.minY) <= threshold ? first.maxY : nil,
        abs(second.maxY - first.minY) <= threshold ? second.maxY : nil
    ].compactMap { $0 }

    return seamCandidates
        .map { abs(mouseLocation.y - $0) }
        .filter { $0 <= threshold }
        .min()
}

func checkSnapKeyOnWindowMoveStart() {
    if !deskZonesReady.isReady { return }

    if isSnapKeyPressed() {
        beginSnapKeyFitting()
    }
}

func beginSnapKeyFitting() {
    guard !deskWindowManagementPaused, !DeskZoneTabs.shared.displayChangeInProgress else { return }
    guard deskZonesReady.isReady,
          appSettings.snapKey != "None",
          !isEditing,
          !isSnapResizing,
          !isQuickSnapping
    else { return }

    if let layoutName = spaceLayoutPreferences.getCurrent()
    {
        userLayouts.setCurrentLayout(name: layoutName)
    }

    isSnapKeyDrivenFitting = true

    if isFitting { return }

    setIsFitting(true)
    isSnapKeyDrivenFitting = true

    let currentLayout = userLayouts.currentLayout

    switch currentLayout.layoutType {
    case .zone:
        currentLayout.layoutWindow.show()
    case .grid:
        currentLayout.gridLayoutWindow?.show()
        currentLayout.gridLayoutWindow?.setAnchorAtMousePosition()
    }
}

func stopSnapKeyFittingIfNeeded() {
    guard isSnapKeyDrivenFitting else { return }

    isSnapKeyDrivenFitting = false
    setIsFitting(false)
    resetMultiZoneSelection()

    if !isQuickSnapping {
        userLayouts.currentLayout.hide()
    }
}

let spaceLayoutPreferences = SpaceLayoutPreferences()

func getWindowUnderMouse() -> (element: AXUIElement, windowId: UInt32)? {
    let mouseLocation = DisplayCoordinates.current.axPoint(fromAppKit: NSEvent.mouseLocation)
    
    guard let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
        return nil
    }
    
    for windowInfo in windowList {
        guard let bounds = windowInfo[kCGWindowBounds as String] as? [String: CGFloat],
              let windowLayer = windowInfo[kCGWindowLayer as String] as? Int,
              let windowId = windowInfo[kCGWindowNumber as String] as? UInt32 else {
            continue
        }
        
        if windowLayer != 0 { continue }
        
        let x = bounds["X"] ?? 0
        let y = bounds["Y"] ?? 0
        let width = bounds["Width"] ?? 0
        let height = bounds["Height"] ?? 0
        
        if mouseLocation.x >= x && mouseLocation.x <= x + width &&
           mouseLocation.y >= y && mouseLocation.y <= y + height {
            
            if let element = retrieveFreshWindowElement(for: windowId) {
                var subroleRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success {
                    if let subrole = subroleRef as? String, subrole == kAXStandardWindowSubrole {
                        return (element: element, windowId: windowId)
                    }
                }
            }
        }
    }
    
    return nil
}

func onMouseDown(event: NSEvent) {
    guard !deskWindowManagementPaused, !DeskZoneTabs.shared.displayChangeInProgress else { return }
    deskSnapRequests.cancelAll()
    DeskZoneTabs.shared.cancelFrameReservationForUserInput()
    guard !DeskZoneTabs.shared.isHandlingStackMove,
          !DeskZoneTabs.shared.ownsStrip(at: NSEvent.mouseLocation) else { return }
    draggedWindowElement = nil
    draggedWindowInitialPosition = nil
    movingWindowInfo = nil
    isMovingAWindow = false
    resetMultiZoneSelection()

    if let preferredLayoutName = spaceLayoutPreferences.getCurrent() {
        userLayouts.currentLayoutName = preferredLayoutName
    }

    captureDraggedWindowIfNeeded()

    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(50)) {
        guard !deskWindowManagementPaused, NSEvent.pressedMouseButtons & 1 != 0,
              !DeskZoneTabs.shared.isHandlingStackMove else { return }
        captureDraggedWindowIfNeeded()
    }
}

func startEditing() {
    setIsFitting(false)
    isEditing = true
    userLayouts.currentLayout.layoutWindow.startEditing()
}

func stopEditing() {
    setIsFitting(false)
    isEditing = false
    userLayouts.currentLayout.layoutWindow.stopEditing()
}

@discardableResult
func toggleEditing() -> Bool {
    setIsFitting(false)
    isEditing = !isEditing
    if isEditing {
        userLayouts.currentLayout.layoutWindow.startEditing()
    } else {
        userLayouts.currentLayout.layoutWindow.stopEditing()
    }
    return isEditing
}

func getMenuBarHeight() -> CGFloat? {
    if let screen = NSScreen.main {
        let fullHeight = screen.frame.height
        let visibleHeight = screen.visibleFrame.height
        let menuBarHeight = fullHeight - visibleHeight
        return menuBarHeight
    }
    return nil
}

func getWindowSizeAndPosition(from windowID: UInt32) -> (CGSize?, CGPoint?) {
    let windowList = CGWindowListCopyWindowInfo(.optionIncludingWindow, windowID) as NSArray?
    
    guard let windowInfoList = windowList as? [[String: AnyObject]], let windowInfo = windowInfoList.first else {
        debugLog("Failed to retrieve window info")
        return (nil, nil)
    }
    
    if let boundsDict = windowInfo[kCGWindowBounds as String] as? [String: CGFloat] {
        let x = boundsDict["X"] ?? 0
        let y = boundsDict["Y"] ?? 0
        let width = boundsDict["Width"] ?? 0
        let height = boundsDict["Height"] ?? 0
        
        let size = CGSize(width: width, height: height)
        let position = CGPoint(x: x, y: y)
        return (size, position)
    } else {
        debugLog("Failed to retrieve window bounds")
        return (nil, nil)
    }
}

func getWindowID(from axElement: AXUIElement) -> UInt32? {
    var windowID: UInt32 = 0
    let result = _AXUIElementGetWindow(axElement, &windowID)

    if result == .success {
        return windowID
    } else {
        debugLog("Failed to get window ID, error code: \(result.rawValue)")
        return nil
    }
}

func onObserverNotification(observer: AXObserver, element: AXUIElement, notification: CFString, refcon: UnsafeMutableRawPointer?) {
    if isEditing { return }
    if isSnapResizing { return }

    if notification as String == kAXWindowCreatedNotification {
        handleWindowCreated(element: element)
        return
    }
    
    var result: AXError
    
    var roleRef: CFTypeRef?
    result = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
    let role = roleRef as? String ?? "Unknown"
    
    if role != kAXWindowRole {
        return
    }
    
    var app: CFTypeRef?
    result = AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &app)
    guard result == .success, let appElement = axElement(from: app) else {
        return
    }
    
    var title: CFTypeRef?
    result = AXUIElementCopyAttributeValue(appElement, kAXTitleAttribute as CFString, &title)
    if result != .success {
        title = "" as CFTypeRef
    }
    let appTitle = title as? String ?? ""
 
    switch notification as String {
    case kAXWindowMovedNotification:
        var position: CGPoint = .zero
        var positionRef: CFTypeRef?
        result = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionRef)
        if result == .success {
            position = axValueAsPoint(positionRef) ?? .zero
        }
        
        onWindowMoved(observer: observer, element: element, notification: notification, title: appTitle, position: position)
        
        break
    case kAXWindowResizedNotification:
        guard let frame = getElementSizeAndPosition(element: element) else { return }
        onWindowResized(element: element,
                        position: frame.position,
                        size: frame.size)
        break
    case kAXUIElementDestroyedNotification:
        if let windowId = getWindowID(from: element) {
            PlacedWindows.unplace(windowId: windowId)
        }
        debugLog("App exited: \(appTitle)")
        break
    default:
        break
    }
}

private func handleWindowCreated(element: AXUIElement) {
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(200)) {
        guard let windowElement = resolveCreatedWindow(from: element) else { return }
        guard isStandardWindow(windowElement) else { return }
        guard !isElementExcludedFromSnapping(windowElement) else { return }

        var pid: pid_t = 0
        if AXUIElementGetPid(windowElement, &pid) == .success,
           let delegate = NSApp.delegate as? AppDelegate
        {
            delegate.startObserving(pid: pid, element: windowElement)
        }

        restoreWindowToLastZoneIfNeeded(element: windowElement)
    }
}

private var pendingTabRestores = Set<String>()

/// Reopen one window per app into its last known tab group, only while the
/// original display, desktop and layout are available. Never move a second
/// window of an app that already has a managed member.
func restoreReopenedTabWindow(_ element: AXUIElement) {
    guard !deskWindowManagementPaused, !DeskZoneTabs.shared.displayChangeInProgress else { return }
    if let key = appIdentity(from: element)?.stableKey {
        let stale = PlacedWindows.assignments.values.filter { assignment in
            guard assignment.appIdentity?.stableKey == key,
                  let oldElement = PlacedWindows.elements[assignment.windowId] else { return false }
            var pid: pid_t = 0
            guard AXUIElementGetPid(oldElement, &pid) == .success else { return true }
            return NSRunningApplication(processIdentifier: pid)?.isTerminated != false
        }.map(\.windowId)
        for id in stale { PlacedWindows.unplace(windowId: id) }
    }
    guard DeskZoneTabs.shared.enabled, !isEditing, !isFitting, !isSnapResizing, !isQuickSnapping,
          NSEvent.pressedMouseButtons == 0, isStandardWindow(element),
          isElementResizable(element: element), !isElementExcludedFromSnapping(element),
          let identity = appIdentity(from: element), let key = identity.stableKey,
          !pendingTabRestores.contains(key),
          let history = appZoneHistory.history(for: identity), history.wasTabGroup == true,
          let windowID = getWindowID(from: element), !PlacedWindows.isPlaced(windowId: windowID),
          !PlacedWindows.assignments.values.contains(where: { $0.appIdentity?.stableKey == key }),
          let screen = SpaceLayoutPreferences.connectedScreen(forDisplayUUID: history.displayUUID),
          let number = getScreenNumber(screen: screen),
          SpaceLayoutPreferences.getCurrentSpaceNumber(on: screen) == history.workspaceNumber,
          let layout = userLayouts.layout(forID: history.layoutId),
          let layoutName = userLayouts.layoutName(id: history.layoutId),
          spaceLayoutPreferences.get(screenNumber: number, spaceNumber: history.workspaceNumber) == layoutName else { return }

    let target: CGRect?
    if let grid = history.gridSelection, let config = layout.gridConfig, layout.layoutType == .grid {
        target = config.getSelectionAXRect(fromRow: grid.minRow, fromCol: grid.minCol,
                                           toRow: grid.maxRow, toCol: grid.maxCol, on: screen)
    } else if layout.layoutType == .zone {
        target = validSpanZoneAXRect(layout: layout, sectionNumbers: history.zoneNumbers, on: screen)
    } else { target = nil }
    guard let full = target else { return }
    let tabKey = DeskZoneTabKey(display: number, space: history.workspaceNumber, layoutID: history.layoutId,
                                zones: history.zoneNumbers, grid: history.gridSelection.map { [$0.minRow, $0.maxRow, $0.minCol, $0.maxCol] })
    let targetFrame = DeskZoneTabs.shared.snapFrame(in: full, key: tabKey)
    let currentDesktop = DeskZoneTabs.shared.placementStillValid()
    pendingTabRestores.insert(key)
    OriginalWindowProperties.update(windowID: windowID)
    func destinationIsCurrent() -> Bool {
        guard currentDesktop(), !DeskZoneTabs.shared.displayChangeInProgress,
              let current = SpaceLayoutPreferences.connectedScreen(forDisplayUUID: history.displayUUID),
              getScreenNumber(screen: current) == number,
              SpaceLayoutPreferences.getCurrentSpaceNumber(on: current) == history.workspaceNumber else { return false }
        return spaceLayoutPreferences.get(screenNumber: number, spaceNumber: history.workspaceNumber) == layoutName
    }
    resizeAndMoveWindow(element: element, newPosition: targetFrame.origin, newSize: targetFrame.size, retries: 2,
                        useFallback: false, canApply: destinationIsCurrent)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
        defer { pendingTabRestores.remove(key) }
        guard DeskZoneTabs.shared.enabled, !PlacedWindows.isPlaced(windowId: windowID),
              NSEvent.pressedMouseButtons == 0,
              let actual = getElementSizeAndPosition(element: element),
              DeskZoneTabRules.matchesZone(CGRect(origin: actual.position, size: actual.size), zone: targetFrame, tolerance: 4),
              appZoneHistory.history(for: identity) == history,
              destinationIsCurrent() else { return }
        PlacedWindows.place(windowId: windowID, screenNumber: number,
                            workspaceNumber: history.workspaceNumber, layoutName: layoutName,
                            zoneNumbers: history.zoneNumbers, gridSelection: history.gridSelection, element: element)
    }
}

private func resolveCreatedWindow(from element: AXUIElement) -> AXUIElement? {
    if isStandardWindow(element) {
        return element
    }

    var focusedWindowRef: CFTypeRef?
    if AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &focusedWindowRef) == .success,
       let focusedWindow = axElement(from: focusedWindowRef),
       isStandardWindow(focusedWindow)
    {
        return focusedWindow
    }

    var windowListRef: CFTypeRef?
    if AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &windowListRef) == .success,
       let windows = windowListRef as? [AXUIElement]
    {
        return windows.first(where: { isStandardWindow($0) })
    }

    return nil
}

func isStandardWindow(_ element: AXUIElement) -> Bool {
    var roleRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
          let role = roleRef as? String,
          role == kAXWindowRole
    else { return false }

    var subroleRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef) == .success,
          let subrole = subroleRef as? String
    else { return false }

    return subrole == kAXStandardWindowSubrole
}

func restoreWindowToLastZoneIfNeeded(element: AXUIElement) {
    guard !deskWindowManagementPaused, !DeskZoneTabs.shared.displayChangeInProgress else { return }
    if appZoneHistory.history(for: appIdentity(from: element))?.wasTabGroup == true, DeskZoneTabs.shared.enabled {
        restoreReopenedTabWindow(element)
        return
    }
    guard appSettings.moveNewWindowsToLastZone,
          !isFitting,
          !isEditing,
          !isSnapResizing,
          !isQuickSnapping,
          isElementResizable(element: element),
          !isElementExcludedFromSnapping(element)
    else { return }

    guard let identity = appIdentity(from: element),
          let history = appZoneHistory.history(for: identity),
          let windowId = getWindowID(from: element),
          !PlacedWindows.isPlaced(windowId: windowId),
          let screen = getFocusedScreen(),
          let (screenNumber, workspaceNumber) = SpaceLayoutPreferences.getCurrentScreenAndSpace()
    else { return }

    let layoutName = userLayouts.layoutName(id: history.layoutId) ?? history.layoutName
    guard let layout = userLayouts.layout(forID: history.layoutId) ?? userLayouts.layouts[history.layoutName] else {
        return
    }

    let targetRect: NSRect?
    let zoneNumbers: [Int]
    let gridSelection: GridSelectionSnapshot?

    switch layout.layoutType {
    case .zone:
        targetRect = validSpanZoneAXRect(layout: layout, sectionNumbers: history.zoneNumbers, on: screen)
        zoneNumbers = history.zoneNumbers
        gridSelection = nil
    case .grid:
        if let snapshot = history.gridSelection,
           let gridConfig = layout.gridConfig
        {
            targetRect = gridConfig.getSelectionAXRect(
                fromRow: snapshot.minRow,
                fromCol: snapshot.minCol,
                toRow: snapshot.maxRow,
                toCol: snapshot.maxCol,
                on: screen
            )
            zoneNumbers = [-1]
            gridSelection = snapshot
        } else {
            targetRect = nil
            zoneNumbers = []
            gridSelection = nil
        }
    }

    guard let targetRect else { return }

    OriginalWindowProperties.update(windowID: windowId)
    resizeAndMoveWindow(
        element: element,
        newPosition: targetRect.origin,
        newSize: targetRect.size,
        retries: 10
    )

    PlacedWindows.place(windowId: windowId,
                        screenNumber: screenNumber,
                        workspaceNumber: workspaceNumber,
                        layoutName: layoutName,
                        zoneNumbers: zoneNumbers,
                        gridSelection: gridSelection,
                        element: element)
}

let shakeCoolDown: TimeInterval = 0.75

var previousPosition: CGPoint?
var previousVelocity: CGPoint?
var previousTime: TimeInterval?
var lastShakeTime: TimeInterval = 0

let shakeClearInterval: TimeInterval = 0.25
var lastShakeClearTime: TimeInterval = 0

var shakeMagnitudeCount: CGFloat = 0

var justDidMouseUp = false

func getHoveredSectionWindow() -> SectionWindow? {
    var hoveredSectionWindow: SectionWindow?
    
    guard let focusedScreen = getFocusedScreen() else {
        for layout in userLayouts.layouts.values {
            for sectionWindow in layout.layoutWindow.sectionWindows {
                sectionWindow.isHovered = false
            }
        }
        
        return nil
    }
    
    let mouseLocation = NSEvent.mouseLocation
    
    if isFitting {
        let screenFrame = focusedScreen.visibleFrame

        if appSettings.snapHighlightStrategy != .centerProximity && appSettings.prioritizeCenterToSnap {
            for sectionWindow in userLayouts.currentLayout.layoutWindow.sectionWindows {
                let bounds = sectionWindow.getBounds(for: focusedScreen)
                let width = bounds.widthPercentage * screenFrame.width
                let height = bounds.heightPercentage * screenFrame.height
                let centerX = screenFrame.origin.x + (bounds.xPercentage * screenFrame.width) + (width / 2)
                let centerY = screenFrame.maxY - (bounds.yPercentage * screenFrame.height) - (height / 2)
                let x = centerX - 50
                let y = centerY - 50
                
                if mouseLocation.x > x && mouseLocation.x < x + 100 && mouseLocation.y > y && mouseLocation.y < y + 100 {
                    hoveredSectionWindow = sectionWindow
                    break
                }
            }
        }
        
        if hoveredSectionWindow == nil {
            let sortedSectionWindows: [SectionWindow]
            
            if appSettings.snapHighlightStrategy == .centerProximity {
                sortedSectionWindows = userLayouts.currentLayout.layoutWindow.sectionWindows.sorted {
                    let bounds1 = $0.getBounds(for: focusedScreen)
                    let width1 = bounds1.widthPercentage * screenFrame.width
                    let height1 = bounds1.heightPercentage * screenFrame.height
                    let center1X = screenFrame.origin.x + bounds1.xPercentage * screenFrame.width + width1 / 2
                    let center1Y = screenFrame.maxY - bounds1.yPercentage * screenFrame.height - height1 / 2
                    let distance1 = sqrt(pow(mouseLocation.x - center1X, 2) + pow(mouseLocation.y - center1Y, 2))
                    
                    let bounds2 = $1.getBounds(for: focusedScreen)
                    let width2 = bounds2.widthPercentage * screenFrame.width
                    let height2 = bounds2.heightPercentage * screenFrame.height
                    let center2X = screenFrame.origin.x + bounds2.xPercentage * screenFrame.width + width2 / 2
                    let center2Y = screenFrame.maxY - bounds2.yPercentage * screenFrame.height - height2 / 2
                    let distance2 = sqrt(pow(mouseLocation.x - center2X, 2) + pow(mouseLocation.y - center2Y, 2))
                    
                    return distance1 < distance2
                }
            } else {
                sortedSectionWindows = userLayouts.currentLayout.layoutWindow.sectionWindows.sorted {
                    let frame1 = $0.window.frame
                    let frame2 = $1.window.frame
                    return (frame1.width * frame1.height) < (frame2.width * frame2.height)
                }
            }
            
            for sectionWindow in sortedSectionWindows {
                let bounds = sectionWindow.getBounds(for: focusedScreen)
                let width = bounds.widthPercentage * screenFrame.width
                let height = bounds.heightPercentage * screenFrame.height
                let x = screenFrame.origin.x + bounds.xPercentage * screenFrame.width
                let y = screenFrame.maxY - bounds.yPercentage * screenFrame.height - height
                
                if mouseLocation.x > x && mouseLocation.x < x + width && mouseLocation.y > y && mouseLocation.y < y + height {
                    hoveredSectionWindow = sectionWindow
                    break
                }
            }
        }
    }

    updateMultiZoneSelection(with: hoveredSectionWindow, mouseLocation: mouseLocation, on: focusedScreen)

    for sectionWindow in userLayouts.currentLayout.layoutWindow.sectionWindows {
        let isSelected = selectedMultiZoneSectionNumbers.contains(sectionWindow.number)
        sectionWindow.isSelectedForMultiZone = isSelected
        sectionWindow.isHovered = (sectionWindow === hoveredSectionWindow) || isSelected
    }
    
    if let hoveredSectionWindow = hoveredSectionWindow {
        hoveredSectionWindow.window.orderFront(nil)
    }
    
    return hoveredSectionWindow
}

func onWindowMoved(observer: AXObserver, element: AXUIElement, notification: CFString, title: String, position: CGPoint) {
    guard !deskWindowManagementPaused, !DeskZoneTabs.shared.displayChangeInProgress else { return }
    guard !DeskZoneTabs.shared.isMovingStackWindow(element) else { return }
    guard deskZonesReady.isReady else { return }

    if let movingOnScreen = windowMovingOnScreen {
        if let screen = getFocusedScreen(), screen != movingOnScreen {
            movingWindowInfo = (element: element, windowId: getWindowID(from: element) ?? 0)
            windowMovingOnScreen = screen
            
            for layout in userLayouts.layouts.values {
                if layout.layoutType == .zone {
                    for sectionWindow in layout.layoutWindow.sectionWindows {
                        sectionWindow.isHovered = false
                        sectionWindow.window.orderOut(nil)
                    }
                } else {
                    layout.gridLayoutWindow?.hide()
                }
            }
            
            if let layoutName = spaceLayoutPreferences.getCurrent() {
                userLayouts.currentLayoutName = layoutName
            }
            
            if isFitting {
                let currentLayout = userLayouts.currentLayout
                switch currentLayout.layoutType {
                    case .zone:
                        currentLayout.layoutWindow.show()
                    case .grid:
                        isFitting = false
                    }
            } else if appSettings.enableLayoutSwitcher {
                layoutSwitcherPanel.move(to: screen)
            }

            toLeaveElement = nil
            toLeaveSectionWindow = nil
            toLeaveGridRect = nil

            return
        }
    }
    
    windowMovingOnScreen = getFocusedScreen()
    
    if appSettings.shakeToSnap && !isSwitcherUsed {
        let currentTime = Date().timeIntervalSince1970
        
        if lastShakeClearTime + shakeClearInterval >= currentTime {
            lastShakeTime = currentTime
            shakeMagnitudeCount = 0
        }
    }
    
    guard !isEditing,
          !isSnapResizing,
          !isQuickSnapping
    else { return }
    
    var subroleRef: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subroleRef)
    
    let subrole = subroleRef as? String ?? "Unknown"
    
    if subrole != kAXStandardWindowSubrole {
        return
    }
    
    var roleRef: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef)
    
    let role = roleRef as? String ?? "Unknown"
    
    if role != kAXWindowRole {
        debugLog("Element is not a window! Role: \(role), Subrole: \(subrole)")
        return
    }

    if isElementExcludedFromSnapping(element) {
        return
    }
    
    if NSEvent.pressedMouseButtons & 1 != 0 {
        isMovingAWindow = true
        checkSnapKeyOnWindowMoveStart()

        if isMultiZoneModifierPressed() {
            layoutSwitcherPanel.hide()
        }
        
        if appSettings.enableLayoutSwitcher && !isFitting && !isMultiZoneModifierPressed(),
           let screen = getFocusedScreen() {
            layoutSwitcherPanel.showActualMode(on: screen)
        }
    }

    let currentLayout = userLayouts.currentLayout

    switch currentLayout.layoutType {
        case .zone:
            if let hoveredSectionWindow = getHoveredSectionWindow() {
                toLeaveElement = element
                toLeaveSectionWindow = hoveredSectionWindow
            }
        case .grid:
            if isFitting {
                currentLayout.gridLayoutWindow?.updateSelectionToMousePosition()
                toLeaveElement = element
                toLeaveGridRect = currentLayout.gridLayoutWindow?.getSelectionAXRect()
            }
    }
    
    guard let windowId = getWindowID(from: element) else {
        debugLog("Failed to get window ID")
        return
    }
    
    let isPlaced = PlacedWindows.isPlaced(windowId: windowId)
    let originalSize = OriginalWindowProperties.getWindowSize(for: windowId)

    if isPlaced && appSettings.enableEdgeExpandSnap && isEdgeExpandResizeModifierPressed() {
        return
    }
    
    if isPlaced && !justDidMouseUp &&
        (!appSettings.onlyFallbackToPreviousSizeWithUserEvent || (NSEvent.pressedMouseButtons & 0x1) != 0)
    {
        if placedWindowMoveStartPosition == nil {
            placedWindowMoveStartPosition = position
        }
        
        if let startPosition = placedWindowMoveStartPosition {
            let distanceMoved = sqrt(pow(position.x - startPosition.x, 2) +
                                     pow(position.y - startPosition.y, 2))
            
            if distanceMoved > 10 {
                placedWindowMoveStartPosition = nil
                appZoneHistory.forgetTabGroup(for: PlacedWindows.assignment(for: windowId)?.appIdentity)
                PlacedWindows.unplace(windowId: windowId)
                
                if appSettings.fallbackToPreviousSize {
                    if let originalSize,
                       case let (currentSize?, currentPosition?) = getWindowSizeAndPosition(from: windowId)
                    {
                        let mouseLocation = NSEvent.mouseLocation
                        let relativeX = (mouseLocation.x - currentPosition.x) / currentSize.width

                        let widthDifference = currentSize.width - originalSize.width
                        if widthDifference != 0 {
                            let newXPosition = mouseLocation.x - (originalSize.width * relativeX)
                            
                            resizeAndMoveWindow(element: element,
                                                newPosition: CGPoint(x: newXPosition, y: currentPosition.y),
                                                newSize: originalSize)
                        }
                    } else if let originalSize {
                        resizeWindow(element: element, newSize: originalSize)
                        debugLog("Window resized to original size!")
                    }
                }
            } else {
                return
            }
        }
    }
    
    justDidMouseUp = false
    placedWindowMoveStartPosition = nil
    
    if isPlaced {
        return
    }
    
    if appSettings.shakeToSnap && !isSwitcherUsed {
        let isSnapKeyPressed = isSnapKeyPressed()

        guard !isSnapKeyPressed else { return }
        
        let dependingPosition = NSEvent.mouseLocation
        let currentTime = Date().timeIntervalSince1970

        if let previousPosition = previousPosition, let previousTime = previousTime {
            let deltaTime = currentTime - previousTime
            let deltaPosition = CGPoint(x: dependingPosition.x - previousPosition.x, y: dependingPosition.y - previousPosition.y)
            let currentVelocity = CGPoint(x: deltaPosition.x / CGFloat(deltaTime), y: deltaPosition.y / CGFloat(deltaTime))

            if let previousVelocity = previousVelocity {
                let oppositeDirectionOnX = (currentVelocity.x > 0 && previousVelocity.x < 0) || (currentVelocity.x < 0 && previousVelocity.x > 0)
                let oppositeDirectionOnY = (currentVelocity.y > 0 && previousVelocity.y < 0) || (currentVelocity.y < 0 && previousVelocity.y > 0)
                
                let deltaVelocity = CGPoint(x: currentVelocity.x - previousVelocity.x, y: currentVelocity.y - previousVelocity.y)
                let acceleration = CGPoint(x: deltaVelocity.x / CGFloat(deltaTime), y: deltaVelocity.y / CGFloat(deltaTime))
                let accelerationMagnitude = sqrt(pow(acceleration.x, 2) + pow(acceleration.y, 2))

                if (oppositeDirectionOnX || oppositeDirectionOnY) && accelerationMagnitude > appSettings.shakeAccelerationThreshold && currentTime - lastShakeTime > shakeCoolDown {
                    shakeMagnitudeCount += 1
                    
                    if shakeMagnitudeCount >= ((100000 - appSettings.shakeAccelerationThreshold) / 10000) {
                        lastShakeTime = currentTime
                        
                        if let layoutName = spaceLayoutPreferences.getCurrent() {
                            userLayouts.setCurrentLayout(name: layoutName)
                        }
                        
                        isFitting = !isFitting
                        if isFitting {
                            userLayouts.currentLayout.show()
                        } else {
                            userLayouts.currentLayout.hide()
                        }
                        
                        shakeMagnitudeCount = 0
                        lastShakeTime = currentTime
                        lastShakeClearTime = currentTime
                    }
                }
            }

            previousVelocity = currentVelocity
        }

        previousPosition = dependingPosition
        previousTime = currentTime
    }
}

func onWindowResized(element: AXUIElement, position: CGPoint, size: CGSize) {
    guard !deskWindowManagementPaused, !DeskZoneTabs.shared.displayChangeInProgress else { return }
    guard !DeskZoneTabs.shared.isMovingStackWindow(element) else { return }
    _ = processEdgeExpandResize(element: element,
                                position: position,
                                size: size)
}

@discardableResult
private func processEdgeExpandResize(element: AXUIElement,
                                     position: CGPoint,
                                     size: CGSize) -> Bool {
    guard deskZonesReady.isReady,
          appSettings.enableEdgeExpandSnap,
          !isEditing,
          !isSnapResizing,
          !isQuickSnapping,
          isEdgeExpandResizeModifierPressed(),
          let windowId = getWindowID(from: element),
          !edgeExpandResizeInProgressWindowIDs.contains(windowId)
    else { return false }

    let liveRect = NSRect(origin: position, size: size)
    guard let context = edgeExpandResizeContext(windowId: windowId,
                                                element: element,
                                                liveRect: liveRect)
    else { return false }

    if let previewRect = edgeExpandedRect(from: context.spanRect,
                                          liveRect: liveRect,
                                          layout: context.layout,
                                          on: context.screen,
                                          threshold: 2),
       let previewZoneNumbers = zoneNumbers(containedIn: previewRect,
                                            layout: context.layout,
                                            on: context.screen) {
        updateEdgeExpandResizePreview(context: context,
                                      targetZoneNumbers: previewZoneNumbers)
    } else {
        updateEdgeExpandResizePreview(context: context,
                                      targetZoneNumbers: context.zoneNumbers)
    }

    guard let targetRect = edgeExpandedRect(from: context.spanRect,
                                            liveRect: liveRect,
                                            layout: context.layout,
                                            on: context.screen,
                                            threshold: max(CGFloat(8), min(appSettings.snapResizeThreshold, CGFloat(48)))),
          let targetZoneNumbers = zoneNumbers(containedIn: targetRect,
                                              layout: context.layout,
                                              on: context.screen),
          Set(targetZoneNumbers) != Set(context.zoneNumbers),
          let spanRect = validSpanZoneAXRect(layout: context.layout,
                                             sectionNumbers: targetZoneNumbers,
                                             on: context.screen)
    else { return true }

    if DeskZoneTabs.shared.resizeStack(containing: windowId, zoneNumbers: targetZoneNumbers) {
        return true
    }

    edgeExpandResizeInProgressWindowIDs.insert(windowId)
    resizeAndMoveWindow(element: element,
                        newPosition: spanRect.origin,
                        newSize: spanRect.size,
                        retries: 3)

    PlacedWindows.place(windowId: windowId,
                        screenNumber: context.screenNumber,
                        workspaceNumber: context.workspaceNumber,
                        layoutName: context.layoutName,
                        zoneNumbers: targetZoneNumbers,
                        gridSelection: nil,
                        element: element)

    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(350)) {
        edgeExpandResizeInProgressWindowIDs.remove(windowId)
    }

    return true
}

private func handleEdgeExpandResizeMouseDrag() -> Bool {
    guard isEdgeExpandResizeModifierPressed() else { return false }

    for candidate in edgeExpandResizeCandidateWindows() {
        let element = candidate.element

        guard let position = copyAXPoint(element, attribute: kAXPositionAttribute),
              let size = copyAXSize(element, attribute: kAXSizeAttribute)
        else { continue }

        let liveRect = NSRect(origin: position, size: size)
        guard let context = edgeExpandResizeContext(windowId: candidate.windowId,
                                                    element: element,
                                                    liveRect: liveRect)
        else { continue }

        let tolerance = max(CGFloat(2), min(appSettings.snapResizeThreshold, CGFloat(48)))
        let edgeIsBeingDragged = liveRect.edgeMatchCount(to: context.spanRect, tolerance: tolerance) >= 2 &&
            (
                abs(liveRect.minX - context.spanRect.minX) > 1 ||
                abs(liveRect.maxX - context.spanRect.maxX) > 1 ||
                abs(liveRect.minY - context.spanRect.minY) > 1 ||
                abs(liveRect.maxY - context.spanRect.maxY) > 1
            )

        guard edgeIsBeingDragged || edgeExpandResizePreview != nil else { continue }

        return processEdgeExpandResize(element: element,
                                       position: position,
                                       size: size)
    }

    return false
}

private func edgeExpandResizeCandidateWindows() -> [(element: AXUIElement, windowId: UInt32)] {
    var candidates: [(element: AXUIElement, windowId: UInt32)] = []
    var seenWindowIds = Set<UInt32>()

    func append(_ candidate: (element: AXUIElement, windowId: UInt32)?) {
        guard let candidate,
              !seenWindowIds.contains(candidate.windowId)
        else { return }

        seenWindowIds.insert(candidate.windowId)
        candidates.append(candidate)
    }

    append(getWindowUnderMouse())

    if let draggedWindowElement,
       let windowId = getWindowID(from: draggedWindowElement) {
        append((element: draggedWindowElement, windowId: windowId))
    }

    if let focusedWindowElement = getFocusedWindowAXUIElement(),
       let windowId = getWindowID(from: focusedWindowElement) {
        append((element: focusedWindowElement, windowId: windowId))
    }

    return candidates
}

private struct EdgeExpandResizeContext {
    var layoutName: String
    var layout: UserLayout
    var screenNumber: Int
    var workspaceNumber: Int
    var screen: NSScreen
    var zoneNumbers: [Int]
    var spanRect: NSRect
}

private func edgeExpandResizeContext(windowId: UInt32,
                                     element: AXUIElement,
                                     liveRect: NSRect) -> EdgeExpandResizeContext? {
    if let assignment = PlacedWindows.assignment(for: windowId),
       let layout = userLayouts.layouts[assignment.layoutName],
       layout.layoutType == .zone,
       let screen = SpaceLayoutPreferences.connectedScreen(forDisplayUUID: assignment.displayUUID),
       let screenNumber = getScreenNumber(screen: screen),
       SpaceLayoutPreferences.getCurrentSpaceNumber(on: screen) == assignment.workspaceNumber,
       spaceLayoutPreferences.get(screenNumber: screenNumber, spaceNumber: assignment.workspaceNumber) == assignment.layoutName,
       let spanRect = validSpanZoneAXRect(layout: layout,
                                          sectionNumbers: assignment.zoneNumbers,
                                          on: screen) {
        return EdgeExpandResizeContext(layoutName: assignment.layoutName,
                                       layout: layout,
                                       screenNumber: screenNumber,
                                       workspaceNumber: assignment.workspaceNumber,
                                       screen: screen,
                                       zoneNumbers: assignment.zoneNumbers,
                                       spanRect: spanRect)
    }

    if let history = appZoneHistory.history(for: appIdentity(from: element)) {
        let layoutName = userLayouts.layoutName(id: history.layoutId) ?? history.layoutName
        if let (currentScreenNumber, currentWorkspaceNumber) = SpaceLayoutPreferences.getCurrentScreenAndSpace(),
           let screen = SpaceLayoutPreferences.connectedScreen(forDisplayUUID: history.displayUUID),
           getScreenNumber(screen: screen) == currentScreenNumber,
           spaceLayoutPreferences.get(screenNumber: currentScreenNumber, spaceNumber: currentWorkspaceNumber) == layoutName,
           history.workspaceNumber == currentWorkspaceNumber,
           let layout = userLayouts.layout(forID: history.layoutId) ?? userLayouts.layouts[history.layoutName],
           layout.layoutType == .zone,
           let spanRect = validSpanZoneAXRect(layout: layout,
                                              sectionNumbers: history.zoneNumbers,
                                              on: screen),
           liveRect.isCloseToSpanOrResize(from: spanRect, tolerance: appSettings.snapResizeThreshold) {
            return EdgeExpandResizeContext(layoutName: layoutName,
                                           layout: layout,
                                           screenNumber: currentScreenNumber,
                                           workspaceNumber: history.workspaceNumber,
                                           screen: screen,
                                           zoneNumbers: history.zoneNumbers,
                                           spanRect: spanRect)
        }
    }

    return inferredEdgeExpandResizeContext(windowId: windowId,
                                           element: element,
                                           liveRect: liveRect)
}

private func inferredCurrentZoneSpan(for liveRect: NSRect,
                                     layout: UserLayout,
                                     on screen: NSScreen) -> (zoneNumbers: [Int], spanRect: NSRect)? {
    let allZoneNumbers = layout.sectionConfigs.keys.filter { $0 > 0 }.sorted()
    guard !allZoneNumbers.isEmpty else { return nil }

    let candidateSets: [[Int]]
    if allZoneNumbers.count <= 12 {
        candidateSets = allZoneSubsets(allZoneNumbers)
    } else {
        candidateSets = [zoneNumbers(containedIn: liveRect, layout: layout, on: screen) ?? []]
    }

    let tolerance = max(CGFloat(8), min(appSettings.snapResizeThreshold, CGFloat(48)))
    let candidates = candidateSets.compactMap { numbers -> (zoneNumbers: [Int], spanRect: NSRect, edgeMatches: Int, areaDelta: CGFloat)? in
        guard !numbers.isEmpty,
              let spanRect = validSpanZoneAXRect(layout: layout,
                                                 sectionNumbers: numbers,
                                                 on: screen),
              liveRect.isCloseToSpanOrResize(from: spanRect, tolerance: tolerance)
        else { return nil }

        return (numbers,
                spanRect,
                liveRect.edgeMatchCount(to: spanRect, tolerance: tolerance),
                abs((liveRect.width * liveRect.height) - (spanRect.width * spanRect.height)))
    }

    return candidates
        .sorted {
            if $0.edgeMatches != $1.edgeMatches {
                return $0.edgeMatches > $1.edgeMatches
            }
            return $0.areaDelta < $1.areaDelta
        }
        .first
        .map { ($0.zoneNumbers, $0.spanRect) }
}

private func inferredEdgeExpandResizeContext(windowId: UInt32,
                                             element: AXUIElement,
                                             liveRect: NSRect) -> EdgeExpandResizeContext? {
    guard let (screenNumber, workspaceNumber) = SpaceLayoutPreferences.getCurrentScreenAndSpace(),
          let screen = resolveScreen(screenNumber: screenNumber) ?? getFocusedScreen()
    else { return nil }

    let tolerance = max(CGFloat(8), min(appSettings.snapResizeThreshold, CGFloat(48)))
    let layoutNames = userLayouts.layouts.keys.sorted()
    let candidates = layoutNames.compactMap { layoutName -> (context: EdgeExpandResizeContext, edgeMatches: Int, areaDelta: CGFloat, preferred: Bool)? in
        guard let layout = userLayouts.layouts[layoutName],
              layout.layoutType == .zone,
              let inferred = inferredCurrentZoneSpan(for: liveRect,
                                                     layout: layout,
                                                     on: screen)
        else { return nil }

        let edgeMatches = liveRect.edgeMatchCount(to: inferred.spanRect, tolerance: tolerance)
        guard edgeMatches >= 3 else { return nil }

        let areaDelta = abs((liveRect.width * liveRect.height) - (inferred.spanRect.width * inferred.spanRect.height))
        let preferred = PlacedWindows.assignment(for: windowId)?.layoutName == layoutName

        let context = EdgeExpandResizeContext(layoutName: layoutName,
                                              layout: layout,
                                              screenNumber: screenNumber,
                                              workspaceNumber: workspaceNumber,
                                              screen: screen,
                                              zoneNumbers: inferred.zoneNumbers,
                                              spanRect: inferred.spanRect)
        return (context, edgeMatches, areaDelta, preferred)
    }

    return candidates
        .sorted {
            if $0.preferred != $1.preferred {
                return $0.preferred
            }

            if $0.edgeMatches != $1.edgeMatches {
                return $0.edgeMatches > $1.edgeMatches
            }

            return $0.areaDelta < $1.areaDelta
        }
        .first?
        .context
}

private func allZoneSubsets(_ numbers: [Int]) -> [[Int]] {
    var result: [[Int]] = []
    let count = 1 << numbers.count
    for mask in 1..<count {
        var subset: [Int] = []
        for index in numbers.indices where (mask & (1 << index)) != 0 {
            subset.append(numbers[index])
        }
        result.append(subset)
    }
    return result
}

private extension NSRect {
    func edgeMatchCount(to other: NSRect, tolerance: CGFloat) -> Int {
        [
            abs(minX - other.minX),
            abs(maxX - other.maxX),
            abs(minY - other.minY),
            abs(maxY - other.maxY)
        ].filter { $0 <= tolerance }.count
    }

    func isCloseToSpanOrResize(from spanRect: NSRect, tolerance: CGFloat) -> Bool {
        guard width > 1, height > 1 else { return false }
        let expandedSpan = spanRect.insetBy(dx: -tolerance, dy: -tolerance)
        return intersects(expandedSpan) && edgeMatchCount(to: spanRect, tolerance: tolerance) >= 2
    }
}

private func edgeExpandedRect(from currentRect: NSRect,
                              liveRect: NSRect,
                              layout: UserLayout,
                              on screen: NSScreen,
                              threshold: CGFloat) -> NSRect? {
    let xBoundaries = zoneBoundaries(layout: layout, on: screen, axis: .x)
    let yBoundaries = zoneBoundaries(layout: layout, on: screen, axis: .y)

    var minX = currentRect.minX
    var maxX = currentRect.maxX
    var minY = currentRect.minY
    var maxY = currentRect.maxY
    var changed = false

    if abs(liveRect.minX - currentRect.minX) >= threshold,
       let next = nextBoundary(from: currentRect.minX, toward: liveRect.minX, in: xBoundaries) {
        minX = next
        changed = true
    }

    if abs(liveRect.maxX - currentRect.maxX) >= threshold,
       let next = nextBoundary(from: currentRect.maxX, toward: liveRect.maxX, in: xBoundaries) {
        maxX = next
        changed = true
    }

    if abs(liveRect.minY - currentRect.minY) >= threshold,
       let next = nextBoundary(from: currentRect.minY, toward: liveRect.minY, in: yBoundaries) {
        minY = next
        changed = true
    }

    if abs(liveRect.maxY - currentRect.maxY) >= threshold,
       let next = nextBoundary(from: currentRect.maxY, toward: liveRect.maxY, in: yBoundaries) {
        maxY = next
        changed = true
    }

    guard changed,
          maxX - minX > 1,
          maxY - minY > 1
    else { return nil }

    return NSRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
}

private enum ZoneBoundaryAxis {
    case x
    case y
}

private func zoneBoundaries(layout: UserLayout, on screen: NSScreen, axis: ZoneBoundaryAxis) -> [CGFloat] {
    let values = layout.sectionConfigs.values.flatMap { sectionConfig -> [CGFloat] in
        let rect = sectionConfig.getAXRect(on: screen)
        switch axis {
        case .x:
            return [rect.minX, rect.maxX]
        case .y:
            return [rect.minY, rect.maxY]
        }
    }

    return values
        .filter { $0.isFinite }
        .sorted()
        .reduce(into: [CGFloat]()) { result, value in
            if result.last.map({ abs($0 - value) > 1 }) ?? true {
                result.append(value)
            }
        }
}

private func nextBoundary(from current: CGFloat, toward live: CGFloat, in boundaries: [CGFloat]) -> CGFloat? {
    let epsilon = CGFloat(1)
    if live < current {
        return boundaries.last { $0 < current - epsilon }
    }

    if live > current {
        return boundaries.first { $0 > current + epsilon }
    }

    return nil
}

private func zoneNumbers(containedIn rect: NSRect, layout: UserLayout, on screen: NSScreen) -> [Int]? {
    let tolerance = CGFloat(1)
    let expandedRect = rect.insetBy(dx: -tolerance, dy: -tolerance)
    let numbers = layout.sectionConfigs.compactMap { number, sectionConfig -> Int? in
        guard number > 0 else { return nil }
        let zoneRect = sectionConfig.getAXRect(on: screen)
        let center = NSPoint(x: zoneRect.midX, y: zoneRect.midY)
        return expandedRect.contains(center) ? number : nil
    }.sorted()

    return numbers.isEmpty ? nil : numbers
}

func isElementResizable(element: AXUIElement) -> Bool {
    var resizable: DarwinBoolean = true
    AXUIElementIsAttributeSettable(element, kAXSizeAttribute as CFString, &resizable)
    return resizable.boolValue
}

func resizeAndMoveWindow(element: AXUIElement, newPosition: CGPoint, newSize: CGSize, retries: Int = 0, retryParent: Bool = false, useFallback: Bool = true,
                         canApply: @escaping () -> Bool = { true }) {
    let currentDesktop = DeskZoneTabs.shared.placementStillValid()
    guard currentDesktop(), canApply() else { return }
    if retryParent && !isElementResizable(element: element) {
        debugLog("Window is not resizable! Trying parent window...")
        
        var ancestor = element
        for _ in 0..<5 {
            
            var result: AXError
            var parentElementRef: CFTypeRef?
            
            result = AXUIElementCopyAttributeValue(ancestor, kAXParentAttribute as CFString, &parentElementRef)
            if result != .success { return }
            guard let parentElement = axElement(from: parentElementRef) else { return }
            ancestor = parentElement

            var subroleRef: CFTypeRef?
            result = AXUIElementCopyAttributeValue(parentElement, kAXSubroleAttribute as CFString, &subroleRef)
            if result != .success { return }
            guard let subrole = subroleRef as? String else { return }
            
            if subrole == kAXStandardWindowSubrole {
                return resizeAndMoveWindow(element: parentElement, newPosition: newPosition, newSize: newSize, retries: retries, useFallback: useFallback, canApply: canApply)
            }
        }
        
        return
    }
    
    guard let windowID = getWindowID(from: element), windowID != 0,
          newSize.width > 0, newSize.height > 0, newSize.width.isFinite, newSize.height.isFinite,
          newPosition.x.isFinite, newPosition.y.isFinite else { return }
    let token = deskSnapRequests.begin(windowID)
    let destination = CGRect(origin: newPosition, size: newSize)
    func ownsWindow() -> Bool {
        currentDesktop() && canApply() && deskSnapRequests.owns(windowID, token) &&
            !DeskZoneTabs.shared.isMovingStackWindow(element)
    }
    func apply(_ remaining: Int) {
        var queued = false
        defer { if !queued { deskSnapRequests.finish(windowID, token) } }
        guard ownsWindow(), getWindowID(from: element) == windowID,
              case let (size?, position?) = getWindowSizeAndPosition(from: windowID) else { return }
        let current = CGRect(origin: position, size: size)
        if DeskZoneTabRules.matchesZone(current, zone: destination, tolerance: 1) { return }
        // Only shrink dimensions that need to shrink before crossing displays.
        // Never issue a temporary ten-point height reduction for every snap.
        var dimensions = newSize
        var point = newPosition
        guard let sizeValue = AXValueCreate(.cgSize, &dimensions),
              let positionValue = AXValueCreate(.cgPoint, &point) else { return }
        let resize = abs(size.width - newSize.width) > 1 || abs(size.height - newSize.height) > 1
        let move = abs(position.x - newPosition.x) > 1 || abs(position.y - newPosition.y) > 1
        let shrinkFirst = newSize.width <= size.width && newSize.height <= size.height
        var failed = false
        func write(_ key: String, _ value: AXValue) {
            guard ownsWindow() else { return }
            if AXUIElementSetAttributeValue(element, key as CFString, value) != .success { failed = true }
        }
        if resize && shrinkFirst { write(kAXSizeAttribute, sizeValue) }
        if move { write(kAXPositionAttribute, positionValue) }
        if resize && !shrinkFirst { write(kAXSizeAttribute, sizeValue) }
        guard ownsWindow() else { return }
        if failed, useFallback, let replacement = freshElementForSameWindow(element, id: windowID) {
            resizeAndMoveWindow(element: replacement, newPosition: newPosition, newSize: newSize,
                                retries: remaining, useFallback: false, canApply: canApply)
            return
        }
        guard remaining > 0 else { return }
        queued = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { apply(remaining - 1) }
    }
    apply(min(2, max(0, retries)))
}

// A focus change or a matching title never authorizes moving a different window.
private func freshElementForSameWindow(_ original: AXUIElement, id: UInt32) -> AXUIElement? {
    var pid: pid_t = 0
    guard AXUIElementGetPid(original, &pid) == .success, pid > 0 else { return nil }
    guard WindowAccess.allows(pid: pid) else { return nil }
    let owner = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(owner, 0.15)
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(owner, kAXWindowsAttribute as CFString, &value) == .success,
          let windows = value as? [AXUIElement] else { return nil }
    return windows.first { getWindowID(from: $0) == id }
}

func getElementSizeAndPosition(element: AXUIElement) -> (size: CGSize, position: CGPoint)? {
    guard let size = copyAXSize(element, attribute: kAXSizeAttribute) else {
        debugLog("Failed to get window size")
        return nil
    }

    guard let position = copyAXPoint(element, attribute: kAXPositionAttribute) else {
        debugLog("Failed to get window position")
        return nil
    }
    
    return (size, position)
}

func getAXPosition(for window: NSWindow) -> CGPoint? {
    let windowId = CGWindowID(window.windowNumber)
    
    let windowList = CGWindowListCopyWindowInfo(.optionIncludingWindow, windowId) as NSArray?
    
    guard let windowInfoList = windowList as? [[String: AnyObject]], let windowInfo = windowInfoList.first else {
        debugLog("Failed to retrieve window info")
        return nil
    }
    
    if let boundsDict = windowInfo[kCGWindowBounds as String] as? [String: CGFloat] {
        guard let x = boundsDict["X"], let y = boundsDict["Y"] else {
            debugLog("Failed to retrieve window bounds from bounds dict")
            return nil
        }
        
        let position = CGPoint(x: x, y: y)
        
        return position
    } else {
        debugLog("Failed to retrieve window bounds")
    }
    
    return nil
}

func snapFrameForExistingTabs(_ frame: CGRect, zones: [Int], grid: GridSelectionSnapshot? = nil) -> CGRect {
    guard let (screen, space) = SpaceLayoutPreferences.getCurrentScreenAndSpace() else { return frame }
    let key = DeskZoneTabKey(display: screen, space: space, layoutID: userLayouts.currentLayout.id,
                            zones: zones, grid: grid.map { [$0.minRow, $0.maxRow, $0.minCol, $0.maxCol] })
    return DeskZoneTabs.shared.snapFrame(in: frame, key: key)
}

func moveWindowToMatch(element: AXUIElement, targetWindow: NSWindow, targetScreen: NSScreen? = nil, sectionConfig: SectionConfig? = nil, retries: Int = 10, joiningZone: Int? = nil) {
    guard let position = getAXPosition(for: targetWindow) else { return }
    
    var newPosition: CGPoint = position
    var newSize: CGSize = targetWindow.frame.size
    
    if let targetScreen, let sectionConfig {
        let rect = sectionConfig.getAXRect(on: targetScreen)
        newPosition = rect.origin
        newSize = rect.size
    }
    
    let full = CGRect(origin: newPosition, size: newSize)
    let destination = joiningZone.map { snapFrameForExistingTabs(full, zones: [$0]) } ?? full
    resizeAndMoveWindow(element: element,
                        newPosition: destination.origin,
                        newSize: destination.size,
                        retries: retries)
}

func resizeWindow(element: AXUIElement, newSize: CGSize) {
    let valid = DeskZoneTabs.shared.placementStillValid()
    var size = newSize
    guard valid(), let id = getWindowID(from: element), id != 0,
          let value = AXValueCreate(.cgSize, &size) else { return }
    deskSnapRequests.cancel(id)
    if AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value) != .success,
       let replacement = freshElementForSameWindow(element, id: id), valid() {
        _ = AXUIElementSetAttributeValue(replacement, kAXSizeAttribute as CFString, value)
    }
}

func retrieveFreshWindowElement(for windowId: UInt32) -> AXUIElement? {
    debugLog("Attempting to retrieve fresh window element for window ID: \(windowId)")
    
    let runningApps = NSWorkspace.shared.runningApplications.filter {
        $0.activationPolicy == .regular
    }
    
    for app in runningApps {
        let pid = app.processIdentifier as pid_t
        guard WindowAccess.allows(app.bundleIdentifier) else { continue }
        let appElement = AXUIElementCreateApplication(pid)
        
        var windowListRef: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowListRef)
        
        if result != .success { continue }
        
        guard let windowList = windowListRef as? [AXUIElement] else { continue }
        
        for window in windowList {
            if let currentWindowId = getWindowID(from: window), currentWindowId == windowId {
                debugLog("Successfully retrieved fresh window element for window ID: \(windowId)")
                return window
            }
        }
    }
    
    debugLog("Failed to retrieve fresh window element for window ID: \(windowId)")
    
    return nil
}

func getFocusedWindowAXUIElement() -> AXUIElement? {
    guard let frontmostApp = NSWorkspace.shared.frontmostApplication else { return nil }
    
    let pid = frontmostApp.processIdentifier
    guard WindowAccess.allows(frontmostApp.bundleIdentifier) else { return nil }
    let focusedApp = AXUIElementCreateApplication(pid)
    
    var focusedWindow: AnyObject?
    let windowResult = AXUIElementCopyAttributeValue(focusedApp, kAXFocusedWindowAttribute as CFString, &focusedWindow)
    
    guard windowResult == .success else {
        debugLog("Failed to get focused window!")
        return nil
    }
    
    return axElement(from: focusedWindow)
}

private func captureDraggedWindowIfNeeded() {
    guard draggedWindowElement == nil else { return }
    guard let focusedWindow = getFocusedWindowAXUIElement() else { return }
    guard isStandardWindow(focusedWindow) else { return }
    guard !isElementExcludedFromSnapping(focusedWindow) else { return }

    draggedWindowElement = focusedWindow
    draggedWindowInitialPosition = copyAXPoint(focusedWindow, attribute: kAXPositionAttribute)

    if let windowId = getWindowID(from: focusedWindow) {
        movingWindowInfo = (element: focusedWindow, windowId: windowId)
    }
}

private func updateSnapTargetUnderMouse(element: AXUIElement?) {
    let currentLayout = userLayouts.currentLayout

    switch currentLayout.layoutType {
    case .zone:
        if let hoveredSectionWindow = getHoveredSectionWindow() {
            toLeaveElement = element ?? toLeaveElement
            toLeaveSectionWindow = hoveredSectionWindow
        } else {
            toLeaveSectionWindow = nil
        }
    case .grid:
        currentLayout.gridLayoutWindow?.updateSelectionToMousePosition()
        toLeaveElement = element ?? toLeaveElement
        toLeaveGridRect = currentLayout.gridLayoutWindow?.getSelectionAXRect()
    }
}

private func draggedWindowHasMovedSinceMouseDown() -> Bool {
    guard let draggedWindowElement,
          let initialPosition = draggedWindowInitialPosition,
          let currentPosition = copyAXPoint(draggedWindowElement, attribute: kAXPositionAttribute)
    else { return isMovingAWindow }

    return hypot(currentPosition.x - initialPosition.x,
                 currentPosition.y - initialPosition.y) > 1
}

func onMouseDragged(event: NSEvent) {
    guard !deskWindowManagementPaused, !DeskZoneTabs.shared.displayChangeInProgress else { return }
    guard !DeskZoneTabs.shared.isHandlingStackMove else { return }
    guard deskZonesReady.isReady,
          !isEditing,
          !isSnapResizing,
          !isQuickSnapping,
          NSEvent.pressedMouseButtons & 1 != 0
    else { return }

    captureDraggedWindowIfNeeded()

    if handleEdgeExpandResizeMouseDrag() {
        return
    }

    if isEdgeExpandResizeModifierPressed() {
        return
    }

    guard isMovingAWindow || draggedWindowHasMovedSinceMouseDown() else { return }

    isMovingAWindow = true

    if isSnapKeyPressed() {
        beginSnapKeyFitting()
    } else {
        stopSnapKeyFittingIfNeeded()
    }

    guard isFitting else { return }

    updateSnapTargetUnderMouse(element: draggedWindowElement)
}

func onMouseUp(event: NSEvent) {
    guard !deskWindowManagementPaused, !DeskZoneTabs.shared.displayChangeInProgress else {
        cancelDeskSnapGesture()
        return
    }
    guard !DeskZoneTabs.shared.isHandlingStackMove else { return }
    guard deskZonesReady.isReady else { return }

    // Hide the layout switcher regardless of mode (actualMode or directMode).
    layoutSwitcherPanel.hide()

    movingWindowInfo = nil
    isMovingAWindow = false
    placedWindowMoveStartPosition = nil
    previousPosition = nil
    previousVelocity = nil
    previousTime = nil
    lastShakeTime = Date().timeIntervalSince1970 + 0.75
    clearEdgeExpandResizePreview()

    guard !isQuickSnapping,
          isFitting
    else { return }

    if isEditing || isSnapResizing || isQuickSnapping {
        setIsFitting(false)
    }

    let currentLayout = userLayouts.currentLayout

    switch currentLayout.layoutType {
    case .zone:
        handleZoneMouseUp()
    case .grid:
        handleGridMouseUp()
    }

    draggedWindowElement = nil
    draggedWindowInitialPosition = nil
}

private func handleZoneMouseUp() {
    if let hoveredSectionWindow = getHoveredSectionWindow() {
        toLeaveSectionWindow = hoveredSectionWindow
    }

    // Mirror handleGridMouseUp: resolve the element from multiple fallback sources
    // so snap still works even if onWindowMoved didn't set toLeaveElement.
    toLeaveElement = toLeaveElement ?? draggedWindowElement ?? getFocusedWindowAXUIElement()

    guard let window = toLeaveElement else {
        setIsFitting(false)
        toLeaveElement = nil
        toLeaveSectionWindow = nil
        userLayouts.currentLayout.layoutWindow.hide()
        return
    }
    guard let windowId = getWindowID(from: window) else {
        setIsFitting(false)
        toLeaveElement = nil
        toLeaveSectionWindow = nil
        userLayouts.currentLayout.layoutWindow.hide()
        return
    }
    guard !isElementExcludedFromSnapping(window) else {
        setIsFitting(false)
        resetMultiZoneSelection()
        toLeaveElement = nil
        toLeaveSectionWindow = nil
        userLayouts.currentLayout.layoutWindow.hide()
        return
    }

    let selectedZoneNumbers = Array(selectedMultiZoneSectionNumbers).sorted()
    if selectedZoneNumbers.count > 1,
       let focusedScreen = getFocusedScreen(),
       let spanRect = validSpanZoneAXRect(layout: userLayouts.currentLayout,
                                          sectionNumbers: selectedZoneNumbers,
                                          on: focusedScreen)
    {
        if isFitting {
            OriginalWindowProperties.update(windowID: windowId)
            let destination = snapFrameForExistingTabs(spanRect, zones: selectedZoneNumbers)

            resizeAndMoveWindow(
                element: window,
                newPosition: destination.origin,
                newSize: destination.size,
                retries: 10
            )

            if let (screenNumber, workspaceNumber) = SpaceLayoutPreferences.getCurrentScreenAndSpace() {
                PlacedWindows.place(windowId: windowId,
                                    screenNumber: screenNumber,
                                    workspaceNumber: workspaceNumber,
                                    layoutName: userLayouts.currentLayoutName,
                                    zoneNumbers: selectedZoneNumbers,
                                    gridSelection: nil,
                                    element: window)
            }

            justDidMouseUp = true
        }

        setIsFitting(false)
        resetMultiZoneSelection()
        toLeaveElement = nil
        toLeaveSectionWindow = nil
        userLayouts.currentLayout.layoutWindow.hide()
    } else if let sectionWindow = toLeaveSectionWindow {
        if isFitting {
            OriginalWindowProperties.update(windowID: windowId)

            moveWindowToMatch(element: window, targetWindow: sectionWindow.window, joiningZone: sectionWindow.number)

            if let (screenNumber, workspaceNumber) = SpaceLayoutPreferences.getCurrentScreenAndSpace() {
                PlacedWindows.place(windowId: windowId,
                                    screenNumber: screenNumber,
                                    workspaceNumber: workspaceNumber,
                                    layoutName: userLayouts.currentLayoutName,
                                    sectionNumber: sectionWindow.number,
                                    element: window)
            }

            justDidMouseUp = true
        }

        setIsFitting(false)
        resetMultiZoneSelection()
        toLeaveElement = nil
        toLeaveSectionWindow = nil
        userLayouts.currentLayout.layoutWindow.hide()
    } else {
        setIsFitting(false)
        resetMultiZoneSelection()
        toLeaveElement = nil
        toLeaveSectionWindow = nil
        userLayouts.currentLayout.layoutWindow.hide()
    }
}

private func validSpanZoneAXRect(layout: UserLayout, sectionNumbers: [Int], on screen: NSScreen) -> NSRect? {
    let uniqueNumbers = Array(Set(sectionNumbers)).sorted()
    guard !uniqueNumbers.isEmpty else { return nil }

    let rects = uniqueNumbers.compactMap { number -> NSRect? in
        guard let sectionConfig = layout.sectionConfigs[number] else {
            return nil
        }

        let rect = sectionConfig.getAXRect(on: screen)
        guard rect.origin.x.isFinite,
              rect.origin.y.isFinite,
              rect.width.isFinite,
              rect.height.isFinite,
              rect.width > 1,
              rect.height > 1
        else { return nil }

        return rect
    }

    guard rects.count == uniqueNumbers.count,
          let firstRect = rects.first
    else { return nil }

    let spanRect = rects.dropFirst().reduce(firstRect) { partial, rect in
        partial.union(rect)
    }
    guard spanRect.width > 1, spanRect.height > 1 else { return nil }

    let rectArea = rects.reduce(CGFloat(0)) { total, rect in
        total + (rect.width * rect.height)
    }
    let spanArea = spanRect.width * spanRect.height
    let tolerance = max(CGFloat(4), spanArea * CGFloat(0.002))

    guard abs(rectArea - spanArea) <= tolerance else { return nil }
    return spanRect
}

private func handleGridMouseUp() {
    let gridLayoutWindow = userLayouts.currentLayout.gridLayoutWindow

    gridLayoutWindow?.updateSelectionToMousePosition()
    toLeaveElement = toLeaveElement ?? draggedWindowElement ?? getFocusedWindowAXUIElement()
    toLeaveGridRect = gridLayoutWindow?.getSelectionAXRect()
    let gridSelection = gridLayoutWindow?.getSelectionSnapshot()

    guard let window = toLeaveElement else {
        setIsFitting(false)
        toLeaveElement = nil
        toLeaveGridRect = nil
        gridLayoutWindow?.hide()
        return
    }
    guard let windowId = getWindowID(from: window) else {
        setIsFitting(false)
        toLeaveElement = nil
        toLeaveGridRect = nil
        gridLayoutWindow?.hide()
        return
    }
    guard !isElementExcludedFromSnapping(window) else {
        setIsFitting(false)
        toLeaveElement = nil
        toLeaveGridRect = nil
        gridLayoutWindow?.hide()
        return
    }
    guard let snapRect = toLeaveGridRect else {
        setIsFitting(false)
        toLeaveElement = nil
        toLeaveGridRect = nil
        gridLayoutWindow?.hide()
        return
    }

    if isFitting {
        OriginalWindowProperties.update(windowID: windowId)
        let destination = snapFrameForExistingTabs(snapRect, zones: [-1], grid: gridSelection)

        resizeAndMoveWindow(
            element: window,
            newPosition: destination.origin,
            newSize: destination.size,
            retries: 10
        )

        if let (screenNumber, workspaceNumber) = SpaceLayoutPreferences.getCurrentScreenAndSpace() {
            PlacedWindows.place(windowId: windowId,
                                screenNumber: screenNumber,
                                workspaceNumber: workspaceNumber,
                                layoutName: userLayouts.currentLayoutName,
                                zoneNumbers: [-1],
                                gridSelection: gridSelection,
                                element: window)
        }

        justDidMouseUp = true
    }

    setIsFitting(false)
    toLeaveElement = nil
    toLeaveGridRect = nil
    gridLayoutWindow?.hide()
}

// MARK: - Window Cycling Functions

func cycleWindowsInZone(forward: Bool) {
    guard !deskWindowManagementPaused, !DeskZoneTabs.shared.displayChangeInProgress else { return }
    guard let focusedElement = getFocusedWindowAXUIElement(),
          let focusedWindowId = getWindowID(from: focusedElement) else {
        debugLog("No focused window found for cycling")
        return
    }
    
    // Check if the focused window is placed in a zone
    guard PlacedWindows.isPlaced(windowId: focusedWindowId) else {
        debugLog("Focused window is not placed in any zone")
        return
    }
    
    let windowsInZone = getWindowsInSameZone(as: focusedWindowId)
    
    // Need at least 2 windows to cycle
    guard windowsInZone.count > 1 else {
        debugLog("Not enough windows in zone to cycle (found \(windowsInZone.count))")
        return
    }
    
    guard let nextID = DeskZoneTabRules.nextID(after: focusedWindowId,
                                              order: DeskZoneTabs.shared.orderedWindowIDs(containing: focusedWindowId,
                                                                                         liveIDs: windowsInZone.map(\.windowId)), forward: forward),
          let targetWindow = windowsInZone.first(where: { $0.windowId == nextID }) else { return }

    // Activate the target window
    activateWindow(element: targetWindow.element, windowId: targetWindow.windowId)
    
    debugLog("Cycled \(forward ? "forward" : "backward") to window \(targetWindow.windowId)")
}

func getWindowsInSameZone(as windowId: UInt32) -> [(windowId: UInt32, element: AXUIElement)] {
    guard let assignment = PlacedWindows.assignments[windowId] else { return [] }
    let windowsInZone = PlacedWindows.assignments.values
        .filter { $0.tabKey == assignment.tabKey }
        .sorted { $0.assignedAt < $1.assignedAt }
        .compactMap { item -> (windowId: UInt32, element: AXUIElement)? in
            guard let element = PlacedWindows.elements[item.windowId] else { return nil }
            return (item.windowId, element)
        }

    return windowsInZone
}

func activateWindow(element: AXUIElement, windowId: UInt32) {
    // Get the application from the window element
    var pid: pid_t = 0
    let result = AXUIElementGetPid(element, &pid)
    
    guard result == .success else {
        debugLog("Failed to get PID for window \(windowId)")
        return
    }
    
    guard let app = NSRunningApplication(processIdentifier: pid) else {
        debugLog("Failed to get running application for PID \(pid)")
        return
    }
    
    // Activate the application and bring the window to front
    app.activate()
    
    // Use AX API to raise the specific window
    AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    
    debugLog("Activated window \(windowId) in application \(app.localizedName ?? "Unknown")")
}

func presentingShortcut(_ shortcut: String) -> String {
    let formattedShortcut = shortcut
        .replacingOccurrences(of: "Command", with: "⌘")
        .replacingOccurrences(of: "Control", with: "⌃")
        .replacingOccurrences(of: "Option", with: "⌥")
        .replacingOccurrences(of: "Shift", with: "⇧")
    
    return formattedShortcut
}

@MainActor
func registerLayoutHotkeys() {
    for hotkey in layoutHotkeys.values {
        hotkey.unregister()
    }
    layoutHotkeys.removeAll()

    guard appSettings.quickLayoutSwitch else { return }

    for digit in 0...9 {
        let hotkey = GlobalHotkey {
            Task { @MainActor in
                switchToLayoutHotkey(digit)
            }
            return noErr
        }
        layoutHotkeys[digit] = hotkey
        hotkey.register(for: "Control+Option+Command+\(digit)")
    }
}

@MainActor
func switchToLayoutHotkey(_ digit: Int) {
    guard !deskWindowManagementPaused, !DeskZoneTabs.shared.displayChangeInProgress else { return }
    if appSettings.isExcluded(runningApplication: NSWorkspace.shared.frontmostApplication) {
        return
    }

    guard appSettings.quickLayoutSwitch,
          let layoutName = userLayouts.layoutName(forHotkey: digit)
    else { return }

    let previousLayout = userLayouts.currentLayout
    previousLayout.hide()

    userLayouts.setCurrentLayout(name: layoutName)
    spaceLayoutPreferences.setCurrent(layoutName: layoutName)

    if isFitting {
        userLayouts.currentLayout.show()
    } else if appSettings.flashZonesOnQuickSwitch {
        flashCurrentLayoutZones()
    }
}

@MainActor
func flashCurrentLayoutZones() {
    userLayouts.currentLayout.show(showLayouts: false)

    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(650)) {
        guard !isFitting, !isEditing, !isSnapResizing, !isQuickSnapping else { return }
        userLayouts.currentLayout.hide()
    }
}
