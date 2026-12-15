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
import SwiftUI
import AppKit

struct SectionView: View {
    @ObservedObject var sectionWindow: SectionWindow
    @Environment(\.colorScheme) var colorScheme

    var isActive: Bool {
        sectionWindow.isHovered || sectionWindow.isSelectedForMultiZone
    }
    
    var backgroundColor: Color {
        isActive ? zoneActiveColor(opacity: 0.1) : zoneInactiveColor(opacity: 0.1)
    }
    
    var borderColor: Color {
        isActive ? zoneActiveColor(opacity: appSettings.zoneAppearance.activeOpacity) : zoneBorderColor(opacity: 0.4)
    }
    
    var centerCircleBckground: AnyView {
        AnyView(
            Circle()
                .fill(isActive ? zoneActiveColor(opacity: 0.15) : zoneInactiveColor(opacity: 0.075))
                .background(
                    Circle()
                        .stroke(isActive ? zoneActiveColor(opacity: 0.6) : zoneBorderColor(opacity: colorScheme == .light ? 0.4 : 0.2), lineWidth: 2)
                )
        )
    }
    
    var body: some View {
        GeometryReader { geometry in
            VStack {
                if appSettings.showZoneNumbers {
                    Text(String(sectionWindow.number))
                        .frame(width: 100, height: 100)
                        .font(.system(size: 50))
                        .foregroundColor(isActive ? zoneActiveColor(opacity: 0.5) : zoneNumberColor(opacity: 0.5))
                        .blendMode(.difference)
                        .fixedSize()
                        .shadow(color: isActive ? zoneActiveColor() : Color.black, radius: 8, x: 0, y: 0)
                        .background(centerCircleBckground)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .modifier(SectionSurfaceModifier(
                isActive: isActive,
                backgroundColor: backgroundColor,
                borderColor: borderColor
            ))
        }
    }
}

private struct SectionSurfaceModifier: ViewModifier {
    let isActive: Bool
    let backgroundColor: Color
    let borderColor: Color

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content
                .background(
                    RoundedRectangle(cornerRadius: 26)
                        .fill(backgroundColor)
                        .stroke(borderColor, lineWidth: 4)
                        .shadow(color: .black.opacity(isActive ? 0.2 : 0.1),
                                radius: isActive ? 8 : 4,
                                x: 0,
                                y: 4)
                )
                .cornerRadius(26)
        } else {
            content
                .background(BlurredSectionBackground(opacity: isActive ? 0.5 : 0.35))
                .border(borderColor, width: 5)
                .cornerRadius(26)
        }
    }
}

enum PositioningPreset: Hashable {
    case leftHalf, rightHalf
    case topHalf, bottomHalf
    case topLeft, topRight, bottomLeft, bottomRight
    case leftThird, centerThirdVertical, rightThird
    case topThird, centerThirdHorizontal, bottomThird
    case center
    case fullScreen
    
    var iconName: String {
        switch self {
        case .leftHalf: return "left-half"
        case .rightHalf: return "right-half"
        case .topHalf: return "top-half"
        case .bottomHalf: return "bottom-half"
        case .topLeft: return "top-left"
        case .topRight: return "top-right"
        case .bottomLeft: return "bottom-left"
        case .bottomRight: return "bottom-right"
        case .leftThird: return "left-third"
        case .centerThirdVertical: return "center-third-vertical"
        case .rightThird: return "right-third"
        case .topThird: return "top-third"
        case .centerThirdHorizontal: return "center-third-horizontal"
        case .bottomThird: return "bottom-third"
        case .center: return "center"
        case .fullScreen: return "fullscreen"
        }
    }
    
    var tooltip: String {
        switch self {
        case .leftHalf: return "Left Half"
        case .rightHalf: return "Right Half"
        case .topHalf: return "Top Half"
        case .bottomHalf: return "Bottom Half"
        case .topLeft: return "Top Left Quarter"
        case .topRight: return "Top Right Quarter"
        case .bottomLeft: return "Bottom Left Quarter"
        case .bottomRight: return "Bottom Right Quarter"
        case .leftThird: return "Left Third"
        case .centerThirdVertical: return "Center Third (Vertical)"
        case .rightThird: return "Right Third"
        case .topThird: return "Top Third"
        case .centerThirdHorizontal: return "Center Third (Horizontal)"
        case .bottomThird: return "Bottom Third"
        case .center: return "Center"
        case .fullScreen: return "Full Screen"
        }
    }
    
    func calculateFrame(for screenFrame: NSRect) -> NSRect {
        let x = screenFrame.origin.x
        let y = screenFrame.origin.y
        let width = screenFrame.width
        let height = screenFrame.height
        
        switch self {
        case .leftHalf:
            return NSRect(x: x, y: y, width: width / 2, height: height)
        case .rightHalf:
            return NSRect(x: x + width / 2, y: y, width: width / 2, height: height)
        case .topHalf:
            return NSRect(x: x, y: y + height / 2, width: width, height: height / 2)
        case .bottomHalf:
            return NSRect(x: x, y: y, width: width, height: height / 2)
        case .topLeft:
            return NSRect(x: x, y: y + height / 2, width: width / 2, height: height / 2)
        case .topRight:
            return NSRect(x: x + width / 2, y: y + height / 2, width: width / 2, height: height / 2)
        case .bottomLeft:
            return NSRect(x: x, y: y, width: width / 2, height: height / 2)
        case .bottomRight:
            return NSRect(x: x + width / 2, y: y, width: width / 2, height: height / 2)
        case .leftThird:
            return NSRect(x: x, y: y, width: width / 3, height: height)
        case .centerThirdVertical:
            return NSRect(x: x + width / 3, y: y, width: width / 3, height: height)
        case .rightThird:
            return NSRect(x: x + width * 2 / 3, y: y, width: width / 3, height: height)
        case .topThird:
            return NSRect(x: x, y: y + height * 2 / 3, width: width, height: height / 3)
        case .centerThirdHorizontal:
            return NSRect(x: x, y: y + height / 3, width: width, height: height / 3)
        case .bottomThird:
            return NSRect(x: x, y: y, width: width, height: height / 3)
        case .center:
            let centerWidth = width * 0.5
            let centerHeight = height * 0.5
            return NSRect(x: x + (width - centerWidth) / 2, y: y + (height - centerHeight) / 2, width: centerWidth, height: centerHeight)
        case .fullScreen:
            return screenFrame
        }
    }
}

struct ViewSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}

struct EditorSectionView: View {
    var onDelete: (() -> Void)?
    @ObservedObject var sectionWindow: SectionWindow
    var number: Int
    @State private var isHovered = false
    
    private let buttonGroups: [[PositioningPreset]] = [
        [.leftHalf, .rightHalf, .topHalf, .bottomHalf, .topLeft, .topRight, .bottomLeft, .bottomRight],
        [.leftThird, .centerThirdVertical, .rightThird, .topThird, .centerThirdHorizontal, .bottomThird, .center, .fullScreen]
    ]
    
    private let baseButtonSize: CGFloat = 32
    private let baseSpacing: CGFloat = 6
    private let baseGroupSpacing: CGFloat = 12
    private let basePadding: CGFloat = 10
    private let baseRowSpacing: CGFloat = 8
    private let baseCircleSize: CGFloat = 150
    private let baseNumberFontSize: CGFloat = 50
    private let baseSizeFontSize: CGFloat = 20
    private let baseSizeTopPadding: CGFloat = 110
    private let baseButtonsTopPadding: CGFloat = 20
    
    private func scaleFactor(for size: CGSize) -> CGFloat {
        let widthScale = size.width / 320
        let heightScale = size.height / 440
        return min(min(widthScale, heightScale), 1.0)
    }
    
    private func isCompact(size: CGSize) -> Bool {
        return size.width < 320 || size.height < 440
    }
    
    private func isVeryCompact(size: CGSize) -> Bool {
        return size.width < 200 || size.height < 280
    }
    
    private func isTiny(size: CGSize) -> Bool {
        return size.width < 140 || size.height < 180
    }
    
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let scale = scaleFactor(for: size)
            let compact = isCompact(size: size)
            let veryCompact = isVeryCompact(size: size)
            let tiny = isTiny(size: size)
            
            let buttonSize = max(16, baseButtonSize * scale)
            let spacing = max(2, baseSpacing * scale)
            let groupSpacing = max(4, baseGroupSpacing * scale)
            let padding = max(4, basePadding * scale)
            let rowSpacing = max(2, baseRowSpacing * scale)
            let circleSize = max(40, baseCircleSize * scale)
            let numberFontSize = max(16, baseNumberFontSize * scale)
            let sizeFontSize = max(10, baseSizeFontSize * scale)
            let sizeTopPadding = max(20, baseSizeTopPadding * scale)
            let buttonsTopPadding = max(8, baseButtonsTopPadding * scale)
            let showExpandedControls = isHovered && !veryCompact
            
            ZStack {
                RoundedRectangle(cornerRadius: 26)
                    .strokeBorder(Color.accentColor.opacity(isHovered ? 0.8 : 0.45), lineWidth: isHovered ? 3 : 2)
                    .background(
                        RoundedRectangle(cornerRadius: 26)
                            .fill(Color.accentColor.opacity(isHovered ? 0.08 : 0.025))
                    )
                
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    
                    if !tiny {
                        ZStack {
                            Circle()
                                .strokeBorder(Color.accentColor.opacity(isHovered ? 0.9 : 0.55), lineWidth: compact ? 1 : 2)
                                .background(
                                    Circle()
                                        .fill(Color.accentColor.opacity(isHovered ? 0.22 : 0.12))
                                )
                                .frame(width: circleSize, height: circleSize)
                            
                            Text("\(number)")
                                .font(.system(size: numberFontSize, weight: .light))
                                .foregroundColor(Color.accentColor.opacity(isHovered ? 1 : 0.75))
                                .shadow(color: Color.black.opacity(0.4), radius: 2, x: 0, y: -1)
                        }
                        
                        if showExpandedControls {
                            let screenWidth = sectionWindow.layoutWindow.window.frame.width
                            let screenHeight = sectionWindow.layoutWindow.window.frame.height
                            let widthPct = screenWidth > 0 ? sectionWindow.windowSize.width / screenWidth : 0
                            let heightPct = screenHeight > 0 ? sectionWindow.windowSize.height / screenHeight : 0
                            let widthRatio = screenRatioString(for: widthPct)
                            let heightRatio = screenRatioString(for: heightPct)
                            let widthLabel = widthRatio.map { "\(Int(sectionWindow.windowSize.width)) px (\($0))" } ?? "\(Int(sectionWindow.windowSize.width)) px"
                            let heightLabel = heightRatio.map { "\(Int(sectionWindow.windowSize.height)) px (\($0))" } ?? "\(Int(sectionWindow.windowSize.height)) px"
                            Text("\(widthLabel) × \(heightLabel)")
                                .font(.system(size: sizeFontSize, weight: .light))
                                .foregroundColor(Color.accentColor.opacity(0.85))
                                .shadow(color: Color.black.opacity(0.4), radius: 2, x: 0, y: -1)
                                .padding(.top, sizeTopPadding)
                        }
                    } else {
                        Text("\(number)")
                            .font(.system(size: max(14, numberFontSize), weight: .light))
                            .foregroundColor(Color.accentColor)
                            .shadow(color: Color.black.opacity(0.4), radius: 2, x: 0, y: -1)
                    }
                    
                    if showExpandedControls {
                        VStack(spacing: rowSpacing) {
                            ForEach(Array(buttonGroups.enumerated()), id: \.offset) { groupIndex, group in
                                HStack(spacing: spacing) {
                                    ForEach(group, id: \.self) { preset in
                                        PositioningButton(preset: preset) {
                                            applyPositioningPreset(preset)
                                        }
                                        .frame(width: buttonSize, height: buttonSize)
                                    }
                                }
                                
                                if groupIndex < buttonGroups.count - 1 {
                                    Spacer()
                                        .frame(height: max(1, groupSpacing - rowSpacing))
                                }
                            }
                        }
                        .padding(padding)
                        .background(
                            RoundedRectangle(cornerRadius: compact ? 8 : 12)
                                .fill(Color.accentColor.opacity(0.15))
                        )
                        .padding(.top, buttonsTopPadding)
                    }
                    
                    Spacer(minLength: 0)
                }
                
                VStack {
                    HStack {
                        Spacer()
                        
                        if isHovered {
                            Button(action: {
                                onDelete?()
                            }) {
                                Image(systemName: "trash")
                                    .font(.system(size: compact ? 14 : 18, weight: .regular))
                                    .foregroundColor(.white)
                                    .frame(width: compact ? 22 : 28, height: compact ? 22 : 28)
                                    .background(
                                        RoundedRectangle(cornerRadius: compact ? 4 : 6)
                                            .fill(Color.accentColor.opacity(0.35))
                                    )
                            }
                            .buttonStyle(PlainButtonStyle())
                            .padding(.top, compact ? 10 : 20)
                            .padding(.trailing, compact ? 10 : 20)
                        }
                    }
                    
                    Spacer()
                }
            }
            .contentShape(Rectangle())
        }
        .ignoresSafeArea()
        .onHover { hovering in
            isHovered = hovering
        }
        .onAppear {
            setCursorInBackground()
        }
    }
    
    private func applyPositioningPreset(_ preset: PositioningPreset) {
        let screenFrame = sectionWindow.layoutWindow.window.frame
        
        let newFrame = preset.calculateFrame(for: screenFrame)
        
        sectionWindow.editorWindow.setFrame(newFrame, display: true, animate: true)
        sectionWindow.window.setFrame(newFrame, display: true, animate: true)
    }
    
    private func setCursorInBackground() {
        let cursorInBg = CFStringCreateWithCString(kCFAllocatorDefault, "SetsCursorInBackground", 0)
        if let cursorInBg = cursorInBg {
            _ = CGSSetConnectionProperty(_CGSDefaultConnection(), _CGSDefaultConnection(), cursorInBg, kCFBooleanTrue)
        }
    }
}

struct PositioningButton: View {
    let preset: PositioningPreset
    let action: () -> Void
    
    @State private var isHovered: Bool = false
    
    var body: some View {
        Button(action: action) {
            if let image = NSImage(named: preset.iconName) {
                Image(nsImage: image)
                    .resizable()
                    .renderingMode(.template)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .buttonStyle(PlainButtonStyle())
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.accentColor.opacity(isHovered ? 0.5 : 0.35))
        )
        .help(preset.tooltip)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

struct BlurredWindowBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let visualEffectView = NSVisualEffectView()
        visualEffectView.material = material
        visualEffectView.blendingMode = blendingMode
        visualEffectView.state = .active
        return visualEffectView
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

struct BlurredSectionBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode
    var opacity: CGFloat = 0.35
    
    init(opacity: CGFloat = 0.35) {
        material = .hudWindow
        blendingMode = .behindWindow
        self.opacity = opacity
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let visualEffectView = NSVisualEffectView()
        visualEffectView.material = material
        visualEffectView.blendingMode = blendingMode
        visualEffectView.state = .active
        visualEffectView.material = .hudWindow
        visualEffectView.state = .active
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = 7
        visualEffectView.layer?.opacity = Float(opacity)
        visualEffectView.layer?.borderWidth = 5
        visualEffectView.layer?.backgroundColor = NSColor.selectedTextBackgroundColor.withAlphaComponent(0.7).cgColor
        visualEffectView.layer?.borderColor = NSColor.selectedTextBackgroundColor.withAlphaComponent(1).cgColor
        return visualEffectView
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.layer?.opacity = Float(opacity)
        nsView.layer?.backgroundColor = NSColor.selectedTextBackgroundColor.withAlphaComponent(0.7).cgColor
    }
}

struct ScreenChangeWarningView: View {
    var onDismiss: (() -> Void)?
    
