import SwiftUI

struct AppLockSettingsSection: View {
    let lock: AppLock
    @State private var failed = false

    var body: some View {
        Section {
            Toggle(isOn: Binding(
                get: { lock.isEnabled },
                set: { value in
                    Task { failed = !(await lock.setEnabled(value)) }
                }
            )) {
                Label { Text("App lock") } icon: { Image.app("lock") }
                    .labelStyle(.settingsRow)
                    .frame(minHeight: Metrics.minTapTarget)
            }
            .disabled(lock.isBusy)
        } header: {
            SettingsHeader("Security")
        } footer: {
            Text("Require Face ID, Touch ID or your device passcode when opening Koppi. Widgets and Shortcuts are not locked.")
            if failed {
                Text("Authentication was not completed. Try again.")
                    .foregroundStyle(Palette.careText)
            }
        }
    }
}
