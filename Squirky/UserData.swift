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

enum LayoutType: String, Codable {
    case zone
    case grid
}

struct GridConfig: Codable {
    var rows: Int
    var columns: Int

    static let defaultGrid = GridConfig(rows: 3, columns: 3)

    func cellAt(point: CGPoint, on screen: NSScreen) -> (row: Int, col: Int)? {
        let visible = screen.visibleFrame
        let relX = point.x - visible.origin.x
        let relY = point.y - visible.origin.y

        if relX < 0 || relY < 0 || relX > visible.width || relY > visible.height {
            return nil
        }

        let flippedY = visible.height - relY
        let col = Int(relX / (visible.width / CGFloat(columns)))
        let row = Int(flippedY / (visible.height / CGFloat(rows)))

        return (row: min(row, rows - 1), col: min(col, columns - 1))
    }

    func getSelectionRect(fromRow: Int, fromCol: Int, toRow: Int, toCol: Int, on screen: NSScreen) -> NSRect {
        let minRow = min(fromRow, toRow)
        let maxRow = max(fromRow, toRow)
        let minCol = min(fromCol, toCol)
        let maxCol = max(fromCol, toCol)

        let visible = screen.visibleFrame
        let cellWidth = visible.width / CGFloat(columns)
        let cellHeight = visible.height / CGFloat(rows)

        let x = visible.origin.x + CGFloat(minCol) * cellWidth
        let width = CGFloat(maxCol - minCol + 1) * cellWidth
        let height = CGFloat(maxRow - minRow + 1) * cellHeight
        let y = visible.origin.y + visible.height - CGFloat(minRow) * cellHeight - height

        return NSRect(x: x, y: y, width: width, height: height)
    }

    func getSelectionAXRect(fromRow: Int, fromCol: Int, toRow: Int, toCol: Int, on screen: NSScreen) -> NSRect {
        let rect = getSelectionRect(fromRow: fromRow, fromCol: fromCol, toRow: toRow, toCol: toCol, on: screen)
        return DisplayCoordinates.current.axRect(fromAppKit: rect)
    }
}

class UserData {
    var name: String
    var data: String
    var fileName: String
    var filePath: URL

    init(name: String, data: String, fileName: String) {
        self.name = name
        self.data = data
        self.fileName = fileName
        
        let fileManager = FileManager.default
        let appName = Bundle.main.bundleIdentifier ?? AppBrand.bundleIdentifier
        let appSupportDirectory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appDirectory = appSupportDirectory.appendingPathComponent(appName)
        
        self.filePath = appDirectory.appendingPathComponent(fileName)
        
        if !fileManager.fileExists(atPath: appDirectory.path) {
            do {
                try fileManager.createDirectory(at: appDirectory, withIntermediateDirectories: true, attributes: nil)
            } catch {
                debugLog("Error creating config directory: \(error)")
            }
        }
        
        load()
    }
    
    func save() {
        let fileManager = FileManager.default
        let appName = Bundle.main.bundleIdentifier ?? AppBrand.bundleIdentifier
        let appSupportDirectory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appDirectory = appSupportDirectory.appendingPathComponent(appName)

        if !fileManager.fileExists(atPath: appDirectory.path) {
            do {
                try fileManager.createDirectory(at: appDirectory, withIntermediateDirectories: true, attributes: nil)
            } catch {
                debugLog("Error creating directory: \(error)")
                return
            }
        }

        let filePath = appDirectory.appendingPathComponent(fileName)
        
        do {
            try data.write(to: filePath, atomically: true, encoding: .utf8)
        } catch (let error) {
            debugLog("Error saving user data: \(error)")
        }
    }
    
    func load() {
        let fileManager = FileManager.default
        
        if !fileManager.fileExists(atPath: filePath.path) {
            debugLog("File doesn't exist, creating it with default data")
            save()
        } else {
            do {
                data = try String(contentsOf: filePath, encoding: .utf8)
            } catch (let error) {
                debugLog("Error loading user data: \(error)")
            }
        }
    }
}

class UserLayout {
    var id: String
    var name: String
    var layoutType: LayoutType
    var hotkeyNumber: Int?

    var sectionConfigs: [Int:SectionConfig] {
        didSet {
            layoutWindow.sectionConfigs = sectionConfigs

            for sectionWindow in layoutWindow.sectionWindows {
                guard let number = sectionWindow.sectionConfig.number,
                      let sectionConfig = sectionConfigs[number]
                else { continue }

                sectionWindow.sectionConfig = sectionConfig
            }
        }
    }

    let layoutWindow: LayoutWindow