    var body: some View {
        VStack(alignment: .center, spacing: 12) {
            Image(systemName: "display.2")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 60, height: 60)
                .foregroundColor(.accentColor)
            
            VStack(alignment: .center, spacing: 2) {
                Text("Layout Design")
                    .lineSpacing(6)
                    .font(.title2)
                
                Spacer().frame(height: 16)
                
                Text("A layout can be designed on one screen.")
                    .font(.system(size: 13))
                    .lineSpacing(5)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                
                Spacer().frame(height: 8)
                
                Text("You can select your preferred layouts for each screen and workspace.")
                    .font(.system(size: 13))
                    .lineSpacing(5)
                    .multilineTextAlignment(.center)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                
                Spacer().frame(height: 20)
                
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundColor(.accentColor)
                        Text("Tip: Design different layouts for each screen and workspace for your workflow.")
                            .font(.system(size: 12))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding()
                .background(Color.accentColor.opacity(0.1))
                .cornerRadius(12)
                
                Spacer().frame(height: 20)
                
                Button(action: {
                    onDismiss?()
                }) {
                    Text("Got It")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 25)
        .padding(.vertical, 20)
        .background(BlurredWindowBackground(material: .hudWindow,
                                            blendingMode: .behindWindow)
            .cornerRadius(16).padding(.horizontal, 10))
        .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .multilineTextAlignment(.center)
    }
}

class ScreenChangeWarningPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                  styleMask: [.fullSizeContentView, .hudWindow, .nonactivatingPanel],
                  backing: .buffered,
                  defer: false)
        
        self.level = .statusBar + 1
        self.isMovableByWindowBackground = true
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.isFloatingPanel = true
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.becomesKeyOnlyIfNeeded = true
    }
}

class ScreenChangeWarningDialog {
    private var panel: ScreenChangeWarningPanel
    var onDismiss: (() -> Void)?
    
    init() {
        panel = ScreenChangeWarningPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 340))
        
        let view = ScreenChangeWarningView(
            onDismiss: {
                self.dismiss()
            }
        )
        panel.contentView = makeStableHostingContainer(rootView: view)
        
        panel.level = .statusBar + 1
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.orderOut(nil)
    }
    
    private func positionOnScreen(_ screen: NSScreen) {
        let screenFrame = screen.visibleFrame
        let panelFrame = panel.frame
        
        let centerX = screenFrame.origin.x + (screenFrame.width - panelFrame.width) / 2
        let centerY = screenFrame.origin.y + (screenFrame.height - panelFrame.height) / 2
        
        panel.setFrameOrigin(NSPoint(x: centerX, y: centerY))
    }
    
    func show(on screen: NSScreen?) {
        if let screen = screen {
            positionOnScreen(screen)
        } else {
            panel.center()
        }
        panel.orderFrontRegardless()
        NSApplication.shared.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }
    
    func dismiss() {
        panel.orderOut(nil)
        onDismiss?()
    }
}

class EditorSectionWindowDelegate: NSObject, NSWindowDelegate {
    weak var sectionWindow: SectionWindow?
    var originalScreen: NSScreen?
    var hasShownWarning = false
    var warningDialog: ScreenChangeWarningDialog?
    
    init(sectionWindow: SectionWindow?) {
        self.sectionWindow = sectionWindow
        self.originalScreen = sectionWindow?.editorWindow.screen
        super.init()
        self.warningDialog = ScreenChangeWarningDialog()
        self.warningDialog?.onDismiss = { [weak self] in
            self?.hasShownWarning = false
        }
    }
    
    func showScreenChangeWarning() {
        warningDialog?.show(on: originalScreen)
    }
    
    func windowDidChangeScreen(_ notification: Notification) {
        guard isEditing else { return }
        guard let window = notification.object as? NSWindow else { return }
        guard let currentScreen = window.screen else { return }
        guard let originalScreen = originalScreen else { return }
        
        if currentScreen != originalScreen {
            debugLog("EditorSectionWindow moved to another screen, bringing it back")
            
            if !hasShownWarning {
                hasShownWarning = true
                showScreenChangeWarning()
            }
            
            let currentFrame = window.frame
            let relativeX = currentFrame.origin.x - currentScreen.frame.origin.x
            let relativeY = currentFrame.origin.y - currentScreen.frame.origin.y
            
            let newX = originalScreen.frame.origin.x + relativeX
            let newY = originalScreen.frame.origin.y + relativeY
            
            window.setFrameOrigin(NSPoint(x: newX, y: newY))
        }
    }
    
    func windowDidResize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        sectionWindow?.windowSize = window.frame.size
        sectionWindow?.layoutWindow?.refreshEditorBarState()
    }
    
    func windowDidMove(_ notification: Notification) {
        sectionWindow?.layoutWindow?.refreshEditorBarState()
    }
}

class EditorSectionWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override var areCursorRectsEnabled: Bool { true }
}

class SectionWindow: Hashable, ObservableObject {
    @Published var number: Int = 0
    @Published var isHovered: Bool = false
    @Published var isSelectedForMultiZone: Bool = false
    @Published var windowSize: CGSize = .zero
    
    var editorWindow: NSWindow!
    var layoutWindow: LayoutWindow!
    var window: NSWindow!
    var sectionConfig: SectionConfig
    var editorWindowDelegate: EditorSectionWindowDelegate?
    
    var isEditing: Bool { layoutWindow.isEditing }
    
    let onDelete: ((SectionWindow) -> Void)

    init(number: Int, layoutWindow: LayoutWindow, sectionConfig: SectionConfig, onDelete: @escaping ((SectionWindow) -> Void)) {
        self.number = number
        self.sectionConfig = sectionConfig
        self.layoutWindow = layoutWindow
        self.onDelete = onDelete
        
        let contentRect = sectionConfig.getRect()
        self.windowSize = contentRect.size

        window = NSWindow(contentRect: contentRect,
                          styleMask: [.borderless],
                          backing: .buffered,
                          defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.title = "\(AppBrand.name) Section"
        window.contentView = makeStableHostingContainer(rootView: SectionView(sectionWindow: self))
        window.isReleasedWhenClosed = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .statusBar - 2

        layoutWindow.window.addChildWindow(window, ordered: .above)
        
        editorWindow = EditorSectionWindow(contentRect: contentRect,
                                           styleMask: [.resizable, .fullSizeContentView, .titled, .unifiedTitleAndToolbar],
                                           backing: .buffered,
                                           defer: false)
        editorWindow.title = ""
        editorWindow.isOpaque = false
        editorWindow.backgroundColor = .clear
        editorWindow.isReleasedWhenClosed = false
        editorWindow.titlebarAppearsTransparent = true
        editorWindow.isMovableByWindowBackground = true
        editorWindow.level = .statusBar - 1
        editorWindow.hasShadow = true
        editorWindow.acceptsMouseMovedEvents = true
        editorWindow.hidesOnDeactivate = false
        editorWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        
        editorWindow.contentView?.wantsLayer = true
        editorWindow.contentView?.layer?.cornerRadius = 7
        
        editorWindow.standardWindowButton(.closeButton)?.isEnabled = false
        editorWindow.standardWindowButton(.miniaturizeButton)?.isEnabled = false
        editorWindow.standardWindowButton(.zoomButton)?.isEnabled = true
        
        editorWindow.standardWindowButton(.closeButton)?.isHidden = false
        editorWindow.standardWindowButton(.miniaturizeButton)?.isHidden = false
        editorWindow.standardWindowButton(.zoomButton)?.isHidden = false
        
        let editorSectionView = EditorSectionView(
            onDelete: { [weak self] in
                guard let self else { return }
                onDelete(self)
            },
            sectionWindow: self,
            number: number
        )
        editorWindow.contentView = makeStableHostingContainer(rootView: editorSectionView)
        
        editorWindowDelegate = EditorSectionWindowDelegate(sectionWindow: self)
        editorWindow.delegate = editorWindowDelegate
        
        layoutWindow.window.addChildWindow(editorWindow, ordered: .above)
        
        window.orderOut(nil)
        editorWindow.orderOut(nil)
    }
    
    func reset(sectionConfig: SectionConfig, on screen: NSScreen? = nil) {
        guard let sectionNumber = sectionConfig.number else { return }

        number = sectionNumber
        self.sectionConfig = sectionConfig
        
        let contentRect = sectionConfig.getRect(on: screen)
        window.setFrame(contentRect, display: true, animate: false)
        editorWindow.setFrame(contentRect, display: true, animate: false)
        windowSize = contentRect.size
        
        editorWindowDelegate?.originalScreen = editorWindow.screen
    }
    
    func getBounds(for screen: NSScreen? = nil) -> SectionBounds {
        let screenFrame = (screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ??
            NSRect(x: 0, y: 0, width: max(window.frame.width, 1), height: max(window.frame.height, 1))
        
        return SectionBounds(
            widthPercentage: window.frame.width / screenFrame.width,
            heightPercentage: window.frame.height / screenFrame.height,
            xPercentage: (window.frame.minX - screenFrame.origin.x) / screenFrame.width,
            yPercentage: (screenFrame.maxY - window.frame.maxY) / screenFrame.height
        )
    }
    
    func startEditing() {
        editorWindowDelegate?.originalScreen = editorWindow.screen
        editorWindow.orderFrontRegardless()
        editorWindow.level = .statusBar - 1
        window.orderOut(nil)
    }
    
    func stopEditing() {
        editorWindow.orderOut(nil)
    }

    func prepareForRemoval() {
        editorWindow.delegate = nil
        editorWindowDelegate = nil

        layoutWindow?.window.removeChildWindow(window)
        layoutWindow?.window.removeChildWindow(editorWindow)

        window.orderOut(nil)
        editorWindow.orderOut(nil)
        window.contentView = NSView()
        editorWindow.contentView = NSView()
    }
    
    static func == (lhs: SectionWindow, rhs: SectionWindow) -> Bool {
        lhs.number == rhs.number
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(number)
    }
}

struct EditorBarView: View {
    @ObservedObject var layoutWindow: LayoutWindow
    
    var onNewSection: () -> Void
    var onSmartPadding: () -> Void
    var onSave: () -> Void
    var onCancel: () -> Void
    
    var isSmartGapEnabled: Bool {
        _ = layoutWindow.zoneLayoutVersion
        return layoutWindow.hasAnyAdjacentZones()
    }
    
    var body: some View {
        HStack {
            Spacer()
            if #available(macOS 14.0, *) {
                Button(action: {
                    onNewSection()
                }) {
                    HStack {
                        Image(systemName: "plus")
                        Text("New Zone")
                    }
                }.frame(maxHeight: .infinity)
                 .buttonStyle(AccessoryBarButtonStyle())
            } else {
                Button(action: {
                    onNewSection()
                }) {
                    HStack {
                        Image(systemName: "plus")
                        Text("New Zone")
                    }
                }.frame(maxHeight: .infinity)
            }
            Divider()
            if #available(macOS 14.0, *) {
                Button(action: {
                    onSmartPadding()
                }) {
                    HStack {
                        if let image = NSImage(named: "smart-padding") {
                            Image(nsImage: image)
                                .renderingMode(.template)
                        }
                        Text("Add Smart Gap")
                    }
                }
                .frame(maxHeight: .infinity)
                .buttonStyle(AccessoryBarButtonStyle())
                .disabled(!isSmartGapEnabled)
            } else {
                Button(action: {
                    onSmartPadding()
                }) {
                    HStack {
                        if let image = NSImage(named: "smart-padding") {
                            Image(nsImage: image)
                                .renderingMode(.template)
                        }
                        Text("Add Smart Gap")
                    }
                }
                .frame(maxHeight: .infinity)
                .disabled(!isSmartGapEnabled)
            }
            Divider()
            if #available(macOS 14.0, *) {
                Button(action: onSave) {
                    HStack {
                        Image(systemName: "checkmark")
                        Text("Save")
                    }
                }.frame(maxHeight: .infinity)
                 .buttonStyle(AccessoryBarButtonStyle())
            } else {
                Button(action: onSave) {
                    HStack {
                        Image(systemName: "checkmark")
                        Text("Save")
                    }
                }.frame(maxHeight: .infinity)
            }
            Divider()
            if #available(macOS 14.0, *) {
                Button(action: onCancel) {
                    HStack {
                        Image(systemName: "xmark")
                        Text("Cancel")
                    }
                }.frame(maxHeight: .infinity)
                 .buttonStyle(AccessoryBarButtonStyle())
            } else {
                Button(action: onCancel) {
                    HStack {
                        Image(systemName: "xmark")
                        Text("Cancel")
                    }
                }.frame(maxHeight: .infinity)
            }
            Spacer()
        }
        .frame(height: 50)
        .padding(.horizontal, 15)
        .fixedSize(horizontal: false, vertical: true)
        .background(BlurredWindowBackground(material: .hudWindow, blendingMode: .behindWindow).cornerRadius(26).padding(.horizontal, 7))
    }
}

struct LayoutEditorCanvasView: View {
    @ObservedObject var layoutWindow: LayoutWindow

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                LayoutEditorCanvasRepresentable(layoutWindow: layoutWindow, revision: layoutWindow.zoneLayoutVersion)
                    .ignoresSafeArea()

                LayoutEditorToolbarView(layoutWindow: layoutWindow)
                    .padding(.top, 14)
                    .padding(.horizontal, 18)
                    .frame(width: geometry.size.width, alignment: .center)
                    .zIndex(2000)
            }
        }
    }
}

struct LayoutEditorToolbarView: View {
    @ObservedObject var layoutWindow: LayoutWindow

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Text(layoutWindow.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Divider()
                    .frame(height: 22)

                Text(layoutWindow.selectedEditorSectionNumber.map { "Zone \($0)" } ?? "No Zone")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.82))
                    .lineLimit(1)

                Divider()
                    .frame(height: 22)

                Button(action: {
                    layoutWindow.onNewSection()
                }) {
                    Label("New", systemImage: "plus")
                }

                Button(action: {
                    layoutWindow.duplicateSelectedEditingSection()
                }) {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
                .disabled(layoutWindow.selectedEditorSectionNumber == nil)

                Button(action: {
                    layoutWindow.removeSelectedEditingSection()
                }) {
                    Label("Delete", systemImage: "trash")
                }
                .disabled(layoutWindow.selectedEditorSectionNumber == nil || layoutWindow.editingSectionConfigs.count <= 1)

                Button(action: {
                    layoutWindow.fillSelectedEditingSectionGaps()
                }) {
                    Label("Fill Gaps", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .disabled(layoutWindow.selectedEditorSectionNumber == nil)

                Button(action: {
                    layoutWindow.fillSelectedEditingSectionToCanvas()
                }) {
                    Label("Fill Screen", systemImage: "rectangle.inset.filled")
                }
                .disabled(layoutWindow.selectedEditorSectionNumber == nil)

                Button(action: {
                    layoutWindow.editorSnapToEdges.toggle()
                    layoutWindow.refreshEditorCanvasState()
                }) {
                    Label(layoutWindow.editorSnapToEdges ? "Snap On" : "Snap Off",
                          systemImage: layoutWindow.editorSnapToEdges ? "magnet.fill" : "magnet")
                }

                Button(action: {
                    layoutWindow.editorAllowsOverlap.toggle()
                    if !layoutWindow.editorAllowsOverlap {
                        layoutWindow.selectFirstInvalidEditingOverlap()
                    }
                    layoutWindow.refreshEditorCanvasState()
                }) {
                    Label(layoutWindow.editorAllowsOverlap ? "Overlap On" : "No Overlap",
                          systemImage: layoutWindow.editorAllowsOverlap ? "square.stack.3d.up.fill" : "square.on.square.dashed")
                }

                Spacer(minLength: 16)

                Button(action: {
                    layoutWindow.onCancel()
                }) {
                    Label("Cancel", systemImage: "xmark")
                }

                Button(action: {
                    layoutWindow.onSave()
                }) {
                    Label("Done", systemImage: "checkmark")
                }
            }

            LayoutEditorSelectionInspectorView(layoutWindow: layoutWindow)
            LayoutEditorPanelBuilderView(layoutWindow: layoutWindow)
        }
        .buttonStyle(BorderlessButtonStyle())
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: 1260)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.72))
                .shadow(color: Color.black.opacity(0.25), radius: 12, x: 0, y: 4)
        )
    }
}

enum LayoutEditorMetric: String {
    case x
    case y
    case width
    case height

    var label: String {
        switch self {
        case .x: return "X"
        case .y: return "Y"
        case .width: return "W"
        case .height: return "H"
        }
    }
}

enum LayoutAutoPanelDirection: String, CaseIterable, Identifiable {
    case horizontal = "Horizontal"
    case vertical = "Vertical"
    case grid = "Grid"

    var id: String { rawValue }
}

private struct LayoutEditorMetricField: View {
    @ObservedObject var layoutWindow: LayoutWindow
    let metric: LayoutEditorMetric

