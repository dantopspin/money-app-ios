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
    @Environment(\.locale) private var systemLocale
    @AppStorage("hasFinishedOnboarding") private var hasFinishedOnboarding = false
    @AppStorage("today.maskBalances") private var maskBalances = false
    @AppStorage(AppLanguage.storageKey) private var appLanguage: AppLanguage = .system

    init() {
        #if DEBUG
        ApplePayReviewMode.persistPrototypeLaunchArgumentIfPresent()
        #endif
        try? Tips.configure([.displayFrequency(.immediate)])
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if hasFinishedOnboarding && appLock.isLocked {
                    AppLockView(lock: appLock)
                } else {
                    RootView()
                }
            }
                .background(LockRootFrameProbe(locked: hasFinishedOnboarding && appLock.isLocked))
                .environment(appLock)
                .environment(store)
                .environment(router)
                .environment(purchases)
                // The first thing that happens, before anything is shown: a payday
                // may have passed while the app was closed.
                .task {
                    store.refreshLiveClock(force: true)
                    store.scheduleAttachmentOrphanPrune()
                }
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    await purchases.refreshEntitlements()
                    guard !Task.isCancelled else { return }
                    await store.refreshRates()
                    guard !Task.isCancelled else { return }
                    if SharedPlanService.isFeatureEnabled {
                        await store.syncSharedPlan()
                    }
                    guard !Task.isCancelled else { return }
                    if PersonalSyncService.isFeatureEnabled, store.personalSync.isEnabled {
                        _ = await store.personalSync.syncNow(store: store)
                    }
                    guard !Task.isCancelled else { return }
                    if UserDefaults.standard.bool(forKey: "hasFinishedOnboarding") {
                        await Reminders.reschedule(for: store)
                    }
                }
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
                .onChange(of: hasFinishedOnboarding, initial: true) { _, finished in
                    appLock.updateOnboarding(finished)
                    if !finished { router.resetForOnboarding() }
                }
                .onChange(of: maskBalances || appLock.isEnabled, initial: true) { _, privateMode in
                    if privateMode { MoneyStore.clearRememberedAmounts() }
                }
                .onChange(of: appLock.isLocked) { _, locked in
                    if !locked { _ = store.drainPendingWidgetQuickAdds() }
                }
                .onChange(of: appLock.isEnabled) { _, _ in
                    store.publishWidgetSnapshot()
                    Task { await Reminders.reschedule(for: store) }
                }
                .onChange(of: maskBalances) { _, _ in
                    store.publishWidgetSnapshot()
                    Task { await Reminders.reschedule(for: store) }
                }
                .onOpenURL { url in
                    guard !store.isWriteBlocked else { return }
                    router.open(url)
                }
                .onChange(of: appLanguage) { _, newValue in
                    newValue.applySystemDefaults()
                    Task { await Reminders.reschedule(for: store) }
                }
                .environment(\.locale, appLanguage.effectiveLocale(systemLocale: systemLocale))
                .tint(Palette.violetText)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                router.sceneDidBecomeActive()
                // A new day means a new daily number, and a payday that passed
                // while the app was shut means a new cycle.
                store.retryLoad()
                store.refreshLiveClock(force: true)
                _ = store.drainPendingWidgetQuickAdds()
            case .background:
                router.sceneDidEnterBackground()
                store.save()
                QuickAction.install(isReady: UserDefaults.standard.bool(forKey: "hasFinishedOnboarding"))
            case .inactive:
                LockLifecycle.shared.coverInactiveScenes()
            @unknown default:
                break
            }
        }
    }
}