    var gridConfig: GridConfig?
    var gridLayoutWindow: GridLayoutWindow?

    init(name: String, sectionConfigs: [SectionConfig], id: String = UUID().uuidString, hotkeyNumber: Int? = nil) {
        self.id = id
        self.name = name
        self.layoutType = .zone
        self.hotkeyNumber = hotkeyNumber
        self.sectionConfigs = [:]
        self.gridConfig = nil

        var numberI = 1

        for var sectionConfig in sectionConfigs {
            let prevNumber = sectionConfig.number ?? 0

            if prevNumber == 0 {
                sectionConfig.number = numberI
                self.sectionConfigs[numberI] = sectionConfig
            } else if prevNumber >= numberI {
                self.sectionConfigs[prevNumber] = sectionConfig
                numberI = prevNumber
            } else {
                self.sectionConfigs[prevNumber] = sectionConfig
            }

            numberI += 1
        }

        self.layoutWindow = LayoutWindow(name: name, sectionConfigs: Array(self.sectionConfigs.values))
        self.gridLayoutWindow = nil
    }

    init(name: String, gridConfig: GridConfig, id: String = UUID().uuidString, hotkeyNumber: Int? = nil) {
        self.id = id
        self.name = name
        self.layoutType = .grid
        self.hotkeyNumber = hotkeyNumber
        self.gridConfig = gridConfig
        self.sectionConfigs = [:]
        self.layoutWindow = LayoutWindow(name: name, sectionConfigs: [])
        self.gridLayoutWindow = GridLayoutWindow(name: name, gridConfig: gridConfig)
    }

    func reArrange() {
        guard layoutType == .zone else { return }

        let sectionConfigs = self.sectionConfigs.values.sorted {
            ($0.number ?? Int.max) < ($1.number ?? Int.max)
        }

        var newSectionConfigs: [Int:SectionConfig] = [:]

        var numberI = 1

        for sectionConfig in sectionConfigs {
            guard let sectionNumber = sectionConfig.number,
                  let sectionWindow = layoutWindow.sectionWindows.first(where: { $0.number == sectionNumber })
            else { continue }

            var newSectionConfig = sectionConfig
            newSectionConfig.number = numberI

            sectionWindow.reset(sectionConfig: newSectionConfig)

            newSectionConfigs[numberI] = newSectionConfig

            numberI += 1
        }

        self.sectionConfigs = newSectionConfigs
    }

    func hideAllWindows() {
        for sectionWindow in layoutWindow.sectionWindows {
            sectionWindow.isHovered = false
            sectionWindow.window.orderOut(nil)
            sectionWindow.editorWindow.orderOut(nil)
        }

        layoutWindow.window.orderOut(nil)

        for sectionResizer in layoutWindow.sectionResizers {
            sectionResizer.orderOut(nil)
        }

        gridLayoutWindow?.hide()
    }

    func show(showLayouts: Bool = true, showSnapresizers: Bool = false) {
        switch layoutType {
        case .zone:
            layoutWindow.show(showLayouts: showLayouts, showSnapResizers: showSnapresizers)
        case .grid:
            gridLayoutWindow?.show()
        }
    }

    func hide() {
        switch layoutType {
        case .zone:
            layoutWindow.hide()
        case .grid:
            gridLayoutWindow?.hide()
        }
    }
}

struct UpdateStateData: Codable {
    var attemptedVersion: String?
    var targetVersion: String?
}

class UpdateState: UserData, ObservableObject {
    @Published var attemptedVersion: String?
    @Published var targetVersion: String?
    
    init() {
        super.init(name: "UpdateState", data: "{}", fileName: "UpdateState.json")
    }
    
    override func load() {
        super.load()
        
        let jsonData = data.data(using: .utf8)!
        
        do {
            let state = try JSONDecoder().decode(UpdateStateData.self, from: jsonData)
            self.attemptedVersion = state.attemptedVersion
            self.targetVersion = state.targetVersion
        } catch {
            debugLog("Error parsing update state JSON: \(error)")
        }
    }
    
    override func save() {
        do {
            let state = UpdateStateData(
                attemptedVersion: attemptedVersion,
                targetVersion: targetVersion
            )
            
            let jsonData = try JSONEncoder().encode(state)
            if let jsonString = String(data: jsonData, encoding: .utf8) {
                data = jsonString
                super.save()
            }
        } catch {
            debugLog("Error encoding update state JSON: \(error)")
        }
    }
    
    func setUpdateAttempt(currentVersion: String, targetVersion: String) {
        self.attemptedVersion = currentVersion
        self.targetVersion = targetVersion
        save()
    }
    