    private static let formatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 1
        formatter.minimum = 0
        formatter.maximum = 100
        return formatter
    }()

    var body: some View {
        HStack(spacing: 4) {
            Text(metric.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.68))
                .frame(width: 12, alignment: .leading)

            TextField("", value: Binding<Double>(
                get: {
                    Double(layoutWindow.selectedEditorMetric(metric))
                },
                set: { newValue in
                    layoutWindow.setSelectedEditorMetric(metric, percentValue: CGFloat(newValue))
                }
            ), formatter: Self.formatter)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundColor(.white)
            .multilineTextAlignment(.trailing)
            .frame(width: 46)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.12))
            .cornerRadius(5)
        }
    }
}

private struct LayoutEditorPixelMetricField: View {
    @ObservedObject var layoutWindow: LayoutWindow
    let metric: LayoutEditorMetric

    private static let formatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 0
        formatter.minimum = 0
        formatter.maximum = 20_000
        return formatter
    }()

    var body: some View {
        HStack(spacing: 4) {
            Text(metric.label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.68))
                .frame(width: 12, alignment: .leading)

            TextField("", value: Binding<Double>(
                get: {
                    Double(layoutWindow.selectedEditorPixelMetric(metric))
                },
                set: { newValue in
                    layoutWindow.setSelectedEditorPixelMetric(metric, pixelValue: CGFloat(newValue))
                }
            ), formatter: Self.formatter)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .foregroundColor(.white)
            .multilineTextAlignment(.trailing)
            .frame(width: 56)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.12))
            .cornerRadius(5)
        }
    }
}

private struct LayoutEditorSelectionInspectorView: View {
    @ObservedObject var layoutWindow: LayoutWindow

    var body: some View {
        HStack(spacing: 8) {
            Text("%")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.62))

            Group {
                LayoutEditorMetricField(layoutWindow: layoutWindow, metric: .x)
                LayoutEditorMetricField(layoutWindow: layoutWindow, metric: .y)
                LayoutEditorMetricField(layoutWindow: layoutWindow, metric: .width)
                LayoutEditorMetricField(layoutWindow: layoutWindow, metric: .height)
            }
            .disabled(layoutWindow.selectedEditorSectionNumber == nil)
            .opacity(layoutWindow.selectedEditorSectionNumber == nil ? 0.45 : 1)

            Divider()
                .frame(height: 20)

            Text("px")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.62))

            Group {
                LayoutEditorPixelMetricField(layoutWindow: layoutWindow, metric: .x)
                LayoutEditorPixelMetricField(layoutWindow: layoutWindow, metric: .y)
                LayoutEditorPixelMetricField(layoutWindow: layoutWindow, metric: .width)
                LayoutEditorPixelMetricField(layoutWindow: layoutWindow, metric: .height)
            }
            .disabled(layoutWindow.selectedEditorSectionNumber == nil)
            .opacity(layoutWindow.selectedEditorSectionNumber == nil ? 0.45 : 1)

            Divider()
                .frame(height: 20)

            Button(action: {
                layoutWindow.nudgeSelectedEditingSection(dx: -0.01, dy: 0)
            }) {
                Image(systemName: "arrow.left")
            }
            .help("Move Left")
            .disabled(layoutWindow.selectedEditorSectionNumber == nil)

            Button(action: {
                layoutWindow.nudgeSelectedEditingSection(dx: 0.01, dy: 0)
            }) {
                Image(systemName: "arrow.right")
            }
            .help("Move Right")
            .disabled(layoutWindow.selectedEditorSectionNumber == nil)

            Button(action: {
                layoutWindow.nudgeSelectedEditingSection(dx: 0, dy: -0.01)
            }) {
                Image(systemName: "arrow.up")
            }
            .help("Move Up")
            .disabled(layoutWindow.selectedEditorSectionNumber == nil)

            Button(action: {
                layoutWindow.nudgeSelectedEditingSection(dx: 0, dy: 0.01)
            }) {
                Image(systemName: "arrow.down")
            }
            .help("Move Down")
            .disabled(layoutWindow.selectedEditorSectionNumber == nil)

            if layoutWindow.hasEditingOverlaps && !layoutWindow.editorAllowsOverlap {
                Text("Overlap")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.red.opacity(0.85))
                    .cornerRadius(5)
            }

            Spacer(minLength: 0)
        }
    }
}

private struct LayoutEditorPanelBuilderView: View {
    @ObservedObject var layoutWindow: LayoutWindow

    private static let pixelFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 0
        formatter.minimum = 32
        formatter.maximum = 20_000
        return formatter
    }()

    var body: some View {
        HStack(spacing: 8) {
            Text("Panels")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.68))

            Stepper(value: $layoutWindow.editorAutoPanelCount, in: 1...64) {
                Text("\(layoutWindow.editorAutoPanelCount)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(.white)
                    .frame(width: 24, alignment: .trailing)
            }
            .frame(width: 86)

            Picker("", selection: $layoutWindow.editorAutoPanelDirection) {
                ForEach(LayoutAutoPanelDirection.allCases) { direction in
                    Text(direction.rawValue).tag(direction)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 230)

            Button(action: {
                layoutWindow.applyAutoPanels()
            }) {
                Label("Apply Count", systemImage: "square.grid.2x2")
            }

            Divider()
                .frame(height: 20)

            Text("Tile")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.68))

            TextField("", value: $layoutWindow.editorTileWidthPixels, formatter: Self.pixelFormatter)
                .textFieldStyle(.plain)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(.white)
                .multilineTextAlignment(.trailing)
                .frame(width: 58)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.12))
                .cornerRadius(5)

            Text("x")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white.opacity(0.62))

            TextField("", value: $layoutWindow.editorTileHeightPixels, formatter: Self.pixelFormatter)
                .textFieldStyle(.plain)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(.white)
                .multilineTextAlignment(.trailing)
                .frame(width: 58)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.12))
                .cornerRadius(5)

            Stepper(value: $layoutWindow.editorTilePanelCount, in: 1...64) {
                Text("\(layoutWindow.editorTilePanelCount)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(.white)
                    .frame(width: 24, alignment: .trailing)
            }
            .frame(width: 86)

            Button(action: {
                layoutWindow.applyPixelPanels()
            }) {
                Label("Apply Pixels", systemImage: "rectangle.split.3x1")
            }

            Spacer(minLength: 0)
        }
    }
}

private enum LayoutEditorCanvasHandle {
    case move
    case left
    case right
    case top
    case bottom
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    var affectsLeft: Bool {
        self == .left || self == .topLeft || self == .bottomLeft
    }

    var affectsRight: Bool {
        self == .right || self == .topRight || self == .bottomRight
    }

    var affectsTop: Bool {
        self == .top || self == .topLeft || self == .topRight
    }

    var affectsBottom: Bool {
        self == .bottom || self == .bottomLeft || self == .bottomRight
    }

    var isResize: Bool {
        self != .move
    }
}

struct LayoutEditorCanvasRepresentable: NSViewRepresentable {
    @ObservedObject var layoutWindow: LayoutWindow
    var revision: Int

    func makeNSView(context: Context) -> LayoutEditorCanvasNSView {
        LayoutEditorCanvasNSView(layoutWindow: layoutWindow)
    }

    func updateNSView(_ nsView: LayoutEditorCanvasNSView, context: Context) {
        nsView.layoutWindow = layoutWindow
        nsView.needsDisplay = true
    }
}

final class LayoutEditorRootNSView: NSView {
    private weak var layoutWindow: LayoutWindow?
    private let canvasView: LayoutEditorCanvasNSView
    private let toolbarHostingView: NSHostingView<LayoutEditorToolbarView>

    override var isFlipped: Bool { true }

    init(layoutWindow: LayoutWindow) {
        self.layoutWindow = layoutWindow
        canvasView = LayoutEditorCanvasNSView(layoutWindow: layoutWindow)
        toolbarHostingView = makeStableHostingView(rootView: LayoutEditorToolbarView(layoutWindow: layoutWindow))
        super.init(frame: .zero)

        wantsLayer = true
        addSubview(canvasView)
        addSubview(toolbarHostingView)

        layoutWindow.editorRootView = self
        layoutWindow.editorCanvasView = canvasView
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func layout() {
        super.layout()

        canvasView.frame = bounds

        let horizontalMargin: CGFloat = 18
        let topMargin: CGFloat = 14
        let toolbarWidth = min(max(bounds.width - (horizontalMargin * 2), 320), 1260)
        let toolbarHeight: CGFloat = 128
        toolbarHostingView.frame = CGRect(x: (bounds.width - toolbarWidth) / 2,
                                          y: topMargin,
                                          width: toolbarWidth,
                                          height: toolbarHeight)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)

        if newWindow == nil {
            if layoutWindow?.editorRootView === self {
                layoutWindow?.editorRootView = nil
            }
            if layoutWindow?.editorCanvasView === canvasView {
                layoutWindow?.editorCanvasView = nil
            }
        }
    }
}

func makeLayoutEditorContentView(layoutWindow: LayoutWindow) -> NSView {
    LayoutEditorRootNSView(layoutWindow: layoutWindow)
}

final class LayoutEditorCanvasNSView: NSView {
    weak var layoutWindow: LayoutWindow?

    private var trackingAreaRef: NSTrackingArea?
    private var activeSectionNumber: Int?
    private var activeHandle: LayoutEditorCanvasHandle?
    private var dragStartPoint: CGPoint = .zero
    private var dragStartRect: CGRect = .zero
    private var lastValidRect: CGRect = .zero
    private var currentDragIsInvalid = false

    private let handleSize: CGFloat = 10
    private let hitOutset: CGFloat = 6
    private let minZoneSize: CGFloat = 42
    private let snapThreshold: CGFloat = 10

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(layoutWindow: LayoutWindow) {
        self.layoutWindow = layoutWindow
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }

