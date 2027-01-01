import MacLockCore
import SwiftUI

struct DevicesSettingsView: View {
    @ObservedObject var store: RemoteDeviceStore
    @ObservedObject var scheduleStore: RemoteScheduleStore
    @Environment(\.dismiss) private var dismiss
    @State private var editingID: UUID?
    @State private var name = ""
    @State private var host = ""
    @State private var username = ""
    @State private var error: String?
    @State private var connectionResults: [UUID: String] = [:]

    private var protectedScheduleIDs: Set<UUID> {
        Set(scheduleStore.active().map(\.deviceID))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(MacLockL10n.text("Devices")).font(.title2.weight(.semibold))
                Spacer()
                Button(MacLockL10n.text("Done")) { dismiss() }
            }

            Text(
                MacLockL10n.text(
                    "Add Macs that have MacLock installed. SSH must work without a password prompt, and the account must be signed in on that Mac."
                )
            )
            .font(.callout)
            .foregroundStyle(.secondary)

            ForEach(store.devices) { device in
                HStack {
                    VStack(alignment: .leading) {
                        Text(device.name).fontWeight(.medium)
                        Text("\(device.username)@\(device.host)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(MacLockL10n.text("Test")) { test(device) }
                    Button(MacLockL10n.text("Edit")) { edit(device) }
                        .disabled(protectedScheduleIDs.contains(device.id))
                    Button(MacLockL10n.text("Remove"), role: .destructive) {
                        if !protectedScheduleIDs.contains(device.id) { store.remove(device.id) }
                    }
                    .disabled(protectedScheduleIDs.contains(device.id))
                }
                if protectedScheduleIDs.contains(device.id) {
                    Text(MacLockL10n.text("Cancel its scheduled lock before editing or removing this device."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let result = connectionResults[device.id] {
                    Text(result).font(.caption).foregroundStyle(.secondary)
                }
            }

            Divider()
            Text(MacLockL10n.text(editingID == nil ? "Add a Mac" : "Edit Mac")).font(.headline)
            TextField(MacLockL10n.text("Name, such as MacBook Pro"), text: $name)
            TextField(MacLockL10n.text("Tailscale hostname"), text: $host)
            TextField(MacLockL10n.text("SSH username"), text: $username)
            if let error {
                Text(error).foregroundStyle(.orange).font(.callout)
            }
            HStack {
                Button(MacLockL10n.text(editingID == nil ? "Add device" : "Save changes")) { save() }
                    .buttonStyle(.borderedProminent)
                if editingID != nil {
                    Button(MacLockL10n.text("Cancel edit")) { clear() }
                }
            }
            Spacer()
        }
        .textFieldStyle(.roundedBorder)
        .padding(24)
        .frame(width: 480, height: 420)
        .environment(\.locale, MacLockL10n.locale)
    }

    private func edit(_ device: RemoteDevice) {
        guard !protectedScheduleIDs.contains(device.id) else { return }
        editingID = device.id
        name = device.name
        host = device.host
        username = device.username
        error = nil
    }

    private func save() {
        do {
            if let editingID, protectedScheduleIDs.contains(editingID) {
                error = MacLockL10n.text("Cancel its scheduled lock before changing this device.")
                return
            }
            let device = try RemoteDevice(
                id: editingID ?? UUID(), name: name, host: host, username: username
            )
            store.upsert(device)
            clear()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func clear() {
        editingID = nil
        name = ""
        host = ""
        username = ""
        error = nil
    }

    private func test(_ device: RemoteDevice) {
        connectionResults[device.id] = MacLockL10n.text("Checking…")
        Task {
            do {
                let response = try await RemoteControlTransport.send(
                    ControlRequest(operation: .status), to: device
                )
                scheduleStore.reconcile(response, for: device.id)
                connectionResults[device.id] =
                    response.accepted
                    ? MacLockL10n.text("MacLock answered from this account.")
                    : MacLockL10n.displayMessage(response.message)
            } catch {
                connectionResults[device.id] = MacLockL10n.displayMessage(error.localizedDescription)
            }
        }
    }
}
