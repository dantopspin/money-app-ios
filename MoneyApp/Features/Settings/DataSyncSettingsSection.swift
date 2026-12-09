import SwiftUI

/// Settings section for private, local-first iCloud synchronization.
struct DataSyncSettingsSection: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.locale) private var locale

    private var sync: PersonalSyncService { store.personalSync }

    var body: some View {
        Section {
            Toggle(isOn: Binding(
                get: { sync.isEnabled },
                set: { enabled in
                    Task { await sync.setEnabled(enabled, store: store) }
                }
            )) {
                Label { Text("iCloud sync") } icon: { Image.app("icloud") }
                    .labelStyle(.settingsRow)
            }
            .disabled(store.isWriteBlocked)

            if sync.isEnabled {
                HStack(spacing: 12) {
                    Label {
                        Text("Sync status")
                    } icon: {
                        Image.app(statusSymbol)
                            .symbolEffect(.rotate, isActive: sync.isSyncing)
                    }
                    .labelStyle(.settingsRow)
                    Spacer(minLength: 8)
                    Text(statusText)
                        .font(.rowDetail)
                        .foregroundStyle(statusColor)
                        .multilineTextAlignment(.trailing)
                }

                if sync.status == .accountChanged {
                    Button {
                        Task { await sync.relinkAccount(store: store) }
                    } label: {
                        Label { Text("Re-link iCloud account") } icon: { Image.app("person.crop.circle.badge.checkmark") }
                            .labelStyle(.settingsRow)
                    }
                    .frame(minHeight: Metrics.minTapTarget)
                }

                Button {
                    Task { _ = await sync.syncNow(store: store) }
                } label: {
                    Label {
                        Text("Sync now")
                    } icon: {
                        Image.app("arrow.triangle.2.circlepath")
                            .symbolEffect(.rotate, isActive: sync.isSyncing)
                    }
                    .labelStyle(.settingsRow)
                }
                .disabled(sync.isSyncing || store.isWriteBlocked)
                .frame(minHeight: Metrics.minTapTarget)
            }
        } header: {
            SettingsHeader("Data & Sync")
        } footer: {
            Text(footerText)
        }
    }

    private var statusSymbol: String {
        switch sync.status {
        case .disabled: "icloud.slash"
        case .idle: "icloud"
        case .syncing: "arrow.triangle.2.circlepath"
        case .upToDate: "checkmark.icloud"
        case .offline: "icloud.slash"
        case .unavailable, .accountChanged, .error: "exclamationmark.icloud"
        }
    }

    private var statusText: String {
        switch sync.status {
        case .disabled:
            String(localized: "Off")
        case .idle:
            String(localized: "Ready")
        case .syncing:
            String(localized: "Syncing…")
        case .upToDate(let date):
            String(localized: "Updated \(date.formatted(.relative(presentation: .named)))")
        case .offline:
            String(localized: "Offline")
        case .unavailable:
            String(localized: "iCloud unavailable")
        case .accountChanged:
            String(localized: "Account changed")
        case .error:
            String(localized: "Sync paused")
        }
    }

    private var statusColor: Color {
        switch sync.status {
        case .upToDate: Palette.ok
        case .offline, .unavailable, .accountChanged, .error: Palette.careText
        case .disabled, .idle, .syncing: Palette.iron
        }
    }

    private var footerText: String {
        switch sync.status {
        case .error(let message):
            return message
        case .accountChanged:
            return PersonalSyncError.accountChanged.errorDescription ?? ""
        case .unavailable:
            return PersonalSyncError.iCloudUnavailable.errorDescription ?? ""
        case .offline:
            return PersonalSyncError.offline.errorDescription ?? ""
        default:
            return String(localized: "Syncs your cards, payments, bills, and goals privately through your Apple iCloud account. Your device remains the primary copy offline.")
        }
    }
}