        let options: NSTrackingArea.Options = [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect]
        let trackingArea = NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil)
        addTrackingArea(trackingArea)
        trackingAreaRef = trackingArea
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.08).setFill()
        bounds.fill()

        drawGrid()

        let selectedNumber = layoutWindow?.selectedEditorSectionNumber
        let hoveredNumber = layoutWindow?.editorHoveredSectionNumber
        let zones = zoneRects()
        let selectedZone = zones.first { $0.number == selectedNumber }

        for zone in zones where zone.number != selectedNumber {
            drawZone(zone, isSelected: false, isHovered: zone.number == hoveredNumber)
        }

        if let selectedZone {
            drawZone(selectedZone, isSelected: true, isHovered: selectedZone.number == hoveredNumber)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let hit = hitTestInteraction(at: point)
        let hoveredNumber = hit?.number

        if layoutWindow?.editorHoveredSectionNumber != hoveredNumber {
            layoutWindow?.editorHoveredSectionNumber = hoveredNumber
            needsDisplay = true
        }

        updateCursor(for: hit?.handle)
    }

    override func mouseExited(with event: NSEvent) {
        layoutWindow?.editorHoveredSectionNumber = nil
        NSCursor.arrow.set()
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)

        let point = convert(event.locationInWindow, from: nil)
        guard let hit = hitTestInteraction(at: point),
              let rect = rectForSection(number: hit.number)
        else {
            layoutWindow?.selectEditingSection(number: nil)
            activeSectionNumber = nil
            activeHandle = nil
            needsDisplay = true
            return
        }

        layoutWindow?.selectEditingSection(number: hit.number)
        activeSectionNumber = hit.number
        activeHandle = hit.handle
        dragStartPoint = point
        dragStartRect = rect
        lastValidRect = rect
        currentDragIsInvalid = false
        updateCursor(for: hit.handle, isDragging: true)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let layoutWindow,
              let activeSectionNumber,
              let activeHandle
        else { return }

        let point = convert(event.locationInWindow, from: nil)
        let delta = CGPoint(x: point.x - dragStartPoint.x, y: point.y - dragStartPoint.y)

        var candidate = rectByApplying(delta: delta, to: dragStartRect, handle: activeHandle)
        candidate = normalized(rect: candidate, handle: activeHandle)
        candidate = clamped(rect: candidate, handle: activeHandle)

        if layoutWindow.editorSnapToEdges {
            candidate = snapped(rect: candidate, excluding: activeSectionNumber, handle: activeHandle)
            candidate = normalized(rect: candidate, handle: activeHandle)
            candidate = clamped(rect: candidate, handle: activeHandle)
        }

        if !layoutWindow.editorAllowsOverlap && rectOverlapsOtherZones(candidate, excluding: activeSectionNumber) {
            currentDragIsInvalid = true
        } else {
            currentDragIsInvalid = false
            lastValidRect = candidate
        }

        if var sectionConfig = layoutWindow.editingSectionConfigs[activeSectionNumber] {
            sectionConfig.number = activeSectionNumber
            sectionConfig.xPercentage = candidate.minX / max(bounds.width, 1)
            sectionConfig.yPercentage = candidate.minY / max(bounds.height, 1)
            sectionConfig.widthPercentage = candidate.width / max(bounds.width, 1)
            sectionConfig.heightPercentage = candidate.height / max(bounds.height, 1)
            layoutWindow.updateEditingSection(number: activeSectionNumber, with: sectionConfig)
        }

        updateCursor(for: activeHandle, isDragging: true)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if currentDragIsInvalid,
           let layoutWindow,
           let activeSectionNumber,
           var sectionConfig = layoutWindow.editingSectionConfigs[activeSectionNumber] {
            sectionConfig.number = activeSectionNumber
            sectionConfig.xPercentage = lastValidRect.minX / max(bounds.width, 1)
            sectionConfig.yPercentage = lastValidRect.minY / max(bounds.height, 1)
            sectionConfig.widthPercentage = lastValidRect.width / max(bounds.width, 1)
            sectionConfig.heightPercentage = lastValidRect.height / max(bounds.height, 1)
            layoutWindow.updateEditingSection(number: activeSectionNumber, with: sectionConfig)
            NSSound.beep()
        }

        currentDragIsInvalid = false
        activeSectionNumber = nil
        activeHandle = nil

        let point = convert(event.locationInWindow, from: nil)
        updateCursor(for: hitTestInteraction(at: point)?.handle)
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if let character = event.charactersIgnoringModifiers?.lowercased() {
            switch character {
            case "n":
                layoutWindow?.onNewSection()
                needsDisplay = true
                return
            case "f":
                layoutWindow?.fillSelectedEditingSectionGaps()
                needsDisplay = true
                return
            case "o":
                layoutWindow?.editorAllowsOverlap.toggle()
                layoutWindow?.refreshEditorCanvasState()
                needsDisplay = true
                return
            case "s":
                layoutWindow?.editorSnapToEdges.toggle()
                layoutWindow?.refreshEditorCanvasState()
                needsDisplay = true
                return
            case "d":
                layoutWindow?.duplicateSelectedEditingSection()
                needsDisplay = true
                return
            default:
                break
            }
        }

        switch event.keyCode {
        case 51, 117:
            layoutWindow?.removeSelectedEditingSection()
            needsDisplay = true
        case 123:
            layoutWindow?.nudgeSelectedEditingSection(dx: event.modifierFlags.contains(.shift) ? -0.05 : -0.01, dy: 0)
            needsDisplay = true
        case 124:
            layoutWindow?.nudgeSelectedEditingSection(dx: event.modifierFlags.contains(.shift) ? 0.05 : 0.01, dy: 0)
            needsDisplay = true
        case 125:
            layoutWindow?.nudgeSelectedEditingSection(dx: 0, dy: event.modifierFlags.contains(.shift) ? 0.05 : 0.01)
            needsDisplay = true
        case 126:
            layoutWindow?.nudgeSelectedEditingSection(dx: 0, dy: event.modifierFlags.contains(.shift) ? -0.05 : -0.01)
            needsDisplay = true
        case 36:
            layoutWindow?.onSave()
        default:
            super.keyDown(with: event)
        }
    }

    private func drawGrid() {
        let path = NSBezierPath()
        for index in 1..<4 {
            let x = bounds.width * CGFloat(index) / 4
            path.move(to: NSPoint(x: x, y: bounds.minY))
            path.line(to: NSPoint(x: x, y: bounds.maxY))

            let y = bounds.height * CGFloat(index) / 4
            path.move(to: NSPoint(x: bounds.minX, y: y))
            path.line(to: NSPoint(x: bounds.maxX, y: y))
        }

        NSColor.white.withAlphaComponent(0.08).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    private func drawZone(_ zone: (number: Int, rect: CGRect), isSelected: Bool, isHovered: Bool) {
        let rect = zone.rect.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14)
        let isInvalidOverlap = layoutWindow?.editorAllowsOverlap == false && rectOverlapsOtherZones(zone.rect, excluding: zone.number)

        let fillAlpha: CGFloat = isSelected ? 0.16 : (isHovered ? 0.11 : 0.045)
        NSColor.controlAccentColor.withAlphaComponent(fillAlpha).setFill()
        path.fill()

        let strokeColor: NSColor
        if isInvalidOverlap {
            strokeColor = NSColor.systemRed.withAlphaComponent(0.95)
        } else if isSelected {
            strokeColor = NSColor.controlAccentColor.withAlphaComponent(0.95)
        } else if isHovered {
            strokeColor = NSColor.controlAccentColor.withAlphaComponent(0.75)
        } else {
            strokeColor = NSColor.white.withAlphaComponent(0.42)
        }

        strokeColor.setStroke()
        path.lineWidth = isSelected ? 3 : 2
        path.stroke()

        let circleSize = min(max(min(rect.width, rect.height) * 0.34, 34), 62)
        let circleRect = CGRect(x: rect.midX - circleSize / 2,
                                y: rect.midY - circleSize / 2,
                                width: circleSize,
                                height: circleSize)
        let circlePath = NSBezierPath(ovalIn: circleRect)
        NSColor.controlAccentColor.withAlphaComponent(isSelected || isHovered ? 0.86 : 0.6).setFill()
        circlePath.fill()

        let numberString = "\(zone.number)" as NSString
        let fontSize = min(max(circleSize * 0.46, 15), 30)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let textSize = numberString.size(withAttributes: attributes)
        let textRect = CGRect(x: circleRect.midX - textSize.width / 2,
                              y: circleRect.midY - textSize.height / 2,
                              width: textSize.width,
                              height: textSize.height)
        numberString.draw(in: textRect, withAttributes: attributes)

        if isSelected {
            drawHandles(for: rect)
        }
    }

    private func drawHandles(for rect: CGRect) {
        NSColor.white.withAlphaComponent(0.95).setFill()
        NSColor.controlAccentColor.withAlphaComponent(0.95).setStroke()

        for handleRect in handleRects(for: rect).map(\.rect) {
            let path = NSBezierPath(roundedRect: handleRect, xRadius: 3, yRadius: 3)
            path.fill()
            path.lineWidth = 1
            path.stroke()
        }
    }

    private func updateCursor(for handle: LayoutEditorCanvasHandle?, isDragging: Bool = false) {
        guard let handle else {
            NSCursor.arrow.set()
            return
        }

        switch handle {
        case .move:
            (isDragging ? NSCursor.closedHand : NSCursor.openHand).set()
        case .left, .right:
            NSCursor.resizeLeftRight.set()
        case .top, .bottom:
            NSCursor.resizeUpDown.set()
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            NSCursor.crosshair.set()
        }
    }

    private func zoneRects() -> [(number: Int, rect: CGRect)] {
        guard let layoutWindow else { return [] }
        let width = max(bounds.width, 1)
        let height = max(bounds.height, 1)

        return layoutWindow.editingSectionConfigs.compactMap { number, config in
            let rect = CGRect(
                x: config.xPercentage * width,
                y: config.yPercentage * height,
                width: config.widthPercentage * width,
                height: config.heightPercentage * height
            )
            return (number, rect)
        }
        .sorted {
            let area1 = $0.rect.width * $0.rect.height
            let area2 = $1.rect.width * $1.rect.height
            if area1 == area2 {
                return $0.number < $1.number
            }
            return area1 > area2
        }
    }

    private func rectForSection(number: Int) -> CGRect? {
        zoneRects().first { $0.number == number }?.rect
    }

    private func hitTestInteraction(at point: CGPoint) -> (number: Int, handle: LayoutEditorCanvasHandle)? {
        let zones = zoneRects()
        if let selectedNumber = layoutWindow?.selectedEditorSectionNumber,
           let selectedRect = zones.first(where: { $0.number == selectedNumber })?.rect,
           let handle = handle(at: point, in: selectedRect, requireResizeEdge: true) {
            return (selectedNumber, handle)
        }

        let hits = zones
            .filter { $0.rect.insetBy(dx: -hitOutset, dy: -hitOutset).contains(point) }
            .sorted {
                let area1 = $0.rect.width * $0.rect.height
                let area2 = $1.rect.width * $1.rect.height
                if area1 == area2 {
                    return $0.number > $1.number
                }
                return area1 < area2
            }

        guard let hit = hits.first else { return nil }
        let handle = handle(at: point, in: hit.rect, requireResizeEdge: false) ?? .move
        return (hit.number, handle)
    }

    private func handle(at point: CGPoint, in rect: CGRect, requireResizeEdge: Bool) -> LayoutEditorCanvasHandle? {
        let expandedRect = rect.insetBy(dx: -hitOutset, dy: -hitOutset)
        guard expandedRect.contains(point) else { return nil }

        let nearLeft = abs(point.x - rect.minX) <= handleSize
        let nearRight = abs(point.x - rect.maxX) <= handleSize
        let nearTop = abs(point.y - rect.minY) <= handleSize
        let nearBottom = abs(point.y - rect.maxY) <= handleSize

        if nearLeft && nearTop { return .topLeft }
        if nearRight && nearTop { return .topRight }
        if nearLeft && nearBottom { return .bottomLeft }
        if nearRight && nearBottom { return .bottomRight }
        if nearLeft { return .left }
        if nearRight { return .right }
        if nearTop { return .top }
        if nearBottom { return .bottom }

        return requireResizeEdge ? nil : .move
    }

    private func handleRects(for rect: CGRect) -> [(handle: LayoutEditorCanvasHandle, rect: CGRect)] {
        let half = handleSize / 2
        let points: [(LayoutEditorCanvasHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.top, CGPoint(x: rect.midX, y: rect.minY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.right, CGPoint(x: rect.maxX, y: rect.midY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY)),
            (.bottom, CGPoint(x: rect.midX, y: rect.maxY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY)),
            (.left, CGPoint(x: rect.minX, y: rect.midY))
        ]

        return points.map { handle, point in
            (handle, CGRect(x: point.x - half, y: point.y - half, width: handleSize, height: handleSize))
        }
    }

    private func rectByApplying(delta: CGPoint, to rect: CGRect, handle: LayoutEditorCanvasHandle) -> CGRect {
        var newRect = rect

        if handle == .move {
            newRect.origin.x += delta.x
            newRect.origin.y += delta.y
            return newRect
        }

        if handle.affectsLeft {
            newRect.origin.x += delta.x
            newRect.size.width -= delta.x
        }
        if handle.affectsRight {
            newRect.size.width += delta.x
        }
        if handle.affectsTop {
            newRect.origin.y += delta.y
            newRect.size.height -= delta.y
        }
        if handle.affectsBottom {
            newRect.size.height += delta.y
        }

        return newRect
    }

    private func normalized(rect: CGRect, handle: LayoutEditorCanvasHandle) -> CGRect {
        var newRect = rect

        if newRect.width < minZoneSize {
            if handle.affectsLeft {
                newRect.origin.x = newRect.maxX - minZoneSize
            }
            newRect.size.width = minZoneSize
        }

        if newRect.height < minZoneSize {
            if handle.affectsTop {
                newRect.origin.y = newRect.maxY - minZoneSize
            }
            newRect.size.height = minZoneSize
        }

        return newRect
    }

    private func clamped(rect: CGRect, handle: LayoutEditorCanvasHandle) -> CGRect {
        var newRect = rect
        let maxWidth = max(bounds.width, minZoneSize)
        let maxHeight = max(bounds.height, minZoneSize)
        newRect.size.width = min(newRect.width, maxWidth)
        newRect.size.height = min(newRect.height, maxHeight)

        if newRect.minX < 0 {
            if handle.affectsLeft {
                newRect.size.width += newRect.minX
            }
            newRect.origin.x = 0
        }

        if newRect.minY < 0 {
            if handle.affectsTop {
                newRect.size.height += newRect.minY
            }
            newRect.origin.y = 0
        }

        if newRect.maxX > bounds.width {
            if handle.affectsRight {
                newRect.size.width = bounds.width - newRect.minX
            } else {
                newRect.origin.x = bounds.width - newRect.width
            }
        }

        if newRect.maxY > bounds.height {
            if handle.affectsBottom {
                newRect.size.height = bounds.height - newRect.minY
            } else {
                newRect.origin.y = bounds.height - newRect.height
            }
        }

        return normalized(rect: newRect, handle: handle)
    }

    private func snapped(rect: CGRect, excluding number: Int, handle: LayoutEditorCanvasHandle) -> CGRect {
        var newRect = rect
        let otherRects = zoneRects()
            .filter { $0.number != number }
            .map(\.rect)

        let xEdges = ([CGFloat(0), bounds.width] + otherRects.flatMap { [$0.minX, $0.maxX] })
        let yEdges = ([CGFloat(0), bounds.height] + otherRects.flatMap { [$0.minY, $0.maxY] })

        if handle == .move {
            if let snappedMinX = closestEdge(to: newRect.minX, in: xEdges) {
                newRect.origin.x = snappedMinX
            } else if let snappedMaxX = closestEdge(to: newRect.maxX, in: xEdges) {
                newRect.origin.x = snappedMaxX - newRect.width
            }

            if let snappedMinY = closestEdge(to: newRect.minY, in: yEdges) {
                newRect.origin.y = snappedMinY
            } else if let snappedMaxY = closestEdge(to: newRect.maxY, in: yEdges) {
                newRect.origin.y = snappedMaxY - newRect.height
            }

            return newRect
        }

        if handle.affectsLeft, let edge = closestEdge(to: newRect.minX, in: xEdges) {
            let right = newRect.maxX
            newRect.origin.x = edge
            newRect.size.width = right - edge
        }

        if handle.affectsRight, let edge = closestEdge(to: newRect.maxX, in: xEdges) {
            newRect.size.width = edge - newRect.minX
        }

        if handle.affectsTop, let edge = closestEdge(to: newRect.minY, in: yEdges) {
            let bottom = newRect.maxY
            newRect.origin.y = edge
            newRect.size.height = bottom - edge
        }

        if handle.affectsBottom, let edge = closestEdge(to: newRect.maxY, in: yEdges) {
            newRect.size.height = edge - newRect.minY
        }

        return newRect
    }

    private func closestEdge(to value: CGFloat, in edges: [CGFloat]) -> CGFloat? {
        edges
            .map { (edge: $0, distance: abs($0 - value)) }
            .filter { $0.distance <= snapThreshold }
            .min { $0.distance < $1.distance }?
            .edge
    }

    private func rectOverlapsOtherZones(_ rect: CGRect, excluding number: Int) -> Bool {
        zoneRects()
            .filter { $0.number != number }
            .contains { other in
                let intersection = rect.intersection(other.rect)
                return intersection.width > 0.5 && intersection.height > 0.5
            }
    }
}

struct LayoutView: View {
    var sections: [SectionView]

    var body: some View {
        ZStack {
            ForEach(0..<sections.count, id: \.self) { index in
                sections[index]
            }
        }
    }
}

func deskZonesStartEditing() { startEditing() }
func deskZonesStopEditing() { stopEditing() }

class LayoutWindow: ObservableObject {
    var name: String
    var sectionConfigs: [Int:SectionConfig] = [:]
    
    var window: NSWindow
    var sectionWindows: [SectionWindow] = []
    var editorBarWindow: NSWindow
    var editorBarHostingView: NSHostingView<EditorBarView>?
    var editorKeyMonitor: Any?
    weak var editorRootView: LayoutEditorRootNSView?
    weak var editorCanvasView: LayoutEditorCanvasNSView?
    @Published var editingSectionConfigs: [Int: SectionConfig] = [:]
    @Published var selectedEditorSectionNumber: Int?
    @Published var editorHoveredSectionNumber: Int?
    @Published var editorAllowsOverlap: Bool = false
    @Published var editorSnapToEdges: Bool = true
    @Published var editorAutoPanelCount: Int = 2
    @Published var editorAutoPanelDirection: LayoutAutoPanelDirection = .horizontal
    @Published var editorTileWidthPixels: Double = 2560
    @Published var editorTileHeightPixels: Double = 1440
    @Published var editorTilePanelCount: Int = 2
    
    var isEditing: Bool = false
    
    var unsavedNewSectionWindows: [SectionWindow] = []
    var unsavedNewSectionConfigs: [Int:SectionConfig] = [:]
    var unsavedRemovedSectionWindows: [SectionWindow] = []
    
    var sectionResizers: [SnapResizer] = []
    
    var mouseMonitor: Any?
    var snapResizerProximityThreshold: CGFloat { appSettings.snapResizeThreshold }
    
    var activeSnapResizers: [String: SnapResizer] = [:]
    
    @Published var zoneLayoutVersion: Int = 0

    var nextNumber: Int {
        if unsavedNewSectionConfigs.count > 0 {
            return (unsavedNewSectionConfigs.values.compactMap { $0.number ?? 0 }.max() ?? 0) + 1
        }
        return (sectionConfigs.values.compactMap { $0.number ?? 0 }.max() ?? 0) + 1
    }
    
    var isShown = false

