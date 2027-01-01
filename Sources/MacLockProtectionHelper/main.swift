import Darwin
import Foundation
import MacLockCore

enum ProtectionHelper {
    static func main() {
        log("helper started")
        // Safety first: never leave an expired immutable flag in place after launch or reboot.
        reconcile(now: Date(), forceClear: true)
        while true {
            reconcile(now: Date(), forceClear: false)
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    static func reconcile(now: Date, forceClear: Bool) {
        ingestRequest(now: now)
        let state = loadRootState()
        let deadline = state?.deadline
        let appPath = ProtectionPolicy.installedAppPath

        if ProtectionPolicy.shouldKeepImmutable(deadline: deadline, now: now) {
            restoreAppIfMissing(appPath: appPath)
            if !FileManager.default.fileExists(atPath: ProtectionPolicy.backupAppPath) {
                backupAppIfPresent(appPath: appPath)
            }
            setImmutable(true, appPath: appPath, force: false)
            writeStatus(deadline: deadline, immutable: isImmutable(appPath: appPath), now: now)
            // App blocking is independent of the UI process. The clock alone ends it.
            BackgroundAppBlockEnforcer.enforce(now: now)
            return
        }

        BackgroundAppBlockEnforcer.enforce(now: now)

        setImmutable(false, appPath: appPath, force: forceClear)
        if state?.deadline != nil {
            saveRootState(ProtectionState(deadline: nil, appPath: appPath, updatedAt: now))
            log("cleared immutable flag after deadline \(state!.deadline!)")
        }
        writeStatus(deadline: nil, immutable: isImmutable(appPath: ProtectionPolicy.installedAppPath), now: now)
    }

    static func ingestRequest(now: Date) {
        guard let request = readState(at: ProtectionPolicy.requestPath) else { return }
        let current = loadRootState()
        let merged = ProtectionPolicy.mergedDeadline(
            current: current?.deadline,
            requested: request.deadline,
            now: now
        )
        if current?.deadline == merged { return }
        let appPath = ProtectionPolicy.installedAppPath
        saveRootState(ProtectionState(deadline: merged, appPath: appPath, updatedAt: now))
        log("accepted deadline=\(String(describing: merged)) path=\(appPath)")
    }

    static func loadRootState() -> ProtectionState? {
        readState(at: ProtectionPolicy.rootStatePath)
    }

    static func saveRootState(_ state: ProtectionState) {
        writeState(state, to: ProtectionPolicy.rootStatePath, permissions: 0o644)
    }

    static func readState(at path: String) -> ProtectionState? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ProtectionState.self, from: data)
    }

    static func writeState(_ state: ProtectionState, to path: String, permissions: Int) {
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
        if path.hasPrefix(ProtectionPolicy.rootStateDirectory) {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: ProtectionPolicy.rootStateDirectory
            )
        }
    }

    static func writeStatus(deadline: Date?, immutable: Bool, now: Date) {
        let state = ProtectionState(deadline: deadline, updatedAt: now)
        writeState(state, to: ProtectionPolicy.statusPath, permissions: 0o644)
        let marker = immutable ? "immutable" : "mutable"
        try? marker.write(
            toFile: "/Users/Shared/MacLock-zh/flag.txt",
            atomically: true,
            encoding: .utf8
        )
    }

    static func restoreAppIfMissing(appPath: String) {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: appPath),
              fm.fileExists(atPath: ProtectionPolicy.backupAppPath)
        else { return }
        do {
            try fm.copyItem(atPath: ProtectionPolicy.backupAppPath, toPath: appPath)
            log("restored missing app from backup to \(appPath)")
        } catch {
            log("failed to restore app: \(error)")
        }
    }

    static func backupAppIfPresent(appPath: String) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: appPath) else { return }
        try? fm.createDirectory(
            atPath: ProtectionPolicy.rootStateDirectory,
            withIntermediateDirectories: true
        )
        if fm.fileExists(atPath: ProtectionPolicy.backupAppPath) {
            try? fm.removeItem(atPath: ProtectionPolicy.backupAppPath)
        }
        try? fm.copyItem(atPath: appPath, toPath: ProtectionPolicy.backupAppPath)
    }

    static func setImmutable(_ immutable: Bool, appPath: String, force: Bool) {
        guard FileManager.default.fileExists(atPath: appPath) else { return }
        let flag = immutable ? "schg" : "noschg"
        // Clearing is recursive. Force it once at helper start so a child file cannot
        // stay undeletable after the bundle directory itself is already mutable.
        if !force && isImmutable(appPath: appPath) == immutable { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/chflags")
        process.arguments = ["-R", flag, appPath]
        do {
            try process.run()
            process.waitUntilExit()
            log("chflags -R \(flag) \(appPath) status=\(process.terminationStatus)")
        } catch {
            log("chflags failed: \(error)")
        }
    }

    static func isImmutable(appPath: String) -> Bool {
        var info = stat()
        guard stat(appPath, &info) == 0 else { return false }
        return (info.st_flags & UInt32(SF_IMMUTABLE)) != 0
    }

    static func log(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        fputs(line, stdout)
        fflush(stdout)
        let path = ProtectionPolicy.logPath
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        guard let handle = FileHandle(forWritingAtPath: path) else { return }
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
        handle.synchronizeFile()
        try? handle.close()
    }
}

ProtectionHelper.main()
