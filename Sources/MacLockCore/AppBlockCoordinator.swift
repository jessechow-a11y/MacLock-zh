import AppKit
import Combine
import Foundation

public struct BlockedApp: Codable, Equatable, Identifiable, Sendable {
    public let bundleIdentifier: String
    public let name: String
    public var id: String { bundleIdentifier }

    public init(bundleIdentifier: String, name: String) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
    }
}

public enum AppBlockError: LocalizedError, Equatable {
    case invalidApplication
    case cannotBlockMacLock
    case noSelection
    case alreadyActive
    case invalidStart
    case noScheduledBlock
    case unavailableInStore

    public var errorDescription: String? {
        switch self {
        case .invalidApplication: MacLockL10n.text("Choose a macOS application with a bundle identifier.")
        case .cannotBlockMacLock: MacLockL10n.text("MacLock cannot block itself.")
        case .noSelection: MacLockL10n.text("Choose at least one application.")
        case .alreadyActive: MacLockL10n.text("The current app block must finish before another begins.")
        case .invalidStart: MacLockL10n.format("Choose a start time in the next %d days.", LockDeadline.maximumDays)
        case .noScheduledBlock: MacLockL10n.text("Only a block that has not started can be cancelled.")
        case .unavailableInStore: MacLockL10n.text("App blocking is available only in the direct-download edition.")
        }
    }
}

public protocol AppBlockStateStoring: AnyObject {
    func loadSelection() -> [BlockedApp]
    func saveSelection(_ apps: [BlockedApp])
    func loadActiveIDs() -> [String]
    func saveActiveIDs(_ ids: [String])
    func loadActiveNames() -> [String: String]
    func saveActiveNames(_ names: [String: String])
    func loadDeadline() -> Date?
    func saveDeadline(_ deadline: Date?)
    func loadScheduledStart() -> Date?
    func saveScheduledStart(_ start: Date?)
}

public extension AppBlockStateStoring {
    func loadActiveNames() -> [String: String] { [:] }
    func saveActiveNames(_ names: [String: String]) {}
}

public final class UserDefaultsAppBlockStateStore: AppBlockStateStoring {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func loadSelection() -> [BlockedApp] {
        guard let data = defaults.data(forKey: "appBlock.selection") else { return [] }
        return (try? JSONDecoder().decode([BlockedApp].self, from: data)) ?? []
    }

    public func saveSelection(_ apps: [BlockedApp]) {
        defaults.set(try? JSONEncoder().encode(apps), forKey: "appBlock.selection")
    }

    public func loadActiveIDs() -> [String] {
        defaults.stringArray(forKey: "appBlock.activeIDs") ?? []
    }

    public func saveActiveIDs(_ ids: [String]) {
        if ids.isEmpty { defaults.removeObject(forKey: "appBlock.activeIDs") }
        else { defaults.set(ids, forKey: "appBlock.activeIDs") }
    }

    public func loadActiveNames() -> [String: String] {
        defaults.dictionary(forKey: "appBlock.activeNames") as? [String: String] ?? [:]
    }

    public func saveActiveNames(_ names: [String: String]) {
        defaults.set(names.isEmpty ? nil : names, forKey: "appBlock.activeNames")
    }

    public func loadDeadline() -> Date? {
        defaults.object(forKey: ActiveLockState.appDeadlineKey) as? Date
    }

    public func saveDeadline(_ deadline: Date?) {
        if let deadline { defaults.set(deadline, forKey: ActiveLockState.appDeadlineKey) }
        else { defaults.removeObject(forKey: ActiveLockState.appDeadlineKey) }
    }

    public func loadScheduledStart() -> Date? {
        defaults.object(forKey: "appBlock.scheduledStart") as? Date
    }

    public func saveScheduledStart(_ start: Date?) {
        if let start { defaults.set(start, forKey: "appBlock.scheduledStart") }
        else { defaults.removeObject(forKey: "appBlock.scheduledStart") }
    }
}

public protocol AppProcessTerminating: AnyObject {
    /// Returns bundle IDs still running after an enforcement attempt.
    func terminateApplications(bundleIDs: Set<String>) -> Set<String>
}

#if APP_STORE
public final class SystemAppProcessTerminator: AppProcessTerminating {
    public init() {}
    public func terminateApplications(bundleIDs: Set<String>) -> Set<String> { [] }
}
#else
public final class SystemAppProcessTerminator: AppProcessTerminating {
    private let workspace: NSWorkspace

    public init(workspace: NSWorkspace = .shared) { self.workspace = workspace }