    init(name: String, sectionConfigs: [SectionConfig]) {
        self.name = name
        
        let focusedScreen = getFocusedScreen()
        let screenSize = focusedScreen?.frame ?? NSRect(x: 0, y: 0, width: 800, height: 600)

        window = EditorSectionWindow(contentRect: screenSize,
                                     styleMask: [.borderless],
                                     backing: .buffered,
                                     defer: false)
        window.title = "\(AppBrand.name) Layout"
        window.level = .statusBar
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.acceptsMouseMovedEvents = true
        window.isMovableByWindowBackground = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.hasShadow = false
        
        editorBarWindow = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 72),
                                  styleMask: [.nonactivatingPanel, .hudWindow, .fullSizeContentView],
                                  backing: .buffered,
                                  defer: false)
        editorBarWindow.title = "\(AppBrand.name) Section Editor Bar"
        editorBarWindow.isOpaque = false
        editorBarWindow.backgroundColor = .clear
        editorBarWindow.titlebarAppearsTransparent = true
        editorBarWindow.isMovableByWindowBackground = true
        editorBarWindow.hidesOnDeactivate = false
        editorBarWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        if let panel = editorBarWindow as? NSPanel {
            panel.isFloatingPanel = true
            panel.becomesKeyOnlyIfNeeded = true
        }
        
        let hostingView = makeStableHostingView(rootView: EditorBarView(
            layoutWindow: self, 
            onNewSection: onNewSection, 
            onSmartPadding: { [weak self] in
                self?.applySmartPadding()
            },
            onSave: onSave, 
            onCancel: onCancel
        ))
        let editorBarContainer = NSView()
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        editorBarContainer.addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: editorBarContainer.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: editorBarContainer.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: editorBarContainer.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: editorBarContainer.bottomAnchor)
        ])

        editorBarWindow.contentView = editorBarContainer
        editorBarHostingView = hostingView
        
        updateEditorBarWindowSize()
        
        editorBarWindow.orderOut(nil)
        editorBarWindow.level = .statusBar + 2
        
        var numberI = 1
        
        for i in 0..<sectionConfigs.count {
            var sectionConfig = sectionConfigs[i]
            let number = sectionConfig.number ?? numberI
            sectionConfig.number = number

            let sectionWindow = SectionWindow(number: number, layoutWindow: self, sectionConfig: sectionConfig, onDelete: onSectionDelete)

            self.sectionConfigs[number] = sectionConfig
            sectionWindows.append(sectionWindow)

            if number > numberI {
                numberI = number
            }
        }
        
        window.orderOut(nil)
        editorBarWindow.orderOut(nil)
        
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.handleMouseMoved(event: event)
        }
    }
    
    deinit {
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }
    
    func hasAnyAdjacentZones() -> Bool {
        let adjacencyThreshold: CGFloat = 10
        let screenFrame = window.frame
        
        for sectionWindow in sectionWindows {
            let originalFrame = sectionWindow.editorWindow.frame
            
            let left = originalFrame.minX
            let right = originalFrame.maxX
            let top = originalFrame.maxY
            let bottom = originalFrame.minY
            
            if abs(left - screenFrame.minX) <= adjacencyThreshold ||
               abs(right - screenFrame.maxX) <= adjacencyThreshold ||
               abs(top - screenFrame.maxY) <= adjacencyThreshold ||
               abs(bottom - screenFrame.minY) <= adjacencyThreshold {
                return true
            }
            
            for otherWindow in sectionWindows {
                guard otherWindow !== sectionWindow else { continue }
                
                let otherFrame = otherWindow.editorWindow.frame
                let otherLeft = otherFrame.minX
                let otherRight = otherFrame.maxX
                let otherTop = otherFrame.maxY
                let otherBottom = otherFrame.minY
                
                if abs(left - otherRight) <= adjacencyThreshold {
                    let overlapTop = min(top, otherTop)
                    let overlapBottom = max(bottom, otherBottom)
                    if overlapTop > overlapBottom {
                        return true
                    }
                }
                
                if abs(right - otherLeft) <= adjacencyThreshold {
                    let overlapTop = min(top, otherTop)
                    let overlapBottom = max(bottom, otherBottom)
                    if overlapTop > overlapBottom {
                        return true
                    }
                }
                
                if abs(top - otherBottom) <= adjacencyThreshold {
                    let overlapLeft = max(left, otherLeft)
                    let overlapRight = min(right, otherRight)
                    if overlapRight > overlapLeft {
                        return true
                    }
                }
                
                if abs(bottom - otherTop) <= adjacencyThreshold {
                    let overlapLeft = max(left, otherLeft)
                    let overlapRight = min(right, otherRight)
                    if overlapRight > overlapLeft {
                        return true
                    }
                }
            }
        }
        
        return false
    }
    
    func applySmartPadding() {
        let padding: CGFloat = 4
        let adjacencyThreshold: CGFloat = 10
        
        let screenFrame = window.frame
        
        for sectionWindow in sectionWindows {
            let originalFrame = sectionWindow.editorWindow.frame
            var newFrame = originalFrame
            
            
            let left = originalFrame.minX
            let right = originalFrame.maxX
            let top = originalFrame.maxY
            let bottom = originalFrame.minY
            
            let isAtScreenLeft = abs(left - screenFrame.minX) <= adjacencyThreshold
            let isAtScreenRight = abs(right - screenFrame.maxX) <= adjacencyThreshold
            let isAtScreenTop = abs(top - screenFrame.maxY) <= adjacencyThreshold
            let isAtScreenBottom = abs(bottom - screenFrame.minY) <= adjacencyThreshold
            
            var hasAdjacentLeft = isAtScreenLeft
            var hasAdjacentRight = isAtScreenRight
            var hasAdjacentTop = isAtScreenTop
            var hasAdjacentBottom = isAtScreenBottom
            
            for otherWindow in sectionWindows {
                guard otherWindow !== sectionWindow else { continue }
                
                let otherFrame = otherWindow.editorWindow.frame
                let otherLeft = otherFrame.minX
                let otherRight = otherFrame.maxX
                let otherTop = otherFrame.maxY
                let otherBottom = otherFrame.minY
                
                if !hasAdjacentLeft && abs(left - otherRight) <= adjacencyThreshold {
                    let overlapTop = min(top, otherTop)
                    let overlapBottom = max(bottom, otherBottom)
                    if overlapTop > overlapBottom {
                        hasAdjacentLeft = true
                    }
                }
                
                if !hasAdjacentRight && abs(right - otherLeft) <= adjacencyThreshold {
                    let overlapTop = min(top, otherTop)
                    let overlapBottom = max(bottom, otherBottom)
                    if overlapTop > overlapBottom {
                        hasAdjacentRight = true
                    }
                }
                
                if !hasAdjacentTop && abs(top - otherBottom) <= adjacencyThreshold {
                    let overlapLeft = max(left, otherLeft)
                    let overlapRight = min(right, otherRight)
                    if overlapRight > overlapLeft {
                        hasAdjacentTop = true
                    }
                }
                
                if !hasAdjacentBottom && abs(bottom - otherTop) <= adjacencyThreshold {
                    let overlapLeft = max(left, otherLeft)
                    let overlapRight = min(right, otherRight)
                    if overlapRight > overlapLeft {
                        hasAdjacentBottom = true
                    }
                }
            }
            
            let leftPadding: CGFloat = hasAdjacentLeft ? padding : 0
            let rightPadding: CGFloat = hasAdjacentRight ? padding : 0
            let topPadding: CGFloat = hasAdjacentTop ? padding : 0
            let bottomPadding: CGFloat = hasAdjacentBottom ? padding : 0
            
            newFrame.origin.x += leftPadding
            newFrame.origin.y += bottomPadding
            newFrame.size.width -= (leftPadding + rightPadding)
            newFrame.size.height -= (bottomPadding + topPadding)
            
            sectionWindow.editorWindow.setFrame(newFrame, display: true, animate: true)
            sectionWindow.window.setFrame(newFrame, display: true, animate: true)
        }
    }
    
    func updateEditorBarWindowSize() {
        guard let hostingView = editorBarHostingView else { return }
        let fittingSize = hostingView.fittingSize
        let screenWidth = getFocusedScreen()?.visibleFrame.width ?? NSScreen.main?.visibleFrame.width ?? 800
        let width = min(max(fittingSize.width, 560), max(screenWidth - 40, 320))
        let height = max(fittingSize.height, 64)
        editorBarWindow.setContentSize(NSSize(width: width, height: height))
    }

    func positionEditorBar(on screen: NSScreen?) {
        updateEditorBarWindowSize()

        guard let screen else {
            editorBarWindow.center()
            return
        }

        let screenFrame = screen.visibleFrame
        let size = editorBarWindow.frame.size
        let x = screenFrame.midX - size.width / 2
        let y = screenFrame.maxY - size.height - 16
        editorBarWindow.setFrameOrigin(NSPoint(x: x, y: y))
    }
    
    func refreshEditorBarState() {
        refreshEditorCanvasState()
        positionEditorBar(on: getFocusedScreen())
    }
    
    func handleMouseMoved(event: NSEvent) {
        if isFitting, !isEditing, !isQuickSnapping, !isSnapResizing,
           userLayouts.currentLayout.layoutWindow === self {
            _ = getHoveredSectionWindow()
            return
        }
        guard appSettings.showSnapResizersOnHover,
              appSettings.snapResize,
              !isFitting, !isEditing,
              userLayouts.currentLayout.layoutWindow === self
        else { return }

        debugLog("LayoutWindow.handleMouseMoved(): currentLayout: \(userLayouts.currentLayout.name)")
        
        let mouseLocation = NSEvent.mouseLocation
        let resizerRectsWithInfo = calculateSnapResizerRectsWithInfo()

        debugLog("resizerRectsWithInfo: \(resizerRectsWithInfo.map { rectKey($0.rect) })")

        let proximityRects = resizerRectsWithInfo.filter {
            $0.rect.insetBy(dx: -snapResizerProximityThreshold,
                            dy: -snapResizerProximityThreshold)
                .contains(mouseLocation) && hasVisibleSnappedWindow(in: $0.relatedSections)
        }
        var newActiveKeys: Set<String> = []
        
        for info in proximityRects {
            let key = rectKey(info.rect)
            
            newActiveKeys.insert(key)
            
            if activeSnapResizers[key] == nil {
                let snapResizer = SnapResizer(width: info.rect.width,
                                              height: info.rect.height,
                                              relatedSections: info.relatedSections,
                                              mode: info.mode,
                                              isMouseOverResizer: true)
                
                snapResizer.setFrame(info.rect, display: true, animate: false)
                snapResizer.alphaValue = 0
                snapResizer.orderFront(nil)

                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.35
                    snapResizer.animator().alphaValue = 1
                }
                
                sectionResizers.append(snapResizer)
                activeSnapResizers[key] = snapResizer
            }
        }
        
        for (key, snapResizer) in activeSnapResizers {
            if !newActiveKeys.contains(key) {
                snapResizer.orderOut(nil)
            }
        }
        
        activeSnapResizers = activeSnapResizers.filter { newActiveKeys.contains($0.key) }
        sectionResizers = sectionResizers.filter { resizer in
            activeSnapResizers.values.contains(where: { $0 === resizer })
        }
    }

    func rectKey(_ rect: NSRect) -> String {
        return String(format: "%.1f,%.1f,%.1f,%.1f", rect.origin.x, rect.origin.y, rect.size.width, rect.size.height)
    }

    func hasVisibleSnappedWindow(in relatedSections: [RelatedSection]) -> Bool {
        let onScreenWindowIDs: Set<UInt32> = {
            guard let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
                return []
            }
            var ids = Set<UInt32>()
            for info in windowList {
                if let windowId = info[kCGWindowNumber as String] as? UInt32 {
                    ids.insert(windowId)
                }
            }
            return ids
        }()

        debugLog("onScreenWindowIDs: \(onScreenWindowIDs)")

        let sectionNumbers = Set(relatedSections.map { $0.sectionWindow.number })

        for (windowId, sectionNumber) in PlacedWindows.windows {
            guard sectionNumbers.contains(sectionNumber) else { continue }
            guard PlacedWindows.layouts[windowId] == name else { continue }
            guard onScreenWindowIDs.contains(windowId) else { continue }

            if let element = PlacedWindows.elements[windowId] {
                var minimizedValue: AnyObject?
                if AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &minimizedValue) == .success,
                   let isMinimized = minimizedValue as? Bool, isMinimized {
                    continue
                }

                var pidValue: pid_t = 0
                AXUIElementGetPid(element, &pidValue)
                if let app = NSRunningApplication(processIdentifier: pidValue), app.isHidden {
                    continue
                }
            }

            if let wList = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(windowId)) as? [[String: Any]],
               let wInfo = wList.first,
               let alpha = wInfo[kCGWindowAlpha as String] as? CGFloat,
               alpha <= 0 {
                continue
            }

            return true
        }

        return false
    }

    func calculateSnapResizerRectsWithInfo() -> [(rect: NSRect, relatedSections: [RelatedSection], mode: SnapResizerMode)] {
        var result: [(rect: NSRect, relatedSections: [RelatedSection], mode: SnapResizerMode)] = []
        let verticalButtonWidth: CGFloat = 8
        let verticalButtonHeight: CGFloat = 50
        let horizontalButtonWidth: CGFloat = 50
        let horizontalButtonHeight: CGFloat = 8
        
        for sectionWindow in sectionWindows {
            let sectionFrame = sectionWindow.window.frame
            for otherSectionWindow in sectionWindows where otherSectionWindow !== sectionWindow {
                let otherSectionFrame = otherSectionWindow.window.frame
                let sectionRight = sectionFrame.maxX
                let sectionTop = sectionFrame.minY
                let sectionBottom = sectionFrame.maxY
                let otherLeft = otherSectionFrame.minX
                let otherTop = otherSectionFrame.minY
                let otherBottom = otherSectionFrame.maxY
                
                if abs(sectionRight - otherLeft) <= appSettings.snapResizeThreshold &&
                    (abs(sectionTop - otherTop) <= appSettings.snapResizeThreshold || abs(sectionBottom - otherBottom) <= appSettings.snapResizeThreshold)
                {
                    let buttonX = ((sectionRight + otherLeft) / 2) - (verticalButtonWidth / 2)
                    let topY = min(sectionFrame.maxY, otherSectionFrame.maxY)
                    let bottomY = max(sectionFrame.minY, otherSectionFrame.minY)
                    let buttonY = ((topY + bottomY) / 2) - (verticalButtonHeight / 2)
                    let xGap = abs(sectionRight - otherLeft)
                    let xGapToButton: CGFloat = xGap / 2
                    var relatedSections: [RelatedSection] = []
                    for possibleRelatedWindow in sectionWindows {
                        let possibleFrame = possibleRelatedWindow.window.frame
                        if abs(sectionRight - possibleFrame.minX) <= appSettings.snapResizeThreshold ||
                            abs(otherLeft - possibleFrame.maxX) <= appSettings.snapResizeThreshold {
                            relatedSections.append(.init(sectionWindow: possibleRelatedWindow,
                                                         direction: (possibleFrame.minX + (possibleFrame.width / 2)) < buttonX ? .left : .right,
                                                         gapToButton: xGapToButton))
                        }
                    }
                    let rect = NSRect(x: buttonX, y: buttonY, width: verticalButtonWidth, height: verticalButtonHeight)
                    result.append((rect, relatedSections, .vertical))
                }
            }
            for otherSectionWindow in sectionWindows where otherSectionWindow !== sectionWindow {
                let otherSectionFrame = otherSectionWindow.window.frame
                let sectionLeft = sectionFrame.minX
                let sectionRight = sectionFrame.maxX
                let sectionBottom = sectionFrame.minY
                let otherLeft = otherSectionFrame.minX
                let otherRight = otherSectionFrame.maxX
                let otherTop = otherSectionFrame.maxY
                
                if abs(sectionBottom - otherTop) <= appSettings.snapResizeThreshold &&
                   (abs(sectionLeft - otherLeft) <= appSettings.snapResizeThreshold || abs(sectionRight - otherRight) <= appSettings.snapResizeThreshold)
                {
                    let buttonY = ((sectionBottom + otherTop) / 2) - (horizontalButtonHeight / 2)
                    let leftX = min(sectionFrame.maxX, otherSectionFrame.maxX)
                    let rightX = max(sectionFrame.minX, otherSectionFrame.minX)
                    let buttonX = ((leftX + rightX) / 2) - (horizontalButtonWidth / 2)
                    let yGap = abs(sectionBottom - otherTop)
                    let yGapToButton: CGFloat = yGap / 2
                    var relatedSections: [RelatedSection] = []
                    for possibleRelatedWindow in sectionWindows {
                        let possibleFrame = possibleRelatedWindow.window.frame
                        if abs(sectionBottom - possibleFrame.maxY) <= appSettings.snapResizeThreshold ||
                           abs(otherTop - possibleFrame.minY) <= appSettings.snapResizeThreshold
                        {
                            relatedSections.append(.init(sectionWindow: possibleRelatedWindow,
                                                         direction: (possibleFrame.minY + (possibleFrame.height / 2)) < buttonY ? .bottom : .top,
                                                         gapToButton: yGapToButton))
                        }
                    }
                    let rect = NSRect(x: buttonX, y: buttonY, width: horizontalButtonWidth, height: horizontalButtonHeight)
                    result.append((rect, relatedSections, .horizontal))
                }
            }
        }
        return result
    }
    
    func onSectionDelete(unowned sectionWindow: SectionWindow) {
        let number = sectionWindow.number
        
        sectionWindow.window.orderOut(nil)
        sectionWindow.editorWindow.orderOut(nil)
        
        let isUnsaved = unsavedNewSectionWindows.contains(where: { $0.number == number })
        
        if !isUnsaved {
            unsavedRemovedSectionWindows.append(sectionWindow)
        }
        
        sectionConfigs.removeValue(forKey: number)
        unsavedNewSectionConfigs.removeValue(forKey: number)
        
        sectionWindows.removeAll { $0.number == number }
        unsavedNewSectionWindows.removeAll { $0.number == number }
        
        refreshEditorBarState()
    }
    
    func onNewSection() {
        if isEditing {
            let number = ((editingSectionConfigs.keys.max() ?? 0) + 1)
            let newSectionConfig = defaultEditingSectionConfig(number: number)
            editingSectionConfigs[number] = newSectionConfig
            selectedEditorSectionNumber = number
            refreshEditorBarState()
            return
        }

        let number = nextNumber
        var newSectionConfig = SectionConfig.defaultSection
        newSectionConfig.number = number
        let sectionWindow = SectionWindow(number: number, layoutWindow: self, sectionConfig: newSectionConfig, onDelete: onSectionDelete)
        sectionWindows.append(sectionWindow)
        
        sectionWindow.editorWindow.orderFront(nil)
        
        unsavedNewSectionWindows.append(sectionWindow)
        unsavedNewSectionConfigs[sectionWindow.number] = newSectionConfig
        
        refreshEditorBarState()
    }

    func updateEditingSection(number: Int, with sectionConfig: SectionConfig) {
        var updated = sectionConfig
        updated.number = number
        editingSectionConfigs[number] = updated
    }

    func selectEditingSection(number: Int?) {
        selectedEditorSectionNumber = number
        refreshEditorCanvasState()
    }

    var hasEditingOverlaps: Bool {
        editingSectionConfigs.keys.contains { number in
            guard let config = editingSectionConfigs[number] else { return false }
            return unitRectOverlapsEditingSections(unitRect(for: config), excluding: number)
        }
    }

    func selectedEditorMetric(_ metric: LayoutEditorMetric) -> CGFloat {
        guard let selectedEditorSectionNumber,
              let selectedConfig = editingSectionConfigs[selectedEditorSectionNumber]
        else { return 0 }

        let rect = unitRect(for: selectedConfig)
        let value: CGFloat

        switch metric {
        case .x:
            value = rect.minX
        case .y:
            value = rect.minY
        case .width:
            value = rect.width
        case .height:
            value = rect.height
        }

        return (value * 1000).rounded() / 10
    }

    func selectedEditorPixelMetric(_ metric: LayoutEditorMetric) -> CGFloat {
        guard let selectedEditorSectionNumber,
              let selectedConfig = editingSectionConfigs[selectedEditorSectionNumber]
        else { return 0 }

        let rect = unitRect(for: selectedConfig)
        let canvasSize = editorCanvasPixelSize

        switch metric {
        case .x:
            return (rect.minX * canvasSize.width).rounded()
        case .y:
            return (rect.minY * canvasSize.height).rounded()
        case .width:
            return (rect.width * canvasSize.width).rounded()
        case .height:
            return (rect.height * canvasSize.height).rounded()
        }
    }

    func setSelectedEditorMetric(_ metric: LayoutEditorMetric, percentValue: CGFloat) {
        guard let selectedEditorSectionNumber,
              let selectedConfig = editingSectionConfigs[selectedEditorSectionNumber]
        else { return }

        let value = min(max(percentValue / 100, 0), 1)
        var rect = unitRect(for: selectedConfig)

        switch metric {
        case .x:
            rect.origin.x = value
        case .y:
            rect.origin.y = value
        case .width:
            rect.size.width = value
        case .height:
            rect.size.height = value
        }

        updateSelectedEditingSection(rect: rect, preserving: selectedConfig)
    }

    func setSelectedEditorPixelMetric(_ metric: LayoutEditorMetric, pixelValue: CGFloat) {
        guard let selectedEditorSectionNumber,
              let selectedConfig = editingSectionConfigs[selectedEditorSectionNumber]
        else { return }

        let canvasSize = editorCanvasPixelSize
        var rect = unitRect(for: selectedConfig)

        switch metric {
        case .x:
            rect.origin.x = pixelValue / canvasSize.width
        case .y:
            rect.origin.y = pixelValue / canvasSize.height
        case .width:
            rect.size.width = pixelValue / canvasSize.width
        case .height:
            rect.size.height = pixelValue / canvasSize.height
        }

        updateSelectedEditingSection(rect: rect, preserving: selectedConfig)
    }

    func applyAutoPanels() {
        let count = min(max(editorAutoPanelCount, 1), 64)
        editorAutoPanelCount = count

        let rects = autoPanelRects(count: count, direction: editorAutoPanelDirection)
        replaceEditingSections(with: rects, baseName: "Panel")
    }

    func applyPixelPanels() {
        let canvasSize = editorCanvasPixelSize
        let tileWidth = min(max(CGFloat(editorTileWidthPixels), 32), canvasSize.width)
        let tileHeight = min(max(CGFloat(editorTileHeightPixels), 32), canvasSize.height)
        editorTileWidthPixels = Double(tileWidth.rounded())
        editorTileHeightPixels = Double(tileHeight.rounded())

        let maxColumns = max(1, Int(floor(canvasSize.width / tileWidth)))
        let maxRows = max(1, Int(floor(canvasSize.height / tileHeight)))
        let maxPanels = maxColumns * maxRows
        let requestedCount = min(max(editorTilePanelCount, 1), 64)
        let count = min(requestedCount, maxPanels)

        if count != requestedCount {
            editorTilePanelCount = count
            NSSound.beep()
        }

        let rects = pixelPanelRects(count: count,
                                    tileWidth: tileWidth,
                                    tileHeight: tileHeight,
                                    maxColumns: maxColumns,
                                    maxRows: maxRows,
                                    direction: editorAutoPanelDirection)
        replaceEditingSections(with: rects, baseName: "Tile")
    }

    func refreshEditorCanvasState() {
        zoneLayoutVersion += 1
        editorCanvasView?.needsDisplay = true
        editorRootView?.needsLayout = true
    }

    func removeSelectedEditingSection() {
        guard let selectedEditorSectionNumber,
              editingSectionConfigs.count > 1
        else { return }

        editingSectionConfigs.removeValue(forKey: selectedEditorSectionNumber)
        self.selectedEditorSectionNumber = editingSectionConfigs.keys.sorted().first
        refreshEditorCanvasState()
    }

    func duplicateSelectedEditingSection() {
        guard let selectedEditorSectionNumber,
              let selectedConfig = editingSectionConfigs[selectedEditorSectionNumber]
        else { return }

        let number = (editingSectionConfigs.keys.max() ?? 0) + 1
        let baseRect = unitRect(for: selectedConfig)
        let offset: CGFloat = 0.035
        let candidateRects = [
            baseRect.offsetBy(dx: offset, dy: offset),
            baseRect.offsetBy(dx: -offset, dy: offset),
            baseRect.offsetBy(dx: offset, dy: -offset),
            baseRect.offsetBy(dx: -offset, dy: -offset),
            CGRect(x: 0.25, y: 0.25, width: baseRect.width, height: baseRect.height),
            CGRect(x: 0, y: 0, width: baseRect.width, height: baseRect.height)
        ]

        let newRect = candidateRects
            .map(clampedUnitRect)
            .first { editorAllowsOverlap || !unitRectOverlapsEditingSections($0, excluding: number) }
            ?? clampedUnitRect(baseRect.offsetBy(dx: offset, dy: offset))

        var newConfig = sectionConfig(from: newRect, number: number, preserving: selectedConfig)
        newConfig.name = selectedConfig.name.map { "\($0) Copy" }
        editingSectionConfigs[number] = newConfig
        self.selectedEditorSectionNumber = number
        refreshEditorCanvasState()
    }

    func nudgeSelectedEditingSection(dx: CGFloat, dy: CGFloat) {
        guard let selectedEditorSectionNumber,
              let selectedConfig = editingSectionConfigs[selectedEditorSectionNumber]
        else { return }

        let rect = unitRect(for: selectedConfig).offsetBy(dx: dx, dy: dy)
        updateSelectedEditingSection(rect: rect, preserving: selectedConfig)
    }

    func selectFirstInvalidEditingOverlap() {
        guard !editorAllowsOverlap else { return }

        let invalidNumber = editingSectionConfigs.keys
            .sorted()
            .first { number in
                guard let config = editingSectionConfigs[number] else { return false }
                return unitRectOverlapsEditingSections(unitRect(for: config), excluding: number)
            }

        if let invalidNumber {
            selectedEditorSectionNumber = invalidNumber
            NSSound.beep()
        }
    }

    func fillSelectedEditingSectionGaps() {
        guard let selectedEditorSectionNumber,
              let selectedConfig = editingSectionConfigs[selectedEditorSectionNumber]
        else { return }

        let currentRect = unitRect(for: selectedConfig)
        let otherRects = editingSectionConfigs
            .filter { $0.key != selectedEditorSectionNumber }
            .map { unitRect(for: $0.value) }

        var minX: CGFloat = 0
        var maxX: CGFloat = 1
        var minY: CGFloat = 0
        var maxY: CGFloat = 1

        for otherRect in otherRects {
            if rangesOverlap(currentRect.minY, currentRect.maxY, otherRect.minY, otherRect.maxY) {
                if otherRect.maxX <= currentRect.minX {
                    minX = max(minX, otherRect.maxX)
                }
                if otherRect.minX >= currentRect.maxX {
                    maxX = min(maxX, otherRect.minX)
                }
            }

            if rangesOverlap(currentRect.minX, currentRect.maxX, otherRect.minX, otherRect.maxX) {
                if otherRect.maxY <= currentRect.minY {
                    minY = max(minY, otherRect.maxY)
                }
                if otherRect.minY >= currentRect.maxY {
                    maxY = min(maxY, otherRect.minY)
                }
            }
        }

        let candidates = [
            CGRect(x: minX, y: minY, width: max(maxX - minX, 0.04), height: max(maxY - minY, 0.04)),
            CGRect(x: minX, y: currentRect.minY, width: max(maxX - minX, 0.04), height: currentRect.height),
            CGRect(x: currentRect.minX, y: minY, width: currentRect.width, height: max(maxY - minY, 0.04))
        ]

        guard let bestCandidate = candidates
            .map(clampedUnitRect)
            .filter({ editorAllowsOverlap || !unitRectOverlapsEditingSections($0, excluding: selectedEditorSectionNumber) })
            .max(by: { ($0.width * $0.height) < ($1.width * $1.height) })
        else {
            NSSound.beep()
            return
        }

        updateEditingSection(number: selectedEditorSectionNumber,
                             with: sectionConfig(from: bestCandidate,
                                                 number: selectedEditorSectionNumber,
                                                 preserving: selectedConfig))
        refreshEditorCanvasState()
    }

    func fillSelectedEditingSectionToCanvas() {
        guard let selectedEditorSectionNumber,
              let selectedConfig = editingSectionConfigs[selectedEditorSectionNumber]
        else { return }

        let fullRect = CGRect(x: 0, y: 0, width: 1, height: 1)

        guard editorAllowsOverlap ||
              editingSectionConfigs.count == 1 ||
              !unitRectOverlapsEditingSections(fullRect, excluding: selectedEditorSectionNumber)
        else {
            fillSelectedEditingSectionGaps()
            return
        }

        updateEditingSection(number: selectedEditorSectionNumber,
                             with: sectionConfig(from: fullRect,
                                                 number: selectedEditorSectionNumber,
                                                 preserving: selectedConfig))
        refreshEditorCanvasState()
    }

    private func updateSelectedEditingSection(rect: CGRect, preserving selectedConfig: SectionConfig) {
        guard let selectedEditorSectionNumber else { return }

        let clampedRect = clampedUnitRect(rect)

        guard editorAllowsOverlap ||
              !unitRectOverlapsEditingSections(clampedRect, excluding: selectedEditorSectionNumber)
        else {
            NSSound.beep()
            selectFirstInvalidEditingOverlap()
            refreshEditorCanvasState()
            return
        }

        updateEditingSection(number: selectedEditorSectionNumber,
                             with: sectionConfig(from: clampedRect,
                                                 number: selectedEditorSectionNumber,
                                                 preserving: selectedConfig))
        refreshEditorCanvasState()
    }

    private func defaultEditingSectionConfig(number: Int) -> SectionConfig {
        let candidateRects: [CGRect] = [
            CGRect(x: 0, y: 0, width: 0.5, height: 0.5),
            CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
            CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5),
            CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5),
            CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5),
            CGRect(x: 0, y: 0, width: 1, height: 0.5),
            CGRect(x: 0, y: 0.5, width: 1, height: 0.5),
            CGRect(x: 0, y: 0, width: 0.5, height: 1),
            CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        ]

        if editorAllowsOverlap {
            return sectionConfig(from: candidateRects[4], number: number, preserving: nil)
        }

        if let openRect = candidateRects.first(where: { !unitRectOverlapsEditingSections($0, excluding: number) }) {
            return sectionConfig(from: openRect, number: number, preserving: nil)
        }

        return sectionConfig(from: candidateRects[4], number: number, preserving: nil)
    }

    private func unitRect(for sectionConfig: SectionConfig) -> CGRect {
        CGRect(x: sectionConfig.xPercentage,
               y: sectionConfig.yPercentage,
               width: sectionConfig.widthPercentage,
               height: sectionConfig.heightPercentage)
    }

    private var editorCanvasPixelSize: CGSize {
        CGSize(width: max(window.frame.width, 1),
               height: max(window.frame.height, 1))
    }

    private func replaceEditingSections(with rects: [CGRect], baseName: String) {
        guard !rects.isEmpty else { return }

        var nextConfigs: [Int: SectionConfig] = [:]

        for (index, rect) in rects.enumerated() {
            let number = index + 1
            var config = sectionConfig(from: rect, number: number, preserving: nil)
            config.name = "\(baseName) \(number)"
            nextConfigs[number] = config
        }

        editingSectionConfigs = nextConfigs
        selectedEditorSectionNumber = 1
        refreshEditorCanvasState()
    }

    private func autoPanelRects(count: Int, direction: LayoutAutoPanelDirection) -> [CGRect] {
        switch direction {
        case .horizontal:
            let width = 1 / CGFloat(count)
            return (0..<count).map { index in
                CGRect(x: CGFloat(index) * width, y: 0, width: width, height: 1)
            }

        case .vertical:
            let height = 1 / CGFloat(count)
            return (0..<count).map { index in
                CGRect(x: 0, y: CGFloat(index) * height, width: 1, height: height)
            }

        case .grid:
            let dimensions = bestGridDimensions(count: count)
            let rowHeight = 1 / CGFloat(dimensions.rows)
            var rects: [CGRect] = []
            var remaining = count

            for row in 0..<dimensions.rows where remaining > 0 {
                let columnsInRow = min(dimensions.columns, remaining)
                let columnWidth = 1 / CGFloat(columnsInRow)

                for column in 0..<columnsInRow {
                    rects.append(CGRect(x: CGFloat(column) * columnWidth,
                                        y: CGFloat(row) * rowHeight,
                                        width: columnWidth,
                                        height: rowHeight))
                }

                remaining -= columnsInRow
            }

            return rects
        }
    }

    private func pixelPanelRects(count: Int,
                                 tileWidth: CGFloat,
                                 tileHeight: CGFloat,
                                 maxColumns: Int,
                                 maxRows: Int,
                                 direction: LayoutAutoPanelDirection) -> [CGRect] {
        let canvasSize = editorCanvasPixelSize
        let columns: Int
        let rows: Int

        switch direction {
        case .horizontal:
            columns = min(maxColumns, count)
            rows = min(maxRows, Int(ceil(Double(count) / Double(columns))))
        case .vertical:
            rows = min(maxRows, count)
            columns = min(maxColumns, Int(ceil(Double(count) / Double(rows))))
        case .grid:
            let dimensions = bestGridDimensions(count: count, maxColumns: maxColumns, maxRows: maxRows)
            columns = dimensions.columns
            rows = dimensions.rows
        }

        var rects: [CGRect] = []
        let cappedCount = min(count, columns * rows)

        for index in 0..<cappedCount {
            let column: Int
            let row: Int

            switch direction {
            case .vertical:
                column = index / rows
                row = index % rows
            case .horizontal, .grid:
                column = index % columns
                row = index / columns
            }

            let x = CGFloat(column) * tileWidth / canvasSize.width
            let y = CGFloat(row) * tileHeight / canvasSize.height
            let width = tileWidth / canvasSize.width
            let height = tileHeight / canvasSize.height

            rects.append(CGRect(x: x, y: y, width: width, height: height))
        }

        return rects
    }

    private func bestGridDimensions(count: Int, maxColumns: Int = Int.max, maxRows: Int = Int.max) -> (columns: Int, rows: Int) {
        let count = max(count, 1)
        let canvasSize = editorCanvasPixelSize
        let targetAspect = Double(canvasSize.width / canvasSize.height)
        var bestColumns = min(count, maxColumns)
        var bestRows = Int(ceil(Double(count) / Double(max(bestColumns, 1))))
        var bestScore = Double.greatestFiniteMagnitude

        for rows in 1...min(count, maxRows) {
            let columns = Int(ceil(Double(count) / Double(rows)))
            guard columns <= maxColumns else { continue }

            let aspect = Double(columns) / Double(rows)
            let unusedCells = columns * rows - count
            let score = abs(aspect - targetAspect) + (Double(unusedCells) * 0.18)

            if score < bestScore {
                bestScore = score
                bestColumns = columns
                bestRows = rows
            }
        }

        return (max(bestColumns, 1), max(bestRows, 1))
    }

    private func sectionConfig(from rect: CGRect, number: Int, preserving existingConfig: SectionConfig?) -> SectionConfig {
        let clampedRect = clampedUnitRect(rect)
        return SectionConfig(number: number,
                             widthPercentage: clampedRect.width,
                             heightPercentage: clampedRect.height,
                             xPercentage: clampedRect.minX,
                             yPercentage: clampedRect.minY,
                             name: existingConfig?.name)
    }

    private func clampedUnitRect(_ rect: CGRect) -> CGRect {
        let minSize: CGFloat = 0.04
        var clampedRect = rect
        clampedRect.size.width = min(max(clampedRect.width, minSize), 1)
        clampedRect.size.height = min(max(clampedRect.height, minSize), 1)
        clampedRect.origin.x = min(max(clampedRect.minX, 0), 1 - clampedRect.width)
        clampedRect.origin.y = min(max(clampedRect.minY, 0), 1 - clampedRect.height)
        return clampedRect
    }

    private func unitRectOverlapsEditingSections(_ rect: CGRect, excluding number: Int) -> Bool {
        editingSectionConfigs.contains { otherNumber, otherConfig in
            guard otherNumber != number else { return false }
            let intersection = rect.intersection(unitRect(for: otherConfig))
            return intersection.width > 0.001 && intersection.height > 0.001
        }
    }

    private func rangesOverlap(_ min1: CGFloat, _ max1: CGFloat, _ min2: CGFloat, _ max2: CGFloat) -> Bool {
        min(max1, max2) - max(min1, min2) > 0.001
    }
    
    func onSave() {
        if isEditing {
            saveCanvasEditorSections()
            return
        }

        let focusedScreen = getFocusedScreen()
        
        for number in unsavedNewSectionConfigs.keys {
            guard let newSectionConfig = unsavedNewSectionConfigs[number] else { continue }
            sectionConfigs[number] = newSectionConfig
        }

        for number in sectionConfigs.keys {
            guard var sectionConfig = sectionConfigs[number] else { continue }
            guard let sectionWindow = sectionWindows.first(where: { $0.number == number }) else { continue }
            
            let width = sectionWindow.editorWindow.frame.size.width
            let height = sectionWindow.editorWindow.frame.size.height
            
            var x: CGFloat
            let y: CGFloat
            
            var screenSize: CGSize
            
            if let screen = sectionWindow.editorWindow.screen {
                let windowFrame = sectionWindow.editorWindow.frame
                let screenFrame = screen.visibleFrame
                screenSize = screenFrame.size
                
                x = windowFrame.origin.x - screenFrame.origin.x
                y = screenFrame.maxY - windowFrame.maxY
            } else {
                guard let focusedScreen else { continue }
                
                let screenFrame = focusedScreen.visibleFrame
                screenSize = screenFrame.size
                
                x = sectionWindow.editorWindow.frame.origin.x - screenFrame.origin.x
                y = screenFrame.maxY - sectionWindow.editorWindow.frame.maxY
            }
            
            sectionConfig.heightPercentage = height / screenSize.height
            sectionConfig.widthPercentage = width / screenSize.width
            sectionConfig.xPercentage = x / screenSize.width
            sectionConfig.yPercentage = y / screenSize.height
            
            self.sectionConfigs[number] = sectionConfig
            sectionWindow.reset(sectionConfig: sectionConfig)
        }
        
        userLayouts.layouts[name]?.sectionConfigs = sectionConfigs
        
        userLayouts.save()
        
        unsavedNewSectionConfigs.removeAll()
        unsavedNewSectionWindows.removeAll()
        unsavedRemovedSectionWindows.removeAll()
        
        deskZonesStopEditing()
        
        userLayouts.layouts[name]?.reArrange()
    }

    private func saveCanvasEditorSections() {
        if !editorAllowsOverlap && hasEditingOverlaps {
            selectFirstInvalidEditingOverlap()
            refreshEditorCanvasState()
            return
        }

        let newSectionConfigs = editingSectionConfigs
        let existingNumbers = Set(sectionWindows.map(\.number))
        let newNumbers = Set(newSectionConfigs.keys)

        for removedNumber in existingNumbers.subtracting(newNumbers) {
            if let sectionWindow = sectionWindows.first(where: { $0.number == removedNumber }) {
                sectionWindow.prepareForRemoval()
            }
        }

        sectionWindows.removeAll { !newNumbers.contains($0.number) }

        for number in newNumbers.sorted() {
            guard var sectionConfig = newSectionConfigs[number] else { continue }
            sectionConfig.number = number
            sectionConfigs[number] = sectionConfig

            if let sectionWindow = sectionWindows.first(where: { $0.number == number }) {
                sectionWindow.sectionConfig = sectionConfig
                sectionWindow.reset(sectionConfig: sectionConfig, on: getFocusedScreen())
            } else {
                let sectionWindow = SectionWindow(number: number, layoutWindow: self, sectionConfig: sectionConfig, onDelete: onSectionDelete)
                sectionWindows.append(sectionWindow)
            }
        }

        for removedNumber in Set(sectionConfigs.keys).subtracting(newNumbers) {
            sectionConfigs.removeValue(forKey: removedNumber)
        }

        userLayouts.layouts[name]?.sectionConfigs = sectionConfigs
        userLayouts.save()

        unsavedNewSectionConfigs.removeAll()
        unsavedNewSectionWindows.removeAll()
        unsavedRemovedSectionWindows.removeAll()

        deskZonesStopEditing()
        userLayouts.layouts[name]?.reArrange()
    }
    
    func onCancel() {
        deskZonesStopEditing()
    }
    
    func show(showLayouts: Bool = true, showSnapResizers: Bool = false) {
        let wasShwon = isShown
        isShown = true

        if appSettings.enableLayoutSwitcher && showLayouts,
           let snapScreen = getFocusedScreen() {
            layoutSwitcherPanel.show(on: snapScreen)
        }
        
        if !wasShwon {
            window.alphaValue = 0
            window.orderFront(nil)
            
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.35
                window.animator().alphaValue = 1
            }
        } else {
            window.alphaValue = 1
            window.orderFront(nil)
        }
        
        editorBarWindow.orderOut(nil)
        
        if showLayouts {
            let focusedScreen = getFocusedScreen()
            if let focusedScreen {
                window.setFrame(focusedScreen.visibleFrame, display: true, animate: false)
            }
            
            let sortedSectionWindows = sectionWindows.sorted { 
                let frame1 = $0.window.frame
                let frame2 = $1.window.frame
                return (frame1.width * frame1.height) > (frame2.width * frame2.height)
            }
            
            for sectionWindow in sortedSectionWindows {
                sectionWindow.editorWindow.orderOut(nil)
                sectionWindow.reset(sectionConfig: sectionWindow.sectionConfig, on: focusedScreen)
                sectionWindow.window.alphaValue = 0
                
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.35
                    sectionWindow.window.animator().alphaValue = 1
                }
                
                sectionWindow.window.orderFrontRegardless()
            }
            
            for sectionResizer in sectionResizers {
                sectionResizer.alphaValue = 0
                sectionResizer.orderFront(nil)
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.35
                    sectionResizer.animator().alphaValue = 1
                }
            }
        }
        
        if appSettings.snapResize && showSnapResizers {
            let verticalButtonWidth: CGFloat = 8
            let verticalButtonHeight: CGFloat = 50
            let horizontalButtonWidth: CGFloat = 50
            let horizontalButtonHeight: CGFloat = 8
            
            sectionResizers = sectionResizers.filter { $0.isMouseOverResizer }
            
            for sectionWindow in sectionWindows {
                let sectionFrame = sectionWindow.window.frame
                for otherSectionWindow in sectionWindows where otherSectionWindow !== sectionWindow {
                    let otherSectionFrame = otherSectionWindow.window.frame
                    let sectionRight = sectionFrame.maxX
                    let sectionTop = sectionFrame.minY
                    let sectionBottom = sectionFrame.maxY
                    let otherLeft = otherSectionFrame.minX
                    let otherTop = otherSectionFrame.minY
                    let otherBottom = otherSectionFrame.maxY
                    
                    if abs(sectionRight - otherLeft) <= appSettings.snapResizeThreshold &&
                        (abs(sectionTop - otherTop) <= appSettings.snapResizeThreshold || abs(sectionBottom - otherBottom) <= appSettings.snapResizeThreshold)
                    {
                        let buttonX = ((sectionRight + otherLeft) / 2) - (verticalButtonWidth / 2)
                        let topY = min(sectionFrame.maxY, otherSectionFrame.maxY)
                        let bottomY = max(sectionFrame.minY, otherSectionFrame.minY)
                        let buttonY = ((topY + bottomY) / 2) - (verticalButtonHeight / 2)
                        let xGap = abs(sectionRight - otherLeft)
                        let xGapToButton: CGFloat = xGap / 2
                        var relatedSections: [RelatedSection] = []
                        for possibleRelatedWindow in sectionWindows {
                            let possibleFrame = possibleRelatedWindow.window.frame
                            if abs(sectionRight - possibleFrame.minX) <= appSettings.snapResizeThreshold ||
                                abs(otherLeft - possibleFrame.maxX) <= appSettings.snapResizeThreshold {
                                relatedSections.append(.init(sectionWindow: possibleRelatedWindow,
                                                             direction: (possibleFrame.minX + (possibleFrame.width / 2)) < buttonX ? .left : .right,
                                                             gapToButton: xGapToButton))
                            }
                        }
                        
                        guard hasVisibleSnappedWindow(in: relatedSections) else { continue }
                        
                        let sectionResizer = SnapResizer(width: verticalButtonWidth,
                                                         height: verticalButtonHeight,
                                                         relatedSections: relatedSections,
                                                         mode: .vertical)
                        sectionResizer.setFrame(NSRect(x: buttonX, y: buttonY, width: verticalButtonWidth, height: verticalButtonHeight), display: true, animate: false)
                        sectionResizer.alphaValue = 0
                        sectionResizer.orderFront(nil)
                        
                        NSAnimationContext.runAnimationGroup { context in
                            context.duration = 0.35
                            sectionResizer.animator().alphaValue = 1
                        }
                        
                        sectionResizers.append(sectionResizer)
                    }
                }
                
                for otherSectionWindow in sectionWindows where otherSectionWindow !== sectionWindow {
                    let otherSectionFrame = otherSectionWindow.window.frame
                    let sectionLeft = sectionFrame.minX
                    let sectionRight = sectionFrame.maxX
                    let sectionBottom = sectionFrame.minY
                    let otherLeft = otherSectionFrame.minX
                    let otherRight = otherSectionFrame.maxX
                    let otherTop = otherSectionFrame.maxY
                    
                    if abs(sectionBottom - otherTop) <= appSettings.snapResizeThreshold &&
                       (abs(sectionLeft - otherLeft) <= appSettings.snapResizeThreshold || abs(sectionRight - otherRight) <= appSettings.snapResizeThreshold)
                    {
                        let buttonY = ((sectionBottom + otherTop) / 2) - (horizontalButtonHeight / 2)
                        let leftX = min(sectionFrame.maxX, otherSectionFrame.maxX)
                        let rightX = max(sectionFrame.minX, otherSectionFrame.minX)
                        let buttonX = ((leftX + rightX) / 2) - (horizontalButtonWidth / 2)
                        let yGap = abs(sectionBottom - otherTop)
                        let yGapToButton: CGFloat = yGap / 2
                        var relatedSections: [RelatedSection] = []
                        
                        for possibleRelatedWindow in sectionWindows {
                            let possibleFrame = possibleRelatedWindow.window.frame
                            if abs(sectionBottom - possibleFrame.maxY) <= appSettings.snapResizeThreshold ||
                               abs(otherTop - possibleFrame.minY) <= appSettings.snapResizeThreshold
                            {
                                relatedSections.append(.init(sectionWindow: possibleRelatedWindow,
                                                             direction: (possibleFrame.minY + (possibleFrame.height / 2)) < buttonY ? .bottom : .top,
                                                             gapToButton: yGapToButton))
                            }
                        }
                        
                        guard hasVisibleSnappedWindow(in: relatedSections) else { continue }
                        
                        let sectionResizer = SnapResizer(width: horizontalButtonWidth, height: horizontalButtonHeight, relatedSections: relatedSections, mode: .horizontal)
                        sectionResizer.setFrame(NSRect(x: buttonX, y: buttonY, width: horizontalButtonWidth, height: horizontalButtonHeight), display: true, animate: false)
                        sectionResizer.alphaValue = 0
                        sectionResizer.orderFront(nil)
                        
                        NSAnimationContext.runAnimationGroup { context in
                            context.duration = 0.35
                            sectionResizer.animator().alphaValue = 1
                        }
                        
                        sectionResizers.append(sectionResizer)
                    }
                }
            }
        }
    }

    func hide() {
        isShown = false
        layoutSwitcherPanel.hide()
        
        // A new gesture can show these same windows immediately. Hide now so
        // an earlier animation cannot order them out during that gesture.
        for sectionResizer in sectionResizers { sectionResizer.orderOut(nil) }
        sectionResizers = sectionResizers.filter { $0.isMouseOverResizer }
        for sectionWindow in sectionWindows {
            sectionWindow.window.orderOut(nil)
            sectionWindow.editorWindow.orderOut(nil)
        }
        window.orderOut(nil)
        editorBarWindow.orderOut(nil)
    }
    
    func startEditing() {
        isEditing = true
        popover?.performClose(nil)
        layoutSwitcherPanel.hide()
        editingSectionConfigs = Dictionary(uniqueKeysWithValues: sectionConfigs.map { number, sectionConfig in
            var normalizedSectionConfig = sectionConfig
            normalizedSectionConfig.number = number
            return (number, normalizedSectionConfig)
        })
        if editingSectionConfigs.isEmpty {
            var defaultSection = SectionConfig.defaultSection
            defaultSection.number = 1
            editingSectionConfigs[1] = defaultSection
        }
        selectedEditorSectionNumber = editingSectionConfigs.keys.sorted().first
        editorHoveredSectionNumber = nil
        
        sectionWindows.sort {
            let frame1 = $0.window.frame
            let frame2 = $1.window.frame
            return (frame1.width * frame1.height) > (frame2.width * frame2.height)
        }
        
        for sectionWindow in sectionWindows {
            sectionWindow.window.orderOut(nil)
            sectionWindow.editorWindow.orderOut(nil)
        }
        
        if let focusedScreen = getFocusedScreen() {
            window.setFrame(focusedScreen.visibleFrame, display: true, animate: false)
        }

        window.ignoresMouseEvents = false
        window.level = .screenSaver
        window.alphaValue = 1
        window.contentView = makeLayoutEditorContentView(layoutWindow: self)
        window.orderFrontRegardless()
        window.makeKey()
        editorCanvasView?.window?.makeFirstResponder(editorCanvasView)
        
        startEditorKeyMonitor()
        editorBarWindow.orderOut(nil)
    }
    
    func stopEditing() {
        isEditing = false
        stopEditorKeyMonitor()
        selectedEditorSectionNumber = nil
        editorHoveredSectionNumber = nil
        editingSectionConfigs.removeAll()
        
        for sectionWindow in sectionWindows {
            sectionWindow.stopEditing()
        }
        
        window.ignoresMouseEvents = true
        editorRootView = nil
        editorCanvasView = nil
        window.contentView = NSView()
        window.orderOut(nil)
        editorBarWindow.orderOut(nil)
        
        for sectionWindow in unsavedRemovedSectionWindows {
            let number = sectionWindow.number
            let sectionConfig = sectionWindow.sectionConfig
            
            sectionConfigs[number] = sectionConfig
            sectionWindows.append(sectionWindow)
        }
        
        unsavedRemovedSectionWindows.removeAll()
        
        for number in sectionConfigs.keys {
            let sectionConfig = sectionConfigs[number]
            guard let sectionConfig else { continue }
            let sectionWindow = sectionWindows.first(where: { $0.number == number })
            guard let sectionWindow else { continue }
            
            sectionWindow.reset(sectionConfig: sectionConfig)
        }
        
        for unsavedSectionWindow in unsavedNewSectionWindows {
            unsavedSectionWindow.prepareForRemoval()
            sectionWindows.removeAll(where: { $0.number == unsavedSectionWindow.number })
        }
        
        unsavedNewSectionConfigs.removeAll()
        unsavedNewSectionWindows.removeAll()
    }

    private func startEditorKeyMonitor() {
        guard editorKeyMonitor == nil else { return }

        editorKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                DispatchQueue.main.async {
                    deskZonesStopEditing()
                }
            }
        }
    }

    private func stopEditorKeyMonitor() {
        guard let editorKeyMonitor else { return }
        NSEvent.removeMonitor(editorKeyMonitor)
        self.editorKeyMonitor = nil
    }
    
    @discardableResult
    func toggleEditing() -> Bool {
        if !isEditing {
            deskZonesStartEditing()
        } else {
            deskZonesStopEditing()
        }
        return isEditing
    }
    
    func closeAllWindows() {
        for sectionWindow in sectionWindows {
            sectionWindow.prepareForRemoval()
            sectionWindow.window.close()
            sectionWindow.editorWindow.close()
        }
        
        window.close()
        editorBarWindow.close()
        stopEditorKeyMonitor()
    }
}

