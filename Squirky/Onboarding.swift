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
    let detail: String
    let hint: String
    let symbol: String
}

// The examples only change local view state. They never inspect running apps,
// request permissions, save a workspace or move a real window.
struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var state = onboardingState
    @State private var index = 0
    @State private var notes = false
    @State private var meetings = false
    private weak var window: NSWindow?

    init(window: NSWindow? = nil) {
        self.window = window
    }

    private let pages = [
        OnboardingPage(title: "Tame your Mac",
                       detail: "Find Squirky in your menu bar. Arrange windows, group apps in tabs and switch your whole desk between tasks.",
                       hint: "Try the examples here without moving any of your windows.",
                       symbol: "menubar.rectangle"),
        OnboardingPage(title: "Snap your first window",
                       detail: "Choose Display layouts in the menu bar. Drag a window by its title bar, hold your snap key (Shift by default) and release inside a highlighted zone.",
                       hint: "Window control needs Accessibility. Choose Set up Accessibility in the menu when you're ready.",
                       symbol: "hand.raised"),
        OnboardingPage(title: "Group windows with Zone Tabs",
                       detail: "Open Zone tabs and Dock badges, enable tabs and snap two windows into the same zone. Try switching the sample tabs above.",
                       hint: "Drag the left grip to move the stack. Drag the double arrow to expand it across zones.",
                       symbol: "arrow.left.and.right"),
        OnboardingPage(title: "Preview a workspace",
                       detail: "Try the sample presets above. In Workspaces, check the preview for your connected displays before choosing Apply workspace.",
                       hint: "Undo last switch restores windows that are still where Squirky placed them.",
                       symbol: "arrow.uturn.backward")
    ]

    var body: some View {
        let page = pages[index]
        VStack(spacing: 18) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 30, height: 30).accessibilityHidden(true)
                Text(AppBrand.name).font(.headline)
                Spacer()
                Text("Step \(index + 1) of \(pages.count)").foregroundStyle(.secondary)
                if index < pages.count - 1 {
                    Button("Skip tour", action: complete).buttonStyle(.link)
                }
            }
            illustration
                .frame(maxWidth: .infinity)
                .frame(height: 190)
                .background(LinearGradient(colors: [Color(red: 0.21, green: 0.15, blue: 0.41),
                                                    Color(red: 0.07, green: 0.25, blue: 0.31)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            VStack(spacing: 10) {
                Text(page.title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text(page.detail).font(.title3).multilineTextAlignment(.center)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            Label(page.hint, systemImage: page.symbol)
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 40)
            Divider()
            HStack {
                Button("Back") { if index > 0 { index -= 1 } }
                    .disabled(index == 0)
                Spacer()
                ProgressView(value: Double(index + 1), total: Double(pages.count))
                    .frame(width: 110).accessibilityLabel("Tour progress")
                Spacer()
                Button(index == pages.count - 1 ? "Finish tour" : "Continue") {
                    if index < pages.count - 1 { index += 1 } else { complete() }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 32)
        .padding(.top, 40)
        .padding(.bottom, 24)
        .frame(idealWidth: 660)
    }

    @ViewBuilder private var illustration: some View {
        switch index {
        case 0:
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().scaledToFit().frame(height: 146)
                .shadow(color: .black.opacity(0.25), radius: 12, y: 7)
                .accessibilityHidden(true)
        case 1:
            HStack(spacing: 10) {
                example("Browser", symbol: "globe")
                Label("Zone 2", systemImage: "cursorarrow")
                    .font(.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.mint.opacity(0.14))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.mint, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
            }
            .padding(28).accessibilityHidden(true)
        default:
            VStack(spacing: 12) {
                if index == 2 {
                    Picker("Sample tabs", selection: $notes) {
                        Text("Browser").tag(false)
                        Text("Notes").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 220)
                    example(notes ? "Notes" : "Browser", symbol: notes ? "note.text" : "globe")
                } else {
                    Picker("Sample workspace", selection: $meetings) {
                        Text("Research").tag(false)
                        Text("Meetings").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 220)
                    HStack(spacing: 10) {
                        example(meetings ? "Video call" : "Browser", symbol: meetings ? "video" : "globe")
                        example("Notes", symbol: "note.text").frame(maxWidth: 155)
                    }
                }
            }
            .padding(.horizontal, 42).padding(.vertical, 20)
            .environment(\.colorScheme, .dark)
        }
    }

    private func example(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.headline).foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.12))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.4)))
            .clipShape(RoundedRectangle(cornerRadius: 10))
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
