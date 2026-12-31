import AppKit
import Foundation
import MacLockCore

@MainActor
final class ProtectionController {
    private var lastDeadline: Date?
    private var installAttempted = false

    func sync(
        macDeadline: Date?,
        macPending: Bool,
        appDeadline: Date?,
        appUntilStart: TimeInterval,
        torDeadline: Date?
    ) {
        let deadline = ProtectionPolicy.enforcementDeadline(
            macDeadline: macDeadline,
            macPending: macPending,
            appDeadline: appDeadline,
            appUntilStart: appUntilStart,
            torDeadline: torDeadline
        )
        if deadline != nil {
            ensureHelperInstalled()
        }
        lastDeadline = deadline
        writeRequest(deadline: deadline)
    }

    func clearIfIdle() {
        if lastDeadline == nil {
            writeRequest(deadline: nil)
        }
    }

    private func writeRequest(deadline: Date?) {
        let directory = URL(fileURLWithPath: ProtectionPolicy.sharedDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let state = ProtectionState(deadline: deadline, updatedAt: Date())
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: URL(fileURLWithPath: ProtectionPolicy.requestPath), options: .atomic)
    }

    private func ensureHelperInstalled() {
        let helperInstalled = FileManager.default.isExecutableFile(atPath: ProtectionPolicy.helperInstallPath)
        let daemonInstalled = FileManager.default.fileExists(atPath: ProtectionPolicy.daemonPlistPath)
        if helperInstalled && daemonInstalled { return }
        guard !installAttempted else { return }
        installAttempted = true
        guard let bundledHelper = Bundle.main.url(forResource: "MacLockProtectionHelper", withExtension: nil)
            ?? Bundle.main.bundleURL
                .appendingPathComponent("Contents/Library/Helpers/MacLockProtectionHelper") as URL?,
              FileManager.default.isExecutableFile(atPath: bundledHelper.path)
        else { return }

        let plistSource = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/LaunchDaemons/com.cpheinrich.MacLock.Protection.plist")
        let script = """
        mkdir -p /Library/PrivilegedHelperTools /var/db/maclock-zh /Users/Shared/MacLock-zh
        chmod 1777 /Users/Shared/MacLock-zh
        cp '\(bundledHelper.path)' '\(ProtectionPolicy.helperInstallPath)'
        chown root:wheel '\(ProtectionPolicy.helperInstallPath)'
        chmod 755 '\(ProtectionPolicy.helperInstallPath)'
        cp '\(plistSource.path)' '\(ProtectionPolicy.daemonPlistPath)'
        chown root:wheel '\(ProtectionPolicy.daemonPlistPath)'
        chmod 644 '\(ProtectionPolicy.daemonPlistPath)'
        launchctl bootout system/\(ProtectionPolicy.daemonLabel) >/dev/null 2>&1 || true
        launchctl bootstrap system '\(ProtectionPolicy.daemonPlistPath)'
        """
        let escaped = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = "do shell script \"\(escaped)\" with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
    }
}
