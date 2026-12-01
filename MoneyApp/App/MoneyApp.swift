import SwiftUI
import TipKit

@main
struct MoneyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = MoneyStore.shared
    @State private var router = AppRouter.shared
    @State private var purchases = PurchaseManager()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        try? Tips.configure([.displayFrequency(.immediate)])
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if store.recoveryRequired {
                    ContentUnavailableView {
                        Label("Your money couldn't be loaded", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text("Your saved data has not been replaced. Unlock your iPhone and try again.")
                        if let error = store.saveError { Text(error) }
                    } actions: {
                        Button("Try again") { store.retryRecovery() }
                            .buttonStyle(.glassProminent)
                    }
                } else {
                    RootView()
                }
            }
                .environment(store)
                .environment(router)
                .environment(purchases)
                .task { await purchases.load() }
                .task { ScreenshotMode.apply(to: router) }
                .tint(Palette.violetText)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, store.recoveryRequired { store.retryRecovery() }
            guard !store.recoveryRequired else { return }
            switch phase {
            case .active:
                router.sceneDidBecomeActive()
                // A new day means a new daily number.
                store.now = .now
                ReviewMoments.recordActiveDay(.now)
                Task {
                    await store.refreshRates()
                    await store.syncSharedPlan()
                    await Reminders.reschedule(for: store)
                }
            case .background:
                router.sceneDidEnterBackground()
                store.save()
                QuickAction.install(isReady: UserDefaults.standard.bool(forKey: "hasFinishedOnboarding"))
            default:
                store.save()
            }
        }
    }
}
