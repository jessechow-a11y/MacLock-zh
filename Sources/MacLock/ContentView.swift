import AppKit
import MacLockCore
import SwiftUI

struct ContentView: View {
    @ObservedObject var coordinator: LockCoordinator
    @ObservedObject var appBlockCoordinator: AppBlockCoordinator
    @ObservedObject var torCoordinator: TorLockCoordinator
    let features: FeatureConfiguration
    @ObservedObject var deviceStore: RemoteDeviceStore
    @ObservedObject var scheduleStore: RemoteScheduleStore
    @ObservedObject var updateChecker: AppUpdateChecker

    @State private var showingDevices = false
    @State private var lockMode = 0
    @State private var showingAppConfirmation = false
    @State private var pendingAppDuration: TimeInterval?
    @State private var pendingAppSchedule: (selectedAt: Date, start: Date)?
    @State private var lockThisMac = true
    @State private var macDeviceIDs: Set<UUID> = []
    @State private var blockTorHere = true
    @State private var torDeviceIDs: Set<UUID> = []
    @State private var knownDeviceIDs: Set<UUID> = []
    @State private var isSubmitting = false
    @AppStorage("lastMultiMacResult") private var lastMultiMacResult = ""

    @State private var macDuration = LockTimeFields(totalMinutes: 15)
    @State private var macDelay = LockTimeFields(totalMinutes: 45)
    @State private var editingMacSchedule = false
    @State private var editingRemoteID: UUID?
    @State private var initialMacDelay: LockTimeFields?
    @State private var torDaysText = "0"
    @State private var torHoursText = "0"
    @State private var torMinutesText = "15"
    @State private var showingMacConfirmation = false
    @State private var showingMacScheduleConfirmation = false
    @State private var showingTorConfirmation = false
    @State private var pendingMacSelectionDate: Date?
    @State private var pendingMacDeadline: Date?
    @State private var pendingMacDuration: TimeInterval?
    @State private var pendingMacStart: Date?
    @State private var pendingTorSelectionDate: Date?
    @State private var pendingTorDeadline: Date?
    @State private var pendingTorDuration: TimeInterval?
    @State private var startError: String?

