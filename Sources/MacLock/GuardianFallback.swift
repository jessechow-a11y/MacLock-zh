import Darwin
import Foundation
import MacLockCore

/// Ad-hoc signed builds can fail SMAppService registration or background relaunch.
/// A user LaunchAgent keeps MacLockGuardian running even after the window process exits.
enum GuardianFallback {
    static let label = "com.cpheinrich.MacLock.GuardianFallback"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    @discardableResult
    static func ensureRunning(appBundle: URL = Bundle.main.bundleURL) -> Bool {
        let guardian = appBundle
            .appendingPathComponent("Contents/Library/Helpers/MacLockGuardian")
        guard FileManager.default.isExecutableFile(atPath: guardian.path) else { return false }

        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [guardian.path],
            "KeepAlive": true,
            "RunAtLoad": true,
            "ProcessType": "Background",
            "ThrottleInterval": 1,
        ]
        do {
            try FileManager.default.createDirectory(
                at: plistURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            let existing = try? Data(contentsOf: plistURL)
            if existing != data {
                try data.write(to: plistURL, options: .atomic)
                _ = launchctl(["bootout", "gui/\(getuid())/\(label)"])
            }
            if launchctl(["print", "gui/\(getuid())/\(label)"]) == 0 {
                return true
            }
            return launchctl(["bootstrap", "gui/\(getuid())", plistURL.path]) == 0
        } catch {
            return false
        }
    }

    @discardableResult
    private static func launchctl(_ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            return -1
        }
    }
}