    public func terminateApplications(bundleIDs: Set<String>) -> Set<String> {
        var stillRunning: Set<String> = []
        for app in workspace.runningApplications {
            guard let id = app.bundleIdentifier,
                  id != ActiveLockState.appBundleIdentifier,
                  bundleIDs.contains(id) else { continue }
            let accepted = app.forceTerminate()
            if !accepted || !app.isTerminated { stillRunning.insert(id) }
        }
        return stillRunning
    }
}
#endif

@MainActor
public final class AppBlockCoordinator: ObservableObject {
    @Published public private(set) var selection: [BlockedApp] = []
    @Published public private(set) var activeApps: [BlockedApp] = []
    @Published public private(set) var deadline: Date?
    @Published public private(set) var scheduledStart: Date?
    @Published public private(set) var remaining: TimeInterval = 0
    @Published public private(set) var untilStart: TimeInterval = 0
    @Published public private(set) var errorMessage: String?
    public var isActive: Bool { deadline != nil }

    private let store: AppBlockStateStoring
    private let terminator: AppProcessTerminating
    private let registrar: LoginItemRegistering
    private var timer: Timer?
    private var terminationFailureSince: Date?
    private var registrationErrorMessage: String?

    public init(
        store: AppBlockStateStoring = UserDefaultsAppBlockStateStore(),
        terminator: AppProcessTerminating = SystemAppProcessTerminator(),
        registrar: LoginItemRegistering = SystemLoginItemRegistrar()
    ) {
        self.store = store
        self.terminator = terminator
        self.registrar = registrar
        selection = store.loadSelection()
    }

    public func addApplication(at url: URL, now: Date = Date()) throws {
        guard url.pathExtension.lowercased() == "app",
              let bundle = Bundle(url: url),
              let id = bundle.bundleIdentifier, !id.isEmpty else {
            throw AppBlockError.invalidApplication
        }
        guard id != ActiveLockState.appBundleIdentifier else {
            throw AppBlockError.cannotBlockMacLock
        }
        let isSaved = selection.contains { $0.id == id }
        let joinsActiveBlock = deadline.map { $0 > now } == true
            && (scheduledStart ?? now) <= now
            && !activeApps.contains(where: { $0.id == id })
        guard !isSaved || joinsActiveBlock else { return }
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let app = BlockedApp(bundleIdentifier: id, name: name)
        if joinsActiveBlock {
            activeApps.append(app)
            persistActiveApps()
        }
        if !isSaved {
            selection.append(app)
            store.saveSelection(selection)
        }
        if joinsActiveBlock {
            publishRuntimeState(now: now)
            enforce(now: now)
        }
    }

    /// Returns whether the app remains blocked until the current deadline.
    @discardableResult
    public func removeApplication(bundleIdentifier: String, now: Date = Date()) -> Bool {
        guard selection.contains(where: { $0.id == bundleIdentifier }) else { return false }
        selection.removeAll { $0.id == bundleIdentifier }
        store.saveSelection(selection)
        return deadline.map { $0 > now } == true
            && activeApps.contains { $0.id == bundleIdentifier }
    }

    public func start(duration: TimeInterval, now: Date = Date()) throws {
        try commit(startAt: now, duration: duration, now: now)
    }

    public func schedule(
        startAt start: Date,
        duration: TimeInterval,
        selectedAt: Date? = nil,
        now: Date = Date()
    ) throws {
        // The confirmation dialog consumes part of the delay selected by the user.
        let delay = start.timeIntervalSince(selectedAt ?? now)
        guard start > now, (LockDeadline.minimumDuration...LockDeadline.maximumDuration).contains(delay) else {
            throw AppBlockError.invalidStart
        }
        try commit(startAt: start, duration: duration, now: now)
    }

    public func cancelSchedule(now: Date = Date()) throws {
        guard let scheduledStart, scheduledStart > now else {
            throw AppBlockError.noScheduledBlock
        }
        finish()
    }

    private func commit(startAt start: Date, duration: TimeInterval, now: Date) throws {
        #if APP_STORE
        throw AppBlockError.unavailableInStore
        #else
        guard !isActive else { throw AppBlockError.alreadyActive }
        guard !selection.isEmpty else { throw AppBlockError.noSelection }
        let end = try LockDeadline(startingAt: start, duration: duration).date
        let selectedApps = selection.filter { $0.id != ActiveLockState.appBundleIdentifier }
        guard !selectedApps.isEmpty else { throw AppBlockError.noSelection }

        do { try registrar.registerIfNeeded(); registrationErrorMessage = nil }
        catch { registrationErrorMessage = error.localizedDescription }
        errorMessage = registrationErrorMessage
        activeApps = selectedApps
        deadline = end
        scheduledStart = start > now ? start : nil
        untilStart = max(0, start.timeIntervalSince(now))
        remaining = end.timeIntervalSince(now)
        persistActiveApps()
        store.saveScheduledStart(scheduledStart)
        store.saveDeadline(end)
        publishRuntimeState(now: now)
        startTimer()
        enforce(now: now)
        #endif
    }

