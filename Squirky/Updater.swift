import Foundation
import Combine

/// The public download button is the release channel. Never execute remote
/// content or accept an arbitrary URL from the page.
struct PublishedRelease: Equatable {
    let version: String
    let build: Int
    static let site = URL(string: "https://squirkyapp.github.io/")!
    static let base = "https://raw.githubusercontent.com/SquirkyApp/squirkyapp.github.io/main/downloads/"
    var download: URL { URL(string: Self.base + "Squirky-\(version)-\(build)-mac.dmg")! }

    static func parse(_ data: Data) -> Self? {
        guard data.count <= 512_000, let html = String(data: data, encoding: .utf8),
              let pattern = try? NSRegularExpression(pattern:
                #"<a\s+class="primary"\s+href=""# + NSRegularExpression.escapedPattern(for: base) +
                #"Squirky-([0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6})-([1-9][0-9]{0,8})-mac\.dmg""#)
        else { return nil }
        let matches = pattern.matches(in: html, range: NSRange(html.startIndex..., in: html))
        guard matches.count == 1, let match = matches.first,
              let version = Range(match.range(at: 1), in: html),
              let number = Range(match.range(at: 2), in: html),
              let build = Int(html[number]) else { return nil }
        return Self(version: String(html[version]), build: build)
    }

    func newer(than version: String, build local: Int) -> Bool {
        build > local && self.version.compare(version, options: .numeric) != .orderedAscending
    }
}

final class AppUpdater: ObservableObject {
    private let defaults = UserDefaults.standard
    private let key = "Squirky.Updates."
    private var timer: Timer?
    private var task: URLSessionDataTask?
    private var generation = 0
    private let session = URLSession(configuration: .ephemeral)
    @Published private(set) var available: PublishedRelease?
    @Published private(set) var isChecking = false
    @Published private(set) var error: String?
    @Published private(set) var lastCheck: Date?
    @Published var automatic: Bool {
        didSet {
            defaults.set(automatic, forKey: key + "automatic")
            if automatic { checkIfDue() }
            else {
                generation += 1
                task?.cancel()
                isChecking = false
            }
        }
    }

    init() {
        automatic = UserDefaults.standard.object(forKey: "Squirky.Updates.automatic") as? Bool ?? true
        lastCheck = defaults.object(forKey: key + "lastCheck") as? Date
        if let version = defaults.string(forKey: key + "version") {
            available = candidate(PublishedRelease(version: version, build: defaults.integer(forKey: key + "build")))
        }
    }

    private func candidate(_ release: PublishedRelease) -> PublishedRelease? {
        guard release.version.range(of: #"^[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}$"#, options: .regularExpression) != nil,
              let info = Bundle.main.infoDictionary,
              let version = info["CFBundleShortVersionString"] as? String,
              let number = info["CFBundleVersion"] as? String, let build = Int(number),
              release.newer(than: version, build: build) else { return nil }
        return release
    }

    func start() {
        guard timer == nil else { return }
        checkIfDue()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            self?.checkIfDue()
        }
        timer?.tolerance = 120
    }

    private func checkIfDue() {
        guard automatic else { return }
        if let lastCheck, (0..<86400).contains(Date().timeIntervalSince(lastCheck)) { return }
        checkForUpdates()
    }

    func checkForUpdates() {
        guard !isChecking else { return }
        generation += 1
        let current = generation
        isChecking = true
        error = nil
        let request = URLRequest(url: PublishedRelease.site, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        task = session.dataTask(with: request) { [weak self] data, response, failure in
            DispatchQueue.main.async {
                guard let self = self, current == self.generation else { return }
                self.isChecking = false
                guard failure == nil, let http = response as? HTTPURLResponse, http.statusCode == 200,
                      http.url == PublishedRelease.site, let data = data, let release = PublishedRelease.parse(data) else {
                    self.error = "Couldn’t check for updates. Try again later."
                    return
                }
                self.available = self.candidate(release)
                self.lastCheck = Date()
                self.defaults.set(release.version, forKey: self.key + "version")
                self.defaults.set(release.build, forKey: self.key + "build")
                self.defaults.set(self.lastCheck, forKey: self.key + "lastCheck")
            }
        }
        task?.resume()
    }
}
