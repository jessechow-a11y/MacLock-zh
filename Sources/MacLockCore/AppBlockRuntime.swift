import Foundation

/// Shared snapshot of a selected-app block. Background helpers read this file so
/// enforcement continues after the MacLock window process exits.
public struct AppBlockRuntimeState: Codable, Equatable, Sendable {
    public var deadline: Date?
    public var scheduledStart: Date?
    public var bundleIDs: [String]
    public var updatedAt: Date

    public init(
        deadline: Date? = nil,
        scheduledStart: Date? = nil,
        bundleIDs: [String] = [],
        updatedAt: Date = Date()
    ) {
        self.deadline = deadline
        self.scheduledStart = scheduledStart
        self.bundleIDs = bundleIDs
        self.updatedAt = updatedAt
    }
}

public enum AppBlockRuntimePolicy {
    public static let sharedStatePath = ProtectionPolicy.sharedDirectory + "/app-block.json"

    public static var statePath: String {
        let override = ProcessInfo.processInfo.environment["MACLOCK_APP_BLOCK_STATE"]
        if let override, !override.isEmpty { return override }
        return sharedStatePath
    }

    /// Keep background helpers alive while a deadline is still in the future,
    /// including a block that has been scheduled but has not started.
    public static func shouldKeepAlive(state: AppBlockRuntimeState?, now: Date = Date()) -> Bool {
        guard let deadline = state?.deadline else { return false }
        return deadline > now
    }

    /// Close the selected apps only after the start time and before the deadline.
    public static func bundleIDsToEnforce(state: AppBlockRuntimeState?, now: Date = Date()) -> Set<String> {
        guard let state, let deadline = state.deadline, deadline > now else { return [] }
        if let start = state.scheduledStart, start > now { return [] }
        return Set(state.bundleIDs.filter { !$0.isEmpty && $0 != ActiveLockState.appBundleIdentifier })
    }
}

public enum AppBlockRuntimeStore {
    public static func load(from path: String = AppBlockRuntimePolicy.statePath) -> AppBlockRuntimeState? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(AppBlockRuntimeState.self, from: data)
    }

    public static func save(
        _ state: AppBlockRuntimeState,
        to path: String = AppBlockRuntimePolicy.statePath
    ) {
        if shouldSkipPublishing(path: path) { return }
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
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
    }

    public static func clear(at path: String = AppBlockRuntimePolicy.statePath) {
        save(AppBlockRuntimeState(deadline: nil, scheduledStart: nil, bundleIDs: [], updatedAt: Date()), to: path)
    }

    public static func publish(
        deadline: Date?,
        scheduledStart: Date?,
        bundleIDs: [String],
        now: Date = Date()
    ) {
        guard let deadline, deadline > now, !bundleIDs.isEmpty else {
            clear()
            return
        }
        save(
            AppBlockRuntimeState(
                deadline: deadline,
                scheduledStart: scheduledStart,
                bundleIDs: bundleIDs.sorted(),
                updatedAt: now
            )
        )
    }

    /// Unit tests must not write the live shared file that a developer Mac might be using.
    static func shouldSkipPublishing(path: String) -> Bool {
        if path != AppBlockRuntimePolicy.sharedStatePath { return false }
        if ProcessInfo.processInfo.environment["MACLOCK_APP_BLOCK_STATE"] != nil { return false }
        let environment = ProcessInfo.processInfo.environment
        if environment["XCTestConfigurationFilePath"] != nil { return true }
        if environment["XCTestBundlePath"] != nil { return true }
        let process = ProcessInfo.processInfo.processName
        if process.contains("xctest") || process.hasSuffix("PackageTests") { return true }
        let executable = ProcessInfo.processInfo.arguments.first ?? ""
        return executable.contains("swift-test") || executable.contains("swiftpm-testing")
    }
}

public enum TerminationPolicy {
    /// Logout, restart, and shutdown must still be allowed. A normal Quit must not
    /// end a committed timer.
    public static func shouldAllowQuit(hasCommittedDeadline: Bool, systemPoweringOff: Bool) -> Bool {
        systemPoweringOff || !hasCommittedDeadline
    }
}
