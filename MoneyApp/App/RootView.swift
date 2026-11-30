import SwiftUI

struct RootView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @AppStorage("hasFinishedOnboarding") private var hasFinishedOnboarding = false
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("hasSeenTour") private var hasSeenTour = false
    @Namespace private var sheetZoom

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
            case .add(let source):
                AddPaymentSheet()
                    .zoomsFrom(source, in: sheetZoom)
            case .voice:
                VoiceEntrySheet { }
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
        .environment(\.sheetZoomNamespace, sheetZoom)
    }

    /// A finished onboarding (first run or a re-run from Settings) is followed by the tour.
    private func finishOnboarding() {
        hasSeenTour = false
        hasFinishedOnboarding = true
    }
}

#Preview {
    RootView()
        .environment(MoneyStore.sample())
        .environment(AppRouter())
        .environment(PurchaseManager())
}
