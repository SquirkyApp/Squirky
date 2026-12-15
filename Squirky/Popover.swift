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

import SwiftUI
import ServiceManagement
import Combine
import UniformTypeIdentifiers

class PopoverState: ObservableObject {
    static let shared = PopoverState()
    @Published var shouldStopListening = false
}

private struct FocusEffectDisabledModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.focusEffectDisabled(true)
        } else {
            content
        }
    }
}

struct ShortcutInputView: View {
    @Binding var shortcut: String
    var isFocused: Binding<Bool> = .constant(false)
    
    @State private var isListening = false
    @State private var flagsMonitor: Any?
    @State private var keyMonitor: Any?
    @State private var currentModifiers: NSEvent.ModifierFlags = []
    @ObservedObject private var popoverState = PopoverState.shared

    var body: some View {
        HStack(spacing: 4) {
            Button(action: {
                toggleListening()
            }) {
                VStack {
                    Text(isListening ? "Listening for shortcut..." : shortcut.isEmpty ? "Click to set shortcut" : presentingShortcut(shortcut))
                        .padding()
                        .frame(maxWidth: .infinity)
                        .cornerRadius(7)
                }
                .frame(height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(isListening ? Color(NSColor.selectedTextBackgroundColor).opacity(0.2) : Color.gray.opacity(0.1))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(isListening ? Color(NSColor.selectedTextBackgroundColor) : Color.gray, lineWidth: 1)
                )
            }
            .buttonStyle(PlainButtonStyle())

            if !shortcut.isEmpty {
                Button(action: {
                    stopListening()
                    shortcut = ""
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.gray)
                        .font(.system(size: 12))
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
        .onDisappear {
            stopListening()
            isFocused.wrappedValue = false
        }
        .onChange(of: isListening) { newValue in
            isFocused.wrappedValue = newValue
        }
        .onChange(of: popoverState.shouldStopListening) { shouldStop in
            if shouldStop && isListening {
                stopListening()
            }
        }
    }
    
    private func toggleListening() {
        isListening.toggle()
        if isListening {
            startListening()
        } else {
            stopListening()
        }
    }

    private func startListening() {
        isListening = true
        
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            self.currentModifiers = event.modifierFlags
            return event
        }
        
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let keyString: String
            switch event.keyCode {
            case 48: keyString = "Tab"
            case 36: keyString = "Return"
            case 51: keyString = "Delete"
            case 53: keyString = "Escape"
            case 123: keyString = "Left"
            case 124: keyString = "Right"
            case 125: keyString = "Down"
            case 126: keyString = "Up"
            case 49: keyString = "Space"
            default:
                keyString = event.charactersIgnoringModifiers?.uppercased() ?? ""
            }
            
            var components = [String]()
            
            if self.currentModifiers.contains(.command) {
                components.append("Command")
            }
            if self.currentModifiers.contains(.option) {
                components.append("Option")
            }
            if self.currentModifiers.contains(.control) {
                components.append("Control")
            }
            if self.currentModifiers.contains(.shift) {
                components.append("Shift")
            }
            
            if !keyString.isEmpty {
                components.append(keyString)
            }
            
            self.shortcut = components.joined(separator: "+")
            self.stopListening()
            return nil
        }
    }

    private func stopListening() {
        if let monitor = flagsMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        flagsMonitor = nil
        keyMonitor = nil
        currentModifiers = []
        isListening = false
    }

    private func createShortcutString(from event: NSEvent) -> String {
        var components = [String]()

        if event.modifierFlags.contains(.command) {
            components.append("Command")
        }
        if event.modifierFlags.contains(.option) {
            components.append("Option")
        }
        if event.modifierFlags.contains(.control) {
            components.append("Control")
        }
        if event.modifierFlags.contains(.shift) {
            components.append("Shift")
        }

        if let characters = event.charactersIgnoringModifiers {
            components.append(characters.uppercased())
        }

        return components.joined(separator: "+")
    }
}

struct Main: View {
    @ObservedObject private var recorder = DeskScreenRecorder.shared
    @Binding var page: String
    
    @ObservedObject var settings = appSettings
    
    @ObservedObject var layouts = userLayouts
    
    @State var showAboutDialog = false
    @State var showResetToDefaultsDialog = false
    
    @State var showDialog = false
    @State var showLayoutHelpDialog = false
    @State var showModifierKeyHelpDialog = false
    @State var showSnapKeyHelpDialog = false
    @State var showQuickSnapperHelpDialog = false
    @State var showSnapResizeHelpDialog = false
    @State var showWindowCyclingHelpDialog = false
    @State var showSnapHighlightStrategyHelpDialog = false
    @State var showPerDesktopLayoutsHelpDialog = false
    @State var showLayoutSwitcherHelpDialog = false
    @State var showLayoutTransferStatusDialog = false
    @State var layoutTransferStatusTitle = ""
    @State var layoutTransferStatusMessage = ""
    
    func resetDialogs() {
        showDialog = false
        showLayoutHelpDialog = false
        showModifierKeyHelpDialog = false
        showSnapKeyHelpDialog = false
        showQuickSnapperHelpDialog = false
        showSnapResizeHelpDialog = false
        showWindowCyclingHelpDialog = false
        showSnapHighlightStrategyHelpDialog = false
        showPerDesktopLayoutsHelpDialog = false
        showLayoutSwitcherHelpDialog = false
        showLayoutTransferStatusDialog = false
        layoutTransferStatusTitle = ""
        layoutTransferStatusMessage = ""
    }
    
