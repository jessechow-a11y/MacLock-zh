import Foundation
import Testing
@testable import MacLockCore

@Suite("App block runtime")
struct AppBlockRuntimeTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Enforcement continues only after start and stops at the deadline")
    func enforcementWindow() {
        let ids = ["com.apple.Safari", ActiveLockState.appBundleIdentifier]
        let running = AppBlockRuntimeState(
            deadline: now.addingTimeInterval(60),
            scheduledStart: nil,
            bundleIDs: ids,
            updatedAt: now
        )
        #expect(AppBlockRuntimePolicy.bundleIDsToEnforce(state: running, now: now) == ["com.apple.Safari"])
        #expect(AppBlockRuntimePolicy.shouldKeepAlive(state: running, now: now))

        let scheduled = AppBlockRuntimeState(
            deadline: now.addingTimeInterval(120),
            scheduledStart: now.addingTimeInterval(30),
            bundleIDs: ["com.apple.Safari"],
            updatedAt: now
        )
        #expect(AppBlockRuntimePolicy.bundleIDsToEnforce(state: scheduled, now: now).isEmpty)
        #expect(AppBlockRuntimePolicy.shouldKeepAlive(state: scheduled, now: now))
        #expect(
            AppBlockRuntimePolicy.bundleIDsToEnforce(
                state: scheduled, now: now.addingTimeInterval(30)
            ) == ["com.apple.Safari"]
        )

        #expect(
            AppBlockRuntimePolicy.bundleIDsToEnforce(
                state: running, now: now.addingTimeInterval(60)
            ).isEmpty
        )
        #expect(!AppBlockRuntimePolicy.shouldKeepAlive(state: running, now: now.addingTimeInterval(60)))
        #expect(AppBlockRuntimePolicy.bundleIDsToEnforce(state: nil, now: now).isEmpty)
    }

    @Test("Shared runtime state round-trips through disk")
    func storeRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("app-block.json").path
        let state = AppBlockRuntimeState(
            deadline: now.addingTimeInterval(90),
            scheduledStart: now.addingTimeInterval(10),
            bundleIDs: ["com.apple.Safari", "com.apple.Music"],
            updatedAt: now
        )
        AppBlockRuntimeStore.save(state, to: path)
        #expect(AppBlockRuntimeStore.load(from: path) == state)
        AppBlockRuntimeStore.clear(at: path)
        let cleared = try #require(AppBlockRuntimeStore.load(from: path))
        #expect(cleared.deadline == nil)
        #expect(cleared.bundleIDs.isEmpty)
        #expect(!AppBlockRuntimePolicy.shouldKeepAlive(state: cleared, now: now))
    }

    @Test("Background enforcement asks the terminator only while the block is active")
    func backgroundEnforcerUsesTerminator() {
        let terminator = RecordingTerminator()
        let active = AppBlockRuntimeState(
            deadline: now.addingTimeInterval(30),
            bundleIDs: ["com.example.block"],
            updatedAt: now
        )
        BackgroundAppBlockEnforcer.enforce(now: now, state: active, terminator: terminator)
        #expect(terminator.calls == [["com.example.block"]])

        BackgroundAppBlockEnforcer.enforce(
            now: now.addingTimeInterval(30), state: active, terminator: terminator
        )
        #expect(terminator.calls.count == 1)
    }

    @Test("A normal quit is refused while a deadline is committed")
    func quitPolicy() {
        #expect(!TerminationPolicy.shouldAllowQuit(hasCommittedDeadline: true, systemPoweringOff: false))
        #expect(TerminationPolicy.shouldAllowQuit(hasCommittedDeadline: true, systemPoweringOff: true))
        #expect(TerminationPolicy.shouldAllowQuit(hasCommittedDeadline: false, systemPoweringOff: false))
    }

    @Test("Bundle identifiers resolve from an executable inside an app wrapper")
    func bundleIdentityFromExecutable() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let app = root.appendingPathComponent("Dummy.app")
        let macOS = app.appendingPathComponent("Contents/MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let plist = [
            "CFBundleIdentifier": "com.maclock.zh.blocktest",
            "CFBundleName": "Dummy",
            "CFBundlePackageType": "APPL",
        ] as [String: Any]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: app.appendingPathComponent("Contents/Info.plist"))
        let executable = macOS.appendingPathComponent("Dummy")
        try Data().write(to: executable)

        #expect(
            AppBundleIdentity.bundleIdentifier(forExecutablePath: executable.path)
                == "com.maclock.zh.blocktest"
        )
        #expect(AppBundleIdentity.bundleIdentifier(forExecutablePath: "/usr/bin/true") == nil)
    }
}

private final class RecordingTerminator: AppProcessTerminating {
    var calls: [Set<String>] = []
    func terminateApplications(bundleIDs: Set<String>) -> Set<String> {
        calls.append(bundleIDs)
        return []
    }
}
