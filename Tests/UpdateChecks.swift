import Foundation

@main struct UpdateChecks {
    static func main() throws {
        let release = PublishedRelease(version: "0.1.10", build: 12)
        let link = "<a class=\"primary\" href=\"\(release.download.absoluteString)\" download>Download</a>"
        func parse(_ html: String) -> PublishedRelease? { PublishedRelease.parse(Data(html.utf8)) }
        precondition(parse(link) == release)
        precondition(release.newer(than: "0.1.9", build: 11))
        precondition(release.newer(than: "0.1.10", build: 11))
        precondition(!release.newer(than: "0.1.10", build: 12))
        precondition(!release.newer(than: "0.2.0", build: 10))
        precondition(!release.newer(than: "0.1.9", build: 13))
        precondition(parse(link + link) == nil)
        for (a,b) in [("https:", "http:"), ("githubusercontent.com", "example.org"),
                      (".dmg", ".dmg.zip"), ("-12-", "-0-"), ("0.1.10", "../foo")] {
            precondition(parse(link.replacingOccurrences(of: a, with: b)) == nil)
        }
        if let path = CommandLine.arguments.dropFirst().first {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            guard let actual = PublishedRelease.parse(data) else { fatalError("Unrecognized download link") }
            print("Detected Squirky", actual.version, actual.build)
        }
        print("Update channel checks passed")
    }
}