    private let macPresets = [15, 30, 60, 120, 240, 480, 720]
    private let torPresets: [(String, TimeInterval)] = [
        ("15 minutes", 15 * 60),
        ("1 hour", 60 * 60),
        ("1 day", 24 * 60 * 60),
        ("7 days", 7 * 24 * 60 * 60),
        ("30 days", 30 * 24 * 60 * 60),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                #if !APP_STORE
                LockModePicker(selection: $lockMode)
                    .onAppear {
                        if appBlockCoordinator.isActive { lockMode = 1 }
                    }
                    .onChange(of: appBlockCoordinator.isActive) { _, active in
                        if active { lockMode = 1 }
                    }
                #endif
                #if APP_STORE
                macSection
                #else
                if lockMode == 0 {
                    macSection
                } else {
                    appSection
                    BlockedApplicationsView(coordinator: appBlockCoordinator, addApplication: chooseApplication)
                }
                #endif
                if !scheduleStore.active().isEmpty {
                    remoteScheduleCard
                }
                if features.torBlocking { torSection }

                if !lastMultiMacResult.isEmpty {
                    Text(lastMultiMacResult)
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if let message = startError ?? coordinator.errorMessage ?? torCoordinator.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }

                if let status = updateChecker.statusMessage {
                    Text(status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                if lockInProgress {
                    Text(MacLockL10n.text("A lock is in progress. Updates, uninstalling, and resetting are unavailable until the timer ends."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(
                    MacLockL10n.text(
                        "MacLock is a self-boundary, not a security boundary. Safe Mode, another administrator account, or removing the app can bypass it."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(28)
        }
        .frame(width: 560, height: 760)
        .environment(\.locale, MacLockL10n.locale)
        .onAppear {
            coordinator.refreshAccessibilityPermission()
            syncDeviceSelection()
        }
        .onChange(of: deviceStore.devices) { _, _ in syncDeviceSelection() }
        .sheet(isPresented: $showingDevices) {
            DevicesSettingsView(
                store: deviceStore,
                scheduleStore: scheduleStore
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            coordinator.refreshAccessibilityPermission()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            coordinator.refreshAccessibilityPermission()
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            coordinator.refreshAccessibilityPermission()
        }
        .alert(MacLockL10n.text("Lock selected Macs?"), isPresented: $showingMacConfirmation) {
            Button(MacLockL10n.text("Cancel"), role: .cancel) {}
            Button(MacLockL10n.text("Lock"), role: .destructive) {
                startMacLock(until: pendingMacDeadline ?? Date())
            }
        } message: {
            let deadline = pendingMacDeadline ?? Date()
            Text(
                MacLockL10n.format(
                    "Selected Macs will lock until %@. Background work will continue. After locking starts, you cannot end it early in MacLock.",
                    MacLockL10n.dateTime(deadline)
                )
            )
        }
        .alert(MacLockL10n.text("Schedule selected Macs?"), isPresented: $showingMacScheduleConfirmation) {
            Button(MacLockL10n.text("Cancel"), role: .cancel) {}
            Button(MacLockL10n.text("Schedule"), role: .destructive) {
                scheduleMacLock()
            }
        } message: {
            let start = pendingMacStart ?? Date()
            let end = pendingMacDeadline ?? Date()
            let editNotice =
                start.timeIntervalSince(Date()) <= LockCoordinator.editFreezeWindow
                ? MacLockL10n.text(
                    "This schedule cannot be changed or cancelled after confirmation. The lock will start automatically at the chosen time, and once it starts you cannot end it early in MacLock."
                )
                : MacLockL10n.text(
                    "You can change or cancel this schedule until 30 minutes before it starts. After the lock starts, you cannot end it early in MacLock."
                )
            Text(
                MacLockL10n.format(
                    "Selected Macs will lock at %@ until %@. %@",
                    MacLockL10n.dateTime(start),
                    MacLockL10n.dateTime(end),
                    editNotice
                )
            )
        }
        .alert(MacLockL10n.text("Block Tor access?"), isPresented: $showingTorConfirmation) {
            Button(MacLockL10n.text("Cancel"), role: .cancel) {}
            Button(MacLockL10n.text("Block Tor"), role: .destructive) {
                startTorLock(until: pendingTorDeadline ?? Date())
            }
        } message: {
            let deadline = pendingTorDeadline ?? Date()
            Text(
                MacLockL10n.format(
                    "Tor will be blocked on selected Macs until %@. This cannot be cancelled in MacLock.",
                    MacLockL10n.dateTime(deadline)
                )
            )
        }
        .alert(MacLockL10n.text("Block selected apps?"), isPresented: $showingAppConfirmation) {
            Button(MacLockL10n.text("Cancel"), role: .cancel) {}
            Button(
                MacLockL10n.text(pendingAppSchedule == nil ? "Block Apps" : "Schedule Block"),
                role: .destructive
            ) {
                guard let duration = pendingAppDuration else { return }
                do {
                    if let schedule = pendingAppSchedule {
                        try appBlockCoordinator.schedule(
                            startAt: schedule.start, duration: duration, selectedAt: schedule.selectedAt
                        )
                    } else {
                        try appBlockCoordinator.start(duration: duration)
                    }
                }
                catch { startError = error.localizedDescription }
                pendingAppDuration = nil
                pendingAppSchedule = nil
            }
        } message: {
            Text(
                MacLockL10n.format(
                    "Selected apps will close from %@ until %@. Save work first. Once the block starts, it cannot be cancelled or ended early in MacLock.",
                    MacLockL10n.dateTime(pendingAppSchedule?.start ?? Date()),
                    MacLockL10n.dateTime((pendingAppSchedule?.start ?? Date()).addingTimeInterval(pendingAppDuration ?? 0))
                )
            )
        }
    }

    #if !APP_STORE
    private var appSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                if appBlockCoordinator.isActive {
                    if let start = appBlockCoordinator.scheduledStart,
                       appBlockCoordinator.untilStart > 0 {
                        Text(MacLockL10n.format("App block starts %@", MacLockL10n.dateTime(start)))
                        if let end = appBlockCoordinator.deadline {
                            Text(MacLockL10n.format("Ends %@", MacLockL10n.dateTime(end)))
                        }
                        Button(MacLockL10n.text("Cancel scheduled block")) {
                            do { try appBlockCoordinator.cancelSchedule() }
                            catch { startError = error.localizedDescription }
                        }
                    } else {
                        activeLock(
                            title: MacLockL10n.text("App block active"),
                            remaining: appBlockCoordinator.remaining,
                            deadline: appBlockCoordinator.deadline,
                            color: .orange,
                            showsDays: false
                        )
                    }
                }
                if let message = appBlockCoordinator.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                if !appBlockCoordinator.isActive {
                    HStack(spacing: 8) {
                        ForEach(macPresets, id: \.self) { minutes in
                            Button(presetLabel(minutes)) { setMacDuration(minutes) }
                                .buttonStyle(.bordered)
                        }
                    }
                    durationFields($macDuration)
                    deadlineRow(
                        label: MacLockL10n.text("Block ends"),
                        date: selectedMacDuration.map { Date().addingTimeInterval($0) },
                        invalidText: MacLockL10n.format("Enter 1 minute to %d days", LockDeadline.maximumDays)
                    )
                    Button(MacLockL10n.text("Block Selected Apps Now")) {
                        pendingAppDuration = selectedMacDuration
                        pendingAppSchedule = nil
                        startError = nil
                        showingAppConfirmation = true
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(appBlockCoordinator.selection.isEmpty || selectedMacDuration == nil)
                    Divider()
                    Text(MacLockL10n.text("Or lock after a delay")).font(.headline)
                    durationFields($macDelay)
                    deadlineRow(
                        label: MacLockL10n.text("Block starts"),
                        date: selectedMacDelay.map { Date().addingTimeInterval($0) },
                        invalidText: MacLockL10n.format("Enter 1 minute to %d days", LockDeadline.maximumDays)
                    )
                    Button(MacLockL10n.text("Schedule Selected Apps")) {
                        guard let delay = selectedMacDelay else { return }
                        let selectedAt = Date()
                        pendingAppSchedule = (selectedAt, selectedAt.addingTimeInterval(delay))
                        pendingAppDuration = selectedMacDuration
                        startError = nil
                        showingAppConfirmation = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(appBlockCoordinator.selection.isEmpty || selectedMacDuration == nil
                        || selectedMacDelay == nil)
                }
            }
            .padding(8)
        }
    }

    private func chooseApplication() {
        let panel = NSOpenPanel()
        panel.message = MacLockL10n.text(
            "If a selected-app lock is running when you add an app, MacLock will close it immediately. Save your work first."
        )
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            do { try appBlockCoordinator.addApplication(at: url) }
            catch { startError = error.localizedDescription }
        }
    }
    #endif

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if let icon = NSApplication.shared.applicationIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 34, height: 34)
                        .accessibilityHidden(true)
                }
                Text("MacLock")
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                Spacer()
                Button(MacLockL10n.text("Check for Updates")) {
                    updateChecker.check(userInitiated: true)
                }
                .disabled(lockInProgress)
                Button(MacLockL10n.text("Devices…")) { showingDevices = true }
                    .accessibilityIdentifier("devicesSettingsButton")
            }
            Text(MacLockL10n.text("Put deliberate distance between you and a distraction."))
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }

    private var macSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                if coordinator.isActive {
                    if coordinator.isPending {
                        scheduledMacLock
                    } else {
                        activeLock(
                            title: MacLockL10n.text("Mac lock active"),
                            remaining: coordinator.remaining,
                            deadline: coordinator.deadline,
                            color: .red,
                            showsDays: false
                        )
                    }
                }
                HStack(spacing: 8) {
                    ForEach(macPresets, id: \.self) { minutes in
                        Button(presetLabel(minutes)) {
                            setMacDuration(minutes)
                        }
                        .buttonStyle(.bordered)
                        .tint(selectedMacDuration == TimeInterval(minutes * 60) ? .accentColor : .secondary)
                    }
                }

                durationFields($macDuration)

                deadlineRow(
                    label: MacLockL10n.text("Unlocks"),
                    date: selectedMacDuration.map { Date().addingTimeInterval($0) },
                    invalidText: MacLockL10n.format("Enter 1 minute to %d days", LockDeadline.maximumDays)
                )

                if !coordinator.hasAccessibilityPermission {
                    permissionStatus
                }

                DeviceTargetsView(
                    title: MacLockL10n.text("Lock on"),
                    devices: deviceStore.devices,
                    thisMac: $lockThisMac,
                    selectedIDs: $macDeviceIDs
                )

                Button {
                    guard let duration = selectedMacDuration else { return }
                    startError = nil
                    let selectedAt = Date()
                    pendingMacSelectionDate = selectedAt
                    pendingMacDeadline = selectedAt.addingTimeInterval(duration)
                    pendingMacDuration = duration
                    showingMacConfirmation = true
                } label: {
                    Label(MacLockL10n.text("Lock Mac Now"), systemImage: "lock.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(
                    isSubmitting || (lockThisMac && !coordinator.hasAccessibilityPermission)
                        || selectedMacDuration == nil || !hasMacTargets)

                Divider()
                Text(MacLockL10n.text("Or lock after a delay"))
                    .font(.headline)
                durationFields($macDelay)
                deadlineRow(
                    label: MacLockL10n.text("Locks"),
                    date: selectedMacDelay.map { Date().addingTimeInterval($0) },
                    invalidText: MacLockL10n.format("Enter 1 minute to %d days", LockDeadline.maximumDays)
                )
                Button {
                    prepareMacSchedule()
                } label: {
                    Label(MacLockL10n.text("Schedule Mac Lock"), systemImage: "clock.badge.checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(
                    isSubmitting || (lockThisMac && !coordinator.hasAccessibilityPermission)
                        || selectedMacDuration == nil || selectedMacDelay == nil || !hasMacTargets)
            }
            .padding(8)
        }
    }

