import AppKit
import MacLockCore
import SwiftUI

@main
struct MacLockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        UserDefaults.standard.set(["zh-Hans"], forKey: "AppleLanguages")
        guard
            let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
            let icon = NSImage(contentsOf: iconURL)
        else { return }

        NSApplication.shared.applicationIconImage = icon
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                coordinator: appDelegate.coordinator,
                appBlockCoordinator: appDelegate.appBlockCoordinator,
                torCoordinator: appDelegate.torCoordinator,
                features: appDelegate.features,
                deviceStore: appDelegate.deviceStore,
                scheduleStore: appDelegate.scheduleStore,
                updateChecker: appDelegate.updateChecker
            )
            .safeAreaInset(edge: .top) {
                if let warning = appDelegate.guardianWarning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.regularMaterial)
                }
            }
            .environment(\.locale, MacLockL10n.locale)
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(MacLockL10n.text("About MacLock")) {
                    NSApplication.shared.orderFrontStandardAboutPanel(nil)
                }
            }
            CommandGroup(after: .appInfo) {
                Button(MacLockL10n.text("Check for Updates")) {
                    appDelegate.updateChecker.check(userInitiated: true)
                }
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    @Published private(set) var guardianWarning: String?
    let features = FeatureConfiguration.current
    let coordinator = LockCoordinator()
    let appBlockCoordinator = AppBlockCoordinator()
    let torCoordinator = TorLockCoordinator()
    let deviceStore = RemoteDeviceStore()
    let scheduleStore = RemoteScheduleStore()
    let updateChecker = AppUpdateChecker()
    let protection = ProtectionController()
    private let inbox = ControlInbox()
    private var inboxTimer: Timer?
    private var protectionTimer: Timer?
    private var systemPoweringOff = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.set(["zh-Hans"], forKey: "AppleLanguages")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MenuLocalizer.apply()
        coordinator.restore()
        #if !APP_STORE
        appBlockCoordinator.restore()
        #endif
        if features.torBlocking {
            torCoordinator.restore()
        } else {
            #if !APP_STORE
            TorFeatureMigration.disable()
            #endif
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.systemPoweringOff = true }
        }
        Task {
            do {
                try await SystemLoginItemRegistrar().prepareOnLaunch()
                guardianWarning = nil
            } catch {
                guardianWarning = MacLockL10n.format(
                    "MacLock could not prepare its background helper. Keep MacLock open during a timer. %@",
                    error.localizedDescription
                )
            }
            GuardianFallback.ensureRunning()
        }
        GuardianFallback.ensureRunning()
        inbox.processPending(mac: coordinator, tor: torCoordinator, torEnabled: features.torBlocking)
        inboxTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.inbox.processPending(
                    mac: self.coordinator, tor: self.torCoordinator,
                    torEnabled: self.features.torBlocking
                )
            }
        }
        updateChecker.check(userInitiated: false)
        syncProtection()
        protectionTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.syncProtection()
                self?.coordinator.refreshAccessibilityPermission()
            }
        }
        DispatchQueue.main.async {
            MenuLocalizer.apply()
        }
    }

    private func syncProtection() {
        protection.sync(
            macDeadline: coordinator.deadline,
            macPending: coordinator.isPending,
            appDeadline: appBlockCoordinator.deadline,
            appUntilStart: appBlockCoordinator.untilStart,
            torDeadline: torCoordinator.deadline
        )
        updateChecker.lockInProgress = ProtectionPolicy.enforcementDeadline(
            macDeadline: coordinator.deadline,
            macPending: coordinator.isPending,
            appDeadline: appBlockCoordinator.deadline,
            appUntilStart: appBlockCoordinator.untilStart,
            torDeadline: torCoordinator.deadline
        ) != nil
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        MenuLocalizer.apply()
        coordinator.refreshAccessibilityPermission()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let committed = hasCommittedDeadline()
        guard TerminationPolicy.shouldAllowQuit(
            hasCommittedDeadline: committed,
            systemPoweringOff: systemPoweringOff
        ) else {
            presentQuitBlockedAlert()
            return .terminateCancel
        }
        return .terminateNow
    }

    private func hasCommittedDeadline(now: Date = Date()) -> Bool {
        if let deadline = coordinator.deadline, deadline > now { return true }
        if let deadline = appBlockCoordinator.deadline, deadline > now { return true }
        if features.torBlocking, let deadline = torCoordinator.deadline, deadline > now { return true }
        return AppBlockRuntimePolicy.shouldKeepAlive(state: AppBlockRuntimeStore.load(), now: now)
    }

    private func presentQuitBlockedAlert() {
        let alert = NSAlert()
        alert.messageText = MacLockL10n.text("A block is in progress. MacLock cannot quit until the timer ends.")
        alert.informativeText = MacLockL10n.text(
            "Selected apps stay blocked until the end time, even if this window is closed."
        )
        alert.alertStyle = .warning
        alert.addButton(withTitle: MacLockL10n.text("OK"))
        alert.runModal()
    }
}

@MainActor
enum MenuLocalizer {
    private static let titles = [
        "About MacLock",
        "Services",
        "Hide MacLock",
        "Hide Others",
        "Show All",
        "Quit MacLock",
        "File",
        "Close",
        "Close Window",
        "Edit",
        "Undo",
        "Redo",
        "Cut",
        "Copy",
        "Paste",
        "Paste and Match Style",
        "Delete",
        "Select All",
        "Window",
        "Minimize",
        "Zoom",
        "Bring All to Front",
        "Help",
        "View",
        "Check for Updates",
    ]

    static func apply() {
        guard let menu = NSApplication.shared.mainMenu else { return }
        localize(menu)
    }

    private static func localize(_ menu: NSMenu) {
        for item in menu.items {
            if titles.contains(item.title) {
                item.title = MacLockL10n.text(item.title)
            } else if item.title.hasPrefix("About ") {
                item.title = MacLockL10n.text("About MacLock")
            } else if item.title.hasPrefix("Hide ") && item.title != "Hide Others" {
                item.title = MacLockL10n.text("Hide MacLock")
            } else if item.title.hasPrefix("Quit ") {
                item.title = MacLockL10n.text("Quit MacLock")
            }
            if let submenu = item.submenu {
                if titles.contains(submenu.title) {
                    submenu.title = MacLockL10n.text(submenu.title)
                }
                localize(submenu)
            }
        }
    }
}