    func sensitivityLabel(for threshold: CGFloat) -> String {
        let minSensitivity: CGFloat = 10000
        let maxSensitivty: CGFloat = 100000
        let levels = ["Very High", "High", "Medium", "Low"]
        
        let relative = threshold - minSensitivity
        let level = Int((relative / CGFloat(maxSensitivty - minSensitivity)) * CGFloat(levels.count))
        let index = max(0, min(level, levels.count - 1))
        
        return levels[index]
    }
    
    @State private var startAtLogin = false
    
    @ObservedObject var updater = appUpdater
    
    func updateStartAtLoginState() {
        if #available(macOS 13.0, *) {
            let actualState = SMAppService.mainApp.status == .enabled
            
            if startAtLogin != actualState {
                startAtLogin = actualState
                debugLog("Updated start at login state to: \(actualState)")
            }
        }
    }
    
    func toggleRunAtStartup() {
        if #available(macOS 13.0, *) {
            do {
                if startAtLogin {
                    try SMAppService.mainApp.register()
                    debugLog("Successfully registered app to start at login")
                } else {
                    try SMAppService.mainApp.unregister()
                    debugLog("Successfully unregistered app from start at login")
                }
                
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    self.updateStartAtLoginState()
                }
                
            } catch {
                debugLog("Failed to toggle run at startup: \(error)")
                DispatchQueue.main.async {
                    self.updateStartAtLoginState()
                }
            }
        }
    }

    func appearanceBinding<T>(_ keyPath: WritableKeyPath<ZoneAppearanceSettings, T>) -> Binding<T> {
        Binding(
            get: { settings.zoneAppearance[keyPath: keyPath] },
            set: { newValue in
                settings.zoneAppearance[keyPath: keyPath] = newValue
                settings.save()
            }
        )
    }

    func showLayoutTransferStatus(title: String, message: String) {
        resetDialogs()
        layoutTransferStatusTitle = title
        layoutTransferStatusMessage = message
        showLayoutTransferStatusDialog = true
        showDialog = true
    }

    func exportLayouts() {
        stopEditing()

        let savePanel = NSSavePanel()
        savePanel.title = "Export Squirky Layouts"
        savePanel.nameFieldStringValue = "Squirky-Layouts.json"
        savePanel.canCreateDirectories = true
        if #available(macOS 11.0, *) {
            savePanel.allowedContentTypes = [.json]
        } else {
            savePanel.allowedFileTypes = ["json"]
        }

        guard savePanel.runModal() == .OK, let url = savePanel.url else { return }

        do {
            let jsonString = try layouts.exportJSONString()
            try jsonString.write(to: url, atomically: true, encoding: .utf8)
            showLayoutTransferStatus(title: "Layouts Exported",
                                     message: "Your Squirky layouts were exported to \(url.lastPathComponent).")
        } catch {
            showLayoutTransferStatus(title: "Export Failed",
                                     message: error.localizedDescription)
        }
    }

    func importLayouts() {
        stopEditing()

        let openPanel = NSOpenPanel()
        openPanel.title = "Import Squirky Layouts"
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = false
        openPanel.canChooseFiles = true
        if #available(macOS 11.0, *) {
            openPanel.allowedContentTypes = [.json]
        } else {
            openPanel.allowedFileTypes = ["json"]
        }

        guard openPanel.runModal() == .OK, let url = openPanel.url else { return }

        do {
            let jsonString = try String(contentsOf: url, encoding: .utf8)
            try layouts.importLayouts(from: jsonString)
            registerLayoutHotkeys()
            showLayoutTransferStatus(title: "Layouts Imported",
                                     message: "Your previous layout file was backed up before importing \(url.lastPathComponent).")
        } catch {
            showLayoutTransferStatus(title: "Import Failed",
                                     message: error.localizedDescription)
        }
    }
    
    var body: some View {
        VStack(alignment: .center, spacing: 8) {
            ScrollView(.vertical) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Group {
                        HStack(spacing: 5) {
                            Text("Layouts").font(.subheadline)
                            Button(action: {
                                resetDialogs()
                                showDialog = true
                                showLayoutHelpDialog = true
                            }) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 13))
                                    .imageScale(.small)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                        }
                        
                        Picker("Select Layout", selection: Binding(
                            get: { layouts.currentLayoutName },
                            set: { name in
                                guard !isFitting else { return }
                                let wasEditing = isEditing
                                stopEditing()
                                userLayouts.selectLayout(name)
                                spaceLayoutPreferences.setCurrent(layoutName: name)
                                if wasEditing { startEditing() }
                            })) {
                            ForEach(Array(layouts.layouts.keys), id: \.self) { name in
                                Text(name)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .labelsHidden()
                        .pickerStyle(MenuPickerStyle())
                        .onAppear {
                            if let preferedLayout = spaceLayoutPreferences.getCurrent() {
                                layouts.currentLayoutName = preferedLayout
                            }
                        }

                        HStack(alignment: .center, spacing: 2) {
                            let buttonHeight: CGFloat = 25

                            Button(action: {
                                if layouts.currentLayout.layoutType == .grid {
                                    stopEditing()
                                    page = "editGrid"
                                } else {
                                    toggleEditing()
                                }
                            }) {
                                Image(systemName: "pencil")
                                    .frame(height: buttonHeight)
                            }

                            Button(action: { stopEditing(); page = "rename" }) {
                                Image(systemName: "rectangle.and.pencil.and.ellipsis")
                                    .frame(height: buttonHeight)
                            }

                            Button(action: { stopEditing(); page = "duplicate" }) {
                                Image(systemName: "plus.rectangle.on.rectangle")
                                    .frame(height: buttonHeight)
                            }

                            Button(action: { stopEditing(); page = "new" }) {
                                Image(systemName: "plus")
                                    .frame(height: buttonHeight)
                            }

                            Button(action: { layouts.removeCurrentLayout() }) {
                                Image(systemName: "trash")
                                    .frame(height: buttonHeight)
                            }
                            .disabled(layouts.layouts.count < 2)

                            Button(action: { exportLayouts() }) {
                                Image(systemName: "square.and.arrow.up")
                                    .frame(height: buttonHeight)
                            }
                            .help("Export layouts")

                            Button(action: { importLayouts() }) {
                                Image(systemName: "square.and.arrow.down")
                                    .frame(height: buttonHeight)
                            }
                            .help("Import layouts")
                        }
                        .frame(maxWidth: .infinity)

                        if layouts.currentLayout.layoutType == .grid,
                           let gridConfig = layouts.currentLayout.gridConfig {
                            HStack(spacing: 4) {
                                Image(systemName: "grid")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                                Text("Grid: \(gridConfig.rows) x \(gridConfig.columns)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.top, 2)
                        }

                        HStack(spacing: 6) {
                            Text("Hotkey").font(.caption2)
                            Picker("Layout Hotkey", selection: Binding(
                                get: { layouts.currentLayout.hotkeyNumber ?? -1 },
                                set: { newValue in
                                    layouts.setHotkey(newValue == -1 ? nil : newValue, for: layouts.currentLayoutName)
                                    registerLayoutHotkeys()
                                }
                            )) {
                                Text("None").tag(-1)
                                ForEach(0...9, id: \.self) { digit in
                                    Text("⌃⌥⌘\(digit)").tag(digit)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(MenuPickerStyle())
                        }
                        .padding(.top, 2)
                    }

                    Divider().padding(.vertical, 2)

                    HStack {
                        Toggle("Layout Switcher & Snap w/ Ease", isOn: $settings.enableLayoutSwitcher)
                            .toggleStyle(.checkbox)
                            .onChange(of: settings.enableLayoutSwitcher) { _ in appSettings.save() }
                        
                        Button(action: {
                            resetDialogs()
                            showDialog = true
                            showLayoutSwitcherHelpDialog = true
                        }) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 13))
                                .imageScale(.small)
                        }
                        .buttonStyle(BorderlessButtonStyle())
                    }
                    
                    Divider().padding(.vertical, 2)
                    
                    Group {
                        HStack(spacing: 5) {
                            Text("Snap Key").font(.subheadline)
                            Button(action: {
                                resetDialogs()
                                showDialog = true
                                showSnapKeyHelpDialog = true
                            }) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 13))
                                    .imageScale(.small)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                        }
                        
                        Picker("Snap Key", selection: $settings.snapKey) {
                            Text("None").tag("None")
                            Text("Shift").tag("Shift")
                            Text("Command").tag("Command")
                            Text("Option").tag("Option")
                            Text("Control").tag("Control")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .labelsHidden()
                        .pickerStyle(MenuPickerStyle())
                        .onChange(of: settings.snapKey) { _ in appSettings.save() }
                        
                        Toggle("Snap with right click", isOn: $settings.snapWithRightClick)
                            .toggleStyle(.checkbox)
                            .onChange(of: settings.snapWithRightClick) { _ in appSettings.save() }
                            .padding(.top, 4)
                    }
                    
                    Divider().padding(.vertical, 2)
                    
                    Group {
                        HStack(spacing: 5) {
                            Text("Modifier Key").font(.subheadline)
                            Button(action: {
                                resetDialogs()
                                showDialog = true
                                showModifierKeyHelpDialog = true
                            }) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 13))
                                    .imageScale(.small)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                        }
                        
                        Picker("Modifier Key", selection: $settings.modifierKey) {
                            Text("None").tag("None")
                            Text("Command").tag("Command")
                            Text("Option").tag("Option")
                            Text("Control").tag("Control")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .labelsHidden()
                        .pickerStyle(MenuPickerStyle())
                        .onChange(of: settings.modifierKey) { _ in appSettings.save() }
                        
                        Text("Delay: \(String(format: "%.2f", Double(settings.modifierKeyDelay) / 1000.0))s")
                            .font(.caption2)
                        Slider(value: Binding(
                            get: { Double(settings.modifierKeyDelay) },
                            set: { settings.modifierKeyDelay = Int($0) }
                        ), in: 0...2000, step: 100)
                        .onChange(of: settings.modifierKeyDelay) { _ in appSettings.save() }
                    }
                    
                    Divider().padding(.vertical, 2)
                    
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 5) {
                            Text("Window Cycling").font(.subheadline)
                            Button(action: {
                                resetDialogs()
                                showDialog = true
                                showWindowCyclingHelpDialog = true
                            }) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 13))
                                    .imageScale(.small)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                        }
                        
                        VStack(alignment: .leading, spacing: 10) {
                            Group {
                                Text("Cycle Forward").font(.caption2)
                                ShortcutInputView(shortcut: $settings.cycleWindowsForwardShortcut)
                                    .onChange(of: settings.cycleWindowsForwardShortcut) { newShortcut in
                                        if #available(macOS 12.0, *) {
                                            cycleForwardHotkey.register(for: newShortcut)
                                        }
                                        
                                        appSettings.save()
                                    }
                            }
                            
                            Group {
                                Text("Cycle Backward").font(.caption2)
                                ShortcutInputView(shortcut: $settings.cycleWindowsBackwardShortcut)
                                    .onChange(of: settings.cycleWindowsBackwardShortcut) { newShortcut in
                                        if #available(macOS 12.0, *) {
                                            cycleBackwardHotkey.register(for: newShortcut)
                                        }
                                        
                                        appSettings.save()
                                    }
                            }
                        }
                    }
                }
                .frame(minWidth: 220)
                .fixedSize()
                
                VStack(alignment: .leading, spacing: 8) {
                    DeskCommandShortcutView()
                    VStack(alignment: .leading) {
                        VStack {
                            HStack(spacing: 5) {
                                Text("Quick Snapper").font(.subheadline)
                                Button(action: {
                                    resetDialogs()
                                    showDialog = true
                                    showQuickSnapperHelpDialog = true
                                }) {
                                    Image(systemName: "info.circle")
                                        .font(.system(size: 13))
                                        .imageScale(.small)
                                }
                                .buttonStyle(BorderlessButtonStyle())
                            }
                            ShortcutInputView(shortcut: $settings.quickSnapShortcut)
                                .onChange(of: settings.quickSnapShortcut) { _ in
                                    if #available(OSX 12.0, *) {
                                        quickSnapper.toggleHotkey?.register(for: settings.quickSnapShortcut)
                                    }
                                    
                                    appSettings.save()
                                }
                        }
                        
                        Divider().padding(.vertical, 2)

                        Group {
                            Text("Squirky v1").font(.subheadline)

                            Toggle("Quick layout hotkeys", isOn: $settings.quickLayoutSwitch)
                                .toggleStyle(.checkbox)
                                .onChange(of: settings.quickLayoutSwitch) { _ in
                                    appSettings.save()
                                    registerLayoutHotkeys()
                                }

                            if settings.quickLayoutSwitch {
                                Toggle("Flash zones on switch", isOn: $settings.flashZonesOnQuickSwitch)
                                    .toggleStyle(.checkbox)
                                    .onChange(of: settings.flashZonesOnQuickSwitch) { _ in appSettings.save() }
                            }

                            Toggle("Move new windows to last zone", isOn: $settings.moveNewWindowsToLastZone)
                                .toggleStyle(.checkbox)
                                .onChange(of: settings.moveNewWindowsToLastZone) { _ in appSettings.save() }

                            Toggle("Span zones", isOn: $settings.enableMultiZoneSpan)
                                .toggleStyle(.checkbox)
                                .onChange(of: settings.enableMultiZoneSpan) { _ in appSettings.save() }

                            if settings.enableMultiZoneSpan {
                                HStack {
                                    Text("Multi-zone key").font(.caption2)
                                    Picker("Multi-zone Key", selection: $settings.multiZoneModifierKey) {
                                        Text("Control + Shift").tag("Control + Shift")
                                        Text("None").tag("None")
                                        Text("Shift").tag("Shift")
                                        Text("Command").tag("Command")
                                        Text("Option").tag("Option")
                                        Text("Control").tag("Control")
                                    }
                                    .labelsHidden()
                                    .pickerStyle(MenuPickerStyle())
                                    .onChange(of: settings.multiZoneModifierKey) { _ in appSettings.save() }
                                }
                                HStack {
                                    Text("Edge hover range").font(.caption2)
                                    Slider(value: $settings.multiZoneEdgeThreshold, in: 4...48, step: 1)
                                        .onChange(of: settings.multiZoneEdgeThreshold) { _ in appSettings.save() }
                                    Text("\(Int(settings.multiZoneEdgeThreshold)) pt").font(.caption2)
                                }
                            }

                            Toggle("Edge expand resize", isOn: $settings.enableEdgeExpandSnap)
                                .toggleStyle(.checkbox)
                                .onChange(of: settings.enableEdgeExpandSnap) { _ in appSettings.save() }

                            if settings.enableEdgeExpandSnap {
                                Text("Shift+Option+Control")
                                    .font(.caption2)
                                    .foregroundColor(.gray)
                            }

                            Toggle("Show zone numbers", isOn: $settings.showZoneNumbers)
                                .toggleStyle(.checkbox)
                                .onChange(of: settings.showZoneNumbers) { _ in appSettings.save() }

                            Toggle("Use system accent color", isOn: appearanceBinding(\.useSystemAccent))
                                .toggleStyle(.checkbox)

                            HStack {
                                Text("Active opacity").font(.caption2)
                                Slider(value: appearanceBinding(\.activeOpacity), in: 0.1...0.9, step: 0.05)
                                    .frame(width: 105)
                            }

                            HStack {
                                Text("Inactive opacity").font(.caption2)
                                Slider(value: appearanceBinding(\.inactiveOpacity), in: 0.02...0.45, step: 0.05)
                                    .frame(width: 100)
                            }

                            if !settings.zoneAppearance.useSystemAccent {
                                TextField("Active #0A84FF", text: appearanceBinding(\.activeColorHex))
                                    .textFieldStyle(.roundedBorder)
                            }

                            TextField("Border #FFFFFF", text: appearanceBinding(\.borderColorHex))
                                .textFieldStyle(.roundedBorder)

                            Text("Excluded apps").font(.caption2)
                            TextEditor(text: $settings.appExclusions)
                                .font(.caption)
                                .frame(height: 58)
                                .border(Color.gray.opacity(0.25))
                                .onChange(of: settings.appExclusions) { _ in appSettings.save() }
                        }

                        Divider().padding(.vertical, 2)
                        
                        Toggle("Snap resize", isOn: $settings.snapResize)
                            .toggleStyle(.checkbox)
                            .onChange(of: settings.snapResize) { _ in appSettings.save() }
                        
                        if settings.snapResize {
                            Text("Threshold: \(Int(settings.snapResizeThreshold))px")
                                .font(.caption2)
                                .padding(.top, 4)
                            
                            Slider(value: Binding(
                                get: { Double(settings.snapResizeThreshold) },
                                set: { settings.snapResizeThreshold = CGFloat($0) }
                            ), in: 5...67, step: 2)
                            .onChange(of: settings.snapResizeThreshold) { _ in appSettings.save() }
                            
                            Toggle("Show snap resizers on hover", isOn: $settings.showSnapResizersOnHover)
                                .toggleStyle(.checkbox)
                                .onChange(of: settings.showSnapResizersOnHover) { _ in appSettings.save() }
                            
                            Divider().padding(.vertical, 2)
                        }
                        
                        Group {
                            Toggle("Prioritize zone center", isOn: $settings.prioritizeCenterToSnap)
                                .toggleStyle(.checkbox)
                                .onChange(of: settings.prioritizeCenterToSnap) { _ in appSettings.save() }
                            
                            HStack(spacing: 5) {
                                Text("Zone Highlighting Strategy").font(.subheadline)
                                    .padding(.top, 4)
                                
                                Button(action: {
                                    resetDialogs()
                                    showDialog = true
                                    showSnapHighlightStrategyHelpDialog = true
                                }) {
                                    Image(systemName: "info.circle")
                                        .font(.system(size: 13))
                                        .imageScale(.small)
                                }
                                .buttonStyle(BorderlessButtonStyle())
                            }
                            
                            Picker("Zone Highlighting Strategy", selection: $settings.snapHighlightStrategy) {
                                Text("Center Proximity").tag(SnapHighlightStrategy.centerProximity)
                                Text("Flat").tag(SnapHighlightStrategy.flat)
                            }
                            .labelsHidden()
                            .pickerStyle(MenuPickerStyle())
                            .onChange(of: settings.snapKey) { _ in appSettings.save() }
                        }
                        
                        Divider().padding(.vertical, 2)
                        
                        Toggle("Fallback previous size when unsnapped", isOn: $settings.fallbackToPreviousSize)
                            .toggleStyle(.checkbox)
                            .onChange(of: settings.fallbackToPreviousSize) { _ in appSettings.save() }
                        
                        if settings.fallbackToPreviousSize {
                            Toggle("Only with user event", isOn: $settings.onlyFallbackToPreviousSizeWithUserEvent)
                                .toggleStyle(.checkbox)
                                .onChange(of: settings.onlyFallbackToPreviousSizeWithUserEvent) { _ in appSettings.save() }
                        }
                        
                        Divider().padding(.vertical, 2)
                        
                        HStack {
                            Toggle("Per-desktop layouts", isOn: $settings.selectPerDesktopLayout)
                                .toggleStyle(.checkbox)
                                .onChange(of: settings.selectPerDesktopLayout) { _ in
                                    appSettings.save()
                                    spaceLayoutPreferences.switchToCurrent()
                                }
                            
                            Button(action: {
                                resetDialogs()
                                showDialog = true
                                showPerDesktopLayoutsHelpDialog = true
                            }) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 13))
                                    .imageScale(.small)
                            }
                            .buttonStyle(BorderlessButtonStyle())
                        }
                        
                        Divider().padding(.vertical, 2)
                        
                        Toggle("Shake to snap", isOn: $settings.shakeToSnap)
                            .toggleStyle(.checkbox)
                            .onChange(of: settings.shakeToSnap) { _ in appSettings.save() }
                        
                        if settings.shakeToSnap {
                            HStack {
                                Text("Shake Power").font(.caption2)
                                    .padding(.top, 4)
                                Spacer()
                                Text(sensitivityLabel(for: settings.shakeAccelerationThreshold)).font(.caption2).foregroundColor(.secondary)
                            }
                            Slider(value: Binding(
                                get: { Double(100000 - settings.shakeAccelerationThreshold) },
                                set: { settings.shakeAccelerationThreshold = CGFloat(100000 - $0) }
                            ), in: 10000...100000, step: 5000)
                            .onChange(of: settings.shakeAccelerationThreshold) { _ in appSettings.save() }
                        }
                    }
                    
                    if #available(macOS 13.0, *) {
                        Divider().padding(.vertical, 2)
                        
                        Toggle("Start at login", isOn: $startAtLogin)
                            .toggleStyle(.checkbox)
                            .onChange(of: startAtLogin) { _ in 
                                toggleRunAtStartup()
                            }
                            .onAppear { 
                                updateStartAtLoginState()
                            }
                            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                                updateStartAtLoginState()
                            }
                    }
                }
                .fixedSize()
            }
            
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            Divider()

            HStack {
                Button(action: {
                    showResetToDefaultsDialog = true
                    showDialog = true
                }) {
                    HStack {
                        Image(systemName: "arrow.counterclockwise.circle")
                        Text("Reset")
                    }
                }
                
                if #available(macOS 12.0, *) {
                    Button(action: { showOnboarding() }) {
                        Image(systemName: "questionmark.circle")
                        Text("Help")
                    }
                }
                
                Button(action: { NSApp.terminate(nil) }) {
                    HStack {
                        Image(systemName: "power")
                        Text("Quit")
                    }
                }
            }
            .fixedSize()
            .padding(.top, 5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .alert(isPresented: $showDialog) {
            if showResetToDefaultsDialog {
                return Alert(
                    title: Text("Reset to Defaults"),
                    message: Text("Are you sure you want to reset all settings to their default values? This action cannot be undone."),
                    primaryButton: .destructive(Text("Reset")) {
                        Task { @MainActor in
                            appSettings.resetToDefaults()
                        }
                    },
                    secondaryButton: .cancel()
                )
            } else if showLayoutTransferStatusDialog {
                return Alert(
                    title: Text(layoutTransferStatusTitle),
                    message: Text(layoutTransferStatusMessage),
                    dismissButton: .default(Text("OK"))
                )
            } else if showLayoutHelpDialog {
                return Alert(
                   title: Text("Layouts"),
                   message: Text("""
                   You can add, remove, rename layouts and select a layout for your current (screen, workspace) pair.
               
                   Squirky will remember the layout you selected for each (screen, workspace) pair.
               
                   Important: Please do NOT place your zones on multiple screens while you are editing a layout. Squirky currently treats that as undefined behavior.
               
                   Instead, you can create many layouts for each screen (or workspace) and switch between them easily; Squirky will remember the layout you selected for each (screen, workspace) pair.
               
                   Enjoy! 🥳
               """),
                   dismissButton: .default(Text("OK"))
                )
            } else if showModifierKeyHelpDialog {
                return Alert(
                   title: Text("Modifier Key"),
                   message: Text("""
                       Modifier key is mainly for performing snap resize but you can also use it to snap your windows to your zones.
                   
                       Modifier key has a delay that you can adjust; when you press and hold the modifier key, Squirky will start to show you the zones with snap resizers between them.
                   
                       You can hold the modifier key and perform snap resizing with your mouse or trackpad.
                       
                       Enjoy! 🥳
                   """),
                   dismissButton: .default(Text("OK"))
                )
            } else if showSnapKeyHelpDialog {
                return Alert(
                   title: Text("Snap Key"),
                   message: Text("""
                       Snap key is for snapping your windows to your zones.
                   
                       You can hold the snap key and drag your windows to the zones.
                   
                       Snap key works only while you are moving a window.
                   
                       Enjoy! 🥳
                   """),
                   dismissButton: .default(Text("OK"))
                )
           } else if showQuickSnapperHelpDialog {
               return Alert(
                   title: Text("Quick Snap Shortcut"),
                   message: Text("""
                       Quick Snap shortcut is for activating the Quick Snapper. 
                       
                       Quick Snapper is a feature that allows you to snap your windows to your zones with your keyboard easily and very quickly.
                   
                       It is also useful as a window switcher. (Like Windows' Alt+Tab window switcher.)
                       
                       Enjoy! 🥳
                   """),
                   dismissButton: .default(Text("OK"))
                )
           } else if showSnapResizeHelpDialog {
               return Alert(
                  title: Text("Snap Resize"),
                  message: Text("""
                      Snap resizing is a feature that allows you to resize your windows to your zones.
                      
                      You can enable or disable snap resizing and adjust the snap threshold.
                  
                      Modifier key has a delay that you can adjust; when you press and hold the modifier key, Squirky will start to show you the zones with snap resizers between them.
                  
                      You can hold the modifier key and perform snap resizing with your mouse or trackpad.
                      
                      Enjoy! 🥳
                  """),
                  dismissButton: .default(Text("OK"))
               )
           } else if showWindowCyclingHelpDialog {
               return Alert(
                  title: Text("Window Cycling"),
                  message: Text("""
                      Window cycling allows you to quickly switch between multiple windows within the same zone.
                      
                      When you have multiple windows placed in the same zone, you can use the configured shortcuts to cycle through them.
                      
                      • Cycle Forward: Brings the next window in the zone to the front
                      • Cycle Backward: Brings the previous window in the zone to the front
                      
                      The cycling will only affect windows that are currently placed in zones, and will cycle through windows in the same zone as the currently focused window.
                      
                      Enjoy! 🥳
                  """),
                  dismissButton: .default(Text("OK"))
               )
            } else if showSnapHighlightStrategyHelpDialog {
                return Alert(
                    title: Text("Zone Highlighting Strategy"),
                    message: Text("""
                        While you are moving a window and holding Snap Key, you'll be seeing your zones; this option lets you choose how zones will be highlighted.

                        We have two options; Center Proximity and Flat:

                        • Center Proximity: The zone that has the closest center circle to mouse pointer will be highlighted.
                        • Flat: The zone visibly most front and under mouse pointer will be highlighted.

                        Note: The other option "Prioritize zone center" has higher priority.

                        Enjoy! 🥳
                    """),
                    dismissButton: .default(Text("OK"))
                )
            } else if showPerDesktopLayoutsHelpDialog {
                return Alert(
                    title: Text("Per-desktop layouts"),
                    message: Text("""
                        Each display always remembers its own layout. Enable this option to choose different layouts for each macOS desktop on that display. Use Display layouts… to choose connected monitors independently.
                    
                        Enjoy! 🥳
                    """),
                    dismissButton: .default(Text("OK"))
                )
            } else if showLayoutSwitcherHelpDialog {
                return Alert(
                    title: Text("Layout Switcher & Snap w/ Ease"),
                    message: Text("""
                        Layout Switcher is a feature that allows you to switch and start snapping on a layout while you move a window.
                        
                        Without Snap Key or Right-click to Snap, you can hold your mouse pointer on a layout and leave your window on a zone to snap with ease.
                    
                        Enjoy! 🥳
                    """),
                    dismissButton: .default(Text("OK"))
                )
            } else {
                return Alert(
                    title: Text("About \(AppBrand.name)"),
                    message: Text("""
                        Squirky is a \(AppBrand.maintainer) window zoning utility for macOS.
                        
                        Maintained by VisualGraphX with local signing, crash fixes, and Squirky branding.
                        
                        Version: \(appVersion) (Build: \(appBuild))
                    """),
                    dismissButton: .default(Text("OK"))
                )
            }
        }
    }
}

