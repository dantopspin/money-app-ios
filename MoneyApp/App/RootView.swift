import SwiftUI

struct RootView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @AppStorage("hasFinishedOnboarding") private var hasFinishedOnboarding = false
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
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
        .sheet(isPresented: $router.isAddPresented) {
            AddPaymentSheet()
                .zoomsFrom(router.addSourceID, in: sheetZoom)
        }
        .sheet(isPresented: $router.isVoicePresented) {
            VoiceEntrySheet { }
        }
        .sheet(isPresented: $router.isCheckListPresented) {
            CheckListSheet()
        }
        .sheet(isPresented: $router.isSettingsPresented) {
            SettingsView()
        }
        .sheet(item: $store.sharedWelcome) { welcome in
            SharedPlanWelcomeSheet(welcome: welcome)
        }
        .onOpenURL(perform: router.open)
        .environment(\.hapticsEnabled, hapticsEnabled)
        .environment(\.sheetZoomNamespace, sheetZoom)
    }

    private func finishOnboarding() {
        hasFinishedOnboarding = true
    }
}

#Preview {
    RootView()
        .environment(MoneyStore.sample())
        .environment(AppRouter())
        .environment(PurchaseManager())
}
