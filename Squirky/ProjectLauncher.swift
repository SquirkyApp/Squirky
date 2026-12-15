import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Local to this Mac. Project definitions are never accepted from links or workspace imports.
struct DeskLaunchProject: Identifiable, Codable, Equatable {
    struct Application: Codable, Equatable {
        let path: String
        let bundleID: String
    }

    struct Issue: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    var id = UUID()
    var name: String
    var folder: String
    var apps: [Application] = []
    var links: [String] = []

    static func webURL(_ value: String) throws -> URL {
        guard value.utf8.count <= 2048, value.lowercased().hasPrefix("https://"),
              value.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.union(.controlCharacters)) == nil,
              !value.contains("\\"),
              let parts = URLComponents(string: value), parts.user == nil, parts.password == nil,
              let host = parts.host, !host.isEmpty, parts.port.map({ (1...65535).contains($0) }) ?? true,
              let url = parts.url else {
            throw Issue("Use an HTTPS address with a host and no embedded credentials.")
        }
        return url
    }

    static func installedApp(_ url: URL) throws -> Application {
        let location = url.resolvingSymlinksInPath().standardizedFileURL
        let roots = [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/System/Applications"),
                     FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
        guard url.isFileURL, location.pathExtension.lowercased() == "app",
              roots.contains(where: { location.path.hasPrefix($0.path + "/") }),
              let bundle = Bundle(url: location), let id = bundle.bundleIdentifier, !id.isEmpty,
              bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL",
              let executable = bundle.executableURL, FileManager.default.isExecutableFile(atPath: executable.path)
        else { throw Issue("Choose an installed app from Applications or your home Applications folder.") }
        return Application(path: location.path, bundleID: id)
    }

    @discardableResult func validate() throws -> [URL] {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 80 else {
            throw Issue("Enter a project name of 1–80 characters.")
        }
        let url = URL(fileURLWithPath: folder)
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
        guard folder.hasPrefix("/"), values.isDirectory == true, values.isPackage != true,
              values.isSymbolicLink != true, FileManager.default.isReadableFile(atPath: folder)
        else { throw Issue("Choose a readable project folder.") }
        guard apps.count <= 8, links.count <= 8, Set(links).count == links.count,
              Set(apps.map(\.bundleID)).count == apps.count else {
            throw Issue("Choose up to eight different apps and eight different links.")
        }
        for app in apps {
            guard try Self.installedApp(URL(fileURLWithPath: app.path)) == app else {
                throw Issue("An app has changed. Remove it and choose it again.")
            }
        }
        return try links.map(Self.webURL)
    }
}

