import SwiftUI

struct AppLockSettingsSection: View {
    @Environment(MoneyStore.self) private var store
    let lock: AppLock
    @State private var failed = false
    @AppStorage("today.maskBalances") private var maskBalances = false

    var body: some View {
        Section {
            Toggle(isOn: Binding(
                get: { lock.isEnabled },
                set: { value in
                    Task {
                        let ok = await lock.setEnabled(value)
                        failed = !ok
                        if ok { store.publishWidgetSnapshot() }
                    }
                }
            )) {
                Label { Text("App lock") } icon: { Image.app("lock") }
                    .labelStyle(.settingsRow)
                    .frame(minHeight: Metrics.minTapTarget)
            }
            .disabled(lock.isBusy)
            Toggle(isOn: $maskBalances) {
                Label { Text("Hide balances") } icon: { Image.app("eye.slash") }
                    .labelStyle(.settingsRow)
                    .frame(minHeight: Metrics.minTapTarget)
            }
        } header: {
            SettingsHeader("Privacy & security")
        } footer: {
            Text("Require Face ID, Touch ID or your device passcode when opening Koppi. Widgets and Shortcuts are not locked.")
            if failed {
                Text("Authentication was not completed. Try again.")
                    .foregroundStyle(Palette.careText)
            }
        }
    }
}
