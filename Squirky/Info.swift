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

struct AccessibilityPermissionView: View {
    var onOpenSettings: (() -> Void)?
    var onCheckAgain: (() -> Void)?
    var onCancel: (() -> Void)?

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: "accessibility")
                .font(.system(size: 48))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text("Allow window control")
                .font(.title.bold())
            Text("\(AppBrand.name) uses Accessibility to move and resize windows in other apps. You can turn this permission off at any time.")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 16) {
                Label("Open Privacy & Security in System Settings.", systemImage: "1.circle")
                Label("Choose Accessibility and enable \(AppBrand.name).", systemImage: "2.circle")
                Label("Return here and choose Check Again.", systemImage: "3.circle")
            }
            .padding()
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
            Text("On macOS Monterey, open System Preferences → Security & Privacy → Privacy.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Settings") { onOpenSettings?() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            HStack(spacing: 16) {
                Button("Cancel") { onCancel?() }
                    .keyboardShortcut(.cancelAction)
                Button("Check Again") { onCheckAgain?() }
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

class AccessibilityPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                  styleMask: [.fullSizeContentView, .hudWindow, .nonactivatingPanel],
                  backing: .buffered,
                  defer: false)

        self.level = .screenSaver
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

class AccessibilityDialog {
    private var panel: AccessibilityPanel

    init() {
        panel = AccessibilityPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 700))

        let view = AccessibilityPermissionView(
            onOpenSettings: {
                requestAccessibilityPermissionFromUser()
                let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
                NSWorkspace.shared.open(url)
            },
            onCheckAgain: {
                let options: [String: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false]
                hasAccessibilityPermission = AXIsProcessTrustedWithOptions(options as CFDictionary)

                if hasAccessibilityPermission {
                    self.dismiss()
                    deskZonesReady.enableWindowControls?()
                }
            },
            onCancel: {
                self.dismiss()
            }
        )
        panel.contentView = makeStableHostingContainer(rootView: view)

        panel.level = .screenSaver
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        positionInLeftHalf()
        panel.orderOut(nil)
    }

    private func positionInLeftHalf() {
        guard let screen = NSScreen.main else { return }
        let screenFrame = screen.visibleFrame
        let panelFrame = panel.frame

        let leftHalfCenterX = screenFrame.origin.x + (screenFrame.width / 4)
        let centerY = screenFrame.origin.y + (screenFrame.height - panelFrame.height) / 2

        panel.setFrameOrigin(NSPoint(x: leftHalfCenterX - panelFrame.width / 2, y: centerY))
    }

    func show() {
        panel.orderFrontRegardless()
        positionInLeftHalf()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func dismiss() {
        panel.orderOut(nil)
    }
}

struct UpdateFailedView: View {
    var onDismiss: (() -> Void)?

    var body: some View {
        VStack(alignment: .center, spacing: 12) {
            Image(nsImage: NSImage(named: "AppIcon") ?? NSImage())
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 75, height: 75)

            VStack(alignment: .center, spacing: 2) {
                Text("Updates Managed Locally")
                    .lineSpacing(6)
                    .font(.title)
                    .foregroundColor(.orange)

                Spacer().frame(height: 26)

                Text(AppBrand.updatesMessage)
                    .font(.system(size: 13))
                    .lineSpacing(5)
                    .multilineTextAlignment(.center)

                Spacer().frame(height: 20)

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                        Text("This build does not download external app replacements.")
                            .font(.system(size: 12))
                    }

                    HStack {
                        Image(systemName: "shippingbox")
                            .foregroundColor(.blue)
                        Text("Build and install Squirky from this local project.")
                            .font(.system(size: 12))
                    }
                }
                .padding()
                .background(Color.orange.opacity(0.1))
                .cornerRadius(16)

                Spacer().frame(height: 26)

                VStack(spacing: 8) {
                    Button(action: {
                        onDismiss?()
                    }) {
                        Text("Continue")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color.gray.opacity(0.2))
                            .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }

                Spacer().frame(height: 20)

                Text("You can continue using the current local build of \(AppBrand.name).")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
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

class UpdateFailedDialog {
    private var panel: AccessibilityPanel

    init() {
        panel = AccessibilityPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 450))

        let view = UpdateFailedView(
            onDismiss: {
                self.dismiss()
            }
        )
        panel.contentView = makeStableHostingContainer(rootView: view)

        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        positionCenter()
        panel.orderOut(nil)
    }

    private func positionCenter() {
        guard let screen = NSScreen.main else { return }
        let screenFrame = screen.visibleFrame
        let panelFrame = panel.frame

        let centerX = screenFrame.origin.x + (screenFrame.width - panelFrame.width) / 2
        let centerY = screenFrame.origin.y + (screenFrame.height - panelFrame.height) / 2

        panel.setFrameOrigin(NSPoint(x: centerX, y: centerY))
    }

    func show() {
        panel.orderFrontRegardless()
        positionCenter()
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func dismiss() {
        panel.orderOut(nil)
    }
}

#Preview("Accessibility Permission") {
    AccessibilityPermissionView()
        .frame(width: 420, height: 700)
}

#Preview("Update Failed") {
    UpdateFailedView()
        .frame(width: 420, height: 450)
}
