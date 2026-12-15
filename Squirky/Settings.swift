//
//  Settings.swift
//  Squirky
//
//  Maintained by VisualGraphX.
//

import AppKit
import SwiftUI

enum SnapHighlightStrategy: String, Codable {
    case centerProximity
    case flat
}

struct ZoneAppearanceSettings: Codable, Equatable {
    var useSystemAccent: Bool
    var activeColorHex: String
    var inactiveColorHex: String
    var borderColorHex: String
    var numberColorHex: String
    var activeOpacity: CGFloat
    var inactiveOpacity: CGFloat

    static let `default` = ZoneAppearanceSettings(
        useSystemAccent: true,
        activeColorHex: "#0A84FF",
        inactiveColorHex: "#FFFFFF",
        borderColorHex: "#FFFFFF",
        numberColorHex: "#FFFFFF",
        activeOpacity: 0.4,
        inactiveOpacity: 0.15
    )
}

struct AppSettingsData: Codable {
    var version: Int?
    var modifierKey: String?
    var snapKey: String?
    var modifierKeyDelay: Int?
    var fallbackToPreviousSize: Bool?
    var onlyFallbackToPreviousSizeWithUserEvent: Bool?
    var selectPerDesktopLayout: Bool?
    var prioritizeCenterToSnap: Bool?
    var shakeToSnap: Bool?
    var shakeAccelerationThreshold: CGFloat?
    var snapResize: Bool?
    var snapResizeThreshold: CGFloat?
    var quickSnapShortcut: String?
    var snapWithRightClick: Bool?
    var showSnapResizersOnHover: Bool?
    var cycleWindowsForwardShortcut: String?
    var cycleWindowsBackwardShortcut: String?
    var snapHighlightStrategy: SnapHighlightStrategy?
    var enableLayoutSwitcher: Bool?
    var appExclusions: String?
    var zoneAppearance: ZoneAppearanceSettings?
    var showZoneNumbers: Bool?
    var enableMultiZoneSpan: Bool?
    var multiZoneModifierKey: String?
    var multiZoneEdgeThreshold: CGFloat?
    var enableEdgeExpandSnap: Bool?
    var moveNewWindowsToLastZone: Bool?
    var quickLayoutSwitch: Bool?
    var flashZonesOnQuickSwitch: Bool?
}

class AppSettings: UserData, ObservableObject {
    // Default values
    private static let defaultModifierKey: String = "Control"
    private static let defaultSnapKey: String = "Shift"
    private static let defaultModifierKeyDelay: Int = 1000
    private static let defaultFallbackToPreviousSize: Bool = true
    private static let defaultOnlyFallbackToPreviousSizeWithUserEvent: Bool = true
    private static let defaultSelectPerDesktopLayout: Bool = true
    private static let defaultPrioritizeCenterToSnap: Bool = true
    private static let defaultShakeToSnap: Bool = true 
    private static let defaultShakeAccelerationThreshold: CGFloat = 50000.0
    private static let defaultSnapResize: Bool = true
    private static let defaultSnapResizeThreshold: CGFloat = 33.0
    private static let defaultQuickSnapShortcut: String = "Control+Shift+S"
    private static let defaultSnapWithRightClick: Bool = true
    private static let defaultShowSnapResizersOnHover: Bool = true
    private static let defaultCycleWindowsForwardShortcut: String = "Command+]"
    private static let defaultCycleWindowsBackwardShortcut: String = "Command+["
    private static let defaultSnapHighlightStrategy: SnapHighlightStrategy = .centerProximity
    private static let defaultEnableLayoutSwitcher: Bool = true
    private static let defaultAppExclusions: String = ""
    private static let defaultZoneAppearance: ZoneAppearanceSettings = .default
    private static let defaultShowZoneNumbers: Bool = true
    private static let defaultEnableMultiZoneSpan: Bool = true
    private static let defaultMultiZoneModifierKey: String = "Option"
    private static let defaultMultiZoneEdgeThreshold: CGFloat = 24.0
    private static let defaultEnableEdgeExpandSnap: Bool = true
    private static let defaultMoveNewWindowsToLastZone: Bool = false
    private static let defaultQuickLayoutSwitch: Bool = true
    private static let defaultFlashZonesOnQuickSwitch: Bool = true
    
