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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .multilineTextAlignment(.center)
    }
}

class UpdateFailedDialog {
    private let panel: NSPanel

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 450),
                        styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "Squirky Updates"
        let view = UpdateFailedView(
            onDismiss: {
                self.dismiss()
            }
        )
        panel.contentView = makeStableHostingContainer(rootView: view)

        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .windowBackgroundColor
        panel.isOpaque = true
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

#Preview("Update Failed") {
    UpdateFailedView()
        .frame(width: 420, height: 450)
}
