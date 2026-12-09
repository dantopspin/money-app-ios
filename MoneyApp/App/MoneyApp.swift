import SwiftUI
import TipKit
import UIKit

@main
struct MoneyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = MoneyStore.shared
    @State private var router = AppRouter.shared
    @State private var purchases = PurchaseManager()
    @State private var appLock = AppLock.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        try? Tips.configure([.displayFrequency(.immediate)])
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if appLock.isLocked {
                    AppLockView(lock: appLock)
                } else {
                    RootView()
                }
            }
                .environment(appLock)
                .environment(store)
                .environment(router)
                .environment(purchases)
                // The first thing that happens, before anything is shown: a payday
                // may have passed while the app was closed.
                .task { store.refreshLiveClock(force: true) }
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(30)) } catch { return }
                        guard !Task.isCancelled else { return }
                        let previousDay = store.startOfToday
                        store.refreshLiveClock()
                        await purchases.refreshEntitlements()
                        if store.startOfToday != previousDay { store.publishWidgetSnapshot() }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    guard scenePhase == .active else { return }
                    store.refreshLiveClock(force: true)
                    store.publishWidgetSnapshot()
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                    guard scenePhase == .active else { return }
                    store.refreshLiveClock()
                    store.publishWidgetSnapshot()
                }
                .task { await purchases.load() }
                .task { ScreenshotMode.apply(to: router) }
                .onOpenURL { url in
                    guard appLock.isLocked, !store.isWriteBlocked else { return }
                    router.open(url)
                }
                .tint(Palette.violetText)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                appLock.foreground()
                router.sceneDidBecomeActive()
                // A new day means a new daily number, and a payday that passed
                // while the app was shut means a new cycle.
                store.retryLoad()
                store.refreshLiveClock(force: true)
                Task {
                    await purchases.refreshEntitlements()
                    await store.refreshRates()
                    if SharedPlanService.isFeatureEnabled {
                        await store.syncSharedPlan()
                    }
                    if UserDefaults.standard.bool(forKey: "hasFinishedOnboarding") {
                        await Reminders.reschedule(for: store)
                    }
                }
            case .background:
                appLock.background()
                if appLock.isLocked {
                    router.sheet = nil
                    router.todayDestination = nil
                    router.isAddMenuOpen = false
                    router.isTouring = false
                }
                router.sceneDidEnterBackground()
                store.save()
                QuickAction.install(isReady: UserDefaults.standard.bool(forKey: "hasFinishedOnboarding"))
            default:
                break
            }
        }
    }
}
