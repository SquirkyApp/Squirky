import Foundation

@main
struct DeskProjectLauncherChecks {
    static func main() throws {
        let valid = "https://example.org/path?q=issue#notes"
        let address = try DeskLaunchProject.webURL(valid)
        precondition(address.absoluteString == valid)
        for value in ["http://example.org", "file:///tmp/test", "squirky://action/region",
                      "javascript:alert(1)", "https://user:password@example.org", "https://",
                      "https://ex ample.org", "https://example.org:99999", "https://x\ny",
                      "https://www.example.org\\@evil.example.org", "https://example.org/" + String(repeating: "a", count: 2100)] {
            precondition((try? DeskLaunchProject.webURL(value)) == nil, value)
        }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("fixture.command")
        try Data().write(to: file)
        let link = root.appendingPathComponent("alias")
        try fm.createSymbolicLink(at: link, withDestinationURL: root)
        let app = try DeskLaunchProject.installedApp(URL(fileURLWithPath: "/System/Applications/Calculator.app"))
        precondition((try? DeskLaunchProject.installedApp(file)) == nil)
        let project = DeskLaunchProject(name: "Fixture", folder: root.path, apps: [app], links: [valid])
        let urls = try project.validate()
        let snapshot = try JSONDecoder().decode(DeskLaunchProject.self, from: JSONEncoder().encode(project))
        precondition(snapshot == project)
        precondition(urls == [address])
        func reject(_ mutate: (inout DeskLaunchProject) -> Void) {
            var invalid = project
            mutate(&invalid)
            precondition((try? invalid.validate()) == nil)
        }
        reject { $0.folder = file.path }
        reject { $0.folder = link.path }
        reject { $0.folder = app.path }
        reject { $0.apps = [.init(path: app.path, bundleID: "wrong")] }
        reject { $0.apps.append(app) }
        reject { $0.links.append(valid) }
        reject { $0.links.append("squirky://settings") }
        reject { $0.links = (0..<9).map { "https://example.org/\($0)" } }
        print("PASS: local project persistence, folder and installed app checks, HTTPS validation and launch limits. No apps were opened.")
    }
}