    private var scheduledMacLock: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(MacLockL10n.text("Mac lock scheduled"), systemImage: "clock.fill")
                .font(.title2.weight(.semibold))
            Text(MacLockL10n.format("Starts in %@", remainingLabel(coordinator.untilStart, showsDays: false)))
                .font(.system(size: 32, weight: .medium, design: .rounded))
                .monospacedDigit()
            if let start = coordinator.scheduledStart, let end = coordinator.deadline {
                Text(
                    MacLockL10n.format(
                        "Starts %@ · Ends %@",
                        MacLockL10n.dateTime(start),
                        MacLockL10n.dateTime(end)
                    )
                )
                .foregroundStyle(.secondary)
                Text(
                    MacLockL10n.format(
                        "Changes close %@.",
                        MacLockL10n.dateTime(start.addingTimeInterval(-LockCoordinator.editFreezeWindow))
                    )
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            if coordinator.canEditSchedule() {
                if editingMacSchedule {
                    Text(MacLockL10n.text("Lock duration"))
                    durationFields($macDuration)
                    Text(MacLockL10n.text("Delay from now"))
                    durationFields($macDelay)
                    Button(MacLockL10n.text("Update schedule")) { prepareMacSchedule() }
                        .disabled(selectedMacDuration == nil || selectedMacDelay == nil)
                } else {
                    Button(MacLockL10n.text("Edit schedule")) { beginEditingMacSchedule() }
                }
                Button(MacLockL10n.text("Cancel schedule"), role: .destructive) {
                    cancelMacSchedule()
                }
            } else {
                Text(
                    MacLockL10n.text(
                        "This schedule can no longer be changed or cancelled in MacLock. The lock will start automatically, and once it starts you cannot end it early."
                    )
                )
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private var remoteScheduleCard: some View {
        GroupBox(MacLockL10n.text("Last confirmed remote schedules")) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(scheduleStore.active()) { schedule in
                    if let device = deviceStore.devices.first(where: { $0.id == schedule.deviceID }) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(device.name).fontWeight(.medium)
                            Text(
                                MacLockL10n.format(
                                    "Starts %@ · Ends %@",
                                    MacLockL10n.dateTime(schedule.start),
                                    MacLockL10n.dateTime(schedule.end)
                                )
                            )
                            .font(.callout)
                            if editingRemoteID == schedule.deviceID {
                                Text(MacLockL10n.text("Lock duration"))
                                durationFields($macDuration)
                                Text(MacLockL10n.text("Delay from now"))
                                durationFields($macDelay)
                                Button(MacLockL10n.text("Update schedule")) { prepareMacSchedule() }
                                    .disabled(selectedMacDuration == nil || selectedMacDelay == nil || isSubmitting)
                            } else if schedule.start.timeIntervalSinceNow > LockCoordinator.editFreezeWindow {
                                Button(MacLockL10n.text("Edit")) { beginEditingRemoteSchedule(schedule) }
                            }
                            Button(MacLockL10n.text("Cancel schedule"), role: .destructive) {
                                cancelRemoteSchedule(schedule)
                            }
                            .disabled(
                                isSubmitting
                                    || schedule.start.timeIntervalSinceNow <= LockCoordinator.editFreezeWindow)
                        }
                        Divider()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var torSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                if torCoordinator.isActive {
                    activeLock(
                        title: MacLockL10n.text("Tor block active"),
                        remaining: torCoordinator.remaining,
                        deadline: torCoordinator.deadline,
                        color: .purple,
                        showsDays: true
                    )
                    Text(
                        MacLockL10n.text(
                            "Tor Browser and processes named tor or arti are stopped continuously. Brave remains usable, but its Tor mode is disabled."
                        )
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    ForEach(torPresets, id: \.0) { preset in
                        Button(MacLockL10n.text(preset.0)) {
                            setTorDuration(preset.1)
                        }
                        .buttonStyle(.bordered)
                        .tint(selectedTorDuration == preset.1 ? .accentColor : .secondary)
                    }
                }

                durationFields(days: $torDaysText, hours: $torHoursText, minutes: $torMinutesText)

                deadlineRow(
                    label: MacLockL10n.text("Block ends"),
                    date: selectedTorDuration.map { Date().addingTimeInterval($0) },
                    invalidText: MacLockL10n.text("Enter 1 minute to 999 days")
                )

                DeviceTargetsView(
                    title: MacLockL10n.text("Block Tor on"),
                    devices: deviceStore.devices,
                    thisMac: $blockTorHere,
                    selectedIDs: $torDeviceIDs
                )

                Button {
                    guard let duration = selectedTorDuration else { return }
                    startError = nil
                    let selectedAt = Date()
                    pendingTorSelectionDate = selectedAt
                    pendingTorDeadline = selectedAt.addingTimeInterval(duration)
                    pendingTorDuration = duration
                    showingTorConfirmation = true
                } label: {
                    Label(MacLockL10n.text("Block Tor Now"), systemImage: "network.slash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .controlSize(.large)
                .disabled(isSubmitting || selectedTorDuration == nil || !hasTorTargets)

                Text(
                    MacLockL10n.text(
                        "This affects Tor independently of the Mac lock. Once started, MacLock provides no cancel or shorten control."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(8)
        } label: {
            Label(MacLockL10n.text("Tor access"), systemImage: "network.slash")
                .font(.headline)
        }
    }

    private var permissionStatus: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised.circle.fill")
                .foregroundStyle(.orange)
            Text(MacLockL10n.text("Accessibility permission is required"))
                .font(.callout)
            Spacer()
            Button(MacLockL10n.text("Grant Access")) {
                coordinator.requestAccessibilityPermission()
            }
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
    }

    private func durationFields(_ fields: Binding<LockTimeFields>) -> some View {
        durationFields(days: fields.days, hours: fields.hours, minutes: fields.minutes)
    }

    private func durationFields(
        days: Binding<String>,
        hours: Binding<String>,
        minutes: Binding<String>
    ) -> some View {
        HStack(spacing: 8) {
            Text(MacLockL10n.text("Custom"))
            Spacer()
            durationField(MacLockL10n.text("Days"), text: days, suffix: MacLockL10n.text("days"))
            durationField(MacLockL10n.text("Hours"), text: hours, suffix: MacLockL10n.text("hours"))
            durationField(MacLockL10n.text("Minutes"), text: minutes, suffix: MacLockL10n.text("min"))
        }
    }

    private func durationField(_ label: String, text: Binding<String>, suffix: String) -> some View {
        HStack(spacing: 5) {
            TextField("0", text: text)
                .frame(width: 48)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel(label)
            Text(suffix)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func deadlineRow(label: String, date: Date?, invalidText: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            if let date {
                Text(MacLockL10n.dateTime(date))
                    .monospacedDigit()
            } else {
                Text(invalidText)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func activeLock(
        title: String,
        remaining: TimeInterval,
        deadline: Date?,
        color: Color,
        showsDays: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: "lock.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(color)
            Text(remainingLabel(remaining, showsDays: showsDays))
                .font(.system(size: 32, weight: .medium, design: .rounded))
                .monospacedDigit()
            if let deadline {
                Text(MacLockL10n.format("Ends %@", MacLockL10n.dateTime(deadline)))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }

    private var lockInProgress: Bool {
        ProtectionPolicy.enforcementDeadline(
            macDeadline: coordinator.deadline,
            macPending: coordinator.isPending,
            appDeadline: appBlockCoordinator.deadline,
            appUntilStart: appBlockCoordinator.untilStart,
            torDeadline: torCoordinator.deadline
        ) != nil
    }

    private var selectedMacDuration: TimeInterval? { macDuration.duration }

    private var hasMacTargets: Bool { lockThisMac || !macDeviceIDs.isEmpty }
    private var hasTorTargets: Bool { blockTorHere || !torDeviceIDs.isEmpty }

    private func syncDeviceSelection() {
        let current = Set(deviceStore.devices.map(\.id))
        torDeviceIDs.formUnion(current.subtracting(knownDeviceIDs))
        torDeviceIDs.formIntersection(current)
        macDeviceIDs.formIntersection(current)
        knownDeviceIDs = current
    }

    private func resetTargetDefaults() {
        lockThisMac = true
        macDeviceIDs = []
        blockTorHere = true
        torDeviceIDs = Set(deviceStore.devices.map(\.id))
    }

    private func verified(_ response: ControlResponse, for request: ControlRequest) -> Bool {
        guard response.accepted else { return false }
        switch request.operation {
        case .lockMac:
            return response.macStart == nil
                && (response.macEnd ?? .distantPast) >= (request.endAt ?? .distantFuture)
        case .scheduleMac:
            return response.macStart == request.startAt && response.macEnd == request.endAt
        case .cancelMacSchedule: return response.macStart == nil && response.macEnd == nil
        case .blockTor: return (response.torEnd ?? .distantPast) >= (request.endAt ?? .distantFuture)
        case .status: return true
        }
    }

    private func dispatch(
        _ request: ControlRequest,
        locally: Bool,
        to deviceIDs: Set<UUID>
    ) async {
        isSubmitting = true
        defer { isSubmitting = false }
        var results: [String] = []
        for device in deviceStore.devices where deviceIDs.contains(device.id) {
            do {
                let response = try await RemoteControlTransport.send(request, to: device)
                scheduleStore.reconcile(response, for: device.id)
                if verified(response, for: request) {
                    let suffix = response.message == "Accepted"
                        ? ""
                        : " (\(MacLockL10n.displayMessage(response.message)))"
                    results.append(MacLockL10n.format("%@: accepted%@", device.name, suffix))
                } else {
                    let detail = response.accepted ? "deadline mismatch" : response.message
                    results.append(
                        MacLockL10n.format("%@: %@", device.name, MacLockL10n.displayMessage(detail))
                    )
                }
            } catch {
                results.append(
                    MacLockL10n.format("%@: %@", device.name, MacLockL10n.displayMessage(error.localizedDescription))
                )
            }
        }
        lastMultiMacResult = results.joined(separator: "\n")
        if locally {
            let response = ControlRequestHandler.handle(
                request, mac: coordinator, tor: torCoordinator,
                torEnabled: features.torBlocking
            )
            results.append(
                verified(response, for: request)
                    ? MacLockL10n.text("This Mac: accepted")
                    : MacLockL10n.format("This Mac: %@", MacLockL10n.displayMessage(response.message))
            )
        }
        lastMultiMacResult = results.joined(separator: "\n")
    }

    private var selectedMacDelay: TimeInterval? { macDelay.duration }

    private var selectedTorDuration: TimeInterval? {
        guard
            let days = Int(torDaysText.trimmingCharacters(in: .whitespaces)),
            let hours = Int(torHoursText.trimmingCharacters(in: .whitespaces)),
            let minutes = Int(torMinutesText.trimmingCharacters(in: .whitespaces)),
            (0...999).contains(days),
            (0...23).contains(hours),
            (0...59).contains(minutes)
        else { return nil }

        let duration = TimeInterval(days * 86_400 + hours * 3_600 + minutes * 60)
        return (TorLockDeadline.minimumDuration...TorLockDeadline.maximumDuration).contains(duration)
            ? duration
            : nil
    }

    private func startMacLock(until deadline: Date) {
        let request = ControlRequest(
            operation: .lockMac,
            issuedAt: Date(),
            selectedAt: pendingMacSelectionDate,
            endAt: deadline
        )
        let local = lockThisMac
        let ids = macDeviceIDs
        Task {
            await dispatch(request, locally: local, to: ids)
            pendingMacSelectionDate = nil
            pendingMacDeadline = nil
            pendingMacDuration = nil
            resetTargetDefaults()
        }
    }

    private func prepareMacSchedule() {
        guard let duration = selectedMacDuration, let delay = selectedMacDelay else { return }
        startError = nil
        let selectedAt = Date()
        let delayWasUnchanged =
            (editingMacSchedule || editingRemoteID != nil)
            && macDelay == initialMacDelay
        let start =
            delayWasUnchanged
            ? (editingRemoteID.flatMap { scheduleStore.schedule(for: $0)?.start }
                ?? coordinator.scheduledStart
                ?? selectedAt.addingTimeInterval(delay))
            : selectedAt.addingTimeInterval(delay)
        pendingMacSelectionDate = selectedAt
        pendingMacStart = start
        pendingMacDeadline = start.addingTimeInterval(duration)
        pendingMacDuration = duration
        showingMacScheduleConfirmation = true
    }

    private func scheduleMacLock() {
        guard let start = pendingMacStart, let duration = pendingMacDuration else { return }
        let request = ControlRequest(
            operation: .scheduleMac, issuedAt: Date(), selectedAt: pendingMacSelectionDate,
            startAt: start, endAt: start.addingTimeInterval(duration)
        )
        let local = editingMacSchedule ? true : (editingRemoteID == nil && lockThisMac)
        let ids: Set<UUID> = editingRemoteID.map { [$0] } ?? (editingMacSchedule ? [] : macDeviceIDs)
        Task {
            await dispatch(request, locally: local, to: ids)
            editingMacSchedule = false
            editingRemoteID = nil
            pendingMacSelectionDate = nil
            pendingMacStart = nil
            pendingMacDeadline = nil
            pendingMacDuration = nil
            resetTargetDefaults()
        }
    }

    private func cancelMacSchedule() {
        let request = ControlRequest(operation: .cancelMacSchedule, issuedAt: Date())
        Task {
            await dispatch(request, locally: true, to: [])
            editingMacSchedule = false
        }
    }

    private func cancelRemoteSchedule(_ schedule: RemoteSchedule) {
        let request = ControlRequest(operation: .cancelMacSchedule, issuedAt: Date())
        Task {
            await dispatch(request, locally: false, to: [schedule.deviceID])
            editingRemoteID = nil
        }
    }

    private func beginEditingRemoteSchedule(_ schedule: RemoteSchedule) {
        let delayMinutes = max(1, Int((schedule.start.timeIntervalSinceNow / 60).rounded(.up)))
        let durationMinutes = Int(schedule.end.timeIntervalSince(schedule.start) / 60)
        macDelay = LockTimeFields(totalMinutes: delayMinutes)
        initialMacDelay = macDelay
        setMacDuration(durationMinutes)
        editingRemoteID = schedule.deviceID
        editingMacSchedule = false
    }

    private func beginEditingMacSchedule() {
        guard let start = coordinator.scheduledStart, let end = coordinator.deadline else { return }
        let delayMinutes = max(1, Int((start.timeIntervalSince(Date()) / 60).rounded(.up)))
        let durationMinutes = Int(end.timeIntervalSince(start) / 60)
        macDelay = LockTimeFields(totalMinutes: delayMinutes)
        initialMacDelay = macDelay
        setMacDuration(durationMinutes)
        editingMacSchedule = true
        editingRemoteID = nil
    }

    private func startTorLock(until deadline: Date) {
        let request = ControlRequest(
            operation: .blockTor,
            issuedAt: Date(),
            selectedAt: pendingTorSelectionDate,
            endAt: deadline
        )
        let local = blockTorHere
        let ids = torDeviceIDs
        Task {
            await dispatch(request, locally: local, to: ids)
            pendingTorSelectionDate = nil
            pendingTorDeadline = nil
            pendingTorDuration = nil
            resetTargetDefaults()
        }
    }

    private func setMacDuration(_ totalMinutes: Int) {
        macDuration = LockTimeFields(totalMinutes: totalMinutes)
    }

    private func setTorDuration(_ duration: TimeInterval) {
        let totalMinutes = Int(duration / 60)
        torDaysText = String(totalMinutes / 1_440)
        torHoursText = String((totalMinutes % 1_440) / 60)
        torMinutesText = String(totalMinutes % 60)
    }

    private func presetLabel(_ minutes: Int) -> String {
        if minutes < 60 {
            return MacLockL10n.format("%d minutes", minutes)
        }
        return MacLockL10n.format("%d hours", minutes / 60)
    }

    private func remainingLabel(_ remaining: TimeInterval, showsDays: Bool) -> String {
        let totalSeconds = max(0, Int(remaining.rounded(.up)))
        let days = totalSeconds / 86_400
        let hours = (totalSeconds % 86_400) / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let seconds = totalSeconds % 60
        if showsDays || days > 0 {
            if days == 1 {
                return MacLockL10n.format("%d day %02d hours %02d minutes %02d seconds", days, hours, minutes, seconds)
            }
            return MacLockL10n.format("%d days %02d hours %02d minutes %02d seconds", days, hours, minutes, seconds)
        }
        return MacLockL10n.format("%02d hours %02d minutes %02d seconds", hours, minutes, seconds)
    }
}