enum RelatedSectionDirection {
    case left
    case right
    case top
    case bottom
}

class RelatedSection {
    let sectionWindow: SectionWindow
    let direction: RelatedSectionDirection
    let gapToButton: CGFloat
    
    init(sectionWindow: SectionWindow, direction: RelatedSectionDirection, gapToButton: CGFloat) {
        self.sectionWindow = sectionWindow
        self.direction = direction
        self.gapToButton = gapToButton
    }
}

enum SnapResizerMode {
    case vertical
    case horizontal
}

class SnapResizer: NSWindow {
    var relatedSections: [RelatedSection] = []
    var mode: SnapResizerMode = .vertical
    
    var resizerX: CGFloat = 0
    var resizerY: CGFloat = 0
    
    var draggedOnce = false
    
    var resizeDelay = 0.1
    var resizeTask: DispatchWorkItem? = nil
    
    var isMouseOverResizer = false

    typealias MouseUpTaskParam = [(element: AXUIElement, window: NSWindow, screen: NSScreen, sectionConfig: SectionConfig)]

    var mouseUpTask: DispatchWorkItem?
    var mouseUpTaskParam: MouseUpTaskParam?
    
    init(width: CGFloat, height: CGFloat, relatedSections: [RelatedSection], mode: SnapResizerMode, isMouseOverResizer: Bool = false) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                   styleMask: [.borderless],
                   backing: .buffered,
                   defer: false)
        
        self.mode = mode
        self.isMouseOverResizer = isMouseOverResizer
        
        isOpaque = false
        backgroundColor = .clear
        title = "\(AppBrand.name) Live Snap Resizer"
        hasShadow = true
        ignoresMouseEvents = false
        level = .statusBar + 1
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = false

        contentView = makeStableHostingContainer(rootView: SnapResizerView(relatedSections: relatedSections,
                                                              isMouseOverResizer: isMouseOverResizer))
        
        self.relatedSections = relatedSections
    }
    
    override func mouseDown(with event: NSEvent) {
        isSnapResizing = true
        
        for sectionResizer in userLayouts.currentLayout.layoutWindow.sectionResizers
        where sectionResizer !== self {
            sectionResizer.orderOut(nil)
        }
        
        resizerX = frame.origin.x
        resizerY = frame.origin.y
        
        if isSnapResizing && isMouseOverResizer {
            userLayouts.currentLayout.layoutWindow.show()
        }
        
        for sectionWindow in (userLayouts.currentLayout.layoutWindow.sectionWindows.filter { sectionWindow in
            !relatedSections.contains(where: { $0.sectionWindow === sectionWindow })
        }) {
            sectionWindow.window.orderOut(nil)
        }
    }
    
    override func mouseUp(with event: NSEvent) {
        isSnapResizing = false
        
        userLayouts.currentLayout.layoutWindow.hide()
        
        if !draggedOnce {
            return
        }
        
        guard let focusedScreen = getFocusedScreen() else { return }
        
        let sectionConfigs = userLayouts.currentLayout.sectionConfigs
        
        for relatedSection in relatedSections {
            let sectionWindow = relatedSection.sectionWindow
            guard let sectionConfig = sectionConfigs[relatedSection.sectionWindow.number]
            else { continue }
            
            let newSectionConfig = sectionConfig.getUpdated(for: sectionWindow.window,
                                                            on: focusedScreen)
            
            userLayouts.currentLayout.sectionConfigs[relatedSection.sectionWindow.number] = newSectionConfig
            sectionWindow.reset(sectionConfig: newSectionConfig)
        }
        
        userLayouts.save()

        for param in mouseUpTaskParam ?? [] {
            moveWindowToMatch(element: param.element,
                              targetWindow: param.window,
                              targetScreen: param.screen,
                              sectionConfig: param.sectionConfig)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        draggedOnce = true
        
        guard let focusedScreen = getFocusedScreen() else { return }
        let focusedScreenNumber = getScreenNumber(screen: focusedScreen)
        
        debugLog("SnapResizer.mouseDragged(): focusedScreen: \(focusedScreen), number: \(getScreenNumber(screen: focusedScreen) ?? -1)")
        
        resizerX += event.deltaX
        resizerY -= event.deltaY

        if mode == .vertical {
            setFrameOrigin(NSPoint(x: resizerX, y: frame.origin.y))
        } else {
            setFrameOrigin(NSPoint(x: frame.origin.x, y: resizerY))
        }

        for relatedSection in relatedSections {
            var sectionFrame = relatedSection.sectionWindow.window.frame
            
            switch relatedSection.direction {
            case .left:
                let newWidth = max(0, sectionFrame.width + event.deltaX)
                sectionFrame.size.width = newWidth
                break
                
            case .right:
                let newX = sectionFrame.origin.x + event.deltaX
                let newWidth = max(0, sectionFrame.width - event.deltaX)
                sectionFrame.origin.x = newX
                sectionFrame.size.width = newWidth
                break
                
            case .top:
                let newY = sectionFrame.origin.y - event.deltaY
                let newHeight = max(0, sectionFrame.size.height + event.deltaY)
                sectionFrame.origin.y = newY
                sectionFrame.size.height = newHeight
                break
                
            case .bottom:
                let newHeight = max(0, sectionFrame.size.height - event.deltaY)
                sectionFrame.size.height = newHeight
                break
            }
            
            relatedSection.sectionWindow.window.setFrame(sectionFrame, display: true, animate: false)
        }
        
        resizeTask?.cancel()
        
        let currentDesktop = DeskZoneTabs.shared.placementStillValid()
        resizeTask = DispatchWorkItem {
            guard currentDesktop() else { return }
            var mouseUpTaskParam: MouseUpTaskParam = []

            for relatedSection in self.relatedSections {
                for (windowId, sectionNumber) in PlacedWindows.windows {
                    guard let element = PlacedWindows.elements[windowId] else { continue }
                    
                    let sectionWindow = relatedSection.sectionWindow
                    
                    if sectionWindow.number != sectionNumber { continue }
                    if PlacedWindows.layouts[windowId] != relatedSection.sectionWindow.layoutWindow.name { continue }
                    
                    guard let screenNumber = PlacedWindows.screens[windowId] else { continue }

                    debugLog("resizerTask: screenNumber: \(screenNumber), focusedScreenNumber: \(focusedScreenNumber ?? -1)")
                    
                    if focusedScreenNumber != screenNumber {
                        guard let screen = resolveScreen(screenNumber: screenNumber) else { continue }
                        
                        let sectionConfig = sectionWindow.sectionConfig.getUpdated(for: sectionWindow.window, on: focusedScreen)
                        
                        moveWindowToMatch(element: element,
                                          targetWindow: sectionWindow.window,
                                          targetScreen: screen,
                                          sectionConfig: sectionConfig,
                                          retries: 1)
                        
                        mouseUpTaskParam.append((element: element, window: sectionWindow.window, screen: screen, sectionConfig: sectionConfig))
                    } else {
                        moveWindowToMatch(element: element, targetWindow: sectionWindow.window, retries: 1)
                        mouseUpTaskParam.append((element: element, window: sectionWindow.window, screen: focusedScreen, sectionConfig: sectionWindow.sectionConfig))
                    }
                }
            }
        }
        
        if let resizeTask {
            DispatchQueue.main.asyncAfter(deadline: .now() + resizeDelay, execute: resizeTask)
        }
    }
}

