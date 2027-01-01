import AppKit
import MacLockCore
import SwiftUI

#if !APP_STORE
struct BlockedApplicationsView: View {
    @ObservedObject var coordinator: AppBlockCoordinator
    let addApplication: () -> Void

    @State private var showingDeferredRemoval = false

    var body: some View {
        let activeIDs = Set(coordinator.activeApps.map(\.id))
        let savedIDs = Set(coordinator.selection.map(\.id))
        let apps = coordinator.activeApps + coordinator.selection.filter { !activeIDs.contains($0.id) }

        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                if apps.isEmpty {
                    Text(MacLockL10n.text("No applications selected"))
                        .foregroundStyle(.secondary)
                } else {
                    Table(apps) {
                        TableColumn(MacLockL10n.text("Application")) { app in
                            BlockedApplicationLabel(
                                app: app,
                                isForFutureLocks: coordinator.isActive && !activeIDs.contains(app.id)
                            )
                        }
                        TableColumn(MacLockL10n.text("Action")) { app in
                            if savedIDs.contains(app.id) {
                                Button(MacLockL10n.text("Remove")) {
                                    showingDeferredRemoval = coordinator.removeApplication(bundleIdentifier: app.id)
                                }
                                .accessibilityLabel(MacLockL10n.format("Remove %@", app.name))
                            } else {
                                Text(MacLockL10n.text("Until lock ends"))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .width(min: 110, ideal: 130, max: 150)
                    }
                    .frame(height: CGFloat(30 * min(apps.count, 6) + 30))
                }
                Button(MacLockL10n.text("Add Application…"), action: addApplication)
                if coordinator.isActive && coordinator.untilStart == 0 {
                    Text(MacLockL10n.text("Save your work before adding an app. MacLock will close it immediately."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        } label: {
            Text(MacLockL10n.text("Blocked applications"))
                .font(.system(size: 24, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
        }
        .alert(MacLockL10n.text("Removal takes effect when the current lock ends"), isPresented: $showingDeferredRemoval) {
            Button(MacLockL10n.text("OK"), role: .cancel) {}
        } message: {
            Text(MacLockL10n.text("This app stays blocked until the timer ends. It has been removed from future locks."))
        }
    }
}

private struct BlockedApplicationLabel: View {
    let app: BlockedApp
    let isForFutureLocks: Bool

    @State private var applicationURL: URL?
    @State private var icon: NSImage?

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app")
                }
            }
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
            Text(applicationName)
            if isForFutureLocks {
                Text(MacLockL10n.text("Future locks only"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: app.id) {
            applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id)
            icon = applicationURL.map { NSWorkspace.shared.icon(forFile: $0.path) }
        }
    }

    private var applicationName: String {
        guard app.name == app.id, let applicationURL else { return app.name }
        return applicationURL.deletingPathExtension().lastPathComponent
    }
}
#endif