    @Published var modifierKey: String = defaultModifierKey
    @Published var snapKey: String = defaultSnapKey
    @Published var modifierKeyDelay: Int = defaultModifierKeyDelay
    @Published var fallbackToPreviousSize: Bool = defaultFallbackToPreviousSize
    @Published var onlyFallbackToPreviousSizeWithUserEvent: Bool = defaultOnlyFallbackToPreviousSizeWithUserEvent
    @Published var selectPerDesktopLayout: Bool = defaultSelectPerDesktopLayout
    @Published var prioritizeCenterToSnap: Bool = defaultPrioritizeCenterToSnap
    @Published var shakeToSnap: Bool = defaultShakeToSnap
    @Published var shakeAccelerationThreshold: CGFloat = defaultShakeAccelerationThreshold
    @Published var snapResize: Bool = defaultSnapResize
    @Published var snapResizeThreshold: CGFloat = defaultSnapResizeThreshold
    @Published var quickSnapShortcut: String = defaultQuickSnapShortcut
    @Published var snapWithRightClick: Bool = defaultSnapWithRightClick
    @Published var showSnapResizersOnHover: Bool = defaultShowSnapResizersOnHover
    @Published var cycleWindowsForwardShortcut: String = defaultCycleWindowsForwardShortcut
    @Published var cycleWindowsBackwardShortcut: String = defaultCycleWindowsBackwardShortcut
    @Published var snapHighlightStrategy: SnapHighlightStrategy = defaultSnapHighlightStrategy
    @Published var enableLayoutSwitcher: Bool = defaultEnableLayoutSwitcher
    @Published var appExclusions: String = defaultAppExclusions
    @Published var zoneAppearance: ZoneAppearanceSettings = defaultZoneAppearance
    @Published var showZoneNumbers: Bool = defaultShowZoneNumbers
    @Published var enableMultiZoneSpan: Bool = defaultEnableMultiZoneSpan
    @Published var multiZoneModifierKey: String = defaultMultiZoneModifierKey
    @Published var multiZoneEdgeThreshold: CGFloat = defaultMultiZoneEdgeThreshold
    @Published var enableEdgeExpandSnap: Bool = defaultEnableEdgeExpandSnap
    @Published var moveNewWindowsToLastZone: Bool = defaultMoveNewWindowsToLastZone
    @Published var quickLayoutSwitch: Bool = defaultQuickLayoutSwitch
    @Published var flashZonesOnQuickSwitch: Bool = defaultFlashZonesOnQuickSwitch

    init() {
        super.init(name: "AppSettings", data: "{}", fileName: "AppSettings.json")
    }

