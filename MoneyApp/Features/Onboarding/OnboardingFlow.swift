import SwiftUI

/// The first-run flow. Each step pushes in from the trailing edge (back pops the
/// other way); the main button sits in a bottom safe-area bar on every screen.
struct OnboardingFlow: View {
    let onFinish: @MainActor () -> Void
    @Environment(MoneyStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = OnboardingModel()

    var body: some View {
        NavigationStack {
            ZStack {
                OnboardingStepView(model: model)
                    .id(model.step)
                    .transition(stepTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Palette.paper)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.canGoBack {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Back", systemImage: "chevron.backward", action: model.back)
                    }
                }
                if let number = model.step.questionNumber {
                    ToolbarItem(placement: .principal) {
                        ProgressView(value: Double(number), total: Double(OnboardingStep.questionCount))
                            .tint(Palette.violet)
                            .frame(width: 140)
                            .animation(.appSmooth, value: number)
                            .accessibilityLabel(Text("Question \(number) of \(OnboardingStep.questionCount)"))
                    }
                }
            }
            .safeAreaBar(edge: .bottom) {
                OnboardingFooter(model: model, finish: finish)
            }
        }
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

    private func finish() {
        store.start(with: model.plan, bills: model.plannedBills, card: model.startingCard)
        onFinish()
    }
}

#Preview {
    OnboardingFlow { }
        .environment(MoneyStore.sample())
        .environment(PurchaseManager())
}