struct DeskConnectionStatusView: View {
    @ObservedObject private var monitors = DeskMonitorConnections.shared
    @ObservedObject private var audio = DeskMonitorControls.shared.audio

    private var displays: String {
        if monitors.detectingDisplays { return "Detecting displays…" }
        if monitors.displays.isEmpty { return "No external display" }
        return monitors.displays.map { "\($0.name) · \($0.id.suffix(6))" }.joined(separator: ", ")
    }

    private var destination: String {
        guard audio.enabled else { return "Controls off" }
        if let target = audio.liveManagedTarget { return "\(target.name) · \(target.id.suffix(6))" }
        if !audio.outputs.contains(where: { $0.id == DeskAudioDriverSetup.deviceUID }) {
            return "Driver unavailable"
        }
        return monitors.detectingDisplays ? "Checking destination…" : "No confirmed speaker destination"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            status("Displays", value: displays, icon: "display")
            status("Squirky Audio", value: destination, icon: "speaker.wave.2")
            status("macOS output", value: audio.enabled ? audio.name(for: audio.defaultUID) : "Monitoring off",
                   icon: "speaker")
        }
        .font(.caption)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }

    private func status(_ label: String, value: String, icon: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: icon).frame(width: 16)
                .accessibilityHidden(true)
            Text(label).foregroundColor(.secondary).frame(width: 100, alignment: .leading)
            Text(value).lineLimit(2).help(value)
        }
        .accessibilityElement(children: .combine)
    }
}