    override func load() {
        super.load()

        let jsonData = data.data(using: .utf8)!
        
        do {
            let settings = try JSONDecoder().decode(AppSettingsData.self, from: jsonData)
            
            self.modifierKey = settings.modifierKey ?? modifierKey
            self.snapKey = settings.snapKey ?? snapKey
            self.modifierKeyDelay = settings.modifierKeyDelay ?? modifierKeyDelay
            self.fallbackToPreviousSize = settings.fallbackToPreviousSize ?? fallbackToPreviousSize
            self.onlyFallbackToPreviousSizeWithUserEvent = settings.onlyFallbackToPreviousSizeWithUserEvent ?? onlyFallbackToPreviousSizeWithUserEvent
            self.selectPerDesktopLayout = settings.selectPerDesktopLayout ?? selectPerDesktopLayout
            self.prioritizeCenterToSnap = settings.prioritizeCenterToSnap ?? prioritizeCenterToSnap
            self.shakeToSnap = settings.shakeToSnap ?? shakeToSnap
            self.shakeAccelerationThreshold = settings.shakeAccelerationThreshold ?? shakeAccelerationThreshold
            self.snapResize = settings.snapResize ?? snapResize
            self.snapResizeThreshold = settings.snapResizeThreshold ?? snapResizeThreshold
            self.quickSnapShortcut = settings.quickSnapShortcut ?? quickSnapShortcut
            self.snapWithRightClick = settings.snapWithRightClick ?? snapWithRightClick
            self.showSnapResizersOnHover = settings.showSnapResizersOnHover ?? showSnapResizersOnHover
            self.cycleWindowsForwardShortcut = settings.cycleWindowsForwardShortcut ?? cycleWindowsForwardShortcut
            self.cycleWindowsBackwardShortcut = settings.cycleWindowsBackwardShortcut ?? cycleWindowsBackwardShortcut
            self.snapHighlightStrategy = settings.snapHighlightStrategy ?? snapHighlightStrategy
            self.enableLayoutSwitcher = settings.enableLayoutSwitcher ?? enableLayoutSwitcher
            self.appExclusions = settings.appExclusions ?? appExclusions
            self.zoneAppearance = settings.zoneAppearance ?? zoneAppearance
            self.showZoneNumbers = settings.showZoneNumbers ?? showZoneNumbers
            self.enableMultiZoneSpan = settings.enableMultiZoneSpan ?? enableMultiZoneSpan
            self.multiZoneModifierKey = settings.multiZoneModifierKey ?? multiZoneModifierKey
            self.multiZoneEdgeThreshold = settings.multiZoneEdgeThreshold ?? multiZoneEdgeThreshold
            self.enableEdgeExpandSnap = settings.enableEdgeExpandSnap ?? enableEdgeExpandSnap
            self.moveNewWindowsToLastZone = settings.moveNewWindowsToLastZone ?? moveNewWindowsToLastZone
            self.quickLayoutSwitch = settings.quickLayoutSwitch ?? quickLayoutSwitch
            self.flashZonesOnQuickSwitch = settings.flashZonesOnQuickSwitch ?? flashZonesOnQuickSwitch
        } catch {
            debugLog("Error parsing settings JSON: \(error)")
        }
    }

    override func save() {
        do {
            let settings = AppSettingsData(
                version: 2,
                modifierKey: modifierKey,
                snapKey: snapKey,
                modifierKeyDelay: modifierKeyDelay,
                fallbackToPreviousSize: fallbackToPreviousSize,
                onlyFallbackToPreviousSizeWithUserEvent: onlyFallbackToPreviousSizeWithUserEvent,
                selectPerDesktopLayout: selectPerDesktopLayout,
                prioritizeCenterToSnap: prioritizeCenterToSnap,
                shakeToSnap: shakeToSnap,
                shakeAccelerationThreshold: shakeAccelerationThreshold,
                snapResize: snapResize,
                snapResizeThreshold: snapResizeThreshold,
                quickSnapShortcut: quickSnapShortcut,
                snapWithRightClick: snapWithRightClick,
                showSnapResizersOnHover: showSnapResizersOnHover,
                cycleWindowsForwardShortcut: cycleWindowsForwardShortcut,
                cycleWindowsBackwardShortcut: cycleWindowsBackwardShortcut,
                snapHighlightStrategy: snapHighlightStrategy,
                enableLayoutSwitcher: enableLayoutSwitcher,
                appExclusions: appExclusions,
                zoneAppearance: zoneAppearance,
                showZoneNumbers: showZoneNumbers,
                enableMultiZoneSpan: enableMultiZoneSpan,
                multiZoneModifierKey: multiZoneModifierKey,
                multiZoneEdgeThreshold: multiZoneEdgeThreshold,
                enableEdgeExpandSnap: enableEdgeExpandSnap,
                moveNewWindowsToLastZone: moveNewWindowsToLastZone,
                quickLayoutSwitch: quickLayoutSwitch,
                flashZonesOnQuickSwitch: flashZonesOnQuickSwitch
            )
            
            let jsonData = try JSONEncoder().encode(settings)
            if let jsonString = String(data: jsonData, encoding: .utf8) {
                data = jsonString
                super.save()
            }
        } catch {
            debugLog("Error encoding settings JSON: \(error)")
        }
    }
    