struct SnapResizerView: View {
    var relatedSections: [RelatedSection] = []
    var isMouseOverResizer = false
    
    @State private var isHovering = false
    @State private var hoverWorkItem: DispatchWorkItem?
    let hoverDelay: TimeInterval = 0.3
    
    var body: some View {
        GeometryReader { geometry in
            Rectangle().fill(Color.white.opacity(0.2))
                .frame(width: geometry.size.width, height: geometry.size.height)
                .background(BlurredWindowBackground(material: .hudWindow, blendingMode: .behindWindow).cornerRadius(10))
                .cornerRadius(.infinity)
                .contentShape(.rect)
                .onHover { hovering in
                    guard isMouseOverResizer else { return }
                    
                    if hovering {
                        isHovering = true
                        
                        let workItem = DispatchWorkItem {
                            if isHovering {
                                NSCursor.resizeUpDown.push()
                                if !isSnapResizing {
                                    userLayouts.currentLayout.layoutWindow.show()
                                    
                                    for sectionWindow in (userLayouts.currentLayout.layoutWindow.sectionWindows.filter { sectionWindow in
                                        !relatedSections.contains(where: { $0.sectionWindow === sectionWindow })
                                    }) {
                                        sectionWindow.window.orderOut(nil)
                                    }
                                }
                            }
                        }
                        
                        hoverWorkItem?.cancel()
                        hoverWorkItem = workItem
                        DispatchQueue.main.asyncAfter(deadline: .now() + hoverDelay, execute: workItem)
                    } else {
                        isHovering = false
                        hoverWorkItem?.cancel()
                        NSCursor.pop()
                        if !isSnapResizing {
                            userLayouts.currentLayout.layoutWindow.hide()
                        }
                    }
                }
        }
    }
}

