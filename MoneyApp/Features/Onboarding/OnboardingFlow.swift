import SwiftUI

/// The first-run flow. Each step pushes in from the trailing edge (back pops the
/// other way); the main button sits in a bottom safe-area bar on every screen.
/// Welcome and Pro are dark; the setup steps show four progress dots.
struct OnboardingFlow: View {
    let onFinish: @MainActor () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var model = OnboardingModel()

    var body: some View {
        NavigationStack {
            ZStack {
                OnboardingStepView(model: model)
                    .id(model.step)
                    .transition(stepTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(model.step.isDark ? Palette.obsidian : Palette.bone)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.canGoBack {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.backward", action: model.back)
                    }
                }
                if let index = model.step.setupIndex {
                    ToolbarItem(placement: .principal) {
                        SetupDots(index: index, count: OnboardingStep.setupCount)
                    }
                }
            }
            .safeAreaBar(edge: .bottom) {
                OnboardingFooter(model: model, finish: onFinish)
            }
        }
        .environment(\.colorScheme, model.step.isDark ? .dark : colorScheme)
        .animation(.appSmooth, value: model.step)
        .haptic(.impact(weight: .light), trigger: model.step)
    }

    private var stepTransition: AnyTransition {
        if reduceMotion {
            .opacity
        } else {
            .push(from: model.isMovingBack ? .leading : .trailing)
        }
    }
}

#Preview {
    OnboardingFlow { }
        .environment(MoneyStore.sample())
        .environment(PurchaseManager())
}