    @MainActor
    func resetToDefaults() {
        modifierKey = Self.defaultModifierKey
        snapKey = Self.defaultSnapKey
        modifierKeyDelay = Self.defaultModifierKeyDelay
        fallbackToPreviousSize = Self.defaultFallbackToPreviousSize
        onlyFallbackToPreviousSizeWithUserEvent = Self.defaultOnlyFallbackToPreviousSizeWithUserEvent
        selectPerDesktopLayout = Self.defaultSelectPerDesktopLayout
        prioritizeCenterToSnap = Self.defaultPrioritizeCenterToSnap
        shakeToSnap = Self.defaultShakeToSnap
        shakeAccelerationThreshold = Self.defaultShakeAccelerationThreshold
        snapResize = Self.defaultSnapResize
        snapResizeThreshold = Self.defaultSnapResizeThreshold
        quickSnapShortcut = Self.defaultQuickSnapShortcut
        snapWithRightClick = Self.defaultSnapWithRightClick
        showSnapResizersOnHover = Self.defaultShowSnapResizersOnHover
        cycleWindowsForwardShortcut = Self.defaultCycleWindowsForwardShortcut
        cycleWindowsBackwardShortcut = Self.defaultCycleWindowsBackwardShortcut
        snapHighlightStrategy = Self.defaultSnapHighlightStrategy
        enableLayoutSwitcher = Self.defaultEnableLayoutSwitcher
        appExclusions = Self.defaultAppExclusions
        zoneAppearance = Self.defaultZoneAppearance
        showZoneNumbers = Self.defaultShowZoneNumbers
        enableMultiZoneSpan = Self.defaultEnableMultiZoneSpan
        multiZoneModifierKey = Self.defaultMultiZoneModifierKey
        multiZoneEdgeThreshold = Self.defaultMultiZoneEdgeThreshold
        enableEdgeExpandSnap = Self.defaultEnableEdgeExpandSnap
        moveNewWindowsToLastZone = Self.defaultMoveNewWindowsToLastZone
        quickLayoutSwitch = Self.defaultQuickLayoutSwitch
        flashZonesOnQuickSwitch = Self.defaultFlashZonesOnQuickSwitch
        
        if #available(macOS 12.0, *) {
            quickSnapper.toggleHotkey?.register(for: quickSnapShortcut)
            cycleForwardHotkey.register(for: cycleWindowsForwardShortcut)
            cycleBackwardHotkey.register(for: cycleWindowsBackwardShortcut)
            registerLayoutHotkeys()
        }
        
        save()
    }

    var exclusionPatterns: [String] {
        appExclusions
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    func isExcluded(appIdentity: AppIdentity?) -> Bool {
        guard let appIdentity else { return false }
        let patterns = exclusionPatterns
        guard !patterns.isEmpty else { return false }

        let candidates = [
            appIdentity.bundleIdentifier,
            appIdentity.localizedName,
            appIdentity.executablePath
        ]
        .compactMap { $0?.lowercased() }

        return patterns.contains { pattern in
            candidates.contains { $0.contains(pattern) }
        }
    }

    func isExcluded(runningApplication app: NSRunningApplication?) -> Bool {
        guard let app else { return false }
        return isExcluded(appIdentity: AppIdentity(app: app))
    }
}

let appSettings = AppSettings()
