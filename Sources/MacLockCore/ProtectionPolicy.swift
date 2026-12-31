import Foundation

public struct ProtectionState: Codable, Equatable, Sendable {
    public var deadline: Date?
    public var appPath: String
    public var updatedAt: Date

    public init(deadline: Date?, appPath: String = ProtectionPolicy.installedAppPath, updatedAt: Date = Date()) {
        self.deadline = deadline
        self.appPath = appPath
        self.updatedAt = updatedAt
    }
}

public enum ProtectionPolicy {
    public static let installedAppPath = "/Applications/MacLock-zh.app"
    public static let helperInstallPath = "/Library/PrivilegedHelperTools/MacLockProtectionHelper"
    public static let daemonPlistPath = "/Library/LaunchDaemons/com.cpheinrich.MacLock.Protection.plist"
    public static let daemonLabel = "com.cpheinrich.MacLock.Protection"
    public static let rootStateDirectory = "/var/db/maclock-zh"
    public static let rootStatePath = "/var/db/maclock-zh/state.json"
    public static let backupAppPath = "/var/db/maclock-zh/MacLock-zh.app"
    public static let sharedDirectory = "/Users/Shared/MacLock-zh"
    public static let requestPath = "/Users/Shared/MacLock-zh/request.json"
    public static let statusPath = "/Users/Shared/MacLock-zh/status.json"
    public static let logPath = "/var/log/maclock-zh-protection.log"

    /// The immutable flag may be kept only while a recorded deadline is still in the future.
    public static func shouldKeepImmutable(deadline: Date?, now: Date = Date()) -> Bool {
        guard let deadline else { return false }
        return deadline > now
    }

    /// A request may start or extend protection, but it cannot clear or shorten
    /// a deadline that is still in the future. Expiry is decided only by the clock.
    public static func mergedDeadline(current: Date?, requested: Date?, now: Date = Date()) -> Date? {
        let active = current.flatMap { $0 > now ? $0 : nil }
        let incoming = requested.flatMap { $0 > now ? $0 : nil }
        switch (active, incoming) {
        case let (active?, incoming?):
            return max(active, incoming)
        case let (active?, nil):
            return active
        case let (nil, incoming?):
            return incoming
        case (nil, nil):
            return nil
        }
    }

    public static func enforcementDeadline(
        macDeadline: Date?,
        macPending: Bool,
        appDeadline: Date?,
        appUntilStart: TimeInterval,
        torDeadline: Date?,
        now: Date = Date()
    ) -> Date? {
        var dates: [Date] = []
        if let macDeadline, macDeadline > now, !macPending {
            dates.append(macDeadline)
        }
        if let appDeadline, appDeadline > now, appUntilStart <= 0 {
            dates.append(appDeadline)
        }
        if let torDeadline, torDeadline > now {
            dates.append(torDeadline)
        }
        return dates.max()
    }
}
