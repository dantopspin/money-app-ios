import SwiftUI

struct RootView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @AppStorage("hasFinishedOnboarding") private var hasFinishedOnboarding = false
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("hasSeenTour") private var hasSeenTour = false
    @AppStorage(Appearance.storageKey) private var appearance: Appearance = .auto
    @AppStorage("importAfterOnboarding") private var importAfterOnboarding = false

    var body: some View {
        @Bindable var router = router
        @Bindable var store = store

        ZStack {
            if hasFinishedOnboarding {
                MainTabView()
                    .transition(.opacity)
            } else {
                OnboardingFlow(onFinish: finishOnboarding)
                    .transition(.opacity)
            }
        }
        .animation(.appSmooth, value: hasFinishedOnboarding)
        .sheet(item: $router.sheet) { sheet in
            switch sheet {
            case .add:
                AddPaymentSheet()
            case .voice:
                VoiceEntrySheet { }
            case .snap:
                SnapReceiptSheet { }
            case .importFile:
                ImportSheet()
            case .checkList:
                CheckListSheet()
            case .settings:
                SettingsView()
            }
        }
        .sheet(item: $store.sharedWelcome) { welcome in
            SharedPlanWelcomeSheet(welcome: welcome)
        }
        .onOpenURL(perform: router.open)
        .environment(\.hapticsEnabled, hapticsEnabled)
        .preferredColorScheme(appearance.colorScheme)
    }

    /// A finished onboarding (first run or a re-run from Settings) is followed by the tour.
    private func finishOnboarding() {
        hasSeenTour = false
        hasFinishedOnboarding = true
        // Chose "I already use another app" on Welcome. The tour waits for this sheet.
        if importAfterOnboarding {
            importAfterOnboarding = false
            router.sheet = .importFile
        }
    }
}

#Preview {
    RootView()
        .environment(MoneyStore.sample())
        .environment(AppRouter())
        .environment(PurchaseManager())
}