    func clearUpdateAttempt() {
        self.attemptedVersion = nil
        self.targetVersion = nil
        save()
    }
    
    func hasFailedUpdate(currentVersion: String) -> Bool {
        guard let attemptedVersion = attemptedVersion,
              let targetVersion = targetVersion else {
            return false
        }
        
        return attemptedVersion == currentVersion && targetVersion != currentVersion
    }
}

struct LayoutData: Codable {
    var id: String?
    var layoutType: LayoutType
    var hotkeyNumber: Int?
    var sectionConfigs: [SectionConfig]?
    var gridConfig: GridConfig?
}

struct UserLayoutsData: Codable {
    var version: Int = 3
    var layouts: [String: LayoutData]
}

enum LayoutImportExportError: LocalizedError {
    case invalidData
    case noLayouts
    case invalidLayoutName
    case duplicateLayoutName(String)
    case duplicateHotkey(Int)
    case invalidZone(String)
    case invalidGrid(String)
    case backupFailed(Error)

    var errorDescription: String? {
        switch self {
        case .invalidData:
            return "The selected file is not a Squirky layout export."
        case .noLayouts:
            return "The selected file does not contain any layouts."
        case .invalidLayoutName:
            return "One or more layouts have an empty name."
        case .duplicateLayoutName(let layoutName):
            return "The import contains more than one layout named \"\(layoutName)\"."
        case .duplicateHotkey(let hotkeyNumber):
            return "The import assigns hotkey \(hotkeyNumber) to more than one layout."
        case .invalidZone(let layoutName):
            return "Layout \"\(layoutName)\" contains a zone outside the screen bounds."
        case .invalidGrid(let layoutName):
            return "Layout \"\(layoutName)\" contains an invalid grid size."
        case .backupFailed(let error):
            return "Could not create a backup before import: \(error.localizedDescription)"
        }
    }
}

class UserLayouts: UserData, ObservableObject {
    @Published var layouts: [String: UserLayout] = [:]
    
    var sideBySideLayout: UserLayout {
        .init(name: "Side by Side", sectionConfigs: [
            .init(number: 1, widthPercentage: 0.5, heightPercentage: 1, xPercentage: 0, yPercentage: 0, name: "Left Half"),
            .init(number: 2, widthPercentage: 0.5, heightPercentage: 1, xPercentage: 0.5, yPercentage: 0, name: "Right Half")
        ])
    }

