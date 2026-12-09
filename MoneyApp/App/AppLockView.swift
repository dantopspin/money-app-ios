import SwiftUI

struct AppLockView: View {
    let lock: AppLock
    @Environment(MoneyStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmErase = false
    @State private var eraseFailed = false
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
                    Task { _ = await lock.unlock() }
                }
                if let failure = lock.failure {
                    Text(failure.message)
                        .font(.rowDetail)
                        .foregroundStyle(Palette.careText)
                        .multilineTextAlignment(.center)
                }
                if lock.failure == .passcodeNotSet {
                    Button("Delete saved data and start again", role: .destructive) {
                        confirmErase = true
                    }
                    .frame(minHeight: Metrics.minTapTarget)
                }
                if eraseFailed {
                    Text("Could not erase data. Koppi remains locked.")
                        .font(.rowDetail)
                        .foregroundStyle(Palette.careText)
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
        .confirmationDialog("Permanently delete your saved data?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Delete saved data", role: .destructive) {
                guard lock.failure == .passcodeNotSet, lock.isLocked else { return }
                do { try store.startFresh() } catch { eraseFailed = true }
            }
        } message: {
            Text("This removes your financial records and recovery copies from this iPhone. It cannot be undone.")
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await lock.automaticUnlock()
        }
    }
}
