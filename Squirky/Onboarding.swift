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

struct OnboardingStateData: Codable {
    var hasCompletedOnboarding: Bool?
}

class OnboardingState: UserData, ObservableObject {
    @Published var hasCompletedOnboarding: Bool = false

    init() {
        super.init(name: "OnboardingState", data: "{}", fileName: "OnboardingState.json")
    }

    override func load() {
        super.load()

        guard let jsonData = data.data(using: .utf8) else {
            debugLog("Error: Unable to convert onboarding state data to UTF-8")
            return
        }

        do {
            let state = try JSONDecoder().decode(OnboardingStateData.self, from: jsonData)
            self.hasCompletedOnboarding = state.hasCompletedOnboarding ?? false
        } catch {
            debugLog("Error parsing onboarding state JSON: \(error)")
        }
    }

    override func save() {
        do {
            let state = OnboardingStateData(hasCompletedOnboarding: hasCompletedOnboarding)

            let jsonData = try JSONEncoder().encode(state)
            if let jsonString = String(data: jsonData, encoding: .utf8) {
                data = jsonString
                super.save()
            }
        } catch {
            debugLog("Error encoding onboarding state JSON: \(error)")
        }
    }
}

let onboardingState = OnboardingState()

private struct OnboardingPage {
    let title: String
    let symbol: String
    let detail: String
}

struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var state = onboardingState
    @State private var index = 0
    private weak var window: NSWindow?

    init(window: NSWindow? = nil) {
        self.window = window
    }

    private let pages = [
        OnboardingPage(title: "Start in the menu bar", symbol: "menubar.rectangle",
                       detail: "Click the split-window icon to open \(AppBrand.name). Use Command Palette to find a tool by name. Choose Pause to temporarily suspend window controls."),
        OnboardingPage(title: "Snap a window", symbol: "rectangle.split.2x1",
                       detail: "Drag a window by its title bar and hold your Snap Key (Shift by default). Release in a highlighted zone. You can also enable Shake to snap in Window Management."),
        OnboardingPage(title: "Design your layout", symbol: "square.grid.2x2",
                       detail: "Open Settings → Window Management and choose the pencil. Add zones with the plus button and drag their edges to resize them. Choose a layout for each display."),
        OnboardingPage(title: "Group windows in tabs", symbol: "rectangle.on.rectangle",
                       detail: "Enable Zone Tabs and snap two windows into the same zone. Click a tab to switch windows. Drag the left grip to move the group or the double arrow to span zones."),
        OnboardingPage(title: "Use the keyboard", symbol: "keyboard",
                       detail: "Open Quick Snapper with your shortcut. Use the arrow keys to change layouts or zones, a number key to select a zone, and Return to finish."),
        OnboardingPage(title: "Preview a workspace", symbol: "display.2",
                       detail: "Open Workspaces, choose a preset and check the preview on your connected displays. Apply the layout when you're ready. Use Undo last switch to restore windows that are still in place.")
    ]

    var body: some View {
        let page = pages[index]
        VStack(spacing: 24) {
            HStack {
                Text("Getting started with \(AppBrand.name)").font(.headline)
                Spacer()
                Button("Skip", action: complete)
            }
            ProgressView(value: Double(index + 1), total: Double(pages.count))
                .accessibilityLabel("Step \(index + 1) of \(pages.count)")
            Image(systemName: page.symbol)
                .font(.system(size: 60))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity, minHeight: 132)
                .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 18))
            Text(page.title).font(.largeTitle.bold())
            Text(page.detail)
                .font(.title3)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 105)
            HStack {
                Button("Back") { if index > 0 { index -= 1 } }
                    .disabled(index == 0)
                Spacer()
                Text("\(index + 1) of \(pages.count)").foregroundStyle(.secondary)
                Spacer()
                Button(index == pages.count - 1 ? "Done" : "Next") {
                    if index < pages.count - 1 { index += 1 } else { complete() }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(32)
        .frame(idealWidth: 640)
    }

    private func complete() {
        state.hasCompletedOnboarding = true
        state.save()
        if let window { window.close() } else { dismiss() }
    }
}

@available(macOS 12.0, *)
struct OnboardingWindowView: View {
    @ObservedObject var state = onboardingState
    @State private var showOnboarding = false

    var body: some View {
        EmptyView()
            .onAppear {
                if !state.hasCompletedOnboarding {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        showOnboarding = true
                    }
                }
            }
            .sheet(isPresented: $showOnboarding) {
                OnboardingView()
            }
    }
}

private var onboardingWindow: NSWindow?

@available(macOS 12.0, *)
func showOnboarding() {
    if let window = onboardingWindow {
        window.makeKeyAndOrderFront(nil)
        return
    }
    let window = NSWindow()
    window.title = "Welcome to Squirky"
    window.styleMask = [.titled, .closable, .fullSizeContentView]
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isReleasedWhenClosed = false
    window.level = .normal

    let onboardingView = OnboardingView(window: window)
    window.contentViewController = makeStableHostingViewController(rootView:
        ScrollView { onboardingView.frame(maxWidth: .infinity) })
    let visible = getFocusedScreen()?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1024, height: 800)
    window.setContentSize(NSSize(width: min(660, visible.width - 32), height: min(570, visible.height - 48)))
    centerWindowOnFocusedScreen(window)

    onboardingWindow = window

    NotificationCenter.default.addObserver(
        forName: NSWindow.willCloseNotification,
        object: window,
        queue: .main
    ) { _ in
        onboardingWindow = nil
    }

    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
}

#Preview {
    if #available(macOS 12.0, *) {
        OnboardingView(window: nil)
    }
}