@MainActor
final class DeskProjectLauncher {
    static let shared = DeskProjectLauncher()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 490),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            panel.title = "Squirky — Projects"
            panel.contentMinSize = NSSize(width: 640, height: 410)
            panel.contentView = NSHostingView(rootView: DeskProjectsView())
            panel.isReleasedWhenClosed = false
            panel.center()
            window = panel
        }
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct DeskProjectsView: View {
    private static let key = "Squirky.localProjects.v1"
    @State private var projects: [DeskLaunchProject] = []
    @State private var selection: UUID?
    @State private var loaded = false
    @State private var notice = ""
    @State private var launching = false
    @AppStorage("Squirky.Paused") private var paused = false

    var body: some View {
        HSplitView {
            VStack(alignment: .leading) {
                List(projects, selection: $selection) { project in
                    Label(project.name, systemImage: "folder").tag(project.id)
                }
                Button("Add project…", action: add).padding(10).disabled(!loaded)
            }.frame(minWidth: 160, idealWidth: 205, maxWidth: 300)
            VStack(alignment: .leading, spacing: 14) {
                if let project = projects.first(where: { $0.id == selection }) {
                    HStack {
                        Text(project.name).font(.title2.bold()).lineLimit(1)
                        Spacer()
                        Button("Rename…") { rename(project) }
                    }
                    Text("Launch opens this folder in Finder, starts the selected apps and opens links in your default browser.")
                        .font(.callout).foregroundColor(.secondary)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            row(project.folder, icon: "folder") { chooseFolder(project) }
                            Divider()
                            ForEach(project.apps, id: \.bundleID) { app in
                                row(app.path, icon: "app") { edit(project) { $0.apps.removeAll { $0 == app } } }
                            }
                            Button("Add app…") { addApp(project) }.disabled(project.apps.count >= 8)
                            Divider()
                            ForEach(project.links, id: \.self) { link in
                                row(link, icon: "link") { edit(project) { $0.links.removeAll { $0 == link } } }
                            }
                            Button("Add HTTPS link…") { addLink(project) }.disabled(project.links.count >= 8)
                            Text("Saved locally on this Mac. Avoid links containing private tokens.").font(.caption).foregroundColor(.secondary)
                        }.padding(.trailing, 8)
                    }
                    HStack {
                        Button("Forget project…", role: .destructive) { forget(project) }
                        Spacer()
                        Button("Launch project") { launch(project) }.buttonStyle(.borderedProminent).disabled(paused)
                    }
                } else {
                    Spacer()
                    Label("Open a project in one step", systemImage: "folder.badge.plus").font(.title2.bold())
                    Text("Choose a project folder, then add the apps and web pages you use with it. Nothing opens until you click Launch project.")
                    Spacer()
                }
                if paused { Text("Resume Squirky to launch projects.").foregroundColor(.secondary) }
                else if !notice.isEmpty { Text(notice).foregroundColor(.secondary).font(.callout) }
            }.padding(20).frame(minWidth: 430, maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .disabled(launching)
        .onAppear {
            guard !loaded else { return }
            if let data = UserDefaults.standard.data(forKey: Self.key) {
                guard let saved = try? JSONDecoder().decode([DeskLaunchProject].self, from: data),
                      Set(saved.map(\.id)).count == saved.count else {
                    notice = "Saved projects could not be read. Your data has been left intact."
                    return
                }
                projects = saved
            }
            loaded = true
            selection = projects.first?.id
        }
    }

    private func row(_ text: String, icon: String, action: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: icon)
            Text(verbatim: text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            Button(icon == "folder" ? "Change…" : "Remove", action: action)
        }
    }

    private func persist(_ list: [DeskLaunchProject], select: UUID?) {
        do {
            let data = try JSONEncoder().encode(list)
            UserDefaults.standard.set(data, forKey: Self.key)
            projects = list
            selection = select
            notice = ""
        } catch { notice = error.localizedDescription }
    }

    private func edit(_ project: DeskLaunchProject, _ update: (inout DeskLaunchProject) -> Void) {
        guard let index = projects.firstIndex(where: { $0.id == project.id }) else { return }
        var list = projects
        update(&list[index])
        persist(list, select: project.id)
    }

    private func folderURL() -> URL? {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.prompt = "Choose folder"
        return picker.runModal() == .OK ? picker.url?.resolvingSymlinksInPath() : nil
    }

    private func add() {
        guard let url = folderURL() else { return }
        let project = DeskLaunchProject(name: String(url.lastPathComponent.prefix(80)), folder: url.path)
        do {
            try project.validate()
            persist(projects + [project], select: project.id)
        } catch { notice = error.localizedDescription }
    }

    private func chooseFolder(_ project: DeskLaunchProject) {
        if let url = folderURL() { edit(project) { $0.folder = url.path } }
    }

    private func prompt(_ title: String, value: String = "") -> String? {
        let alert = NSAlert()
        alert.messageText = title
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 350, height: 24))
        field.stringValue = value
        field.setAccessibilityLabel(title)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func rename(_ project: DeskLaunchProject) {
        guard let name = prompt("Project name", value: project.name) else { return }
        guard !name.isEmpty, name.count <= 80 else { notice = "Use 1–80 characters."; return }
        edit(project) { $0.name = name }
    }

    private func addApp(_ project: DeskLaunchProject) {
        let picker = NSOpenPanel()
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.allowedContentTypes = [.applicationBundle]
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            let app = try DeskLaunchProject.installedApp(url)
            guard !project.apps.contains(where: { $0.bundleID == app.bundleID }) else { notice = "App already added."; return }
            edit(project) { $0.apps.append(app) }
        } catch { notice = error.localizedDescription }
    }

    private func addLink(_ project: DeskLaunchProject) {
        guard let input = prompt("HTTPS link", value: "https://") else { return }
        do {
            let link = try DeskLaunchProject.webURL(input).absoluteString
            guard !project.links.contains(link) else { notice = "Link already added."; return }
            edit(project) { $0.links.append(link) }
        } catch { notice = error.localizedDescription }
    }

    private func forget(_ project: DeskLaunchProject) {
        let alert = NSAlert()
        alert.messageText = "Forget “\(project.name)”?"
        alert.informativeText = "This removes the launcher entry. Files, apps and web pages stay untouched."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Forget")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        let remaining = projects.filter { $0.id != project.id }
        persist(remaining, select: remaining.first?.id)
    }

    private func launch(_ project: DeskLaunchProject) {
        launching = true
        notice = "Opening project…"
        Task { @MainActor in
            defer { launching = false }
            do {
                guard !paused else { notice = ""; return }
                let addresses = try project.validate()
                let workspace = NSWorkspace.shared
                guard workspace.selectFile(nil, inFileViewerRootedAtPath: project.folder) else {
                    throw DeskLaunchProject.Issue("Finder could not open this folder.")
                }
                var failed = 0
                for address in addresses where !workspace.open(address) { failed += 1 }
                for app in project.apps {
                    guard !paused else { notice = "Launch interrupted."; return }
                    do {
                        _ = try await workspace.openApplication(at: URL(fileURLWithPath: app.path), configuration: .init())
                    } catch { failed += 1 }
                }
                notice = failed == 0 ? "Opened \(project.name)." : "\(failed) item(s) failed to open. Review the project."
            } catch { notice = error.localizedDescription }
        }
    }
}
