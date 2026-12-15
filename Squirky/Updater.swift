//
// Squirky, macOS system utility for managing windows on your Mac.
//
// Copyright (C) 2026 VisualGraphX.
// Previously maintained by VisualGraphX under GNU General Public License v3.0.
// See LICENSE file.
//

import Foundation

class AppUpdater: ObservableObject {
    @Published var isChecking = false
    @Published var isUpdatable: Bool?
    @Published var isDownloading = false
    @Published var latestVersion: String?

    func checkForUpdates(download: Bool = false) {
        Task { @MainActor in
            self.isChecking = false
            self.isDownloading = false
            self.isUpdatable = false
            self.latestVersion = nil
        }

        debugLog(AppBrand.updatesMessage)
    }
}

func isVersionGreater(_ version: String, than otherVersion: String) -> Bool {
    let cleanVersion = version.hasPrefix("v") ? String(version.dropFirst()) : version
    let cleanOtherVersion = otherVersion.hasPrefix("v") ? String(otherVersion.dropFirst()) : otherVersion

    let versionComponents = cleanVersion.split(separator: ".")
    let otherVersionComponents = cleanOtherVersion.split(separator: ".")

    let minComponents = min(versionComponents.count, otherVersionComponents.count)

    for index in 0..<minComponents {
        guard let versionNumber = Int(versionComponents[index]),
              let otherVersionNumber = Int(otherVersionComponents[index])
        else {
            if versionComponents[index] > otherVersionComponents[index] {
                return true
            } else if versionComponents[index] < otherVersionComponents[index] {
                return false
            }
            continue
        }

        if versionNumber > otherVersionNumber {
            return true
        } else if versionNumber < otherVersionNumber {
            return false
        }
    }

    return versionComponents.count > otherVersionComponents.count
}
