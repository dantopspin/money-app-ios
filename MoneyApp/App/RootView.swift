import SwiftUI

struct RootView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(AppRouter.self) private var router
    @AppStorage("hasFinishedOnboarding") private var hasFinishedOnboarding = false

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
        .sheet(isPresented: $router.isCheckListPresented) {
            CheckListSheet()
        }
        .sheet(isPresented: $router.isSettingsPresented) {
            SettingsView()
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
}
