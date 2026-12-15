import AppKit
import SwiftUI

/// Session-only history. Observe change counts, never the keyboard. Accept a
/// single plain text item with no unrecognized representations or markers.
@MainActor final class DeskClipboardTools: ObservableObject {
    static let shared = DeskClipboardTools()
    static let maxItems = 12
    static let maxBytes = 8192
    private static let plainTypes: Set<NSPasteboard.PasteboardType> = [
        .string, .init("NSStringPboardType"), .init("public.utf16-plain-text"),
        .init("public.utf16-external-plain-text")
    ]
    private let pasteboard: NSPasteboard
    private let defaults: UserDefaults
    private var observed: Int
    private var active = false
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var window: NSWindow?
    @Published private(set) var enabled = false
    @Published private(set) var items: [String] = []
    @Published private(set) var status = ""

    init(pasteboard: NSPasteboard = .general, defaults: UserDefaults = .standard) {
        self.pasteboard = pasteboard
        self.defaults = defaults
        observed = pasteboard.changeCount
    }

    func start() {
        guard !defaults.bool(forKey: "Squirky.Paused"), !active else { return }
        active = true
        observed = pasteboard.changeCount
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.setEnabled(false)
                    self?.window?.orderOut(nil)
                }
            })
        }
    }

    func stop() {
        active = false
        setEnabled(false)
        window?.orderOut(nil)
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
    }

    private var available: Bool { active && !defaults.bool(forKey: "Squirky.Paused") }

    func setEnabled(_ value: Bool) {
        timer?.invalidate()
        timer = nil
        clear()
        enabled = value && available
        guard enabled else {
            if value { status = "Resume Squirky to enable history." }
            return
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    func clear() {
        observed = pasteboard.changeCount
        items.removeAll()
        status = ""
    }

    func poll() {
        guard enabled else { return }
        guard available else { setEnabled(false); return }
        let change = pasteboard.changeCount
        guard observed != change else { return }
        observed = change
        guard let text = plainText(), pasteboard.changeCount == change else { return }
        items.removeAll { $0 == text }
        items.insert(text, at: 0)
        if items.count > Self.maxItems { items.removeLast() }
    }

    private func plainText(allowFormatting: Bool = false) -> String? {
        guard let entries = pasteboard.pasteboardItems, entries.count == 1,
              let item = entries.first, item.types.contains(.string) else { return nil }
        var allowed = Self.plainTypes
        if allowFormatting { allowed.formUnion([.rtf, .html]) }
        guard item.types.allSatisfy(allowed.contains),
              let data = item.data(forType: .string), data.count <= Self.maxBytes,
              let text = String(data: data, encoding: .utf8), !text.contains("\0"),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    func copyCurrentAsPlainText() {
        let change = pasteboard.changeCount
        guard available, let text = plainText(allowFormatting: true), pasteboard.changeCount == change else {
            status = "Choose one unprotected text item up to 8 KB while Squirky is active."
            return
        }
        write(text)
    }

    func copyItem(_ item: String) {
        guard available, enabled, items.contains(item) else { return }
        write(item)
    }

    private func write(_ text: String) {
        pasteboard.clearContents()
        status = pasteboard.setString(text, forType: .string) ? "Plain text copied. Press ⌘V to paste." : "Could not copy text."
        observed = pasteboard.changeCount
    }

    func show() {
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 530, height: 430),
                                 styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            panel.title = "Squirky — Clipboard"
            panel.minSize = NSSize(width: 480, height: 350)
            panel.contentView = NSHostingView(rootView: DeskClipboardView(model: self))
            panel.isReleasedWhenClosed = false
            panel.isRestorable = false
            panel.sharingType = .none
            panel.center()
            window = panel
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct DeskClipboardView: View {
    @ObservedObject var model: DeskClipboardTools

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Clipboard").font(.title.bold())
                Spacer()
                Button("Copy current as plain text") { model.copyCurrentAsPlainText() }
            }
            Text("Remove formatting from the current copy without enabling history.")
                .font(.callout).foregroundColor(.secondary)
            Divider()
            HStack {
                Toggle("Remember plain text this session", isOn: Binding(get: { model.enabled }, set: model.setEnabled))
                Spacer()
                Button("Clear history") { model.clear() }.disabled(model.items.isEmpty)
            }
            Text("Keeps the last 12 plain text items up to 8 KB each in memory. Protected clipboard markers are excluded. Unmarked secrets can still appear. Sleep, pause or turning history off clears the list.")
                .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            List(model.items, id: \.self) { item in
                HStack {
                    Text(verbatim: item).lineLimit(1)
                    Spacer()
                    Button("Copy") { model.copyItem(item) }
                }
            }
            Text(model.status).font(.callout).foregroundColor(.secondary)
        }.padding(20)
    }
}
