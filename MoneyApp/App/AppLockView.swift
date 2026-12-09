import SwiftUI

struct AppLockView: View {
    let lock: AppLock
    @Environment(\.scenePhase) private var scenePhase
    @State private var failed = false
    @AppStorage(Appearance.storageKey) private var appearance: Appearance = .auto

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image.app("lock")
                    .font(.title)
                    .accessibilityHidden(true)
                Text("Koppi is locked")
                    .font(.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                Text("Use Face ID, Touch ID or your device passcode to unlock.")
                    .font(.rowDetail)
                    .multilineTextAlignment(.center)
                PrimaryActionButton("Unlock Koppi", isEnabled: !lock.isBusy) {
                    Task {
                        failed = !(await lock.unlock())
                    }
                }
                if failed {
                    Text("Authentication was not completed. Try again.")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.careText)
                        .multilineTextAlignment(.center)
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.ground.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .preferredColorScheme(appearance.colorScheme)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            lock.foreground()
            await lock.automaticUnlock()
        }
    }
}