    var splitScreenLayout: UserLayout {
        .init(name: "Split Screen", sectionConfigs: [
            .init(number: 1, widthPercentage: 0.5, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Left Half"),
            .init(number: 2, widthPercentage: 0.5, heightPercentage: 1.0, xPercentage: 0.5, yPercentage: 0.0, name: "Right Half"),
            .init(number: 3, widthPercentage: 0.6, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Left 60%"),
            .init(number: 4, widthPercentage: 0.6, heightPercentage: 1.0, xPercentage: 0.4, yPercentage: 0.0, name: "Right 60%"),
            .init(number: 5, widthPercentage: 1.0, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Fullscreen")
        ])
    }
    
    var mainSidebarLayout: UserLayout {
        .init(name: "Main + Sidebar", sectionConfigs: [
            .init(number: 1, widthPercentage: 0.7, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Main 70%"),
            .init(number: 2, widthPercentage: 0.3, heightPercentage: 1.0, xPercentage: 0.7, yPercentage: 0.0, name: "Sidebar 30%"),
            .init(number: 3, widthPercentage: 0.75, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Main 75%"),
            .init(number: 4, widthPercentage: 0.25, heightPercentage: 1.0, xPercentage: 0.75, yPercentage: 0.0, name: "Sidebar 25%"),
            .init(number: 5, widthPercentage: 0.6667, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Main 2/3"),
            .init(number: 6, widthPercentage: 0.3333, heightPercentage: 1.0, xPercentage: 0.6667, yPercentage: 0.0, name: "Sidebar 1/3"),
            .init(number: 7, widthPercentage: 1.0, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Fullscreen")
        ])
    }
    
    var quartersLayout: UserLayout {
        .init(name: "Quarters", sectionConfigs: [
            .init(number: 1, widthPercentage: 0.5, heightPercentage: 0.5, xPercentage: 0.0, yPercentage: 0.0, name: "Top Left"),
            .init(number: 2, widthPercentage: 0.5, heightPercentage: 0.5, xPercentage: 0.5, yPercentage: 0.0, name: "Top Right"),
            .init(number: 3, widthPercentage: 0.5, heightPercentage: 0.5, xPercentage: 0.0, yPercentage: 0.5, name: "Bottom Left"),
            .init(number: 4, widthPercentage: 0.5, heightPercentage: 0.5, xPercentage: 0.5, yPercentage: 0.5, name: "Bottom Right"),
            .init(number: 5, widthPercentage: 0.5, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Left Half"),
            .init(number: 6, widthPercentage: 0.5, heightPercentage: 1.0, xPercentage: 0.5, yPercentage: 0.0, name: "Right Half"),
            .init(number: 7, widthPercentage: 1.0, heightPercentage: 0.5, xPercentage: 0.0, yPercentage: 0.0, name: "Top Half"),
            .init(number: 8, widthPercentage: 1.0, heightPercentage: 0.5, xPercentage: 0.0, yPercentage: 0.5, name: "Bottom Half"),
            .init(number: 9, widthPercentage: 1.0, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Fullscreen")
        ])
    }
    
    var focusedLayout: UserLayout {
        .init(name: "Focused", sectionConfigs: [
            .init(number: 1, widthPercentage: 0.7, heightPercentage: 0.85, xPercentage: 0.15, yPercentage: 0.075, name: "Large Focus"),
            .init(number: 2, widthPercentage: 0.6, heightPercentage: 0.75, xPercentage: 0.2, yPercentage: 0.125, name: "Medium Focus"),
            .init(number: 3, widthPercentage: 0.5, heightPercentage: 0.65, xPercentage: 0.25, yPercentage: 0.175, name: "Small Focus"),
            .init(number: 4, widthPercentage: 1.0, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Fullscreen Focus")
        ])
    }
    
    var tripleColumnLayout: UserLayout {
        .init(name: "Triple Column", sectionConfigs: [
            .init(number: 1, widthPercentage: 0.3333, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Left 1/3"),
            .init(number: 2, widthPercentage: 0.3333, heightPercentage: 1.0, xPercentage: 0.3333, yPercentage: 0.0, name: "Center 1/3"),
            .init(number: 3, widthPercentage: 0.3333, heightPercentage: 1.0, xPercentage: 0.6667, yPercentage: 0.0, name: "Right 1/3"),
            .init(number: 4, widthPercentage: 0.6667, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Left 2/3"),
            .init(number: 5, widthPercentage: 0.6667, heightPercentage: 1.0, xPercentage: 0.3333, yPercentage: 0.0, name: "Right 2/3"),
            .init(number: 6, widthPercentage: 1.0, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Fullscreen")
        ])
    }
    
    var productivityLayout: UserLayout {
        .init(name: "Productivity", sectionConfigs: [
            .init(number: 1, widthPercentage: 0.65, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Main 65%"),
            .init(number: 2, widthPercentage: 0.7, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Main 70%"),
            .init(number: 3, widthPercentage: 0.35, heightPercentage: 0.5, xPercentage: 0.65, yPercentage: 0.0, name: "Top Right"),
            .init(number: 4, widthPercentage: 0.35, heightPercentage: 0.5, xPercentage: 0.65, yPercentage: 0.5, name: "Bottom Right"),
            .init(number: 5, widthPercentage: 0.35, heightPercentage: 1.0, xPercentage: 0.65, yPercentage: 0.0, name: "Right Full"),
            .init(number: 6, widthPercentage: 0.3, heightPercentage: 1.0, xPercentage: 0.7, yPercentage: 0.0, name: "Right Narrow"),
            .init(number: 7, widthPercentage: 1.0, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Fullscreen")
        ])
    }
    
    var ultrawideLayout: UserLayout {
        .init(name: "Ultrawide", sectionConfigs: [
            .init(number: 1, widthPercentage: 0.2, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Left Panel"),
            .init(number: 2, widthPercentage: 0.6, heightPercentage: 1.0, xPercentage: 0.2, yPercentage: 0.0, name: "Center Main"),
            .init(number: 3, widthPercentage: 0.2, heightPercentage: 1.0, xPercentage: 0.8, yPercentage: 0.0, name: "Right Panel"),
            .init(number: 4, widthPercentage: 0.8, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Left + Center"),
            .init(number: 5, widthPercentage: 0.8, heightPercentage: 1.0, xPercentage: 0.2, yPercentage: 0.0, name: "Center + Right"),
            .init(number: 6, widthPercentage: 0.7, heightPercentage: 1.0, xPercentage: 0.15, yPercentage: 0.0, name: "Wide Center"),
            .init(number: 7, widthPercentage: 1.0, heightPercentage: 1.0, xPercentage: 0.0, yPercentage: 0.0, name: "Fullscreen")
        ])
    }
    
    var defaultLayout: UserLayout {
        splitScreenLayout
    }
    
    @Published var currentLayoutName: String = "Split Screen"
    
    var currentLayout: UserLayout {
        layouts[currentLayoutName] ?? defaultLayout
    }
    
    override init(name: String = "UserLayouts", data: String = #"{"version":3,"layouts":{}}"#, fileName: String = "UserLayouts.json") {
        super.init(name: name, data: data, fileName: fileName)
    }
    
    override func load() {
        super.load()

        guard let jsonData = data.data(using: .utf8) else {
            debugLog("Layouts JSON is not valid UTF-8; restoring defaults")
            restoreDefaultLayouts(preservingCurrentData: true)
            return
        }

        do {
            // Try new versioned format first
            if let layoutsData = try? JSONDecoder().decode(UserLayoutsData.self, from: jsonData) {
                for (name, layoutData) in layoutsData.layouts {
                    switch layoutData.layoutType {
                    case .zone:
                        if let configs = layoutData.sectionConfigs {
                            layouts[name] = .init(
                                name: name,
                                sectionConfigs: configs,
                                id: layoutData.id ?? UUID().uuidString,
                                hotkeyNumber: layoutData.hotkeyNumber
                            )
                        }
                    case .grid:
                        if let gridConfig = layoutData.gridConfig {
                            layouts[name] = .init(
                                name: name,
                                gridConfig: gridConfig,
                                id: layoutData.id ?? UUID().uuidString,
                                hotkeyNumber: layoutData.hotkeyNumber
                            )
                        }
                    }
                }
            } else {
                let layoutConfigs = try JSONDecoder().decode([String:[SectionConfig]].self, from: jsonData)

                for (layoutName, sectionConfigs) in layoutConfigs {
                    layouts[layoutName] = .init(name: layoutName, sectionConfigs: sectionConfigs)
                }
            }

            if layouts.isEmpty {
                restoreDefaultLayouts()
            } else {
                if layouts["Side by Side"] == nil { layouts["Side by Side"] = sideBySideLayout }
                currentLayoutName = layouts.keys.sorted().first ?? "Side by Side"
                save()
            }
        } catch {
            debugLog("Error parsing layouts JSON: \(error)")
            restoreDefaultLayouts(preservingCurrentData: true)
        }
    }

    private func restoreDefaultLayouts(preservingCurrentData: Bool = false) {
        if preservingCurrentData {
            preserveUnusableLayoutsData()
        }

        layouts = [
            "Side by Side": sideBySideLayout,
            "Split Screen": splitScreenLayout,
            "Main + Sidebar": mainSidebarLayout,
            "Quarters": quartersLayout,
            "Focused": focusedLayout,
            "Triple Column": tripleColumnLayout,
            "Productivity": productivityLayout,
            "Ultrawide": ultrawideLayout
        ]
        currentLayoutName = "Side by Side"
        // Defaults may be created during global UserLayouts initialization.
        // Per-display choices are prepared after the layout registry is ready.
        save()
    }

    private func preserveUnusableLayoutsData() {
        let fileManager = FileManager.default
        let backupDirectory = filePath.deletingLastPathComponent().appendingPathComponent("LayoutBackups", isDirectory: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let backupURL = backupDirectory.appendingPathComponent("UserLayouts-unusable-\(formatter.string(from: Date())).json")

        do {
            try fileManager.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
            try data.write(to: backupURL, atomically: true, encoding: .utf8)
        } catch {
            debugLog("Could not preserve unusable layouts data: \(error)")
        }
    }

    override func save() {
        do {
            let jsonData = try JSONEncoder().encode(exportData())
            if let jsonString = String(data: jsonData, encoding: .utf8) {
                data = jsonString
                super.save()
            }
        } catch {
            debugLog("Error encoding layouts JSON: \(error)")
        }
    }

    func exportData() -> UserLayoutsData {
        var layoutsData = UserLayoutsData(version: 3, layouts: [:])

        for (name, layout) in layouts {
            switch layout.layoutType {
            case .zone:
                layoutsData.layouts[name] = LayoutData(
                    id: layout.id,
                    layoutType: .zone,
                    hotkeyNumber: layout.hotkeyNumber,
                    sectionConfigs: Array(layout.sectionConfigs.values)
                )
            case .grid:
                layoutsData.layouts[name] = LayoutData(
                    id: layout.id,
                    layoutType: .grid,
                    hotkeyNumber: layout.hotkeyNumber,
                    gridConfig: layout.gridConfig
                )
            }
        }

        return layoutsData
    }

    func exportJSONString(prettyPrinted: Bool = true) throws -> String {
        let encoder = JSONEncoder()
        if prettyPrinted {
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        }

        let jsonData = try encoder.encode(exportData())
        return String(data: jsonData, encoding: .utf8) ?? "{}"
    }

    func importLayouts(from jsonString: String) throws {
        guard let jsonData = jsonString.data(using: .utf8) else {
            throw LayoutImportExportError.invalidData
        }

        let decodedData: UserLayoutsData
        do {
            decodedData = try JSONDecoder().decode(UserLayoutsData.self, from: jsonData)
        } catch {
            throw LayoutImportExportError.invalidData
        }

        let importedLayouts = try makeLayouts(from: decodedData)
        try backupBeforeImport()

        stopEditing()
        currentLayout.hideAllWindows()
        layouts.values.forEach { $0.hideAllWindows() }

        layouts = importedLayouts
        currentLayoutName = layouts.keys.sorted().first ?? "Split Screen"
        spaceLayoutPreferences.setCurrent(layoutName: currentLayoutName)
        save()
    }

    private func makeLayouts(from layoutsData: UserLayoutsData) throws -> [String: UserLayout] {
        guard !layoutsData.layouts.isEmpty else {
            throw LayoutImportExportError.noLayouts
        }

        var importedLayouts: [String: UserLayout] = [:]
        var assignedHotkeys = Set<Int>()

        for (name, layoutData) in layoutsData.layouts {
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty else {
                throw LayoutImportExportError.invalidLayoutName
            }
            guard importedLayouts[trimmedName] == nil else {
                throw LayoutImportExportError.duplicateLayoutName(trimmedName)
            }

            let hotkeyNumber = try validatedHotkey(layoutData.hotkeyNumber, assignedHotkeys: &assignedHotkeys)

            switch layoutData.layoutType {
            case .zone:
                guard let sectionConfigs = layoutData.sectionConfigs, !sectionConfigs.isEmpty else {
                    throw LayoutImportExportError.invalidZone(name)
                }

                guard sectionConfigs.allSatisfy({ isValid(sectionConfig: $0) }) else {
                    throw LayoutImportExportError.invalidZone(name)
                }

                importedLayouts[trimmedName] = UserLayout(
                    name: trimmedName,
                    sectionConfigs: sectionConfigs,
                    id: layoutData.id ?? UUID().uuidString,
                    hotkeyNumber: hotkeyNumber
                )
            case .grid:
                guard let gridConfig = layoutData.gridConfig,
                      (1...64).contains(gridConfig.rows),
                      (1...64).contains(gridConfig.columns)
                else {
                    throw LayoutImportExportError.invalidGrid(name)
                }

                importedLayouts[trimmedName] = UserLayout(
                    name: trimmedName,
                    gridConfig: gridConfig,
                    id: layoutData.id ?? UUID().uuidString,
                    hotkeyNumber: hotkeyNumber
                )
            }
        }

        guard !importedLayouts.isEmpty else {
            throw LayoutImportExportError.noLayouts
        }

        return importedLayouts
    }

    private func backupBeforeImport() throws {
        let fileManager = FileManager.default
        let backupDirectory = filePath.deletingLastPathComponent().appendingPathComponent("LayoutBackups", isDirectory: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let backupURL = backupDirectory.appendingPathComponent("UserLayouts-\(formatter.string(from: Date())).json")

        do {
            try fileManager.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
            try data.write(to: backupURL, atomically: true, encoding: .utf8)
        } catch {
            throw LayoutImportExportError.backupFailed(error)
        }
    }

    private func isValid(sectionConfig: SectionConfig) -> Bool {
        let values = [
            sectionConfig.widthPercentage,
            sectionConfig.heightPercentage,
            sectionConfig.xPercentage,
            sectionConfig.yPercentage
        ]

        guard values.allSatisfy({ $0.isFinite }) else { return false }
        guard sectionConfig.widthPercentage > 0,
              sectionConfig.heightPercentage > 0,
              sectionConfig.widthPercentage <= 1,
              sectionConfig.heightPercentage <= 1,
              sectionConfig.xPercentage >= 0,
              sectionConfig.yPercentage >= 0
        else { return false }

        return sectionConfig.xPercentage + sectionConfig.widthPercentage <= 1.0001 &&
               sectionConfig.yPercentage + sectionConfig.heightPercentage <= 1.0001
    }

    private func validatedHotkey(_ hotkeyNumber: Int?, assignedHotkeys: inout Set<Int>) throws -> Int? {
        guard let hotkeyNumber, (0...9).contains(hotkeyNumber) else { return nil }
        guard !assignedHotkeys.contains(hotkeyNumber) else {
            throw LayoutImportExportError.duplicateHotkey(hotkeyNumber)
        }
        assignedHotkeys.insert(hotkeyNumber)
        return hotkeyNumber
    }
    
    func setCurrentLayout(name: String) {
        if layouts.keys.contains(name) {
            currentLayoutName = name
        } else {
            currentLayoutName = "Split Screen"
        }
    }
    
    func selectLayout(_ layoutName: String) {
        currentLayoutName = layoutName
    }

    func layoutName(id: String) -> String? {
        layouts.first(where: { $0.value.id == id })?.key
    }

    func layout(forID id: String) -> UserLayout? {
        layouts.first(where: { $0.value.id == id })?.value
    }

    func layoutName(forHotkey hotkeyNumber: Int) -> String? {
        layouts
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .first { $0.value.hotkeyNumber == hotkeyNumber }?
            .key
    }

    func setHotkey(_ hotkeyNumber: Int?, for layoutName: String) {
        guard let layout = layouts[layoutName] else { return }

        if let hotkeyNumber {
            for otherLayout in layouts.values where otherLayout.id != layout.id && otherLayout.hotkeyNumber == hotkeyNumber {
                otherLayout.hotkeyNumber = nil
            }
        }

        layout.hotkeyNumber = hotkeyNumber
        save()
    }
    
    func hideAllSectionWindows() {
        for layout in layouts.values {
            for sectionWindow in layout.layoutWindow.sectionWindows {
                sectionWindow.window.orderOut(nil)
            }
            layout.gridLayoutWindow?.hide()
        }
    }
    
    func createLayout(name: String) {
        stopEditing()
        currentLayout.hideAllWindows()

        if layouts.keys.contains(name) { return }

        let newLayout = UserLayout(name: name, sectionConfigs: [SectionConfig.defaultSection])
        layouts[name] = newLayout

        currentLayoutName = name
        spaceLayoutPreferences.setCurrent(layoutName: name)

        userLayouts.save()
    }

    func createGridLayout(name: String, rows: Int, columns: Int) {
        stopEditing()
        currentLayout.hideAllWindows()

        if layouts.keys.contains(name) { return }

        let gridConfig = GridConfig(rows: rows, columns: columns)
        let newLayout = UserLayout(name: name, gridConfig: gridConfig)
        layouts[name] = newLayout

        currentLayoutName = name
        spaceLayoutPreferences.setCurrent(layoutName: name)

        userLayouts.save()
    }
    
    @discardableResult
    func renameCurrentLayout(to newName: String) -> Bool {
        stopEditing()

        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedName.isEmpty { return false }
        if trimmedName == currentLayoutName { return true }
        if layouts.keys.contains(trimmedName) { return false }

        guard let layout = layouts[currentLayoutName] else {
            return false
        }

        layout.hideAllWindows()

        layout.name = trimmedName
        layout.layoutWindow.name = trimmedName
        layout.gridLayoutWindow?.name = trimmedName

        layouts[trimmedName] = layout

        let oldName = currentLayoutName
        layouts.removeValue(forKey: oldName)

        currentLayoutName = trimmedName
        spaceLayoutPreferences.setCurrent(layoutName: trimmedName)

        save()
        return true
    }
    
    func removeCurrentLayout() {
        stopEditing()
        
        if layouts.count < 2 { return }
        
        if let layout = layouts[currentLayoutName] {
            layout.layoutWindow.closeAllWindows()
            
            layouts.removeValue(forKey: currentLayoutName)
            
            guard let fallbackLayout = layouts.keys.sorted().first else { return }

            currentLayoutName = fallbackLayout
            spaceLayoutPreferences.setCurrent(layoutName: fallbackLayout)
        }
        
        save()
    }
    
    func duplicateCurrentLayout(newName: String) {
        stopEditing()
        currentLayout.hideAllWindows()

        if layouts.keys.contains(newName) { return }

        if let currentLayout = layouts[currentLayoutName] {
            let duplicatedLayout: UserLayout

            switch currentLayout.layoutType {
            case .zone:
                let sectionConfigs = Array(currentLayout.sectionConfigs.values)
                duplicatedLayout = UserLayout(name: newName, sectionConfigs: sectionConfigs)
            case .grid:
                let gridConfig = currentLayout.gridConfig ?? GridConfig.defaultGrid
                duplicatedLayout = UserLayout(name: newName, gridConfig: gridConfig)
            }

            layouts[newName] = duplicatedLayout

            currentLayoutName = newName
            spaceLayoutPreferences.setCurrent(layoutName: newName)

            save()
        }
    }
}

struct SectionConfig: Codable {
    var number: Int? = nil
    var widthPercentage: CGFloat
    var heightPercentage: CGFloat
    var xPercentage: CGFloat
    var yPercentage: CGFloat
    var name: String?
    
    static var defaultSection: SectionConfig {
        .init(widthPercentage: 0.5, heightPercentage: 0.5, xPercentage: 0.25, yPercentage: 0.25, name: "Default Zone")
    }
    
    func getRect(on targetScreen: NSScreen? = nil) -> NSRect {
        var screen: NSScreen
        
        if let targetScreen {
            screen = targetScreen
        } else {
            guard let focusedScreen = getFocusedScreen() else {
                return NSRect(x: 0, y: 0, width: 800, height: 600)
            }
            
            screen = focusedScreen
        }

        let frame = screen.visibleFrame
        let width = frame.width * widthPercentage
        let height = frame.height * heightPercentage

        let x = frame.origin.x + (frame.width * xPercentage)
        let y = frame.maxY - (frame.height * yPercentage) - height

        return NSRect(x: x, y: y, width: width, height: height)
    }
    
    func getAXRect(on targetScreen: NSScreen? = nil) -> NSRect {
        guard let screen = targetScreen ?? getFocusedScreen() else {
            return NSRect(x: 0, y: 0, width: 800, height: 600)
        }
        return DisplayCoordinates.current.axRect(fromAppKit: getRect(on: screen))
    }
    
    func getUpdated(for targetWindow: NSWindow, on targetScreen: NSScreen) -> SectionConfig {
        var sectionConfig = self
        
        let width = targetWindow.frame.size.width
        let height = targetWindow.frame.size.height
        
        var x: CGFloat
        let y: CGFloat
        
        let frame = targetScreen.visibleFrame
        x = targetWindow.frame.origin.x - frame.origin.x
        y = frame.maxY - targetWindow.frame.maxY
        
        sectionConfig.heightPercentage = height / frame.size.height
        sectionConfig.widthPercentage = width / frame.size.width
        sectionConfig.xPercentage = x / frame.size.width
        sectionConfig.yPercentage = y / frame.size.height
        
        return sectionConfig
    }
    
    static func create(number: Int, for targetWindow: NSWindow, on targetScreen: NSScreen) -> SectionConfig {
        let width = targetWindow.frame.size.width
        let height = targetWindow.frame.size.height
        
        let frame = targetScreen.visibleFrame
        let x: CGFloat = targetWindow.frame.origin.x - frame.origin.x
        let y: CGFloat = frame.maxY - targetWindow.frame.maxY
        
        let heightPercentage = height / frame.size.height
        let widthPercentage = width / frame.size.width
        let xPercentage = x / frame.size.width
        let yPercentage = y / frame.size.height
        
        let sectionConfig = SectionConfig(number: number,
                                          widthPercentage: widthPercentage,
                                          heightPercentage: heightPercentage,
                                          xPercentage: xPercentage,
                                          yPercentage: yPercentage)
        
        return sectionConfig
    }
}

class SectionBounds {
    var widthPercentage: CGFloat = 0
    var heightPercentage: CGFloat = 0
    var xPercentage: CGFloat = 0
    var yPercentage: CGFloat = 0
    
    init(widthPercentage: CGFloat, heightPercentage: CGFloat, xPercentage: CGFloat, yPercentage: CGFloat) {
        self.widthPercentage = widthPercentage
        self.heightPercentage = heightPercentage
        self.xPercentage = xPercentage
        self.yPercentage = yPercentage
    }
    
    func toArray() -> [Float] { [
        Float(widthPercentage) * 100,
        Float(heightPercentage) * 100,
        Float(xPercentage) * 100,
        Float(yPercentage) * 100
    ] }
    
    func toDictionary() -> [String: Float] { [
        "widthPercentage": Float(widthPercentage) * 100,
        "heightPercentage": Float(heightPercentage) * 100,
        "xPercentage": Float(xPercentage) * 100,
        "yPercentage": Float(yPercentage) * 100
    ] }
    
    func toJSON() -> String? {
        let dictionary = toDictionary()
        if let jsonData = try? JSONSerialization.data(withJSONObject: dictionary, options: .prettyPrinted) {
            return String(data: jsonData, encoding: .utf8)
        }
        return nil
    }
}
