import Foundation
import CryptoKit

enum AudioInstaller {
    static var package: URL? {
        Bundle.main.url(forResource: "SquirkyAudio", withExtension: "pkg")
    }

    static func matches(_ url: URL, expected: String?) -> Bool {
        guard let expected, expected.count == 64,
              let attrs = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              attrs.isRegularFile == true, attrs.isSymbolicLink != true,
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return false }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == expected
    }
}