struct NewView: View {
    @Binding var page: String
    @ObservedObject var layouts = userLayouts

    @State var layoutName: String = "My Layout"
    @State var layoutType: LayoutType = .zone
    @State var gridRows: Int = 3
    @State var gridColumns: Int = 3

    @State var showAlreadyExistsAlert: Bool = false

    var body: some View {
        VStack {
            Text(AppBrand.name).font(.headline).padding(.bottom, 10)

            Text("Layout Name:").font(.subheadline)

            VStack {
                TextField("Enter Layout Name", text: $layoutName).cornerRadius(5)

                Picker("Layout Type", selection: $layoutType) {
                    Text("Zones").tag(LayoutType.zone)
                    Text("Grid").tag(LayoutType.grid)
                }
                .pickerStyle(SegmentedPickerStyle())
                .padding(.vertical, 4)

                if layoutType == .grid {
                    VStack(spacing: 6) {
                        Stepper("Rows: \(gridRows)", value: $gridRows, in: 1...24)
                        Stepper("Columns: \(gridColumns)", value: $gridColumns, in: 1...24)
                    }
                    .padding(8)
                    .background(Color.gray.opacity(0.1))
                    .cornerRadius(8)
                }

                HStack(alignment: .center) {
                    Button(action: {
                        page = "main"
                    }) {
                        Image(systemName: "xmark").foregroundColor(.red)
                        Text("Cancel")
                    }

                    Button(action: {
                        if layoutName.trimmingCharacters(in: .whitespaces).isEmpty {
                            return
                        }

                        if layouts.layouts.keys.contains(layoutName) {
                            showAlreadyExistsAlert = true
                            return
                        }

                        switch layoutType {
                        case .zone:
                            layouts.createLayout(name: layoutName)
                            startEditing()
                        case .grid:
                            layouts.createGridLayout(name: layoutName, rows: gridRows, columns: gridColumns)
                        }

                        page = "main"
                    }) {
                        Image(systemName: "checkmark").foregroundColor(.green)
                        Text("Create")
                    }
                    .disabled(layoutName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .alert(isPresented: $showAlreadyExistsAlert) {
            Alert(
                title: Text("Omg!"),
                message: Text("Another layout with this name already exists. Please choose another name."),
                dismissButton: .default(Text("OK"))
            )
        }
    }
}

struct RenameView: View {
    @Binding var page: String
    @ObservedObject var layouts = userLayouts
    
    @State var layoutName: String = ""
    @State var showAlreadyExistsAlert: Bool = false
    
    var body: some View {
        VStack {
            Text(AppBrand.name).font(.headline).padding(.bottom, 10)
            
            Text("Layout Name:").font(.subheadline)
            
            VStack {
                TextField("Enter Layout Name", text: $layoutName).cornerRadius(5)
                
                HStack(alignment: .center) {
                    Button(action: {
                        page = "main"
                    }) {
                        Image(systemName: "xmark").foregroundColor(.red)
                        Text("Cancel")
                    }
                    
                    Button(action: {
                        let trimmedName = layoutName.trimmingCharacters(in: .whitespacesAndNewlines)

                        if trimmedName.isEmpty {
                            return
                        }

                        guard userLayouts.renameCurrentLayout(to: trimmedName) else {
                            showAlreadyExistsAlert = true
                            return
                        }

                        page = "main"
                    }) {
                        Image(systemName: "checkmark").foregroundColor(.green)
                        Text("Rename")
                    }
                    .disabled(layoutName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .onAppear {
            if layoutName.isEmpty {
                layoutName = layouts.currentLayoutName
            }
        }
        .alert(isPresented: $showAlreadyExistsAlert) {
            Alert(
                title: Text("Layout name unavailable"),
                message: Text("Another layout with this name already exists. Please choose another name."),
                dismissButton: .default(Text("OK"))
            )
        }
    }
}

struct DuplicateView: View {
    @Binding var page: String
    @ObservedObject var layouts = userLayouts
    
    @State var layoutName: String
    
    @State var showAlreadyExistsAlert: Bool = false
    
    var body: some View {
        VStack {
            Text(AppBrand.name).font(.headline).padding(.bottom, 10)
            
            Text("Layout Name:").font(.subheadline)
            
            VStack {
                TextField("Enter Layout Name", text: $layoutName).cornerRadius(5)
                
                HStack(alignment: .center) {
                    Button(action: {
                        page = "main"
                    }) {
                        Image(systemName: "xmark").foregroundColor(.red)
                        Text("Cancel")
                    }
                    
                    Button(action: {
                        let trimmedName = layoutName.trimmingCharacters(in: .whitespacesAndNewlines)

                        if trimmedName.isEmpty {
                            return
                        }
                        
                        if layouts.layouts.keys.contains(trimmedName) {
                            showAlreadyExistsAlert = true
                            return
                        }
                        
                        layouts.duplicateCurrentLayout(newName: trimmedName)
                        startEditing()
                        
                        page = "main"
                    }) {
                        Image(systemName: "checkmark").foregroundColor(.green)
                        Text("Duplicate")
                    }
                    .disabled(layoutName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .alert(isPresented: $showAlreadyExistsAlert) {
            Alert(
                title: Text("Layout name unavailable"),
                message: Text("Another layout with this name already exists. Please choose another name."),
                dismissButton: .default(Text("OK"))
            )
        }
    }
}

struct GridPreview: View {
    let rows: Int
    let columns: Int

    var body: some View {
        GeometryReader { geometry in
            let cellWidth = geometry.size.width / CGFloat(columns)
            let cellHeight = geometry.size.height / CGFloat(rows)

            ForEach(0..<rows, id: \.self) { row in
                ForEach(0..<columns, id: \.self) { col in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.accentColor.opacity(0.15))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(Color.accentColor.opacity(0.4), lineWidth: 1)
                        )
                        .frame(width: cellWidth - 3, height: cellHeight - 3)
                        .position(
                            x: CGFloat(col) * cellWidth + cellWidth / 2,
                            y: CGFloat(row) * cellHeight + cellHeight / 2
                        )
                }
            }
        }
        .background(Color.gray.opacity(0.05))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.gray.opacity(0.3), lineWidth: 1)
        )
    }
}

struct GridEditorView: View {
    @Binding var page: String
    @ObservedObject var layouts = userLayouts

    @State var gridRows: Int
    @State var gridColumns: Int

    init(page: Binding<String>) {
        _page = page
        let config = userLayouts.currentLayout.gridConfig ?? GridConfig.defaultGrid
        _gridRows = State(initialValue: config.rows)
        _gridColumns = State(initialValue: config.columns)
    }

    var body: some View {
        VStack(spacing: 12) {
            Text(AppBrand.name).font(.headline).padding(.bottom, 4)

            Text("Edit Grid: \(layouts.currentLayoutName)").font(.subheadline)

            GridPreview(rows: gridRows, columns: gridColumns)
                .frame(width: 200, height: 130)
                .padding(.vertical, 4)

            VStack(spacing: 6) {
                Stepper("Rows: \(gridRows)", value: $gridRows, in: 1...24)
                Stepper("Columns: \(gridColumns)", value: $gridColumns, in: 1...24)
            }
            .padding(8)
            .background(Color.gray.opacity(0.1))
            .cornerRadius(8)

            HStack(spacing: 12) {
                Button(action: {
                    page = "main"
                }) {
                    Image(systemName: "xmark").foregroundColor(.red)
                    Text("Cancel")
                }

                Button(action: {
                    let newConfig = GridConfig(rows: gridRows, columns: gridColumns)
                    layouts.currentLayout.gridConfig = newConfig
                    layouts.currentLayout.gridLayoutWindow?.gridConfig = newConfig
                    layouts.currentLayout.gridLayoutWindow?.updateView()
                    layouts.save()
                    page = "main"
                }) {
                    Image(systemName: "checkmark").foregroundColor(.green)
                    Text("Save")
                }
            }
        }
    }
}

struct TrayPopupView: View {
    @ObservedObject var ready = deskZonesReady
    
    @State private var page = "main"
    @ObservedObject var layouts = userLayouts
    
    func generateUniqueDuplicateName() -> String {
        let baseName = layouts.currentLayoutName
        var copyName = baseName + " Copy"
        var counter = 2
        
        while layouts.layouts.keys.contains(copyName) {
            copyName = baseName + " Copy \(counter)"
            counter += 1
        }
        
        return copyName
    }
    
    var body: some View {
        if !ready.isReady {
            VStack {
                VStack(alignment: .center) {
                    Text("\(AppBrand.name) is loading...").padding(.bottom, 10).padding(.top, 25)
                    ProgressView().padding(.bottom, 25)
                }.frame(width: 240)
            }
        } else if !hasAccessibilityPermission {
            VStack(alignment: .center, spacing: 14) {
                Text("Accessibility Required")
                    .font(.headline)

                Text("\(AppBrand.name) needs Accessibility access before it can move or resize windows.")
                    .font(.system(size: 12))
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)

                Button(action: {
                    requestAccessibilityPermissionFromUser()
                    showAccessibilityPermissionPopover()
                }) {
                    Text("Grant Access")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }

                Button(action: {
                    refreshAccessibilityPermissionIfGranted()
                }) {
                    Text("Check Again")
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: 300)
            .padding()
        } else {
            VStack {
                switch page {
                case "new":
                    NewView(page: $page)
                case "rename":
                    RenameView(page: $page, layoutName: layouts.currentLayoutName)
                case "duplicate":
                    DuplicateView(page: $page, layoutName: generateUniqueDuplicateName())
                case "editGrid":
                    GridEditorView(page: $page)
                default:
                    Main(page: $page)
                }
            }
            .padding()
        }
    }
}

extension NSColor {
    func saturate(by factor: CGFloat) -> NSColor {
        guard let rgb = self.usingColorSpace(.deviceRGB) else { return self }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: h, saturation: min(s * factor, 1.0), brightness: b, alpha: a)
    }

    func enlighten(by factor: CGFloat) -> NSColor {
        guard let rgb = self.usingColorSpace(.deviceRGB) else { return self }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: h, saturation: s, brightness: min(b * factor, 1.0), alpha: a)
    }
}

#Preview {
    TrayPopupView(layouts: UserLayouts())
}