// MARK: - Grid Layout

struct GridCell: Hashable {
    var row: Int
    var col: Int
}

class GridSelectionState: ObservableObject {
    @Published var anchorCell: GridCell?
    @Published var currentCell: GridCell?
    @Published var isSelecting: Bool = false

    var selectionBounds: (minRow: Int, maxRow: Int, minCol: Int, maxCol: Int)? {
        guard let anchor = anchorCell, let current = currentCell else { return nil }
        return (minRow: min(anchor.row, current.row),
                maxRow: max(anchor.row, current.row),
                minCol: min(anchor.col, current.col),
                maxCol: max(anchor.col, current.col))
    }

    func reset() {
        anchorCell = nil
        currentCell = nil
        isSelecting = false
    }
}

struct GridOverlayView: View {
    let width: CGFloat
    let height: CGFloat
    let rows: Int
    let columns: Int
    @ObservedObject var selectionState: GridSelectionState

    private func isCellSelected(row: Int, col: Int) -> Bool {
        guard let bounds = selectionState.selectionBounds else { return false }
        return row >= bounds.minRow && row <= bounds.maxRow &&
               col >= bounds.minCol && col <= bounds.maxCol
    }

    var body: some View {
        let cellWidth = width / CGFloat(columns)
        let cellHeight = height / CGFloat(rows)

        ZStack {
            ForEach(0..<rows, id: \.self) { row in
                ForEach(0..<columns, id: \.self) { col in
                    let isSelected = isCellSelected(row: row, col: col)

                    RoundedRectangle(cornerRadius: 8)
                        .fill(isSelected ? zoneActiveColor(opacity: 0.25) : zoneInactiveColor(opacity: 0.04))
                        .overlay(RoundedRectangle(cornerRadius: 8)
                                    .stroke(isSelected ? zoneActiveColor(opacity: 0.5) : zoneBorderColor(opacity: 0.15), lineWidth: isSelected ? 2 : 1))
                        .frame(width: cellWidth - 4, height: cellHeight - 4)
                        .position(x: CGFloat(col) * cellWidth + cellWidth / 2,
                                  y: CGFloat(row) * cellHeight + cellHeight / 2)
                }
            }

            if let bounds = selectionState.selectionBounds {
                let x = CGFloat(bounds.minCol) * cellWidth
                let y = CGFloat(bounds.minRow) * cellHeight
                let width = CGFloat(bounds.maxCol - bounds.minCol + 1) * cellWidth
                let height = CGFloat(bounds.maxRow - bounds.minRow + 1) * cellHeight

                RoundedRectangle(cornerRadius: 12)
                    .stroke(zoneActiveColor(), lineWidth: 3)
                    .shadow(color: zoneActiveColor(opacity: 0.4), radius: 8, x: 0, y: 0)
                    .frame(width: width - 2, height: height - 2)
                    .position(x: x + width / 2, y: y + height / 2)
            }
        }
        .frame(width: width, height: height)
    }
}

class GridLayoutWindow {
    var name: String
    var gridConfig: GridConfig
    var window: NSWindow
    var selectionState = GridSelectionState()
    var isShown = false

    init(name: String, gridConfig: GridConfig) {
        self.name = name
        self.gridConfig = gridConfig

        let screenSize = getFocusedScreen()?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        window = NSWindow(
            contentRect: screenSize,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.title = "\(AppBrand.name) Grid Layout"
        window.level = .statusBar
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.isMovableByWindowBackground = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary]
        window.hasShadow = false

        updateView()
        window.orderOut(nil)
    }

    func updateView() {
        let view = GridOverlayView(width: window.frame.width,
                                                    height: window.frame.height,
                                                    rows: gridConfig.rows,
                                                    columns: gridConfig.columns,
                                                    selectionState: selectionState)
        window.contentView = makeStableHostingContainer(rootView: view)
    }

    func show() {
        let wasShown = isShown
        isShown = true

        if let focusedScreen = getFocusedScreen() {
            window.setFrame(focusedScreen.visibleFrame, display: true, animate: false)

            if appSettings.enableLayoutSwitcher {
                layoutSwitcherPanel.show(on: focusedScreen)
            }
        }

        selectionState.reset()
        updateView()

        if !wasShown {
            window.alphaValue = 0
            window.orderFront(nil)

            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.35
                window.animator().alphaValue = 1
            }
        } else {
            window.alphaValue = 1
            window.orderFront(nil)
        }
    }

    func hide() {
        isShown = false
        layoutSwitcherPanel.hide()

        window.orderOut(nil)
        selectionState.reset()
    }

    func setAnchorAtMousePosition() {
        guard let screen = getFocusedScreen() else { return }
        let mouseLocation = NSEvent.mouseLocation

        if let cell = gridConfig.cellAt(point: mouseLocation, on: screen) {
            selectionState.anchorCell = GridCell(row: cell.row, col: cell.col)
            selectionState.currentCell = GridCell(row: cell.row, col: cell.col)
            selectionState.isSelecting = true
        }
    }

    func updateSelectionToMousePosition() {
        guard selectionState.isSelecting else { return }
        guard let screen = getFocusedScreen() else { return }
        let mouseLocation = NSEvent.mouseLocation

        if let cell = gridConfig.cellAt(point: mouseLocation, on: screen) {
            selectionState.currentCell = GridCell(row: cell.row, col: cell.col)
        }
    }

    func getSelectionRect() -> NSRect? {
        guard let bounds = selectionState.selectionBounds,
              let screen = getFocusedScreen() else { return nil }

        return gridConfig.getSelectionRect(
            fromRow: bounds.minRow,
            fromCol: bounds.minCol,
            toRow: bounds.maxRow,
            toCol: bounds.maxCol,
            on: screen
        )
    }

    func getSelectionSnapshot() -> GridSelectionSnapshot? {
        guard let bounds = selectionState.selectionBounds else { return nil }

        return GridSelectionSnapshot(
            minRow: bounds.minRow,
            maxRow: bounds.maxRow,
            minCol: bounds.minCol,
            maxCol: bounds.maxCol
        )
    }

    func getSelectionAXRect() -> NSRect? {
        guard let bounds = selectionState.selectionBounds,
              let screen = getFocusedScreen() else { return nil }

        return gridConfig.getSelectionAXRect(
            fromRow: bounds.minRow,
            fromCol: bounds.minCol,
            toRow: bounds.maxRow,
            toCol: bounds.maxCol,
            on: screen
        )
    }
}

#Preview {
}
