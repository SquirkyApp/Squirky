import AppKit
import SwiftUI

final class DeskDisplayLayoutsWindow {
    static let shared = DeskDisplayLayoutsWindow()
    private var window: NSWindow?

    func show() {
        spaceLayoutPreferences.prepareConnectedDisplays()
        popover?.performClose(nil)
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 420),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "Squirky — Display layouts"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: DeskDisplayLayoutsView())
            window.center()
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct DeskDisplayLayoutsView: View {
    @ObservedObject private var preferences = spaceLayoutPreferences
    @ObservedObject private var layouts = userLayouts
    @ObservedObject private var settings = appSettings
    @State private var screens = NSScreen.screens

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            Text("Choose a layout for each display").font(.headline)
            Text("Side by Side has two equal zones. Split Screen also includes overlapping 60% and fullscreen snap targets.")
                .font(.caption).foregroundColor(.secondary)
            ForEach(screens, id: \.self) { screen in
                if let number = getScreenNumber(screen: screen) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(screen.localizedName).fontWeight(.medium)
                        if let desktop = SpaceLayoutPreferences.getCurrentSpaceNumber(on: screen),
                           let uuid = SpaceLayoutPreferences.displayUUID(for: number) {
                            Picker("Layout", selection: Binding(
                                get: { preferences.get(screenNumber: number, spaceNumber: desktop) ?? "Side by Side" },
                                set: { name in
                                    guard SpaceLayoutPreferences.displayUUID(for: number) == uuid,
                                          SpaceLayoutPreferences.getCurrentSpaceNumber(on: screen) == desktop else { return }
                                    if isEditing { stopEditing() }
                                    setIsFitting(false)
                                    layouts.hideAllSectionWindows()
                                    preferences.set(screenNumber: number, spaceNumber: desktop, layoutName: name)
                                    preferences.switchToCurrent()
                                })) {
                                ForEach(layouts.layouts.keys.sorted(), id: \.self) { name in Text(name).tag(name) }
                            }
                        } else {
                            Text("Waiting for desktop…").foregroundColor(.secondary)
                        }
                    }
                }
            }
            Toggle("Different layouts on each desktop", isOn: $settings.selectPerDesktopLayout)
                .onChange(of: settings.selectPerDesktopLayout) { _ in
                    settings.save()
                    preferences.switchToCurrent()
                }
            Text("Display choices are remembered after reconnecting. With desktop layouts enabled, the picker changes this display’s current desktop and its default for new desktops.")
                .font(.caption).foregroundColor(.secondary)
            Spacer(minLength: 0)
        }
        .padding(24)
        }.frame(minWidth: 460, minHeight: 280)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in screens = NSScreen.screens }
    }
}
