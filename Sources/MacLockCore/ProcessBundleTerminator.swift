import Darwin
import Foundation

/// Finds running processes by the bundle identifier of their `.app` wrapper.
/// This does not need AppKit, so a launch daemon can use it after the UI exits.
public enum AppBundleIdentity {
    public static func bundleURL(forExecutablePath path: String) -> URL? {
        var url = URL(fileURLWithPath: path).standardizedFileURL
        while url.path != "/" {
            if url.pathExtension.lowercased() == "app" {
                let info = url.appendingPathComponent("Contents/Info.plist")
                if FileManager.default.fileExists(atPath: info.path) {
                    return url
                }
            }
            url.deleteLastPathComponent()
        }
        return nil
    }

    public static func bundleIdentifier(forExecutablePath path: String) -> String? {
        guard let bundleURL = bundleURL(forExecutablePath: path) else { return nil }
        if let bundle = Bundle(url: bundleURL), let identifier = bundle.bundleIdentifier, !identifier.isEmpty {
            return identifier
        }
        let infoURL = bundleURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let identifier = plist["CFBundleIdentifier"] as? String,
              !identifier.isEmpty
        else { return nil }
        return identifier
    }
}

public final class ProcessBundleTerminator: AppProcessTerminating {
    public init() {}

    public func terminateApplications(bundleIDs: Set<String>) -> Set<String> {
        let targets = bundleIDs.subtracting([ActiveLockState.appBundleIdentifier])
        guard !targets.isEmpty else { return [] }

        var remaining: Set<String> = []
        for pid in Self.allPIDs() {
            guard pid > 1, pid != getpid() else { continue }
            guard let path = Self.executablePath(for: pid),
                  let identifier = AppBundleIdentity.bundleIdentifier(forExecutablePath: path),
                  targets.contains(identifier)
            else { continue }
            kill(pid, SIGKILL)
        }

        for pid in Self.allPIDs() {
            guard pid > 1 else { continue }
            guard let path = Self.executablePath(for: pid),
                  let identifier = AppBundleIdentity.bundleIdentifier(forExecutablePath: path),
                  targets.contains(identifier)
            else { continue }
            remaining.insert(identifier)
        }
        return remaining
    }

    static func allPIDs() -> [pid_t] {
        var capacity = 4096
        while capacity <= 65_536 {
            var pids = [pid_t](repeating: 0, count: capacity)
            let bytes = Int32(pids.count * MemoryLayout<pid_t>.stride)
            let written = pids.withUnsafeMutableBufferPointer { buffer -> Int32 in
                proc_listallpids(buffer.baseAddress, bytes)
            }
            guard written > 0 else { return [] }
            if Int(written) < capacity {
                return Array(pids.prefix(Int(written))).filter { $0 > 0 }
            }
            capacity *= 2
        }
        return []
    }

    static func executablePath(for pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let length = buffer.withUnsafeMutableBufferPointer { pointer in
            proc_pidpath(pid, pointer.baseAddress, UInt32(pointer.count))
        }
        guard length > 0 else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

public enum BackgroundAppBlockEnforcer {
    /// One enforcement pass used by the guardian and the protection helper.
    @discardableResult
    public static func enforce(
        now: Date = Date(),
        state: AppBlockRuntimeState? = AppBlockRuntimeStore.load(),
        terminator: AppProcessTerminating = ProcessBundleTerminator()
    ) -> Set<String> {
        let bundleIDs = AppBlockRuntimePolicy.bundleIDsToEnforce(state: state, now: now)
        guard !bundleIDs.isEmpty else { return [] }
        return terminator.terminateApplications(bundleIDs: bundleIDs)
    }
}
