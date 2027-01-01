import AppKit
import Foundation
import MacLockCore

@MainActor
final class AppUpdateChecker: ObservableObject {
    @Published var statusMessage: String?
    var lockInProgress = false

    private let releasesURL = URL(
        string: "https://api.github.com/repos/jessechow-a11y/MacLock-zh/releases/latest"
    )!
    private var isChecking = false

    func check(userInitiated: Bool) {
        if lockInProgress {
            if userInitiated {
                presentInfo(MacLockL10n.text("A lock is in progress. Updates, uninstalling, and resetting are unavailable until the timer ends."))
            }
            return
        }
        guard !isChecking else { return }
        isChecking = true
        if userInitiated {
            statusMessage = MacLockL10n.text("Checking for updates…")
        }

        Task {
            defer { isChecking = false }
            do {
                let release = try await fetchLatestRelease()
                let current = currentVersion()
                if Self.isNewer(release.version, than: current) {
                    statusMessage = nil
                    presentUpdate(release, current: current)
                } else if userInitiated {
                    statusMessage = nil
                    presentInfo(MacLockL10n.format("You are using the latest version (%@).", current))
                } else {
                    statusMessage = nil
                }
            } catch {
                if userInitiated {
                    statusMessage = nil
                    presentInfo(MacLockL10n.format("Could not check for updates. %@", error.localizedDescription))
                } else {
                    statusMessage = nil
                }
            }
        }
    }

    private func currentVersion() -> String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }

    private func fetchLatestRelease() async throws -> ReleaseInfo {
        var request = URLRequest(url: releasesURL)
        request.setValue("MacLock-zh", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.message(MacLockL10n.text("No published MacLock-zh release was found."))
        }
        if http.statusCode == 404 {
            throw UpdateError.message(MacLockL10n.text("No published MacLock-zh release was found."))
        }
        guard (200...299).contains(http.statusCode) else {
            throw UpdateError.message("HTTP \(http.statusCode)")
        }
        let decoded = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard let asset = decoded.assets.first(where: { $0.name.hasSuffix(".dmg") }) else {
            throw UpdateError.message(MacLockL10n.text("The latest release does not include a disk image."))
        }
        let version = decoded.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
        return ReleaseInfo(
            version: version,
            notes: decoded.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            downloadURL: asset.browserDownloadURL,
            fileName: asset.name
        )
    }

    private func presentUpdate(_ release: ReleaseInfo, current: String) {
        let alert = NSAlert()
        alert.messageText = MacLockL10n.text("Update available")
        let notes = release.notes.isEmpty ? "" : release.notes
        alert.informativeText = MacLockL10n.format(
            "MacLock-zh %@ is available. You are using %@.\n\n%@",
            release.version,
            current,
            notes
        )
        alert.addButton(withTitle: MacLockL10n.text("Download"))
        alert.addButton(withTitle: MacLockL10n.text("Later"))
        if alert.runModal() == .alertFirstButtonReturn {
            download(release)
        }
    }

    private func download(_ release: ReleaseInfo) {
        statusMessage = MacLockL10n.text("Downloading update…")
        Task {
            do {
                let (temporaryURL, response) = try await URLSession.shared.download(from: release.downloadURL)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    throw UpdateError.message(MacLockL10n.text("The latest release does not include a disk image."))
                }
                let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                    ?? FileManager.default.temporaryDirectory
                let destination = downloads.appendingPathComponent(release.fileName)
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: temporaryURL, to: destination)
                NSWorkspace.shared.open(destination)
                statusMessage = nil
                presentInfo(
                    MacLockL10n.text(
                        "The update was downloaded and opened. Drag the new MacLock into the Applications folder and replace the old version."
                    )
                )
            } catch {
                statusMessage = nil
                presentInfo(MacLockL10n.format("Could not download the update. %@", error.localizedDescription))
            }
        }
    }

    private func presentInfo(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "MacLock"
        alert.informativeText = message
        alert.addButton(withTitle: MacLockL10n.text("OK"))
        alert.runModal()
    }

    static func isNewer(_ remote: String, than local: String) -> Bool {
        let remoteParts = numericParts(remote)
        let localParts = numericParts(local)
        let count = max(remoteParts.count, localParts.count)
        for index in 0..<count {
            let left = index < remoteParts.count ? remoteParts[index] : 0
            let right = index < localParts.count ? localParts[index] : 0
            if left != right { return left > right }
        }
        return false
    }

    private static func numericParts(_ version: String) -> [Int] {
        version
            .replacingOccurrences(of: "-zh", with: "")
            .split(separator: ".")
            .map { Int($0.filter(\.isNumber)) ?? 0 }
    }
}

private struct ReleaseInfo {
    let version: String
    let notes: String
    let downloadURL: URL
    let fileName: String
}

private struct GitHubRelease: Decodable {
    let tagName: String
    let body: String?
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case body
        case assets
    }

    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }
}

private enum UpdateError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): text
        }
    }
}
