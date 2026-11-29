import SwiftUI

struct RootView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @AppStorage("hasFinishedOnboarding") private var hasFinishedOnboarding = false
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true
    @AppStorage("appearance") private var appearance: AppAppearance = .system

    var body: some View {
        @Bindable var router = router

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
        .onOpenURL(perform: open)
        .environment(\.hapticsEnabled, hapticsEnabled)
        .preferredColorScheme(appearance.colorScheme)
    }

    /// Links from the widget: moneyapp://today and moneyapp://add.
    private func open(_ url: URL) {
        guard url.scheme == "moneyapp", hasFinishedOnboarding else { return }
        router.selectedTab = .today
        if url.host() == "add" {
            router.presentAdd()
        }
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