    public func restore(now: Date = Date()) {
        #if APP_STORE
        finish()
        return
        #else
        recoverRuntimeStateIfNeeded(now: now)
        guard let persisted = store.loadDeadline(), persisted > now else {
            // A relaunched window must not erase a block the background helpers are still enforcing.
            if AppBlockRuntimePolicy.shouldKeepAlive(state: AppBlockRuntimeStore.load(), now: now) {
                return
            }
            finish()
            return
        }
        var ids = Set(store.loadActiveIDs())
            .subtracting([ActiveLockState.appBundleIdentifier])
        if ids.isEmpty, let runtime = AppBlockRuntimeStore.load() {
            ids = AppBlockRuntimePolicy.bundleIDsToEnforce(state: runtime, now: now)
            if ids.isEmpty {
                ids = Set(runtime.bundleIDs).subtracting([ActiveLockState.appBundleIdentifier])
            }
            if !ids.isEmpty { store.saveActiveIDs(ids.sorted()) }
        }
        guard !ids.isEmpty else { finish(); return }
        let savedNames = store.loadActiveNames()
        activeApps = ids.sorted().map { id in
            BlockedApp(
                bundleIdentifier: id,
                name: savedNames[id] ?? selection.first { $0.id == id }?.name ?? id
            )
        }
        deadline = persisted
        scheduledStart = store.loadScheduledStart().flatMap { $0 < persisted ? $0 : nil }
        untilStart = max(0, (scheduledStart ?? now).timeIntervalSince(now))
        remaining = persisted.timeIntervalSince(now)
        do { try registrar.registerIfNeeded(); registrationErrorMessage = nil }
        catch { registrationErrorMessage = error.localizedDescription }
        errorMessage = registrationErrorMessage
        publishRuntimeState(now: now)
        startTimer()
        enforce(now: now)
        #endif
    }

    public func enforce(now: Date = Date()) {
        guard let deadline else { return }
        remaining = max(0, deadline.timeIntervalSince(now))
        guard remaining > 0 else { finish(); return }
        untilStart = max(0, (scheduledStart ?? now).timeIntervalSince(now))
        guard untilStart == 0 else { return }
        let stillRunning = terminator.terminateApplications(bundleIDs: Set(activeApps.map(\.id)))
        if stillRunning.isEmpty {
            terminationFailureSince = nil
            errorMessage = registrationErrorMessage
        } else {
            let firstFailure = terminationFailureSince ?? now
            terminationFailureSince = firstFailure
            if now.timeIntervalSince(firstFailure) >= 3 {
                errorMessage = MacLockL10n.text("Could not close a selected app. Check its permissions or quit it manually. MacLock will keep trying.")
            }
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.enforce() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    private func persistActiveApps() {
        let names = Dictionary(activeApps.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        store.saveActiveIDs(names.keys.sorted())
        store.saveActiveNames(names)
    }

    private func finish() {
        timer?.invalidate()
        timer = nil
        deadline = nil
        scheduledStart = nil
        remaining = 0
        untilStart = 0
        activeApps = []
        terminationFailureSince = nil
        registrationErrorMessage = nil
        errorMessage = nil
        store.saveDeadline(nil)
        store.saveScheduledStart(nil)
        persistActiveApps()
        AppBlockRuntimeStore.clear()
    }

    private func publishRuntimeState(now: Date) {
        AppBlockRuntimeStore.publish(
            deadline: deadline,
            scheduledStart: scheduledStart,
            bundleIDs: activeApps.map(\.id),
            now: now
        )
    }

    /// If the window process comes back without its saved deadline, keep the
    /// shared snapshot written for the guardian and protection helper.
    private func recoverRuntimeStateIfNeeded(now: Date) {
        if let persisted = store.loadDeadline(), persisted > now { return }
        guard let runtime = AppBlockRuntimeStore.load(),
              let runtimeDeadline = runtime.deadline,
              runtimeDeadline > now
        else { return }
        let ids = runtime.bundleIDs.filter { $0 != ActiveLockState.appBundleIdentifier }
        guard !ids.isEmpty else { return }
        store.saveDeadline(runtimeDeadline)
        store.saveScheduledStart(runtime.scheduledStart)
        store.saveActiveIDs(ids.sorted())
    }
}
